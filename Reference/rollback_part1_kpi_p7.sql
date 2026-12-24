-- ย้อนกลับ part1_kpi_p7_2569-12.sql ให้เหมือนหลังรัน p6 · รันซ้ำได้ · ถอดรหัสข้อมูลกลับทั้งหมดก่อน · ไม่ลบกุญแจใน Vault
-- ⚠️ ชื่อ HN AN จะกลับไปอ่านได้ตรง ๆ ในฐาน และบันทึกผู้เปิดดูจะถูกลบ
begin;
do $do$
declare k text;
begin
  if to_regprocedure('public.pi_key()') is null then return; end if;
  k := public.pi_key();
  drop trigger if exists zz_pi_records_seal on public.pi_records;
  drop trigger if exists kpi_doc_data_seal on public.kpi_doc_data;
  drop trigger if exists kpi_doc_sub_seal on public.kpi_doc_submissions;
  drop trigger if exists kpi_reset_log_seal on public.kpi_reset_log;
  alter table public.pi_records disable trigger user;
  update public.pi_records r set an = public.pi_open(r.an, k), hn = public.pi_open(r.hn, k), pt_name = public.pi_open(r.pt_name, k);
  alter table public.pi_records enable trigger user;
  update public.kpi_doc_data d set data = public.kpi_unseal(d.data) where d.data ? '_e';
  update public.kpi_doc_submissions s set snapshot_json = jsonb_set(s.snapshot_json, '{an}', public.kpi_unseal(s.snapshot_json -> 'an')) where s.snapshot_json #> '{an,_e}' is not null;
  update public.kpi_reset_log l set items = (select coalesce(jsonb_agg(case when e.v ->> 't' = 'doc' and e.v ? 'val' then jsonb_set(e.v, '{val}', public.kpi_unseal(e.v -> 'val')) else e.v end order by e.o), '[]'::jsonb) from jsonb_array_elements(l.items) with ordinality e(v, o));
end $do$;

CREATE OR REPLACE FUNCTION public.pi_can_view(r pi_records)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_dz   jsonb;
  v_is_pi boolean;
begin
  if public.pi_can_edit(r) then
    return true;
  end if;

  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null or v_org <> r.org_owner_id or v_nid is null or v_nid = '' then
    return false;
  end if;

  v_dz := coalesce(r.diseases, '[]'::jsonb);
  v_is_pi := (
    r.bi is not null
    or r.braden is not null
    or coalesce(r.old_src, 'ไม่มี') <> 'ไม่มี'
    or r.new_status = 'เกิด'
    or (jsonb_typeof(v_dz) = 'array' and v_dz ? 'pi')
  );

  -- D6: พยาบาลผู้รับผิดชอบเอกสารเห็นทุกเคสของภาวะที่ตนรับผิดชอบ (อ่านอย่างเดียว)
  return exists (
    select 1
      from public.kpi_doc_owners o
     where o.org_owner_id = r.org_owner_id
       and o.nurse_id = v_nid
       and (
         (o.perm_key = 'pi' and v_is_pi)
         or exists (
           select 1
             from public.kpi_perm_disease_map pm
            where pm.perm_key = o.perm_key
              and pm.perm_key <> 'pi'
              and jsonb_typeof(v_dz) = 'array'
              and v_dz ? pm.disease_id
         )
       )
  );
end
$function$;

