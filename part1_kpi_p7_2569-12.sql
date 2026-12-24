-- part1_kpi_p7_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p6_2569-12.sql · รันซ้ำได้ (idempotent)
-- ข้อมูลผู้ป่วย KPI (.936)
-- 1) ทุกบัญชีที่ใช้งานได้ของหอ อ่านผู้ป่วยได้ทุกราย · แก้/ลบ/โอน/ประเมิน ยังเป็นสิทธิ์เดิม (pi_can_edit / pi_can_delete / pi_transfer ไม่เปลี่ยน)
-- 2) ชื่อ HN AN เข้ารหัส (AES-256) ก่อนลงฐาน · กุญแจอยู่ใน Supabase Vault ชื่อ pi_key_v1 · ห้ามลบกุญแจนี้ ถ้าหายจะอ่านข้อมูลเดิมไม่ได้
--    ครอบคลุม: ทะเบียน · แบบฟอร์มเอกสาร (ยกเว้น pi / no ที่มีแต่ตัวเลข) · รายการ AN ในสำเนาที่ส่ง · สำเนากู้คืนของการล้างข้อมูล
-- 3) อ่านชื่อ HN AN ได้ทาง rpc pi_read เท่านั้น และบันทึกผู้เปิดดูทุกครั้ง (คนเดิม เรื่องเดิม ภายใน 30 นาที = แถวเดียว) · เก็บ 365 วัน · อ่านบันทึกได้เฉพาะแอดมินและหัวหน้าหอ
-- ย้อนกลับ: Reference/rollback_part1_kpi_p7.sql (ถอดรหัสข้อมูลกลับให้ก่อน)
begin;

-- ---------- กุญแจและการเข้ารหัส (เรียกตรงไม่ได้ทุกบทบาท) ----------
do $key$
begin
  if not exists (select 1 from vault.secrets where name = 'pi_key_v1') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'pi_key_v1', 'KPI patient identity key - DO NOT DELETE');
  end if;
end
$key$;

create or replace function public.pi_key()
 returns text language plpgsql stable security definer set search_path to 'public', 'vault'
as $function$
declare v text;
begin
  select decrypted_secret into v from vault.decrypted_secrets where name = 'pi_key_v1';
  if coalesce(length(v), 0) < 64 then raise exception 'pi_key_missing'; end if;
  return v;
end
$function$;

create or replace function public.pi_seal(p text, p_key text)
 returns text language sql volatile security definer set search_path to 'public'
as $function$
  select case when p is null or p = '' then p
              else 'enc1:' || translate(encode(extensions.pgp_sym_encrypt(p, p_key, 'cipher-algo=aes256, s2k-mode=1, compress-algo=0'), 'base64'), E'\n', '') end
$function$;

create or replace function public.pi_open(p text, p_key text)
 returns text language sql stable security definer set search_path to 'public'
as $function$
  select case when p like 'enc1:%' then extensions.pgp_sym_decrypt(decode(substr(p, 6), 'base64'), p_key) else p end
$function$;

create or replace function public.pi_an_hash(p_org text, p_an text, p_key text)
 returns text language sql immutable security definer set search_path to 'public'
as $function$
  select case when x.n in ('', '-') then null else encode(extensions.hmac(p_org || '|' || x.n, p_key, 'sha256'), 'hex') end
    from (select upper(regexp_replace(coalesce(p_an, ''), '\s', '', 'g')) as n) x
$function$;

create or replace function public.kpi_unseal(p jsonb)
 returns jsonb language sql stable security definer set search_path to 'public'
as $function$
  select case when jsonb_typeof(p) = 'object' and p ? '_e' then public.pi_open(p ->> '_e', public.pi_key())::jsonb else p end
$function$;

-- ---------- ทะเบียนผู้ป่วย ----------
alter table public.pi_records add column if not exists an_h text;

create or replace function public.pi_records_seal()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
declare
  k text := public.pi_key();
  o public.pi_records;
