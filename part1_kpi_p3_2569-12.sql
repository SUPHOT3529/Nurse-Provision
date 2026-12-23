-- part1_kpi_p3_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p2_2569-12.sql · รันซ้ำได้ (idempotent)
-- 1) ล้างข้อมูล/สถานะ KPI ที่เกิดจากการกดผิด — เฉพาะแอดมินหอ (role = 'admin') · เก็บสำเนาก่อนล้าง 30 วัน กู้คืนได้ · ทุกครั้งมีเหตุผลและผู้ทำ
-- 2) รองหัวหน้าใช้สิทธิ์ KPI เท่าพยาบาล · 3) ตัวชี้วัด Stroke ไม่นับรายที่ยังไม่ลงค่า + จำนวนรายที่ค้างลง · 4) ยอดรวมหอของ HAPI (piTot)
-- การรันไฟล์นี้ไม่ลบข้อมูลใด ๆ
begin;

create table if not exists public.kpi_reset_log (
  id           bigint generated always as identity primary key,
  org_owner_id text not null,
  at           timestamptz not null default now(),
  by_uid       uuid default auth.uid(),
  by_name      text,
  reason       text not null check (length(btrim(reason)) between 3 and 300),
  items        jsonb not null,           -- สำเนาก่อนล้าง (มีข้อมูลผู้ป่วย: ห้ามเข้าถึงตรง)
  undone_at    timestamptz
);
create index if not exists kpi_reset_log_org_at on public.kpi_reset_log (org_owner_id, at desc);
alter table public.kpi_reset_log enable row level security;
alter table public.kpi_reset_log force row level security;
revoke all on table public.kpi_reset_log from public, anon, authenticated;
grant all on table public.kpi_reset_log to service_role;

alter table public.kpi_doc_events drop constraint if exists kpi_doc_events_event_type_check;
alter table public.kpi_doc_events add constraint kpi_doc_events_event_type_check check (event_type = any (array[
  'submit','approve','reject','ack_change','central_send','download_approved','data_changed','admin_reset','admin_undo']));

create or replace function public.kpi_reset_admin()
returns text language plpgsql stable security definer set search_path = public as $fn$
declare v_org text; v_role text;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m limit 1;
  if v_org is null or v_role is distinct from 'admin' then raise exception 'forbidden_admin_only'; end if;
  return v_org;
end
$fn$;

-- เขียนเอกสารหนึ่งชุดกลับ + ขึ้นป้าย "ข้อมูลเปลี่ยน" ให้งวดที่อนุมัติแล้วและเนื้อหาเปลี่ยนจริง
create or replace function public.kpi_reset_doc_write(p_org text, p_pk text, p_old jsonb, p_new jsonb)
returns void language plpgsql security definer set search_path = public as $fn$
declare v_r record;
begin
  update public.kpi_doc_data d set data = p_new, updated_by = auth.uid(), updated_at = clock_timestamp() where d.org_owner_id = p_org and d.perm_key = p_pk;
  for v_r in
    update public.kpi_doc_submissions s set data_changed_after_approve = true, updated_at = now()
     where s.org_owner_id = p_org and s.perm_key = p_pk and s.status in ('approved', 'sent') and not s.data_changed_after_approve
       and public.kpi_doc_period_part(p_pk, p_old, s.period_key) is distinct from public.kpi_doc_period_part(p_pk, p_new, s.period_key)
    returning s.period_key
  loop
    insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid) values (p_org, p_pk, v_r.period_key, 'data_changed', auth.uid());
  end loop;
end
$fn$;