CREATE OR REPLACE FUNCTION public.kpi_doc_data_save(p_perm_key text, p_data jsonb, p_base text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_pk   text := btrim(coalesce(p_perm_key, ''));
  v_cur  public.kpi_doc_data;
  v_ver  text;
  v_ts   timestamptz := clock_timestamp();
  v_r    record;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if v_pk !~ '^[A-Za-z0-9_-]{1,64}$' then raise exception 'invalid_perm_key'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then raise exception 'forbidden_doc_owner_only'; end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'invalid_data'; end if;
  if octet_length(p_data::text) > 2000000 then raise exception 'data_too_large'; end if;

  perform pg_advisory_xact_lock(hashtextextended('kpi_doc_data|' || v_org || '|' || v_pk, 0));
  select * into v_cur from public.kpi_doc_data d where d.org_owner_id = v_org and d.perm_key = v_pk for update;
  if found then
    v_ver := (extract(epoch from v_cur.updated_at) * 1000000)::bigint::text || 'f';
    if v_ver is distinct from p_base then
      return jsonb_build_object('ok', false, 'conflict', true, 'v', v_ver, 'data', v_cur.data);
    end if;
    update public.kpi_doc_data d set data = p_data, updated_by = auth.uid(), updated_at = v_ts
     where d.org_owner_id = v_org and d.perm_key = v_pk;
  else
    insert into public.kpi_doc_data (org_owner_id, perm_key, data, updated_by, updated_at) values (v_org, v_pk, p_data, auth.uid(), v_ts);
  end if;
  -- เอกสารงวดที่อนุมัติ/ส่งแล้ว ถ้าเนื้อหาของงวดนั้นเปลี่ยน → ขึ้นป้าย "ข้อมูลเปลี่ยน" (ต้องส่งใหม่)
  for v_r in
    update public.kpi_doc_submissions s set data_changed_after_approve = true, updated_at = now()
     where s.org_owner_id = v_org and s.perm_key = v_pk and s.status in ('approved', 'sent') and not s.data_changed_after_approve
       and public.kpi_doc_period_part(v_pk, coalesce(v_cur.data, '{}'::jsonb), s.period_key) is distinct from public.kpi_doc_period_part(v_pk, p_data, s.period_key)
    returning s.period_key
  loop
    insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
    values (v_org, v_pk, v_r.period_key, 'data_changed', auth.uid(), v_nid, '{}'::jsonb);
  end loop;
  return jsonb_build_object('ok', true, 'v', (extract(epoch from v_ts) * 1000000)::bigint::text || 'f');
end
$function$;

CREATE OR REPLACE FUNCTION public.kpi_doc_data_get(p_known jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org text;
  v_out jsonb;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  select coalesce(jsonb_object_agg(t.perm_key, jsonb_build_object('v', t.ver, 'full', t.ok,
           'data', case when t.ok then t.data else public.kpi_doc_public(t.perm_key, t.data) end)), '{}'::jsonb)
    into v_out
    from (select d.perm_key, d.data, a.ok, (extract(epoch from d.updated_at) * 1000000)::bigint::text || case when a.ok then 'f' else 'r' end as ver
            from public.kpi_doc_data d
            cross join lateral (select public.kpi_can_read_doc(d.org_owner_id, d.perm_key) as ok) a
           where d.org_owner_id = v_org) t
   where t.ver is distinct from (coalesce(p_known, '{}'::jsonb) ->> t.perm_key);
  return v_out;
end
$function$;

CREATE OR REPLACE FUNCTION public.kpi_admin_reset(p_items jsonb, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.kpi_admin_reset_undo(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;

drop index if exists public.pi_records_org_an_uq;
alter table public.pi_records drop column if exists an_h;
create unique index pi_records_org_an_uq on public.pi_records (org_owner_id, upper(regexp_replace(an, '\s', '', 'g'))) where regexp_replace(coalesce(an, ''), '\s', '', 'g') not in ('', '-');
drop function if exists public.pi_read(date, date, uuid[], boolean, text);
drop function if exists public.pi_log_case(uuid);
drop function if exists public.pi_access_logs(integer);
drop function if exists public.pi_access_note(text, uuid);
drop table if exists public.pi_access_log;
drop function if exists public.pi_records_seal();
drop function if exists public.kpi_doc_data_seal();
drop function if exists public.kpi_doc_sub_seal();
drop function if exists public.kpi_reset_log_seal();
drop function if exists public.kpi_unseal(jsonb);
drop function if exists public.pi_an_hash(text, text, text);
drop function if exists public.pi_open(text, text);
drop function if exists public.pi_seal(text, text);
drop function if exists public.pi_key();
do $do$ begin
  if to_regnamespace('cron') is not null then
    perform cron.unschedule(j.jobname) from cron.job j where j.jobname = 'pi-access-purge';
  end if;
end $do$;
commit;
notify pgrst, 'reload schema';