begin
  if tg_op = 'UPDATE' then o := old; end if;
  -- ค่าเดิม (ทั้งแบบรหัสและแบบอ่านได้) คงรหัสเดิมไว้ → ไม่ถือว่าข้อมูลเปลี่ยน
  new.an      := case when o.an      like 'enc1:%' and (new.an      = o.an      or public.pi_open(o.an, k)      = new.an)      then o.an
                      when new.an      ~* '^\s*enc1:' then new.an      else public.pi_seal(new.an, k) end;
  new.hn      := case when o.hn      like 'enc1:%' and (new.hn      = o.hn      or public.pi_open(o.hn, k)      = new.hn)      then o.hn
                      when new.hn      ~* '^\s*enc1:' then new.hn      else public.pi_seal(new.hn, k) end;
  new.pt_name := case when o.pt_name like 'enc1:%' and (new.pt_name = o.pt_name or public.pi_open(o.pt_name, k) = new.pt_name) then o.pt_name
                      when new.pt_name ~* '^\s*enc1:' then new.pt_name else public.pi_seal(new.pt_name, k) end;
  -- รหัสที่ส่งเข้ามาเองต้องถอดได้จริง
  begin
    new.an_h := public.pi_an_hash(new.org_owner_id, public.pi_open(new.an, k), k);
    perform public.pi_open(new.hn, k), public.pi_open(new.pt_name, k);
  exception when others then raise exception 'invalid_patient_identity';
  end;
  if new.an ~* '^\s*enc1:' and new.an not like 'enc1:%' or new.hn ~* '^\s*enc1:' and new.hn not like 'enc1:%' or new.pt_name ~* '^\s*enc1:' and new.pt_name not like 'enc1:%' then
    raise exception 'invalid_patient_identity';
  end if;
  return new;
end
$function$;

-- เข้ารหัสแถวเดิม (ไม่ขึ้นป้ายข้อมูลเปลี่ยน ไม่เปลี่ยนเวลาแก้ไข)
do $mig$
declare k text := public.pi_key();
begin
  if exists (select 1 from public.pi_records r where r.an_h is null or (r.an <> '' and r.an not like 'enc1:%')) then
    alter table public.pi_records disable trigger user;
    update public.pi_records r
       set an_h    = public.pi_an_hash(r.org_owner_id, public.pi_open(r.an, k), k),
           an      = case when r.an      like 'enc1:%' then r.an      else public.pi_seal(r.an, k) end,
           hn      = case when r.hn      like 'enc1:%' then r.hn      else public.pi_seal(r.hn, k) end,
           pt_name = case when r.pt_name like 'enc1:%' then r.pt_name else public.pi_seal(r.pt_name, k) end;
    alter table public.pi_records enable trigger user;
  end if;
end
$mig$;

drop index if exists public.pi_records_org_an_uq;
create unique index pi_records_org_an_uq on public.pi_records (org_owner_id, an_h) where an_h is not null;

drop trigger if exists pi_records_seal on public.pi_records;
drop trigger if exists zz_pi_records_seal on public.pi_records;
create trigger zz_pi_records_seal before insert or update on public.pi_records for each row execute function public.pi_records_seal();   -- ทำงานหลัง guard/touch (เรียงตามชื่อ)

create or replace function public.pi_can_view(r public.pi_records)
 returns boolean language sql stable security definer set search_path to 'public'
as $function$
  select exists (select 1 from public.dr_me() m where m.org_owner_id = r.org_owner_id)
$function$;

-- ---------- บันทึกผู้เปิดดู ----------
create table if not exists public.pi_access_log (
  id           bigint generated always as identity primary key,
  org_owner_id text not null,
  uid          uuid not null,
  nurse_id     text,
  by_name      text,
  kind         text not null check (kind in ('list', 'case', 'xls', 'sync')),
  case_id      uuid,
  at           timestamptz not null default now(),
  last_at      timestamptz not null default now(),
  n            integer not null default 1
);
create index if not exists pi_access_log_org_last on public.pi_access_log (org_owner_id, last_at desc);
create index if not exists pi_access_log_uid_last on public.pi_access_log (uid, last_at desc);
alter table public.pi_access_log enable row level security;
alter table public.pi_access_log force row level security;
revoke all on table public.pi_access_log from public, anon, authenticated;
grant all on table public.pi_access_log to service_role;