-- p_items: [{t:'sub',k,p,v} | {t:'fix',id} | {t:'day',id,v} | {t:'hp',id,k} | {t:'doc',k,path[],m?} | {t:'sp',fy,path[]}]
-- รายการใดผิดหรือถูกแก้ไปก่อน = ไม่ล้างอะไรเลยทั้งชุด
create or replace function public.kpi_admin_reset(p_items jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare
  v_org  text := public.kpi_reset_admin();
  v_rsn  text := btrim(coalesce(p_reason, ''));
  v_i    jsonb; v_t text; v_path text[]; v_old jsonb; v_new jsonb; v_cut jsonb;
  v_out  jsonb := '[]'::jsonb;
  v_sub  public.kpi_doc_submissions; v_fix public.kpi_case_fix_requests; v_day public.pi_daily; v_rec public.pi_records; v_sp public.kpi_service_profile_yearly;
  v_id   bigint;
begin
  if length(v_rsn) not between 3 and 300 then raise exception 'reason_required'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 500 then raise exception 'invalid_items'; end if;
  perform pg_advisory_xact_lock(hashtextextended('kpi_reset|' || v_org, 0));
  delete from public.kpi_reset_log l where l.at < now() - interval '30 days';

  for v_i in select e.value from jsonb_array_elements(p_items) with ordinality e(value, o) order by case when e.value ->> 't' = 'sub' then 0 else 1 end, e.o loop
    v_t := v_i ->> 't';
    if v_t = 'sub' then
      delete from public.kpi_doc_submissions s where s.org_owner_id = v_org and s.perm_key = v_i ->> 'k' and s.period_key = v_i ->> 'p'
        and s.updated_at = (v_i ->> 'v')::timestamptz returning * into v_sub;
      if not found then raise exception 'stale_item'; end if;
      insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, detail_json)
      values (v_org, v_sub.perm_key, v_sub.period_key, 'admin_reset', auth.uid(), jsonb_build_object('version_no', v_sub.version_no, 'from', v_sub.status, 'reason', v_rsn));
      v_out := v_out || jsonb_build_object('t', v_t, 'row', to_jsonb(v_sub));
    elsif v_t = 'fix' then
      delete from public.kpi_case_fix_requests f where f.org_owner_id = v_org and f.id = (v_i ->> 'id')::bigint returning * into v_fix;
      if not found then raise exception 'stale_item'; end if;
      v_out := v_out || jsonb_build_object('t', v_t, 'row', to_jsonb(v_fix));
    elsif v_t = 'day' then
      delete from public.pi_daily d where d.org_owner_id = v_org and d.id = (v_i ->> 'id')::uuid and d.updated_at = (v_i ->> 'v')::timestamptz returning * into v_day;
      if not found then raise exception 'stale_item'; end if;
      v_cut := null;   -- ผลประเมินแผลล่าสุดในทะเบียนที่มาจากวันนี้
      select jsonb_build_object('wound_eval', r.wound_eval, 'wound_eval_date', r.wound_eval_date) into v_cut from public.pi_records r where r.id = v_day.record_id and r.wound_eval_date = v_day.d;
      if v_cut is not null then update public.pi_records r set wound_eval = null, wound_eval_date = null where r.id = v_day.record_id; end if;
      v_out := v_out || jsonb_build_object('t', v_t, 'row', to_jsonb(v_day), 'we', v_cut);
    elsif v_t = 'hp' then
      if coalesce(v_i ->> 'k', '') not in ('stroke', 'stemi', 'sepsis', 'dm', 'pc', 'phlebitis') then raise exception 'invalid_items'; end if;
      select * into v_rec from public.pi_records r where r.org_owner_id = v_org and r.id = (v_i ->> 'id')::uuid for update;
      if not found or v_rec.hapi -> (v_i ->> 'k') is null then raise exception 'stale_item'; end if;
      update public.pi_records r set hapi = r.hapi - (v_i ->> 'k') where r.id = v_rec.id;
      v_out := v_out || jsonb_build_object('t', v_t, 'id', v_rec.id, 'k', v_i ->> 'k', 'val', v_rec.hapi -> (v_i ->> 'k'));
    elsif v_t = 'doc' then
      select coalesce(array_agg(x.v order by x.o), '{}') into v_path from jsonb_array_elements_text(v_i -> 'path') with ordinality x(v, o);
      if cardinality(v_path) = 0 or not (v_path = array['dzSub'] or (cardinality(v_path) between 2 and 5
           and v_path[1] in ('mr','ic','icByDept','no','stat','risk','sepsis','dm','pc','phlebitis','stemiDoc','piTot'))) then raise exception 'invalid_items'; end if;
      select d.data into v_old from public.kpi_doc_data d where d.org_owner_id = v_org and d.perm_key = v_i ->> 'k' for update;
      if not found or v_old #> v_path is null then raise exception 'stale_item'; end if;
      if v_i ? 'm' then   -- รายการในทั้งปีที่เป็นของเดือนเดียว (Phlebitis)
        if v_path[1] <> 'phlebitis' or (v_i ->> 'm') !~ '^\d{4}-\d{2}$' or jsonb_typeof(v_old #> v_path) <> 'array' then raise exception 'invalid_items'; end if;
        select jsonb_agg(x.v) filter (where x.hit), coalesce(jsonb_agg(x.v) filter (where not x.hit), '[]'::jsonb) into v_cut, v_new
          from (select e.v, coalesce(e.v ->> 'foundDate' like (v_i ->> 'm') || '-%', false) as hit from jsonb_array_elements(v_old #> v_path) e(v)) x;
        if v_cut is null then raise exception 'stale_item'; end if;
        v_new := jsonb_set(v_old, v_path, v_new);
      else
        v_cut := v_old #> v_path; v_new := v_old #- v_path;
      end if;
      perform public.kpi_reset_doc_write(v_org, v_i ->> 'k', v_old, v_new);
      v_out := v_out || jsonb_build_object('t', v_t, 'k', v_i ->> 'k', 'path', to_jsonb(v_path), 'm', v_i -> 'm', 'val', v_cut);
    elsif v_t = 'sp' then
      select coalesce(array_agg(x.v order by x.o), '{}') into v_path from jsonb_array_elements_text(v_i -> 'path') with ordinality x(v, o);
      if cardinality(v_path) <> 2 or v_path[1] not in ('wl', 'ind') then raise exception 'invalid_items'; end if;
      select * into v_sp from public.kpi_service_profile_yearly y where y.org_owner_id = v_org and y.fy_be = (v_i ->> 'fy')::int for update;
      if not found or v_sp.metrics_json #> v_path is null then raise exception 'stale_item'; end if;
      if coalesce((v_sp.metrics_json ->> 'archived')::boolean, false) then raise exception 'fy_archived'; end if;
      update public.kpi_service_profile_yearly y set metrics_json = y.metrics_json #- v_path where y.org_owner_id = v_org and y.fy_be = v_sp.fy_be;
      v_out := v_out || jsonb_build_object('t', v_t, 'fy', v_sp.fy_be, 'path', to_jsonb(v_path), 'val', v_sp.metrics_json #> v_path);
    else
      raise exception 'invalid_items';
    end if;
  end loop;

  insert into public.kpi_reset_log (org_owner_id, by_name, reason, items)
  values (v_org, (select u.display_name from public.app_users u where u.id = auth.uid()), v_rsn, v_out) returning id into v_id;
  return jsonb_build_object('id', v_id, 'n', jsonb_array_length(v_out));
end
$fn$;

-- กู้คืน: คืนเฉพาะจุดที่ยังว่าง ไม่ทับข้อมูลที่ลงใหม่หลังล้าง
create or replace function public.kpi_admin_reset_undo(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare
  v_org text := public.kpi_reset_admin();
  v_log public.kpi_reset_log;
  v_i jsonb; v_t text; v_path text[]; v_old jsonb; v_new jsonb; v_n int; v_ok int := 0; v_skip int := 0;
begin
  perform pg_advisory_xact_lock(hashtextextended('kpi_reset|' || v_org, 0));
  select * into v_log from public.kpi_reset_log l where l.id = p_id and l.org_owner_id = v_org and l.at >= now() - interval '30 days' for update;
  if not found then raise exception 'reset_not_found'; end if;
  if v_log.undone_at is not null then raise exception 'already_undone'; end if;
  for v_i in select e.value from jsonb_array_elements(v_log.items) e(value) order by case when e.value ->> 't' = 'sub' then 1 else 0 end loop
    v_t := v_i ->> 't'; v_n := 0;
    if v_t = 'sub' then
      insert into public.kpi_doc_submissions select * from jsonb_populate_record(null::public.kpi_doc_submissions, v_i -> 'row') on conflict do nothing;
      get diagnostics v_n = row_count;
      if v_n > 0 then insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, detail_json)
        values (v_org, v_i #>> '{row,perm_key}', v_i #>> '{row,period_key}', 'admin_undo', auth.uid(), jsonb_build_object('version_no', v_i #> '{row,version_no}')); end if;
    elsif v_t = 'fix' then
      if exists (select 1 from public.pi_records r where r.org_owner_id = v_org and r.id::text = v_i #>> '{row,case_id}') then
        insert into public.kpi_case_fix_requests select * from jsonb_populate_record(null::public.kpi_case_fix_requests, v_i -> 'row') on conflict do nothing;
        get diagnostics v_n = row_count;
      end if;
    elsif v_t = 'day' then
      if exists (select 1 from public.pi_records r where r.org_owner_id = v_org and r.id::text = v_i #>> '{row,record_id}') then
        insert into public.pi_daily select * from jsonb_populate_record(null::public.pi_daily, v_i -> 'row') on conflict do nothing;
        get diagnostics v_n = row_count;
        if v_n > 0 and jsonb_typeof(v_i -> 'we') = 'object' then
          update public.pi_records r set wound_eval = v_i #>> '{we,wound_eval}', wound_eval_date = (v_i #>> '{we,wound_eval_date}')::date
           where r.id::text = v_i #>> '{row,record_id}' and r.wound_eval_date is null;
        end if;
      end if;
    elsif v_t = 'hp' then
      update public.pi_records r set hapi = coalesce(r.hapi, '{}'::jsonb) || jsonb_build_object(v_i ->> 'k', v_i -> 'val')
       where r.org_owner_id = v_org and r.id::text = v_i ->> 'id' and coalesce(r.hapi, '{}'::jsonb) -> (v_i ->> 'k') is null;
      get diagnostics v_n = row_count;
    elsif v_t in ('doc', 'sp') then
      select array_agg(x.v order by x.o) into v_path from jsonb_array_elements_text(v_i -> 'path') with ordinality x(v, o);
      v_old := null;
      if v_t = 'doc' then select d.data into v_old from public.kpi_doc_data d where d.org_owner_id = v_org and d.perm_key = v_i ->> 'k' for update;
      else select y.metrics_json into v_old from public.kpi_service_profile_yearly y where y.org_owner_id = v_org and y.fy_be = (v_i ->> 'fy')::int
             and not coalesce((y.metrics_json ->> 'archived')::boolean, false) for update; end if;
      if v_old is not null then
        v_new := v_old;
        for n in 1 .. cardinality(v_path) - 1 loop
          if v_new #> v_path[1:n] is null then v_new := jsonb_set(v_new, v_path[1:n], '{}'::jsonb, true); end if;
        end loop;
        if jsonb_typeof(v_i -> 'm') = 'string' then
          if not exists (select 1 from jsonb_array_elements(coalesce(v_new #> v_path, '[]'::jsonb)) e(v) where e.v ->> 'foundDate' like (v_i ->> 'm') || '-%') then
            v_new := jsonb_set(v_new, v_path, coalesce(v_new #> v_path, '[]'::jsonb) || (v_i -> 'val'), true); v_n := 1;
          end if;
        elsif v_new #> v_path is null then v_new := jsonb_set(v_new, v_path, v_i -> 'val', true); v_n := 1;
        end if;
        if v_n > 0 and v_t = 'doc' then perform public.kpi_reset_doc_write(v_org, v_i ->> 'k', v_old, v_new);
        elsif v_n > 0 then update public.kpi_service_profile_yearly y set metrics_json = v_new where y.org_owner_id = v_org and y.fy_be = (v_i ->> 'fy')::int; end if;
      end if;
    end if;
    if v_n > 0 then v_ok := v_ok + 1; else v_skip := v_skip + 1; end if;
  end loop;
  update public.kpi_reset_log l set undone_at = now() where l.id = p_id;
  return jsonb_build_object('restored', v_ok, 'skipped', v_skip);
end
$fn$;

-- ประวัติการล้าง (ไม่ส่งสำเนาข้อมูลผู้ป่วย)
create or replace function public.kpi_admin_reset_logs()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare v_org text := public.kpi_reset_admin();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'at', l.at, 'by', l.by_name, 'reason', l.reason, 'n', jsonb_array_length(l.items), 'undone_at', l.undone_at) order by l.at desc), '[]'::jsonb)
            from public.kpi_reset_log l where l.org_owner_id = v_org and l.at >= now() - interval '30 days');
end
$fn$;

revoke all on function public.kpi_reset_admin(), public.kpi_reset_doc_write(text, text, jsonb, jsonb), public.kpi_admin_reset(jsonb, text), public.kpi_admin_reset_undo(bigint), public.kpi_admin_reset_logs() from public, anon, authenticated;
grant execute on function public.kpi_reset_admin(), public.kpi_reset_doc_write(text, text, jsonb, jsonb) to service_role;
grant execute on function public.kpi_admin_reset(jsonb, text), public.kpi_admin_reset_undo(bigint), public.kpi_admin_reset_logs() to authenticated, service_role;

-- ── 2) งาน KPI: รองหัวหน้า = พยาบาล (แก้เฉพาะรายชื่อบทบาทในฟังก์ชัน/กติกาของ KPI · ส่วนอื่นคงเดิมทุกตัวอักษร) ──
do $do$
declare v_f record; v_p record; v_q text; v_c text;
begin
  for v_f in select pg_get_functiondef(p.oid) as def from pg_proc p
              where p.pronamespace = 'public'::regnamespace and p.prosrc like '%''admin'', ''head'', ''deputy''%'
                and p.proname in ('pi_can_edit','pi_can_delete','pi_transfer','pi_guard_ownership','kpi_doc_review','kpi_can_read_doc','kpi_doc_owners_set','kpi_doc_log_download',
                                  'kpi_doc_editor_email_set','kpi_is_doc_owner_or_exec','kpi_fix_request_mark_fixed') loop
    execute replace(v_f.def, '''admin'', ''head'', ''deputy''', '''admin'', ''head''');
  end loop;
  for v_p in select c.tablename, c.policyname, c.qual, c.with_check from pg_policies c where c.schemaname = 'public'
              and c.tablename in ('kpi_doc_editor_emails','kpi_doc_owners','kpi_doc_settings','kpi_service_profile_yearly') and coalesce(c.qual, '') || coalesce(c.with_check, '') like '%''deputy''::text%' loop
    v_q := replace(v_p.qual, ', ''deputy''::text', ''); v_c := replace(v_p.with_check, ', ''deputy''::text', '');
    execute format('alter policy %I on public.%I', v_p.policyname, v_p.tablename) || coalesce(' using (' || v_q || ')', '') || coalesce(' with check (' || v_c || ')', '');
  end loop;
end
$do$;

-- ── 3) pi_ward_summary: ร้อยละ Stroke หารเฉพาะรายที่ลงค่าแล้ว (ตรงกับ kpiStrokeCalcRange ใน .923) ──
do $do$
declare v_d text; v_r text[]; v_x text[][] := array[
  [$x$and s ->> 'cocRep' = 'Y')::int as coc_rep$x$, $x$and s ->> 'cocRep' = 'Y')::int as coc_rep,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and coalesce(s ->> 'onset', '') <> '')::int as on_f,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and coalesce(s ->> 'rtpa', '') <> '')::int as rtpa_f,
      count(*) filter (where coalesce(s ->> 'swal', '') <> '')::int as swal_f,
      count(*) filter (where coalesce(s ->> 'edu', '') <> '')::int as edu_f,
      count(*) filter (where coalesce(s ->> 'coc', '') <> '' and discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead)'))::int as coc_f,
      count(*) filter (where coalesce(s ->> 'type', '') = '' or coalesce(s ->> 'swal', '') = ''
        or (s ->> 'type' = 'Ischemic Stroke (I63)' and (coalesce(s ->> 'onset', '') = '' or coalesce(s ->> 'rtpa', '') = ''))
        or (coalesce(s ->> 'pt', '') = '' and (discharge_date is not null or (now() at time zone 'Asia/Bangkok')::date - admit_date >= 3))
        or (discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead)') and (coalesce(s ->> 'edu', '') = '' or coalesce(s ->> 'coc', '') = '' or coalesce(s ->> 'bi1', '') = ''))
        or (discharge_date is not null and (coalesce(s ->> 'pneu', '') = '' or coalesce(s ->> 'cauti', '') = '' or coalesce(s ->> 'fall', '') = '' or (coalesce(s ->> 'pi2', '') = '' and eff_pi2 is not true))))::int as st_miss,
      count(*) filter (where coalesce(s ->> 'pneu', '') <> '')::int as pneu_f,
      count(*) filter (where coalesce(s ->> 'cauti', '') <> '')::int as cauti_f,
      count(*) filter (where coalesce(s ->> 'pi2', '') <> '')::int as pi2_f,
      count(*) filter (where coalesce(s ->> 'fall', '') <> '')::int as fall_f$x$],
  [$x$'pneu',       a.pneu,$x$, $x$'pneu',       case when a.pneu > 0 or a.n = 0 or a.pneu_f > 0 then a.pneu end,$x$],
  [$x$'cauti',      a.cauti,$x$, $x$'cauti',      case when a.cauti > 0 or a.n = 0 or a.cauti_f > 0 then a.cauti end,$x$],
  [$x$'pi2',        a.pi2,$x$, $x$'pi2',        case when a.pi2 > 0 or a.n = 0 or a.pi2_f > 0 then a.pi2 end,$x$],
  [$x$'fall',       a.fall,$x$, $x$'fall',       case when a.fall > 0 or a.n = 0 or a.fall_f > 0 then a.fall end,$x$],
  ['case when a.isch > 0 then round((a.on45::numeric / a.isch::numeric)', 'case when a.on_f > 0 then round((a.on45::numeric / a.on_f::numeric)'],
  ['case when a.isch > 0 then round((a.rtpa::numeric / a.isch::numeric)', 'case when a.rtpa_f > 0 then round((a.rtpa::numeric / a.rtpa_f::numeric)'],
  ['case when a.n > 0 then round((a.swal_done::numeric / a.n::numeric)', 'case when a.swal_f > 0 then round((a.swal_done::numeric / a.swal_f::numeric)'],
  ['case when coalesce(nullif(a.pt_elig, 0), a.n) > 0 then round((a.pt_done::numeric / coalesce(nullif(a.pt_elig, 0), a.n)::numeric)', 'case when a.pt_elig > 0 then round((a.pt_done::numeric / a.pt_elig::numeric)'],
  ['case when a.n > 0 then round((a.edu::numeric / a.n::numeric)', 'case when a.edu_f > 0 then round((a.edu::numeric / a.edu_f::numeric)'],
  ['case when coalesce(nullif(a.dc_alive, 0), a.n) > 0 then round((a.coc_sent::numeric / coalesce(nullif(a.dc_alive, 0), a.n)::numeric)', 'case when a.coc_f > 0 then round((least(a.coc_sent, a.coc_f)::numeric / a.coc_f::numeric)'],
  [$x$'cocSent',    a.coc_sent,$x$, $x$'miss',       a.st_miss,
    'cocSent',    a.coc_sent,$x$]];
begin
  select pg_get_functiondef('public.pi_ward_summary(date,date)'::regprocedure) into v_d;
  if v_d like '%as st_miss%' then return; end if;
  foreach v_r slice 1 in array v_x loop
    if length(v_d) - length(replace(v_d, v_r[1], '')) <> length(v_r[1]) then raise exception 'pi_ward_summary ไม่ตรงฉบับที่คาดไว้: %', left(v_r[1], 80); end if;
    v_d := replace(v_d, v_r[1], v_r[2]);
  end loop;
  execute v_d;
end
$do$;

-- ── 4) ยอดรวมหอของ HAPI ที่ผู้รับผิดชอบลงเอง (kpi_doc_data 'pi' → piTot[ปีงบ][เดือน]) : ทุกคนในหอเห็นตัวเลข · อนุมัติแล้วเปลี่ยน = ขึ้นป้ายข้อมูลเปลี่ยน ──
do $do$
declare v_d text; v_a text;
begin
  select pg_get_functiondef('public.kpi_doc_public(text,jsonb)'::regprocedure) into v_d;
  if v_d not like '%piTot%' then
    v_a := 'elsif p_pk in (''dm'', ''pc'', ''stat'') then';
    if length(v_d) - length(replace(v_d, v_a, '')) <> length(v_a) then raise exception 'kpi_doc_public ไม่ตรงฉบับที่คาดไว้'; end if;
    execute replace(v_d, v_a, 'elsif p_pk = ''pi'' then
    return jsonb_build_object(''piTot'', coalesce(public.kpi_json_nums(v -> ''piTot''), ''{}''::jsonb));
  ' || v_a);
  end if;
  select pg_get_functiondef('public.kpi_doc_period_part(text,jsonb,text)'::regprocedure) into v_d;
  if v_d not like '%piTot%' then
    v_a := 'when ''_stemi'' then';
    if length(v_d) - length(replace(v_d, v_a, '')) <> length(v_a) then raise exception 'kpi_doc_period_part ไม่ตรงฉบับที่คาดไว้'; end if;
    execute replace(v_d, v_a, 'when ''pi''    then p_data #> array[''piTot'', fy, m]
    ' || v_a);
  end if;
end
$do$;

commit;
notify pgrst, 'reload schema';