create or replace function public.pi_access_note(p_kind text, p_case uuid)
 returns void language plpgsql security definer set search_path to 'public'
as $function$
declare v_org text; v_nid text;
begin
  select m.org_owner_id, m.nurse_id into v_org, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  perform pg_advisory_xact_lock(hashtextextended('pi_access|' || auth.uid()::text, 0));
  update public.pi_access_log l set last_at = now(), n = l.n + 1
   where l.id = (select x.id from public.pi_access_log x
                  where x.uid = auth.uid() and x.kind = p_kind and x.case_id is not distinct from p_case and x.last_at > now() - interval '30 minutes'
                  order by x.last_at desc limit 1);
  if not found then
    insert into public.pi_access_log (org_owner_id, uid, nurse_id, by_name, kind, case_id)
    values (v_org, auth.uid(), v_nid, (select coalesce(nullif(btrim(u.display_name), ''), u.username) from public.app_users u where u.id = auth.uid()), p_kind, p_case);
  end if;
end
$function$;

create or replace function public.pi_log_case(p_id uuid)
 returns void language plpgsql security definer set search_path to 'public'
as $function$
begin
  if not exists (select 1 from public.pi_records r join public.dr_me() m on m.org_owner_id = r.org_owner_id where r.id = p_id) then raise exception 'case_not_found'; end if;
  perform public.pi_access_note('case', p_id);
end
$function$;

create or replace function public.pi_access_logs(p_days integer default 30)
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_org text; v_role text;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m limit 1;
  if v_org is null or v_role not in ('admin', 'head') then raise exception 'forbidden_admin_head_only'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('at', x.at, 'last', x.last_at, 'n', x.n, 'nid', x.nurse_id, 'by', x.by_name, 'k', x.kind, 'case', x.case_id) order by x.last_at desc), '[]'::jsonb)
            from (select * from public.pi_access_log l where l.org_owner_id = v_org and l.last_at >= now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 365))
                   order by l.last_at desc limit 500) x);
end
$function$;

-- ---------- อ่านทะเบียนแบบถอดรหัส ----------
create or replace function public.pi_read(p_lo date default null, p_hi date default null, p_ids uuid[] default null, p_mine boolean default false, p_src text default 'list')
 returns setof public.pi_records language plpgsql volatile security definer set search_path to 'public'
as $function$
declare v_org text; v_nid text; k text; r public.pi_records;
begin
  select m.org_owner_id, m.nurse_id into v_org, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if not coalesce(p_mine, false) then perform public.pi_access_note(case when p_src in ('xls', 'sync') then p_src else 'list' end, null); end if;
  k := public.pi_key();
  for r in select * from public.pi_records x
            where x.org_owner_id = v_org
              and (p_lo is null or x.discharge_date is null or x.discharge_date >= p_lo or x.admit_date >= p_lo)
              and (p_hi is null or x.admit_date <= p_hi)
              and (p_ids is null or x.id = any (p_ids))
              and (not coalesce(p_mine, false) or (x.nurse_id = v_nid and x.discharge_date is null)) loop
    r.an := public.pi_open(r.an, k); r.hn := public.pi_open(r.hn, k); r.pt_name := public.pi_open(r.pt_name, k); r.an_h := null;
    return next r;
  end loop;
end
$function$;

-- ---------- แบบฟอร์มเอกสาร · สำเนาที่ส่ง · สำเนากู้คืน ----------
create or replace function public.kpi_doc_data_seal()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if new.perm_key not in ('pi', 'no') and not (new.data ? '_e') then new.data := jsonb_build_object('_e', public.pi_seal(new.data::text, public.pi_key())); end if;
  return new;
end
$function$;

create or replace function public.kpi_doc_sub_seal()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if jsonb_typeof(new.snapshot_json -> 'an') = 'array' then
    new.snapshot_json := jsonb_set(new.snapshot_json, '{an}', jsonb_build_object('_e', public.pi_seal((new.snapshot_json -> 'an')::text, public.pi_key())));
  end if;
  return new;
end
$function$;

create or replace function public.kpi_reset_log_seal()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if jsonb_typeof(new.items) = 'array' then
    new.items := (select coalesce(jsonb_agg(case when e.v ->> 't' = 'doc' and e.v ? 'val' and not (jsonb_typeof(e.v -> 'val') = 'object' and e.v -> 'val' ? '_e')
                                                 then jsonb_set(e.v, '{val}', jsonb_build_object('_e', public.pi_seal((e.v -> 'val')::text, public.pi_key()))) else e.v end order by e.o), '[]'::jsonb)
                    from jsonb_array_elements(new.items) with ordinality e(v, o));
  end if;
  return new;
end
$function$;

drop trigger if exists kpi_doc_data_seal on public.kpi_doc_data;
create trigger kpi_doc_data_seal before insert or update on public.kpi_doc_data for each row execute function public.kpi_doc_data_seal();
drop trigger if exists kpi_doc_sub_seal on public.kpi_doc_submissions;
create trigger kpi_doc_sub_seal before insert or update on public.kpi_doc_submissions for each row execute function public.kpi_doc_sub_seal();
drop trigger if exists kpi_reset_log_seal on public.kpi_reset_log;
create trigger kpi_reset_log_seal before insert or update on public.kpi_reset_log for each row execute function public.kpi_reset_log_seal();

update public.kpi_doc_data set data = data where perm_key not in ('pi', 'no') and not (data ? '_e');
update public.kpi_doc_submissions set snapshot_json = snapshot_json where jsonb_typeof(snapshot_json -> 'an') = 'array';
update public.kpi_reset_log l set items = items where exists (select 1 from jsonb_array_elements(l.items) e(v) where e.v ->> 't' = 'doc' and not (jsonb_typeof(e.v -> 'val') = 'object' and e.v -> 'val' ? '_e'));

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
    v_cur.data := public.kpi_unseal(v_cur.data);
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
    from (select d.perm_key, case when (extract(epoch from d.updated_at) * 1000000)::bigint::text || case when a.ok then 'f' else 'r' end is distinct from (coalesce(p_known, '{}'::jsonb) ->> d.perm_key) then public.kpi_unseal(d.data) end as data, a.ok, (extract(epoch from d.updated_at) * 1000000)::bigint::text || case when a.ok then 'f' else 'r' end as ver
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
      select public.kpi_unseal(d.data) into v_old from public.kpi_doc_data d where d.org_owner_id = v_org and d.perm_key = v_i ->> 'k' for update;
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
    if v_t = 'doc' then v_i := jsonb_set(v_i, '{val}', public.kpi_unseal(v_i -> 'val')); end if;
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
      if v_t = 'doc' then select public.kpi_unseal(d.data) into v_old from public.kpi_doc_data d where d.org_owner_id = v_org and d.perm_key = v_i ->> 'k' for update;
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

-- ---------- สิทธิ์เรียกใช้ ----------
do $acl$
declare f text;
begin
  foreach f in array array['pi_key()', 'pi_seal(text, text)', 'pi_open(text, text)', 'pi_an_hash(text, text, text)', 'kpi_unseal(jsonb)', 'pi_access_note(text, uuid)',
                           'pi_records_seal()', 'kpi_doc_data_seal()', 'kpi_doc_sub_seal()', 'kpi_reset_log_seal()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['pi_read(date, date, uuid[], boolean, text)', 'pi_log_case(uuid)', 'pi_access_logs(integer)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end
$acl$;

do $do$
begin
  if to_regnamespace('cron') is null then
    raise notice 'KPI_P7: ไม่มี pg_cron ในฐานนี้ · ข้ามการตั้งเวลา';
    return;
  end if;
  perform cron.schedule('pi-access-purge', '37 20 * * *', $q$delete from public.pi_access_log where last_at < now() - interval '365 days'$q$);
end
$do$;

commit;
notify pgrst, 'reload schema';
