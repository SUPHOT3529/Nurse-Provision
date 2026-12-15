-- ════════════════════════════════════════════════════════════════════
-- ระบบจัดตารางเวรพยาบาล · ตั้งค่าฐานข้อมูลหน่วยงานใหม่ (ครั้งแรก)
-- แม่แบบสำหรับ dept-provision: __REF7__ = 7 ตัวแรกของ project ref (แทนค่าอัตโนมัติ)
-- คัดโครงสร้างจากต้นแบบ (ส่วนที่ 1 · 2026-12-08): 14 ตาราง · 57 ฟังก์ชัน · สิทธิ์ RLS · ทริกเกอร์ · Realtime
-- วิธีใช้: Supabase → SQL Editor → วางทั้งไฟล์ → Run (รันซ้ำได้ ไม่ลบข้อมูลเดิม)
-- ท้ายไฟล์: ตั้งบัญชี "admin" ที่สร้างไว้แล้ว ให้เป็นแอดมินของหน่วยงาน
-- ════════════════════════════════════════════════════════════════════
set check_function_bodies = off;
create extension if not exists pgcrypto with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;
-- ═══ smnc_op: แทน smnc_exec ด้วยคำสั่งลงลายมือชื่อ HMAC-SHA256 (service_role เท่านั้น · idempotent) ═══
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.smnc_cfg (
  id integer primary key check (id = 1),
  hmac_key text not null,
  allow_apply boolean not null default true,
  allow_wipe boolean not null default true,
  updated_at timestamptz not null default now()
);

create table if not exists public.smnc_nonce (
  nonce text primary key,
  at timestamptz not null default now()
);

create table if not exists public.smnc_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  op text not null,
  ok boolean not null,
  detail text
);

alter table public.smnc_cfg enable row level security;
alter table public.smnc_cfg force row level security;
alter table public.smnc_nonce enable row level security;
alter table public.smnc_nonce force row level security;
alter table public.smnc_log enable row level security;
alter table public.smnc_log force row level security;

revoke all on table public.smnc_cfg, public.smnc_nonce, public.smnc_log from public, anon, authenticated, service_role;
revoke all on sequence public.smnc_log_id_seq from public, anon, authenticated, service_role;

insert into public.smnc_cfg (id, hmac_key)
values (1, '__SMNC_KEY__')
on conflict (id) do nothing;

create or replace function public.smnc_op(
  p_op text,
  p_ts bigint,
  p_nonce text,
  p_sql text default null,
  p_sig text default ''
) returns json
language plpgsql
security definer
set search_path = public, extensions
as $smnc$
declare
  v_cfg record;
  v_now bigint := extract(epoch from now())::bigint;
  v_sql text := nullif(p_sql, '');
  v_sql_hash text := coalesce(encode(digest(convert_to(v_sql, 'utf8'), 'sha256'), 'hex'), '');
  v_sql_len integer := coalesce(length(p_sql), 0);
  v_msg text;
  v_exp text;
  v_sig text := lower(coalesce(p_sig, ''));
  v_diff integer := 0;
  v_i integer;
  v_ins integer := 0;
  v_tbl text;
  v_meta text := 'sha256=' || v_sql_hash || ' len=' || v_sql_len;
begin
  select hmac_key, allow_apply, allow_wipe into v_cfg
  from public.smnc_cfg
  where id = 1;

  if not found or v_cfg.hmac_key is null or v_cfg.hmac_key = '__SMNC_KEY__' or length(v_cfg.hmac_key) < 32 then
    insert into public.smnc_log (op, ok, detail) values (coalesce(p_op, ''), false, 'not_configured ' || v_meta);
    return json_build_object('ok', false, 'error', 'not_configured');
  end if;

  if p_ts is null or abs(v_now - p_ts) > 300 then
    insert into public.smnc_log (op, ok, detail) values (coalesce(p_op, ''), false, 'stale_ts ' || v_meta);
    return json_build_object('ok', false, 'error', 'stale_ts');
  end if;

  v_msg := coalesce(p_op, '') || '|' || p_ts::text || '|' || coalesce(p_nonce, '') || '|' || v_sql_hash;
  v_exp := encode(hmac(convert_to(v_msg, 'utf8'), convert_to(v_cfg.hmac_key, 'utf8'), 'sha256'), 'hex');

  if length(v_sig) <> length(v_exp) then
    v_diff := 1;
  else
    for v_i in 1..length(v_exp) loop
      v_diff := v_diff | (ascii(substr(v_sig, v_i, 1)) # ascii(substr(v_exp, v_i, 1)));
    end loop;
  end if;

  if v_diff <> 0 then
    insert into public.smnc_log (op, ok, detail) values (coalesce(p_op, ''), false, 'bad_sig ' || v_meta);
    return json_build_object('ok', false, 'error', 'bad_sig');
  end if;

  if p_nonce is null or length(p_nonce) < 16 or length(p_nonce) > 64 then
    insert into public.smnc_log (op, ok, detail) values (coalesce(p_op, ''), false, 'replay ' || v_meta);
    return json_build_object('ok', false, 'error', 'replay');
  end if;

  insert into public.smnc_nonce (nonce) values (p_nonce) on conflict (nonce) do nothing;
  get diagnostics v_ins = row_count;
  if v_ins = 0 then
    insert into public.smnc_log (op, ok, detail) values (coalesce(p_op, ''), false, 'replay ' || v_meta);
    return json_build_object('ok', false, 'error', 'replay');
  end if;
  delete from public.smnc_nonce where at < now() - interval '1 day';
  if random() < 0.02 then
    delete from public.smnc_log where at < now() - interval '90 days';
  end if;

  if p_op = 'ping' then
    insert into public.smnc_log (op, ok, detail) values ('ping', true, v_meta);
    return json_build_object(
      'ok', true,
      'version', '1.0',
      'allow_apply', v_cfg.allow_apply,
      'allow_wipe', v_cfg.allow_wipe
    );
  end if;

  if p_op = 'apply_schema' then
    if not v_cfg.allow_apply then
      insert into public.smnc_log (op, ok, detail) values ('apply_schema', false, 'op_disabled ' || v_meta);
      return json_build_object('ok', false, 'error', 'op_disabled');
    end if;
    if v_sql is null or length(btrim(v_sql)) = 0 then
      insert into public.smnc_log (op, ok, detail) values ('apply_schema', false, 'bad_op ' || v_meta);
      return json_build_object('ok', false, 'error', 'bad_op');
    end if;
    execute v_sql;
    insert into public.smnc_log (op, ok, detail) values ('apply_schema', true, v_meta);
    return json_build_object('ok', true, 'op', 'apply_schema');
  end if;

  if p_op = 'wipe_ward' then
    if not v_cfg.allow_wipe then
      insert into public.smnc_log (op, ok, detail) values ('wipe_ward', false, 'op_disabled ' || v_meta);
      return json_build_object('ok', false, 'error', 'op_disabled');
    end if;
    foreach v_tbl in array array[
      'day_request_log','day_requests','dm_pins','nurse_photos','nurse_schedule_data',
      'org_secrets','ot_rates','rl_hits','shift_swaps','user_presence','user_sessions',
      'user_signatures','username_directory','pi_records','app_users',
      'pi_daily','ward_files','doc_audit_log','kpi_doc_owners'
    ] loop
      if to_regclass('public.' || v_tbl) is not null then
        execute format('truncate table public.%I restart identity cascade', v_tbl);
      end if;
    end loop;
    delete from auth.users;
    insert into public.smnc_log (op, ok, detail) values ('wipe_ward', true, 'wiped');
    return json_build_object('ok', true, 'op', 'wipe_ward', 'wiped', true);
  end if;

  insert into public.smnc_log (op, ok, detail) values (coalesce(p_op, ''), false, 'bad_op ' || v_meta);
  return json_build_object('ok', false, 'error', 'bad_op');
end;
$smnc$;

revoke all on function public.smnc_op(text, bigint, text, text, text) from public, anon, authenticated;
grant execute on function public.smnc_op(text, bigint, text, text, text) to service_role;

drop function if exists public.smnc_exec(text);

create sequence if not exists public.day_request_log_id_seq;
create sequence if not exists public.day_requests_id_seq;
create sequence if not exists public.rl_hits_id_seq;
create sequence if not exists public.shift_swaps_id_seq;

create table if not exists public.nurse_schedule_data (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  data jsonb not null,
  updated_at timestamp with time zone default now() not null,
  created_at timestamp with time zone default now() not null,
  constraint nurse_schedule_data_user_id_key UNIQUE (user_id),
  constraint nurse_schedule_data_pkey PRIMARY KEY (id)
);

create table if not exists public.username_directory (
  username_lower text not null,
  email text not null,
  org_owner_id uuid not null,
  created_at timestamp with time zone default now() not null,
  constraint username_directory_email_key UNIQUE (email),
  constraint username_directory_pkey PRIMARY KEY (username_lower)
);

create table if not exists public.app_users (
  id uuid not null,
  org_owner_id uuid not null,
  username text not null,
  role text not null,
  nurse_id text,
  display_name text,
  active boolean default true not null,
  created_at timestamp with time zone default now() not null,
  self_edited boolean default false not null,
  constraint app_users_pkey PRIMARY KEY (id),
  constraint app_users_role_check CHECK ((role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text, 'nurse'::text])))
);

create table if not exists public.day_requests (
  id bigint default nextval('day_requests_id_seq'::regclass) not null,
  org_owner_id text not null,
  nurse_id text not null,
  req_date date not null,
  code text not null,
  requested_by uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null,
  pending boolean default false not null,
  pend_code text,
  pend_at timestamp with time zone,
  is_default boolean default false not null,
  constraint day_requests_org_owner_id_nurse_id_req_date_key UNIQUE (org_owner_id, nurse_id, req_date),
  constraint day_requests_pkey PRIMARY KEY (id),
  constraint day_requests_code_check CHECK ((code = ANY (ARRAY['X'::text, 'VA'::text, 'ML'::text, 'ป'::text, 'ช'::text, 'บ'::text, 'ด'::text, 'ชบ'::text, 'ชด'::text]))),
  constraint day_requests_pend_code_check CHECK (((pend_code IS NULL) OR (pend_code = ANY (ARRAY['X'::text, 'VA'::text, 'ML'::text, 'ป'::text, 'ช'::text, 'บ'::text, 'ด'::text, 'ชบ'::text, 'ชด'::text]))))
);

create table if not exists public.shift_swaps (
  id bigint default nextval('shift_swaps_id_seq'::regclass) not null,
  org_owner_id text not null,
  kind text default 'swap'::text not null,
  status text default 'wait_rcv'::text not null,
  req_nid text not null,
  req_name text,
  req_pos text,
  req_date date not null,
  req_from text,
  req_to text,
  rcv_nid text,
  rcv_name text,
  rcv_pos text,
  rcv_date date,
  rcv_from text,
  rcv_to text,
  req_sign text,
  rcv_sign text,
  head_sign text,
  req_signed_at timestamp with time zone,
  rcv_signed_at timestamp with time zone,
  head_signed_at timestamp with time zone,
  head_name text,
  note text,
  reason text,
  applied boolean default false not null,
  requested_by uuid default auth.uid(),
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  constraint shift_swaps_pkey PRIMARY KEY (id),
  constraint shift_swaps_kind_check CHECK ((kind = ANY (ARRAY['swap'::text, 'head'::text]))),
  constraint shift_swaps_status_check CHECK ((status = ANY (ARRAY['wait_rcv'::text, 'wait_head'::text, 'approved'::text, 'rejected'::text, 'head_rejected'::text, 'cancelled'::text, 'closed'::text])))
);

create table if not exists public.user_signatures (
  user_id uuid not null,
  sig text not null,
  updated_at timestamp with time zone default now() not null,
  constraint user_signatures_pkey PRIMARY KEY (user_id)
);

create table if not exists public.user_sessions (
  user_id uuid not null,
  session_id text not null,
  device text default ''::text not null,
  updated_at timestamp with time zone default now() not null,
  constraint user_sessions_pkey PRIMARY KEY (user_id)
);

create table if not exists public.nurse_photos (
  org_owner_id uuid not null,
  nurse_id text not null,
  photo text not null,
  updated_at timestamp with time zone default now() not null,
  constraint nurse_photos_pkey PRIMARY KEY (org_owner_id, nurse_id),
  constraint nurse_photos_photo_check CHECK (((length(photo) <= 120000) AND ((photo ~ '^tpl:a[0-9]{1,2}$'::text) OR (photo ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$'::text))))
);

create table if not exists public.rl_hits (
  id bigint default nextval('rl_hits_id_seq'::regclass) not null,
  k text not null,
  at timestamp with time zone default now() not null,
  constraint rl_hits_pkey PRIMARY KEY (id)
);

create table if not exists public.dm_pins (
  org_owner_id uuid not null,
  hash text not null,
  set_at timestamp with time zone default now() not null,
  constraint dm_pins_pkey PRIMARY KEY (org_owner_id)
);

create table if not exists public.ot_rates (
  org_owner_id uuid not null,
  data jsonb default '{}'::jsonb not null,
  updated_at timestamp with time zone default now() not null,
  constraint ot_rates_pkey PRIMARY KEY (org_owner_id)
);

create table if not exists public.org_secrets (
  org_owner_id uuid not null,
  bk_pw text,
  set_at timestamp with time zone default now() not null,
  constraint org_secrets_pkey PRIMARY KEY (org_owner_id)
);

create table if not exists public.user_presence (
  user_id uuid not null,
  org_owner_id uuid not null,
  name text default ''::text not null,
  role text default ''::text not null,
  seen_at timestamp with time zone default now() not null,
  constraint user_presence_pkey PRIMARY KEY (user_id)
);

create table if not exists public.day_request_log (
  id bigint default nextval('day_request_log_id_seq'::regclass) not null,
  org_owner_id text not null,
  nurse_id text not null,
  req_date date not null,
  act text not null,
  code text,
  from_code text,
  by_uid uuid,
  at timestamp with time zone default now() not null,
  constraint day_request_log_pkey PRIMARY KEY (id),
  constraint day_request_log_act_check CHECK ((act = ANY (ARRAY['add'::text, 'dflt'::text, 'pend'::text, 'chg'::text, 'rej'::text, 'del'::text])))
);
alter sequence public.rl_hits_id_seq owned by public.rl_hits.id;
alter sequence public.day_requests_id_seq owned by public.day_requests.id;
alter sequence public.day_request_log_id_seq owned by public.day_request_log.id;
alter sequence public.shift_swaps_id_seq owned by public.shift_swaps.id;
do $x$ begin alter table public.app_users add constraint app_users_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE; exception when duplicate_object then null; end $x$;
do $x$ begin alter table public.nurse_schedule_data add constraint nurse_schedule_data_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE; exception when duplicate_object then null; end $x$;
do $x$ begin alter table public.user_presence add constraint user_presence_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE; exception when duplicate_object then null; end $x$;
do $x$ begin alter table public.user_sessions add constraint user_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE; exception when duplicate_object then null; end $x$;
CREATE INDEX IF NOT EXISTS day_request_log_org_at ON public.day_request_log USING btree (org_owner_id, at);
CREATE INDEX IF NOT EXISTS day_request_log_org_date ON public.day_request_log USING btree (org_owner_id, req_date);
CREATE INDEX IF NOT EXISTS day_requests_org_date_idx ON public.day_requests USING btree (org_owner_id, req_date);
CREATE INDEX IF NOT EXISTS rl_hits_k_at ON public.rl_hits USING btree (k, at);
CREATE INDEX IF NOT EXISTS shift_swaps_org_date_idx ON public.shift_swaps USING btree (org_owner_id, req_date);
CREATE INDEX IF NOT EXISTS user_presence_org_seen ON public.user_presence USING btree (org_owner_id, seen_at DESC);

-- ฟังก์ชัน
CREATE OR REPLACE FUNCTION public.admin_purge_data(p_kind text, p_before date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text;
  v_org  uuid;
  v_n    integer := 0;
  v_this_month date := date_trunc('month', (now() at time zone 'Asia/Bangkok'))::date;
  has_org boolean;
begin
  -- สิทธิ์: บัญชีในตาราง app_users (admin/head/deputy) หรือเจ้าของข้อมูลหน่วยงาน (แอดมินหลัก)
  select role, org_owner_id into v_role, v_org from app_users where id = auth.uid() and coalesce(active, true) limit 1;
  if v_role is null and exists (select 1 from nurse_schedule_data where user_id = auth.uid()) then
    v_role := 'admin'; v_org := auth.uid();
  end if;
  if v_role is null or v_role not in ('admin', 'head', 'deputy') then
    raise exception 'ไม่มีสิทธิ์ลบข้อมูล (เฉพาะแอดมิน / หัวหน้าหน่วยงาน)';
  end if;
  if p_kind in ('req', 'swap') and (p_before is null or p_before > v_this_month) then
    raise exception 'ลบข้อมูลของเดือนปัจจุบันหรืออนาคตไม่ได้';
  end if;

  if p_kind = 'req' then
    select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'day_requests' and column_name = 'org_owner_id') into has_org;
    if has_org then execute 'delete from public.day_requests where req_date < $1 and org_owner_id = $2' using p_before, v_org;
    else execute 'delete from public.day_requests where req_date < $1' using p_before; end if;
    get diagnostics v_n = row_count;

  elsif p_kind = 'swap' then
    select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shift_swaps' and column_name = 'org_owner_id') into has_org;
    if has_org then execute 'delete from public.shift_swaps where req_date < $1 and coalesce(rcv_date, req_date) < $1 and org_owner_id = $2' using p_before, v_org;
    else execute 'delete from public.shift_swaps where req_date < $1 and coalesce(rcv_date, req_date) < $1' using p_before; end if;
    get diagnostics v_n = row_count;

  elsif p_kind = 'sess' then
    -- ประวัติเครื่องที่ล็อกอิน ที่ไม่ได้ใช้เกิน 30 วัน (ของบัญชีในหน่วยงานนี้)
    delete from public.user_sessions
     where updated_at < now() - interval '30 days'
       and (user_id in (select id from app_users where org_owner_id = v_org) or user_id = v_org);
    get diagnostics v_n = row_count;

  else
    raise exception 'ไม่รู้จักประเภทข้อมูล: %', p_kind;
  end if;
  return v_n;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.bk_pw_get()
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := coalesce(public.my_org_owner_id(), auth.uid()); v text;
begin
  if auth.uid() is null or not public.is_org_manager(v_org) then raise exception 'not_allowed'; end if;
  select bk_pw into v from public.org_secrets where org_owner_id = v_org;
  return v;
end $function$
;
CREATE OR REPLACE FUNCTION public.bk_pw_set(p_pw text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := coalesce(public.my_org_owner_id(), auth.uid());
begin
  if auth.uid() is null or not public.is_org_admin(v_org) then raise exception 'not_allowed'; end if;
  if p_pw is null or length(p_pw) < 8 or length(p_pw) > 128 then raise exception 'bad_pw'; end if;
  insert into public.org_secrets (org_owner_id, bk_pw, set_at) values (v_org, p_pw, now())
    on conflict (org_owner_id) do update set bk_pw = excluded.bk_pw, set_at = now();
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.claim_session(p_sid text, p_device text DEFAULT ''::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_sid is null or length(p_sid) < 8 or length(p_sid) > 100 then
    raise exception 'bad_sid';
  end if;
  insert into public.user_sessions (user_id, session_id, device, updated_at)
  values (v_uid, p_sid, left(coalesce(p_device, ''), 80), now())
  on conflict (user_id) do update
    set session_id = excluded.session_id,
        device     = excluded.device,
        updated_at = now();
end;
$function$
;
CREATE OR REPLACE FUNCTION public.dm_pin_check(p_pin text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if v_org is null or v_role not in ('admin', 'head', 'deputy') then return false; end if;
  perform public.rl_hit('pin', 5, 600);   -- ใส่รหัสได้ 5 ครั้ง / 10 นาที
  return public.dm_pin_ok(v_org, p_pin);
end $function$
;
CREATE OR REPLACE FUNCTION public.dm_pin_ok(v_org text, p_pin text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_h text; v_legacy text;
begin
  if coalesce(p_pin, '') !~ '^[0-9]{6}$' then return false; end if;
  select hash into v_h from public.dm_pins where org_owner_id = v_org::uuid;
  if found then return v_h = extensions.crypt(p_pin, v_h); end if;
  select d.data -> 'retention' ->> 'pin' into v_legacy from public.nurse_schedule_data d where d.user_id::text = v_org limit 1;
  if coalesce(v_legacy, '') = '' or v_legacy <> encode(extensions.digest('smnc-pin|' || p_pin, 'sha256'), 'hex') then return false; end if;
  insert into public.dm_pins (org_owner_id, hash) values (v_org::uuid, extensions.crypt(p_pin, extensions.gen_salt('bf', 8)));   -- ย้ายรหัสเดิมเข้าตาราง แล้วลบแฮชออกจากก้อนข้อมูล
  update public.nurse_schedule_data d set data = jsonb_set(d.data, '{retention}', (d.data -> 'retention') - 'pin') where d.user_id::text = v_org;
  return true;
end $function$
;
CREATE OR REPLACE FUNCTION public.dm_pin_set(p_old text, p_new text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_has boolean;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if v_org is null or v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  perform public.rl_hit('pinset', 5, 600);
  if coalesce(p_new, '') !~ '^[0-9]{6}$' or p_new = '123456' then raise exception 'bad_pin'; end if;
  v_has := exists (select 1 from public.dm_pins where org_owner_id = v_org::uuid)
        or exists (select 1 from public.nurse_schedule_data d where d.user_id::text = v_org and coalesce(d.data -> 'retention' ->> 'pin', '') <> '');
  if v_has and not public.dm_pin_ok(v_org, p_old) then raise exception 'wrong_pin'; end if;
  insert into public.dm_pins (org_owner_id, hash, set_at) values (v_org::uuid, extensions.crypt(p_new, extensions.gen_salt('bf', 8)), now())
    on conflict (org_owner_id) do update set hash = excluded.hash, set_at = now();
  update public.nurse_schedule_data d set data = jsonb_set(d.data, '{retention}', (d.data -> 'retention') - 'pin') where d.user_id::text = v_org and d.data -> 'retention' ? 'pin';
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.dm_pin_state()
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_set boolean;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if v_org is null or v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  v_set := exists (select 1 from public.dm_pins where org_owner_id = v_org::uuid)
        or exists (select 1 from public.nurse_schedule_data d where d.user_id::text = v_org and coalesce(d.data -> 'retention' ->> 'pin', '') <> '');
  return json_build_object('set', v_set);
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_adj_cell(p_data jsonb, p_nid text, p_date date)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when coalesce(p_data -> 'requestApplied' ->> k, '') <> '' and coalesce(p_data -> 'schedule' ->> k, '') = coalesce(p_data -> 'requestApplied' ->> k, '')
              then coalesce(p_data -> 'otSchedule' ->> k, '')
              else coalesce(p_data -> 'schedule' ->> k, '') || coalesce(p_data -> 'otSchedule' ->> k, '') end
  from (select (extract(year from p_date)::int + 543)::text || '-' || extract(month from p_date)::int::text || '|' || p_nid || '-' || extract(day from p_date)::int::text as k) s;
$function$
;
CREATE OR REPLACE FUNCTION public.dr_du_ch_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  j jsonb := to_jsonb(new);
  v_org text := j->>'org_owner_id';
begin
  if new.code is null or new.req_date is null then return new; end if;
  if not coalesce((select (x.data->'requestWindow'->'rules'->'duCh'->>'on')::boolean from public.nurse_schedule_data x where x.user_id::text = v_org limit 1), true) then return new; end if;
  if position('ช' in new.code) > 0 and exists (
      select 1 from public.day_requests x
      where x.nurse_id = new.nurse_id and x.req_date = new.req_date - 1
        and position('ด' in coalesce(x.code, '')) > 0
        and (to_jsonb(x)->>'org_owner_id') is not distinct from v_org) then
    raise exception 'du_ch';
  end if;
  if position('ด' in new.code) > 0 and exists (
      select 1 from public.day_requests x
      where x.nurse_id = new.nurse_id and x.req_date = new.req_date + 1
        and position('ช' in coalesce(x.code, '')) > 0
        and (to_jsonb(x)->>'org_owner_id') is not distinct from v_org) then
    raise exception 'du_ch';
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.dr_fest_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text := to_jsonb(new) ->> 'org_owner_id'; v_data jsonb; v_idx int;
begin
  if new.code is null or new.code not in ('X', 'VA') then return new; end if;
  if coalesce((to_jsonb(new) ->> 'is_default')::boolean, false) then return new; end if;
  if v_org is not null and public.is_org_manager(v_org::uuid) then return new; end if;   -- หัวหน้าหน่วยงาน/แอดมินลงแทน
  select d.data into v_data from public.nurse_schedule_data d where d.user_id::text = v_org limit 1;
  v_idx := public.dr_fest_idx(v_data, new.req_date);
  if v_idx is null then return new; end if;
  if (v_data -> 'requestWindow' -> 'festDec' -> (v_idx::text) -> (new.nurse_id::text) ->> 'st') = 'no' then
    raise exception 'fest_rejected';   -- build .317: หัวหน้าไม่อนุมัติวันหยุดเทศกาลนี้แล้ว
  end if;
  if not coalesce((v_data->'requestWindow'->'rules'->'festAlt'->>'on')::boolean, true) then return new; end if;
  if exists (select 1 from jsonb_array_elements(coalesce(v_data -> 'nurses', '[]'::jsonb)) e
             where e ->> 'id' = new.nurse_id::text
               and ((e ->> 'position') = 'หัวหน้าหอผู้ป่วย' or coalesce((e -> 'turn' ->> 'on')::boolean, false))) then
    return new;   -- build .312: หัวหน้าหอผู้ป่วย + เทิร์นงาน ยกเว้นเงื่อนไขเทศกาล
  end if;
  if coalesce((v_data -> 'requestWindow' -> 'festHist' -> (new.nurse_id::text) ->> ((v_idx - 1)::text))::boolean, false) then
    raise exception 'fest_alt';   -- build .319: ประวัติที่หัวหน้าบันทึกย้อนหลัง
  end if;
  if exists (select 1 from public.day_requests x
             where x.nurse_id::text = new.nurse_id::text and x.code in ('X', 'VA')
               and not coalesce((to_jsonb(x) ->> 'is_default')::boolean, false)
               and (to_jsonb(x) ->> 'org_owner_id') is not distinct from v_org
               and x.id is distinct from new.id
               and x.req_date between new.req_date - 400 and new.req_date - 1
               and public.dr_fest_idx(v_data, x.req_date) = v_idx - 1) then
    raise exception 'fest_alt';
  end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_fest_idx(p_data jsonb, p_date date)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare
  f jsonb := coalesce(p_data -> 'requestWindow' -> 'fest', '{}'::jsonb);
  ny_a text := coalesce(f -> 'ny' ->> 0, '12-31'); ny_b text := coalesce(f -> 'ny' ->> 1, '01-01');
  sk_a text := coalesce(f -> 'sk' ->> 0, '04-13'); sk_b text := coalesce(f -> 'sk' ->> 1, '04-15');
  md text := to_char(p_date, 'MM-DD'); y int := extract(year from p_date)::int; mo int := extract(month from p_date)::int;
begin
  if (ny_a <= ny_b and md between ny_a and ny_b) or (ny_a > ny_b and (md >= ny_a or md <= ny_b)) then
    return 2 * (y + case when mo >= 7 then 1 else 0 end);
  end if;
  if (sk_a <= sk_b and md between sk_a and sk_b) or (sk_a > sk_b and (md >= sk_a or md <= sk_b)) then
    return 2 * y + 1;
  end if;
  return null;
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_grp(p_data jsonb, p_nid text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select case
      when e->>'formGroup' in ('jad', 'nong') then e->>'formGroup'
      when coalesce(e->>'docPosition', e->>'position', '') ~ '(ผู้ช่วย|พนักงาน|คนงาน|ลูกจ้าง)' then 'nong'
      else 'jad' end
    from jsonb_array_elements(coalesce(p_data->'nurses', '[]'::jsonb)) e
    where e->>'id' = p_nid limit 1
  ), 'jad');
$function$
;
CREATE OR REPLACE FUNCTION public.dr_head_cnt(p_data jsonb, p_nid text, p_date date, p_part text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare r jsonb := p_data -> 'orgInfo' -> 'schedRules' -> 'headNoCount'; k text; v jsonb;
begin
  if r is null or coalesce(r ->> 'on', 'false') not in ('true', '1') then return true; end if;
  if not exists (select 1 from jsonb_array_elements(coalesce(p_data -> 'nurses', '[]'::jsonb)) e
                  where e ->> 'id' = p_nid and e ->> 'position' = 'หัวหน้าหอผู้ป่วย') then return true; end if;
  if p_part = 'ด' then return true; end if;
  if p_part not in ('ช', 'บ') then return false; end if;
  k := case when public.dr_is_hol(p_data, p_date) then 'h' else extract(dow from p_date)::int::text end;
  v := r -> 'm' -> k -> p_part;
  return coalesce(v, 'null'::jsonb) not in ('null'::jsonb, 'false'::jsonb, '0'::jsonb, '""'::jsonb);
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_is_hol(p_data jsonb, p_date date)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
declare yb text := (extract(year from p_date)::int + 543)::text; m int := extract(month from p_date)::int; d int := extract(day from p_date)::int;
  k text := yb || '-' || m || '-' || d; md text := m || '-' || d;
  B constant jsonb := '{"f":{"1-1":1,"4-6":1,"4-13":1,"4-14":1,"4-15":1,"5-4":1,"6-3":1,"7-28":1,"8-12":1,"10-13":1,"10-23":1,"12-5":1,"12-10":1,"12-31":1},"v":{"2567":{"2-24":1,"2-26":1,"4-8":1,"4-12":1,"4-16":1,"5-6":1,"5-10":1,"5-22":1,"7-20":1,"7-21":1,"7-22":1,"7-29":1,"10-14":1,"12-30":1},"2568":{"2-12":1,"4-7":1,"4-16":1,"5-5":1,"5-9":1,"5-11":1,"5-12":1,"6-2":1,"7-10":1,"7-11":1,"8-11":1},"2569":{"1-2":1,"3-3":1,"5-13":1,"5-31":1,"6-1":1,"7-29":1,"7-30":1,"12-7":1},"2570":{"2-21":1,"2-22":1,"5-20":1,"7-18":1,"7-19":1,"7-20":1,"10-25":1,"12-6":1},"2571":{"2-11":1,"5-9":1,"7-7":1,"7-8":1},"2572":{"3-1":1,"5-27":1,"7-25":1,"7-26":1},"2573":{"2-18":1,"5-17":1,"7-15":1,"7-16":1},"2574":{"2-7":1,"5-6":1,"7-3":1,"7-4":1},"2575":{"2-25":1,"5-24":1,"7-21":1,"7-22":1}}}'::jsonb;   -- FIXED_HOLIDAYS / VARIABLE_HOLIDAYS จากแอป
begin
  if coalesce(p_data -> 'removedHolidays' -> k, 'null'::jsonb) not in ('null'::jsonb, 'false'::jsonb, '""'::jsonb, '0'::jsonb) then return false; end if;
  if coalesce(p_data -> 'customHolidays' -> k, 'null'::jsonb) not in ('null'::jsonb, 'false'::jsonb, '""'::jsonb, '0'::jsonb) then return true; end if;
  if coalesce(p_data -> 'officialHolidays' -> 'y' -> yb -> md, 'null'::jsonb) not in ('null'::jsonb, 'false'::jsonb, '""'::jsonb, '0'::jsonb) then return true; end if;
  if B -> 'v' -> yb ? md then return true; end if;
  return B -> 'f' ? md;
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_log_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' then
    insert into day_request_log (org_owner_id, nurse_id, req_date, act, code, by_uid)
    values (new.org_owner_id, new.nurse_id, new.req_date, case when coalesce(new.is_default, false) then 'dflt' else 'add' end, new.code, auth.uid());
    if coalesce(new.pending, false) then
      insert into day_request_log (org_owner_id, nurse_id, req_date, act, code, from_code, by_uid)
      values (new.org_owner_id, new.nurse_id, new.req_date, 'pend', new.pend_code, new.code, auth.uid());
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if new.code is distinct from old.code then
      insert into day_request_log (org_owner_id, nurse_id, req_date, act, code, from_code, by_uid)
      values (new.org_owner_id, new.nurse_id, new.req_date, 'chg', new.code, old.code, auth.uid());
    elsif coalesce(new.pending, false) and (not coalesce(old.pending, false) or new.pend_code is distinct from old.pend_code) then
      insert into day_request_log (org_owner_id, nurse_id, req_date, act, code, from_code, by_uid)
      values (new.org_owner_id, new.nurse_id, new.req_date, 'pend', new.pend_code, new.code, auth.uid());
    elsif coalesce(old.pending, false) and not coalesce(new.pending, false) then
      insert into day_request_log (org_owner_id, nurse_id, req_date, act, code, from_code, by_uid)
      values (new.org_owner_id, new.nurse_id, new.req_date, 'rej', old.pend_code, new.code, auth.uid());
    end if;
    return new;
  else
    insert into day_request_log (org_owner_id, nurse_id, req_date, act, code, by_uid)
    values (old.org_owner_id, old.nurse_id, old.req_date, 'del', old.code, auth.uid());
    return old;
  end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_me()
 RETURNS TABLE(org_owner_id text, role text, nurse_id text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select u.org_owner_id::text, u.role::text, u.nurse_id::text
  from public.app_users u
  where u.id = auth.uid() and coalesce(u.active, true)
  limit 1
$function$
;
CREATE OR REPLACE FUNCTION public.dr_off_counted(p_data jsonb, p_nid text, p_date date)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select not coalesce((
    select coalesce((e->'turn'->>'on')::boolean, false) or (e->>'position') = 'หัวหน้าหอผู้ป่วย'
    from jsonb_array_elements(coalesce(p_data->'nurses', '[]'::jsonb)) e
    where e->>'id' = p_nid
    limit 1
  ), false);
$function$
;
CREATE OR REPLACE FUNCTION public.dr_off_quota_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text := to_jsonb(new)->>'org_owner_id'; v_data jsonb; v_grp text; v_max int; v_cnt int;
begin
  if new.code is null or new.code not in ('X', 'VA') then return new; end if;
  if coalesce((to_jsonb(new)->>'is_default')::boolean, false) then return new; end if;
  if v_org is not null and public.is_org_manager(v_org::uuid) then return new; end if;   -- build .328: หัวหน้าหน่วยงาน/แอดมินลงหยุดเพิ่มเกินโควตาได้
  select d.data into v_data from public.nurse_schedule_data d where d.user_id::text = v_org limit 1;
  if v_data is null and (select count(*) from public.nurse_schedule_data) = 1 then select d.data into v_data from public.nurse_schedule_data d limit 1; end if;
  if public.dr_fest_idx(v_data, new.req_date) is not null then return new; end if;   -- build .311: วันเทศกาล ไม่จำกัดโควตา
  v_grp := public.dr_grp(v_data, new.nurse_id::text);
  v_max := case when v_grp = 'nong' then coalesce(nullif(v_data->'requestWindow'->>'maxOffNong', '')::int, 1) else coalesce(nullif(v_data->'requestWindow'->>'maxOff', '')::int, 3) end;
  if v_max <= 0 then return new; end if;   -- 0 = ไม่จำกัด
  if not public.dr_off_counted(v_data, new.nurse_id::text, new.req_date) then return new; end if;
  select count(*) into v_cnt from public.day_requests x
   where x.req_date = new.req_date and x.nurse_id::text <> new.nurse_id::text and x.code in ('X', 'VA')
     and not coalesce((to_jsonb(x)->>'is_default')::boolean, false)
     and (to_jsonb(x)->>'org_owner_id') is not distinct from v_org
     and public.dr_grp(v_data, x.nurse_id::text) = v_grp
     and public.dr_off_counted(v_data, x.nurse_id::text, x.req_date);
  if v_cnt >= v_max then raise exception 'day_full'; end if;
  return new;
end $function$
;
CREATE OR REPLACE FUNCTION public.dr_wo_on(p_data jsonb, p_nid text, p_date date)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select coalesce((p_data -> 'weeklyOff' -> ((extract(year from p_date)::int + 543)::text || '-' || extract(month from p_date)::int::text || '|' || p_nid))
                  @> to_jsonb(extract(day from p_date)::int), false)
$function$
;
CREATE OR REPLACE FUNCTION public.is_org_admin(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select auth.uid() is not null and (
  (org = auth.uid() and not exists (select 1 from public.app_users where id = auth.uid() and org_owner_id <> org))
  or exists (select 1 from public.app_users where id = auth.uid() and org_owner_id = org and active and role = 'admin')) $function$
;
CREATE OR REPLACE FUNCTION public.is_org_manager(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select auth.uid() is not null and (
  (org = auth.uid() and not exists (select 1 from public.app_users where id = auth.uid() and org_owner_id <> org))
  or exists (select 1 from public.app_users where id = auth.uid() and org_owner_id = org and active and role in ('admin','head','deputy'))) $function$
;
CREATE OR REPLACE FUNCTION public.is_org_member(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select auth.uid() is not null and (
  (org = auth.uid() and not exists (select 1 from public.app_users where id = auth.uid() and org_owner_id <> org))
  or exists (select 1 from public.app_users where id = auth.uid() and org_owner_id = org and active)) $function$
;
CREATE OR REPLACE FUNCTION public.login_email(p_username text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v text;
  u text := lower(btrim(coalesce(p_username, '')));
begin
  perform public.rl_hit('login', 100, 600);
  if length(u) not between 3 and 60 then return null; end if;
  select d.email into v from public.username_directory d where d.username_lower = u limit 1;
  if v is null then
    v := regexp_replace(u, '[^a-z0-9._-]', '_', 'g') || '@smnc-nurse-schedule-__REF7__.app';
  end if;
  return v;
end $function$
;
CREATE OR REPLACE FUNCTION public.my_org_owner_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select org_owner_id from public.app_users where id = auth.uid()
$function$
;
CREATE OR REPLACE FUNCTION public.nsd_get(p_ts_only boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_nid text; v_data jsonb; v_ts timestamptz; d jsonb;
begin
  if auth.uid() is null then raise exception 'not_member'; end if;
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m;
  if v_org is null then
    if public.org_exists(auth.uid()) then v_org := auth.uid()::text; v_role := 'admin';   -- เจ้าของข้อมูลหน่วยงาน
    else raise exception 'not_member'; end if;
  end if;
  select x.data, x.updated_at into v_data, v_ts from public.nurse_schedule_data x where x.user_id::text = v_org limit 1;
  if v_data is null then return null; end if;
  if p_ts_only then return jsonb_build_object('updated_at', v_ts); end if;
  if v_role in ('admin', 'head', 'deputy') then return jsonb_build_object('data', v_data, 'updated_at', v_ts); end if;

  -- พยาบาล: เก็บเฉพาะรายการของตัวเอง (คีย์ "ปี-เดือน|รหัสพยาบาล-วัน")
  d := v_data;
  d := jsonb_set(d, '{otRed}', coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(d -> 'otRed') = 'object' then d -> 'otRed' else '{}'::jsonb end) e
         where v_nid is not null and substring(split_part(e.key, '|', 2) from '^(.*)-[0-9]+$') = v_nid), '{}'::jsonb));
  d := jsonb_set(d, '{otSchedule}', coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(d -> 'otSchedule') = 'object' then d -> 'otSchedule' else '{}'::jsonb end) e
         where v_nid is not null and substring(split_part(e.key, '|', 2) from '^(.*)-[0-9]+$') = v_nid), '{}'::jsonb));
  d := jsonb_set(d, '{festOT}', coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(d -> 'festOT') = 'object' then d -> 'festOT' else '{}'::jsonb end) e
         where v_nid is not null and substring(split_part(e.key, '|', 2) from '^(.*)-[0-9]+$') = v_nid), '{}'::jsonb));
  d := jsonb_set(d, '{headRedOrder}', coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(case when jsonb_typeof(d -> 'headRedOrder') = 'object' then d -> 'headRedOrder' else '{}'::jsonb end) e
         where e.key not like 'sig|%' or (v_nid is not null and split_part(e.key, '|', 2) = v_nid)), '{}'::jsonb));
  d := d || '{"__filtered": true}'::jsonb;
  return jsonb_build_object('data', d, 'updated_at', v_ts);
end $function$
;
CREATE OR REPLACE FUNCTION public.org_count()
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select count(*) from public.nurse_schedule_data $function$
;
CREATE OR REPLACE FUNCTION public.org_exists(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select exists (select 1 from public.nurse_schedule_data where user_id = org) $function$
;
CREATE OR REPLACE FUNCTION public.ot_rates_get()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := coalesce(public.my_org_owner_id(), auth.uid()); v_d jsonb; v_nid text;
begin
  if auth.uid() is null then raise exception 'not_member'; end if;
  select data into v_d from public.ot_rates where org_owner_id = v_org;
  v_d := coalesce(v_d, '{}'::jsonb);
  if public.is_org_manager(v_org) then return v_d; end if;
  select m.nurse_id into v_nid from public.dr_me() m;
  if coalesce(v_nid, '') = '' or not (v_d ? v_nid) then return '{}'::jsonb; end if;
  return jsonb_build_object(v_nid, v_d -> v_nid);
end $function$
;
CREATE OR REPLACE FUNCTION public.ot_rates_put(p jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := coalesce(public.my_org_owner_id(), auth.uid());
begin
  if auth.uid() is null or not public.is_org_manager(v_org) then raise exception 'not_allowed'; end if;
  if p is null or jsonb_typeof(p) <> 'object' or length(p::text) > 300000 then raise exception 'bad_data'; end if;
  insert into public.ot_rates (org_owner_id, data, updated_at) values (v_org, p, now())
    on conflict (org_owner_id) do update set data = excluded.data, updated_at = now();
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.pres_leave()
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  delete from public.user_presence where user_id = auth.uid();
$function$
;
CREATE OR REPLACE FUNCTION public.pres_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid; v_role text;
begin
  if auth.uid() is null then raise exception 'not_member'; end if;
  perform public.rl_hit('pres_list', 30, 60);
  select u.org_owner_id, u.role into v_org, v_role from public.app_users u where u.id = auth.uid() and coalesce(u.active, true) limit 1;
  if v_org is null and public.org_exists(auth.uid()) then v_org := auth.uid(); v_role := 'admin'; end if;
  if v_org is null or coalesce(v_role, '') not in ('admin', 'head') then raise exception 'not_allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.user_id, 'name', p.name, 'role', p.role) order by p.name)
                     from public.user_presence p where p.org_owner_id = v_org and p.seen_at > now() - interval '150 seconds'), '[]'::jsonb);
end $function$
;
CREATE OR REPLACE FUNCTION public.pres_ping()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid; v_role text; v_name text;
begin
  if auth.uid() is null then return; end if;
  perform public.rl_hit('pres_ping', 20, 60);
  select u.org_owner_id, u.role, coalesce(nullif(u.display_name, ''), u.username) into v_org, v_role, v_name
    from public.app_users u where u.id = auth.uid() and coalesce(u.active, true) limit 1;
  if v_org is null then
    if public.org_exists(auth.uid()) then v_org := auth.uid(); v_role := 'admin'; v_name := 'แอดมิน'; else return; end if;
  end if;
  insert into public.user_presence (user_id, org_owner_id, name, role, seen_at)
  values (auth.uid(), v_org, left(coalesce(v_name, ''), 120), coalesce(v_role, ''), now())
  on conflict (user_id) do update set org_owner_id = excluded.org_owner_id, name = excluded.name, role = excluded.role, seen_at = now();
  if random() < 0.02 then delete from public.user_presence where seen_at < now() - interval '1 day'; end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.public_logo(p_key text DEFAULT '__logo_hosp'::text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.photo from public.nurse_photos p
   where p_key ~ '^__logo_hosp(_[A-Za-z0-9]{1,40})?$' and p.nurse_id = p_key and public.org_exists(p.org_owner_id)
   order by p.updated_at desc nulls last limit 1 $function$
;
CREATE OR REPLACE FUNCTION public.review_day_request(p_nurse_id text, p_date date, p_approve boolean)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_pend text; v_pending boolean;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  select r.pending, r.pend_code into v_pending, v_pend from public.day_requests r
   where r.org_owner_id = v_org and r.nurse_id = p_nurse_id and r.req_date = p_date;
  if not found or not v_pending then return json_build_object('ok', true, 'none', true); end if;
  if not p_approve then
    update public.day_requests set pending = false, pend_code = null, pend_at = null
     where org_owner_id = v_org and nurse_id = p_nurse_id and req_date = p_date;
    return json_build_object('ok', true, 'approved', false);
  end if;
  if v_pend is null then
    delete from public.day_requests where org_owner_id = v_org and nurse_id = p_nurse_id and req_date = p_date;
  else
    update public.day_requests set code = v_pend, pending = false, pend_code = null, pend_at = null, created_at = now()
     where org_owner_id = v_org and nurse_id = p_nurse_id and req_date = p_date;
  end if;
  return json_build_object('ok', true, 'approved', true);
end
$function$
;
CREATE OR REPLACE FUNCTION public.rl_hit(p_fn text, p_max integer, p_secs integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_who text; v_n int;
begin
  v_who := coalesce(auth.uid()::text, nullif(btrim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1)), ''));
  if v_who is null then return; end if;   -- ไม่รู้ตัวตน/IP = ไม่จำกัด (กันล็อกทุกคนพร้อมกัน)
  if random() < 0.02 then delete from public.rl_hits where at < now() - interval '1 day'; end if;
  select count(*) into v_n from public.rl_hits where k = p_fn || '|' || v_who and at > now() - make_interval(secs => p_secs);
  if v_n >= p_max then raise exception 'rate_limited'; end if;
  insert into public.rl_hits (k) values (p_fn || '|' || v_who);
end $function$
;
CREATE OR REPLACE FUNCTION public.seed_day_defaults(p_nurse_id text, p_items jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_n int := 0; v_rc int; it jsonb;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    continue when coalesce(it ->> 'c', '') not in ('X', 'VA', 'ML', 'ป', 'ช', 'บ', 'ด', 'ชบ', 'ชด');
    insert into public.day_requests (org_owner_id, nurse_id, req_date, code, requested_by, is_default)
    values (v_org, p_nurse_id, (it ->> 'd')::date, it ->> 'c', auth.uid(), true)
    on conflict (org_owner_id, nurse_id, req_date) do nothing;
    get diagnostics v_rc = row_count; v_n := v_n + v_rc;
  end loop;
  return json_build_object('ok', true, 'inserted', v_n);
end
$function$
;
CREATE OR REPLACE FUNCTION public.self_edit_profile(p_username text DEFAULT NULL::text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org text; v_old_username text; v_new text;
begin
  select org_owner_id, username into v_org, v_old_username
    from public.app_users where id = auth.uid() and coalesce(active, true);
  if not found then raise exception 'not_member'; end if;

  v_new := nullif(trim(p_username), '');
  if v_new is not null and v_new <> v_old_username then
    if length(v_new) < 3 or length(v_new) > 40 or v_new ~ '[<>"''&\s]' then raise exception 'bad_username'; end if;   -- build .604: กันฝังโค้ด
    if exists (select 1 from public.username_directory where username_lower = lower(v_new)) then
      raise exception 'username_taken';
    end if;
  end if;

  -- ล็อกด้วยเงื่อนไข self_edited = false ในคำสั่ง update เอง (กันการเรียกซ้ำ/แข่งกัน) — ถ้าเคยแก้แล้วจะไม่มีแถวไหนตรง
  update public.app_users
     set username = coalesce(v_new, username), self_edited = true
   where id = auth.uid() and self_edited = false;
  if not found then raise exception 'already_edited'; end if;

  if v_new is not null and v_new <> v_old_username then
    delete from public.username_directory where username_lower = lower(v_old_username);
    insert into public.username_directory (username_lower, email, org_owner_id)
      values (lower(v_new), (select email from auth.users where id = auth.uid()), v_org)
      on conflict (username_lower) do update set email = excluded.email, org_owner_id = excluded.org_owner_id;
  end if;

  return json_build_object('ok', true, 'username', coalesce(v_new, v_old_username));
end
$function$
;
CREATE OR REPLACE FUNCTION public.self_set_info(p jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org text; v_role text; v_nid text;
  v_id uuid; v_data jsonb; v_nurses jsonb; v_idx int; v_n jsonb;
  v_name text; v_code text; v_pos text; v_photo text; v_year int; v_rev text;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if coalesce(v_nid, '') = '' then raise exception 'no_nurse'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'bad_input'; end if;

  select d.id, d.data into v_id, v_data from public.nurse_schedule_data d where d.user_id::text = v_org for update;
  if not found then raise exception 'no_data'; end if;
  v_nurses := coalesce(v_data -> 'nurses', '[]'::jsonb);
  select (e.ord - 1)::int into v_idx from jsonb_array_elements(v_nurses) with ordinality e(x, ord) where e.x ->> 'id' = v_nid limit 1;
  if v_idx is null then raise exception 'no_nurse'; end if;
  v_n := v_nurses -> v_idx;

  if p ? 'name' and btrim(coalesce(p ->> 'name', '')) <> coalesce(v_n ->> 'name', '') then raise exception 'name_locked'; end if;
  if p ? 'profileName' then
    v_name := btrim(coalesce(p ->> 'profileName', ''));
    if v_name = '' then v_n := v_n - 'profileName';
    else
      if length(v_name) > 40 or v_name ~ '[<>"]' then raise exception 'bad_profile'; end if;
      v_n := jsonb_set(v_n, '{profileName}', to_jsonb(v_name));
    end if;
  end if;
  if p ? 'ringName' then
    if coalesce(p ->> 'ringName', '') not in ('real', 'profile') then raise exception 'bad_ring'; end if;
    if p ->> 'ringName' = 'real' then v_n := v_n - 'ringName'; else v_n := jsonb_set(v_n, '{ringName}', to_jsonb('profile'::text)); end if;
  end if;
  if p ? 'staffCode' then
    v_code := btrim(coalesce(p ->> 'staffCode', ''));
    if v_code = '' then v_n := v_n - 'staffCode';
    else
      if length(v_code) > 20 or v_code !~ '^[0-9A-Za-z\-]+$' then raise exception 'bad_code'; end if;
      if exists (select 1 from jsonb_array_elements(v_nurses) x where x ->> 'id' <> v_nid and coalesce(x ->> 'staffCode', '') = v_code) then raise exception 'dup_code'; end if;
      v_n := jsonb_set(v_n, '{staffCode}', to_jsonb(v_code));
    end if;
  end if;
  if p ? 'position' then
    v_pos := btrim(coalesce(p ->> 'position', ''));
    if coalesce(v_n ->> 'position', '') = 'หัวหน้าหอผู้ป่วย' then
      if v_pos <> 'หัวหน้าหอผู้ป่วย' then raise exception 'pos_locked'; end if;
    else
      if v_pos not in ('รองหัวหน้าหอผู้ป่วย', 'พยาบาลหัวหน้าเวร', 'พยาบาลวิชาชีพชำนาญการพิเศษ', 'พยาบาลวิชาชีพชำนาญการ', 'พยาบาลวิชาชีพปฏิบัติการ', 'พยาบาลวิชาชีพ', 'พยาบาลเทคนิค', 'ผู้ช่วยพยาบาล', 'พนักงานช่วยเหลือคนไข้') then raise exception 'bad_pos'; end if;
      if v_pos <> coalesce(v_n ->> 'position', '') then
        v_n := jsonb_set(jsonb_set(v_n, '{position}', to_jsonb(v_pos)), '{docPosition}', to_jsonb(v_pos));
      end if;
    end if;
  end if;
  if p ? 'startYearBE' then
    if coalesce(p ->> 'startYearBE', '') = '' then v_n := v_n - 'startYearBE';
    else
      if (p ->> 'startYearBE') !~ '^[0-9]{4}$' then raise exception 'bad_year'; end if;
      v_year := (p ->> 'startYearBE')::int;
      if v_year < 2400 or v_year > extract(year from (now() at time zone 'Asia/Bangkok'))::int + 543 then raise exception 'bad_year'; end if;
      v_n := jsonb_set(v_n, '{startYearBE}', to_jsonb(v_year));
    end if;
  end if;
  v_data := jsonb_set(v_data, array['nurses', v_idx::text], v_n);

  if p ? 'photo' then   -- 14/11/69: รูปเก็บที่ตาราง nurse_photos · ก้อนหลักเก็บแค่ photosRev
    v_photo := coalesce(p ->> 'photo', '');
    if v_photo = '' then
      delete from public.nurse_photos where org_owner_id = v_org::uuid and nurse_id = v_nid;
    else
      if length(v_photo) > 120000 or not (v_photo ~ '^tpl:a[0-9]{1,2}$' or v_photo ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$') then raise exception 'bad_photo'; end if;
      insert into public.nurse_photos (org_owner_id, nurse_id, photo) values (v_org::uuid, v_nid, v_photo)
      on conflict (org_owner_id, nurse_id) do update set photo = excluded.photo, updated_at = now();
    end if;
    v_rev := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSMS');
    v_data := jsonb_set(v_data - 'photos', '{photosRev}', to_jsonb(v_rev));
  end if;

  update public.nurse_schedule_data set data = v_data, updated_at = now() where id = v_id;
  return json_build_object('ok', true, 'nurse', v_n, 'photo', case when p ? 'photo' then nullif(v_photo, '') end, 'rev', v_rev);
end $function$
;
CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.sig_get()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select s.sig from public.user_signatures s where s.user_id = auth.uid()
$function$
;
CREATE OR REPLACE FUNCTION public.sig_save(p_sig text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from public.dr_me()) then raise exception 'not_member'; end if;
  if p_sig is null or p_sig = '' then
    delete from public.user_signatures where user_id = auth.uid();
    return json_build_object('ok', true, 'deleted', true);
  end if;
  if length(p_sig) > 200000 then raise exception 'too_large'; end if;
  if not public.swap_sig_ok(p_sig) then raise exception 'bad_sig'; end if;
  insert into public.user_signatures (user_id, sig, updated_at) values (auth.uid(), p_sig, now())
  on conflict (user_id) do update set sig = excluded.sig, updated_at = now();
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.submit_day_request(p_date date, p_code text, p_nurse_id text DEFAULT NULL::text, p_caps jsonb DEFAULT NULL::jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org text; v_role text; v_my_nid text;
  v_full boolean; v_nid text; v_cnt int;
  v_today date := (now() at time zone 'Asia/Bangkok')::date;
  v_target date; v_data jsonb; v_cfg jsonb; v_ov jsonb; v_open date; v_close date;
  v_len int; v_extra int; v_d date; v_code text; v_plan boolean; v_step int;
  v_ahead int; v_cd int; v_max int; v_units int; v_part text; v_cap int;
  v_grp text; v_g jsonb; v_req jsonb; v_mx int;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_my_nid from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  perform public.rl_hit('submit', 300, 600);   -- build .604: จำกัด 300 ครั้ง / 10 นาที / คน
  v_full := v_role in ('admin', 'head', 'deputy');
  if p_code is not null and p_code not in ('X', 'VA', 'ML', 'ป', 'ช', 'บ', 'ด', 'ชบ', 'ชด') then raise exception 'bad_code'; end if;
  v_nid := case when v_full and p_nurse_id is not null then p_nurse_id else v_my_nid end;
  if v_nid is null then raise exception 'no_nurse'; end if;

  -- v.184: กันข้อมูลชน — คำขอของคนเดียวกัน / วันเดียวกัน ที่ส่งมาพร้อมกัน ถูกตรวจทีละรายการตามลำดับ (ล็อกรายคนก่อนรายวันเสมอ → ไม่ deadlock)
  perform pg_advisory_xact_lock(hashtext('dr|' || v_org || '|' || v_nid));
  perform pg_advisory_xact_lock(hashtext('drd|' || v_org || '|' || p_date::text));

  select d.data::jsonb into v_data from public.nurse_schedule_data d where d.user_id::text = v_org limit 1;
  v_cfg := v_data -> 'requestWindow';
  if not v_full then
    -- ช่วงรับคำร้องของเดือนเวร (เดือนของวันที่ขอ)
    v_target := date_trunc('month', p_date)::date;
    v_ov := v_cfg -> 'rounds' -> to_char(v_target, 'YYYY-MM');
    if v_ov is not null and coalesce(v_ov ->> 'open', '') <> '' and coalesce(v_ov ->> 'close', '') <> '' then
      v_open := (v_ov ->> 'open')::date; v_close := (v_ov ->> 'close')::date;
    else   -- v.180: ล่วงหน้า ahead เดือน (วันที่ 1) ถึงวันที่ closeDay ของเดือนก่อนหน้าเวร
      v_ahead := least(greatest(coalesce(nullif(v_cfg ->> 'ahead', '')::int, 12), 1), 12);
      v_cd    := least(greatest(coalesce(nullif(v_cfg ->> 'closeDay', '')::int, 20), 1), 28);
      v_open  := (v_target - make_interval(months => v_ahead))::date;
      v_close := (v_target - interval '1 month')::date + (v_cd - 1);
    end if;
    if v_today < v_open or v_today > v_close then raise exception 'window_closed'; end if;
  end if;

  -- v.184: เลิกคำขอแก้ไขรออนุมัติ — ลง / แก้ / ยกเลิก ได้ทันที (ผ่านกติกา = บันทึกเลย)
  if p_code is null then
    delete from public.day_requests where org_owner_id = v_org and nurse_id = v_nid and req_date = p_date;
    return json_build_object('ok', true, 'deleted', true);
  end if;

  if not v_full and p_code in ('X', 'VA') then
    -- build .612: ห้ามขอ X / VA วันศุกร์สุดท้ายของเดือน (เมื่อเปิดสวิตซ์ lastFri)
    if coalesce((v_cfg->'rules'->'lastFri'->>'on')::boolean, false) and extract(isodow from p_date) = 5
       and (p_date + 7) >= (date_trunc('month', p_date) + interval '1 month')::date
       and not exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date and r.code in ('X', 'VA'))   -- อนุโลมคำขอ X/VA ที่ส่งไว้ก่อน
       then raise exception 'last_fri'; end if;
    select count(*) into v_cnt from public.day_requests r
     where r.org_owner_id = v_org and r.nurse_id = v_nid
       and date_trunc('month', r.req_date) = date_trunc('month', p_date)
       and r.req_date <> p_date
       and r.code in ('X', 'VA')
       -- v.122: คำร้อง X ที่ตรงวันหยุดประจำสัปดาห์ (แอปตั้ง requestApplied = 'XW') ไม่นับโควตา
       and coalesce(v_data -> 'requestApplied' ->> ((extract(year from r.req_date)::int + 543)::text || '-' || extract(month from r.req_date)::int::text
             || '|' || r.nurse_id || '-' || extract(day from r.req_date)::int::text), '') <> 'XW'
       -- v.141: X ที่ตรงแผนวันหยุดประจำสัปดาห์ ไม่นับ
       and not (r.code = 'X' and public.dr_wo_on(v_data, r.nurse_id, r.req_date));
    if v_cnt >= 7 and not (p_code = 'X' and public.dr_wo_on(v_data, v_nid, p_date)) then null; /* build .242: ยกเลิกโควตา X + VA ต่อเดือน */ end if;

    -- v.141: หยุดติดกัน (X ที่ขอ + X ประจำสัปดาห์ + VA) รวมไม่เกิน 7 วัน
    v_len := 1; v_extra := case when p_code = 'VA' and public.dr_wo_on(v_data, v_nid, p_date) then 1 else 0 end;
    foreach v_step in array array[-1, 1] loop
      v_d := p_date + v_step;
      loop
        select r.code into v_code from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = v_d and r.code in ('X', 'VA');
        if not found then v_code := null; end if;
        v_plan := public.dr_wo_on(v_data, v_nid, v_d);
        exit when v_code is null and not v_plan;
        v_len := v_len + 1;
        if v_plan and v_code = 'VA' then v_extra := v_extra + 1; end if;
        exit when v_len > 40;
        v_d := v_d + v_step;
      end loop;
    end loop;
    if coalesce((v_cfg->'rules'->'offRun'->>'on')::boolean, true) and v_len + v_extra > coalesce(nullif(v_cfg->'rules'->'offRun'->>'n', '')::int, 7) then raise exception 'block_7'; end if;
    -- v.180: ขอ X / VA วันเดียวกันได้ไม่เกิน maxOff คน (ทั้งหน่วยงาน) · v.184: ไม่นับค่าเริ่มต้นหัวหน้าหอ
    v_max := least(greatest(coalesce(nullif(v_cfg ->> 'maxOff', '')::int, 3), 0), 30);
    if v_max > 0 and (select count(*) from public.day_requests r where r.org_owner_id = v_org and r.req_date = p_date and r.nurse_id <> v_nid
                       and r.code in ('X', 'VA') and not r.is_default) >= v_max then
      null; /* build .239: ย้ายไปทริกเกอร์ dr_off_quota_guard */
    end if;
  end if;

  if not v_full and p_code in ('ช', 'บ', 'ด', 'ชบ', 'ชด') then
    -- v.195: ห้ามดึกต่อจากบ่าย — ขอเวรที่มี ด ต่อจากวันก่อนที่ขอเวรมี บ (หรือขอ บ ก่อนวันที่ขอ ด) = ทำงานต่อเนื่อง 16 ชม.
    if (position('ด' in p_code) > 0 and exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date - 1 and position('บ' in r.code) > 0))
       or (position('บ' in p_code) > 0 and exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date + 1 and position('ด' in r.code) > 0)) then
      null; /* build .238: ปิดกฎเดิม ห้าม บ → ด */
    end if;
    -- v.184: ขอเวรเรียงติดกันไม่เกิน 7 วัน / 12 เวร (ชบ ชด = 2 เวร)
    v_len := 1; v_units := char_length(p_code);
    foreach v_step in array array[-1, 1] loop
      v_d := p_date + v_step;
      loop
        select r.code into v_code from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = v_d and r.code in ('ช', 'บ', 'ด', 'ชบ', 'ชด');
        exit when not found;
        v_len := v_len + 1; v_units := v_units + char_length(v_code);
        exit when v_len > 40;
        v_d := v_d + v_step;
      end loop;
    end loop;
    if coalesce((v_cfg->'rules'->'workRun'->>'on')::boolean, true) and v_len > coalesce(nullif(v_cfg->'rules'->'workRun'->>'n', '')::int, 7) then raise exception 'work_7'; end if;
    -- v.184: ขอเวรไม่เกินอัตรากำลังของวันนั้น (กลุ่มเดียวกัน · ไม่นับค่าเริ่มต้นหัวหน้าหอ) — ตรวจหลังล็อกรายวัน = คนที่ส่งทีหลังถูกปฏิเสธ
    -- build .602: ตรวจอัตรากำลังด้วยข้อมูลฝั่งเซิร์ฟเวอร์ — ไม่เชื่อ p_caps จากเครื่องลูกข่ายอย่างเดียว (ส่งว่าง/ปลอมกลุ่ม/ใส่เพดานสูง = ข้ามโควตาไม่ได้)
    if coalesce((v_cfg->'rules'->'cap'->>'on')::boolean, true) and p_code in ('ช', 'บ', 'ด', 'ชบ', 'ชด') then
      v_grp := public.dr_grp(v_data, v_nid);
      select coalesce(jsonb_agg(e->>'id'), '[]'::jsonb) into v_g from jsonb_array_elements(coalesce(v_data->'nurses', '[]'::jsonb)) e where public.dr_grp(v_data, e->>'id') = v_grp;
      if p_caps is not null and jsonb_typeof(p_caps -> 'g') = 'array' then v_g := v_g || (p_caps -> 'g'); end if;
      v_req := v_data -> (case when v_grp = 'nong' then 'requirementsNong' else 'requirements' end);
      foreach v_part in array regexp_split_to_array(p_code, '') loop
        select max(nullif(e.value ->> (case v_part when 'ช' then 'ch' when 'บ' then 'ba' else 'du' end), '')::int) into v_mx
          from jsonb_each(case when jsonb_typeof(v_req) = 'object' then v_req else '{}'::jsonb end) e where jsonb_typeof(e.value) = 'object';
        v_cap := case when p_caps is not null then nullif(p_caps ->> v_part, '')::int end;
        v_cap := case when v_cap is null or v_cap <= 0 then v_mx else least(v_cap, coalesce(v_mx, v_cap)) end;
        continue when v_cap is null or v_cap <= 0;
        select count(*) into v_cnt from public.day_requests r
         where r.org_owner_id = v_org and r.req_date = p_date and r.nurse_id <> v_nid and not r.is_default
           and r.code in ('ช', 'บ', 'ด', 'ชบ', 'ชด') and position(v_part in r.code) > 0
           and v_g ? r.nurse_id
           and public.dr_head_cnt(v_data, r.nurse_id, p_date, v_part);   -- build .615: นับหัวหน้าตามกฎ headNoCount
        if v_cnt >= v_cap then raise exception 'shift_full:%', v_part; end if;
      end loop;
    end if;
  end if;

  -- build .678: ห้ามเด็ดขาด ด → ช (ทุกบทบาท) — คำขอวันข้างเคียง + ตารางเวร
  if position('ช' in p_code) > 0 and (exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date - 1 and position('ด' in r.code) > 0)
       or (not exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date - 1) and position('ด' in public.dr_adj_cell(v_data, v_nid, p_date - 1)) > 0)) then raise exception 'du_ch'; end if;
  if position('ด' in p_code) > 0 and (exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date + 1 and position('ช' in r.code) > 0)
       or (not exists (select 1 from public.day_requests r where r.org_owner_id = v_org and r.nurse_id = v_nid and r.req_date = p_date + 1) and position('ช' in public.dr_adj_cell(v_data, v_nid, p_date + 1)) > 0)) then raise exception 'du_ch'; end if;

  insert into public.day_requests (org_owner_id, nurse_id, req_date, code, requested_by)
  values (v_org, v_nid, p_date, p_code, auth.uid())
  on conflict (org_owner_id, nurse_id, req_date)
  do update set code = excluded.code, requested_by = excluded.requested_by, created_at = now(), pending = false, pend_code = null, pend_at = null, is_default = false;
  return json_build_object('ok', true);
end
$function$
;
CREATE OR REPLACE FUNCTION public.swap_cells(p_note text, p_req_nid text, p_req_date date, p_rcv_nid text, p_rcv_date date)
 RETURNS TABLE(nid text, d date)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  with t as (select substring(coalesce(p_note, '') from '⟦set:([^⟧]*)⟧') s),
  tag as (
    select m[1] as nid, m[2]::date as d
    from t, regexp_split_to_table(t.s, ',') x, regexp_match(x, '^(.+)@(\d{4}-\d{2}-\d{2})=(.*)$') m
    where t.s is not null and m is not null)
  select tag.nid, tag.d from tag
  union
  select a.nid, b.d
  from (values (p_req_nid), (nullif(p_rcv_nid, ''))) a(nid),
       (values (p_req_date), (coalesce(p_rcv_date, p_req_date))) b(d)
  where a.nid is not null and b.d is not null
$function$
;
CREATE OR REPLACE FUNCTION public.swap_close(p_id bigint)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_nid text; v_row public.shift_swaps;
begin
  select m.org_owner_id, m.nurse_id into v_org, v_nid from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  select * into v_row from public.shift_swaps where id = p_id and org_owner_id = v_org for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.req_nid is distinct from v_nid then raise exception 'not_requester'; end if;
  -- v.194: ยกเลิก (รอผู้รับ/รอหัวหน้า) หรือรับทราบการปฏิเสธ = ลบคำขอทิ้ง ไม่เก็บบันทึก
  if v_row.status in ('wait_rcv', 'wait_head', 'rejected', 'head_rejected') then delete from public.shift_swaps where id = p_id;
  else raise exception 'bad_status'; end if;
  return json_build_object('ok', true, 'deleted', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_code_ok(p text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select p is null or p ~ '^[A-Za-z0-9ก-๙]{0,8}$'
$function$
;
CREATE OR REPLACE FUNCTION public.swap_create(p jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_nid text; v_id bigint; v_full boolean; v_part boolean;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  v_full := v_role in ('admin', 'head', 'deputy');
  if v_full and coalesce(p ->> 'req_nid', '') <> '' then v_nid := p ->> 'req_nid'; end if;
  if v_nid is null then raise exception 'no_nurse'; end if;
  if coalesce(p ->> 'rcv_nid', '') = '' or p ->> 'rcv_nid' = v_nid then if not (
        (p->>'rcv_nid') = (select u.nurse_id::text from public.app_users u where u.id = auth.uid() limit 1)
        and coalesce(p->>'rcv_date', '') <> '' and coalesce(p->>'rcv_date', '') <> coalesce(p->>'req_date', '')
      ) then raise exception 'bad_receiver'; end if; end if;
  if length(coalesce(p ->> 'note', '')) > 4000 or length(coalesce(p ->> 'req_name', '')) > 120 or length(coalesce(p ->> 'rcv_name', '')) > 120
     or length(coalesce(p ->> 'req_pos', '')) > 120 or length(coalesce(p ->> 'rcv_pos', '')) > 120 or length(coalesce(p ->> 'sign', '')) > 300000 then raise exception 'too_long'; end if;   -- build .602
  if concat_ws(' ', p ->> 'note', p ->> 'req_name', p ->> 'rcv_name', p ->> 'req_pos', p ->> 'rcv_pos') ~ '[<>]' then raise exception 'bad_text'; end if;   -- build .604: กันฝังโค้ด
  perform public.rl_hit('swcreate', 30, 600);
  if coalesce(p ->> 'sign', '') = '' then raise exception 'need_sign'; end if;
  if not public.swap_sig_ok(p ->> 'sign') then raise exception 'bad_sign'; end if;
  if not (public.swap_code_ok(p ->> 'req_from') and public.swap_code_ok(p ->> 'req_to') and public.swap_code_ok(p ->> 'rcv_from') and public.swap_code_ok(p ->> 'rcv_to')) then raise exception 'bad_code'; end if;
  v_part := public.swap_part_ok(p ->> 'note', v_nid, p ->> 'rcv_nid', (p ->> 'req_date')::date, nullif(p ->> 'rcv_date', '')::date);
  -- ตรวจคำขอค้างทุกช่อง (คน, วัน) · build .540: ยกเว้นช่องของผู้ขอเอง เมื่อทั้งสองคำขอเป็นแบบให้/รับบางเวรและเวรไม่ซ้ำกัน
  if coalesce((select (x.data->'orgInfo'->'swRules'->'dup'->>'on')::boolean from public.nurse_schedule_data x where x.user_id::text = v_org limit 1), true) and exists (
    select 1
    from public.shift_swaps s
    cross join lateral public.swap_cells(s.note, s.req_nid, s.req_date, s.rcv_nid, s.rcv_date) c
    join public.swap_cells(p ->> 'note', v_nid, (p ->> 'req_date')::date, p ->> 'rcv_nid', nullif(p ->> 'rcv_date', '')::date) n
      on n.nid = c.nid and n.d = c.d
    where s.org_owner_id = v_org and s.status in ('wait_rcv', 'wait_head')
      and not (v_part and c.nid = v_nid and s.req_nid = v_nid
        and public.swap_part_ok(s.note, s.req_nid, s.rcv_nid, s.req_date, s.rcv_date)
        and public.swap_parts_disjoint(coalesce(s.req_from, '') || coalesce(s.rcv_from, ''), coalesce(p ->> 'req_from', '') || coalesce(p ->> 'rcv_from', '')))) then
    raise exception 'busy';
  end if;
  insert into public.shift_swaps (org_owner_id, kind, status, req_nid, req_name, req_pos, req_date, req_from, req_to,
      rcv_nid, rcv_name, rcv_pos, rcv_date, rcv_from, rcv_to, req_sign, req_signed_at, note)
    values (v_org, 'swap', 'wait_rcv', v_nid, p ->> 'req_name', p ->> 'req_pos', (p ->> 'req_date')::date, p ->> 'req_from', p ->> 'req_to',
      p ->> 'rcv_nid', p ->> 'rcv_name', p ->> 'rcv_pos', (p ->> 'rcv_date')::date, p ->> 'rcv_from', p ->> 'rcv_to', p ->> 'sign', now(), nullif(p ->> 'note', ''))
    returning id into v_id;
  return json_build_object('ok', true, 'id', v_id);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_head(p_id bigint, p_approve boolean, p_sign text DEFAULT NULL::text, p_name text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_row public.shift_swaps;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  select * into v_row from public.shift_swaps where id = p_id and org_owner_id = v_org for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status not in ('wait_head', 'wait_rcv') then raise exception 'bad_status'; end if;
  if p_approve then
    if v_row.status <> 'wait_head' then raise exception 'wait_receiver'; end if;
    if coalesce(p_sign, '') = '' then raise exception 'need_sign'; end if;
    if not public.swap_sig_ok(p_sign) then raise exception 'bad_sign'; end if;
    update public.shift_swaps set status = 'approved', head_sign = p_sign, head_name = p_name, head_signed_at = now(), reason = nullif(p_reason, ''), updated_at = now() where id = p_id;
  else
    update public.shift_swaps set status = 'head_rejected', head_name = p_name, reason = coalesce(nullif(p_reason, ''), 'หัวหน้าหน่วยงานไม่อนุมัติ'), updated_at = now() where id = p_id;
  end if;
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_head_assign(p_id bigint, p_code text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_row public.shift_swaps;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  if coalesce(p_code, '') = '' or not public.swap_code_ok(p_code) then raise exception 'bad_code'; end if;
  select * into v_row from public.shift_swaps where id = p_id and org_owner_id = v_org for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status <> 'wait_head' then raise exception 'bad_status'; end if;
  if v_row.req_nid is distinct from v_row.rcv_nid then raise exception 'not_self_swap'; end if;
  update public.shift_swaps set rcv_to = p_code, updated_at = now() where id = p_id;
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_head_edit(p_id bigint, p_reason text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_row public.shift_swaps;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  select * into v_row from public.shift_swaps where id = p_id and org_owner_id = v_org for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status <> 'approved' or v_row.kind <> 'swap' then raise exception 'bad_status'; end if;
  if coalesce(p_reason, '') !~ '⟦set:' or length(p_reason) > 4000 then raise exception 'bad_reason'; end if;
  update public.shift_swaps set reason = p_reason, updated_at = now() where id = p_id;
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_head_log(p jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_id bigint; v_rcv text := nullif(p ->> 'rcv_nid', '');
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  if not public.swap_sig_ok(p ->> 'sign') then raise exception 'bad_sign'; end if;
  if not (public.swap_code_ok(p ->> 'req_from') and public.swap_code_ok(p ->> 'req_to')) then raise exception 'bad_code'; end if;
  if v_rcv is not null and not (public.swap_code_ok(coalesce(p ->> 'rcv_from', '')) and public.swap_code_ok(coalesce(p ->> 'rcv_to', ''))) then raise exception 'bad_code'; end if;
  insert into public.shift_swaps (org_owner_id, kind, status, req_nid, req_name, req_pos, req_date, req_from, req_to,
      rcv_nid, rcv_name, rcv_pos, rcv_date, rcv_from, rcv_to,
      head_sign, head_name, head_signed_at, note, applied)
    values (v_org, 'head', 'approved', p ->> 'req_nid', p ->> 'req_name', p ->> 'req_pos', (p ->> 'req_date')::date, p ->> 'req_from', p ->> 'req_to',
      v_rcv, case when v_rcv is null then null else p ->> 'rcv_name' end, case when v_rcv is null then null else p ->> 'rcv_pos' end,
      case when v_rcv is null then null else nullif(p ->> 'rcv_date', '')::date end,
      case when v_rcv is null then null else p ->> 'rcv_from' end, case when v_rcv is null then null else p ->> 'rcv_to' end,
      p ->> 'sign', p ->> 'name', now(), nullif(p ->> 'note', ''), true)
    returning id into v_id;
  return json_build_object('ok', true, 'id', v_id);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_head_reopen(p_id bigint, p_cancel boolean DEFAULT false, p_reason text DEFAULT NULL::text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text; v_row public.shift_swaps;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  select * into v_row from public.shift_swaps where id = p_id and org_owner_id = v_org for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.status <> 'approved' then raise exception 'bad_status'; end if;
  if p_cancel then
    delete from public.shift_swaps where id = p_id;   -- build .352: ยกเลิก = ลบทิ้ง
  else
    update public.shift_swaps set status = 'wait_head', applied = false, head_sign = null, head_name = null, head_signed_at = null,
           reason = coalesce(nullif(p_reason, ''), 'หัวหน้าหอถอนการอนุมัติเพื่อแก้ไข'), updated_at = now() where id = p_id;
  end if;
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_mark_applied(p_id bigint)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_role text;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  if v_role not in ('admin', 'head', 'deputy') then raise exception 'not_allowed'; end if;
  update public.shift_swaps set applied = true, updated_at = now() where id = p_id and org_owner_id = v_org and status = 'approved';
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_part_ok(p_note text, p_req_nid text, p_rcv_nid text, p_req_date date, p_rcv_date date)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select coalesce(p_note, '') !~ '⟦set:' and coalesce(p_note, '') !~ '⟦full⟧'
    and coalesce(p_rcv_nid, '') <> '' and p_rcv_nid <> p_req_nid
    and coalesce(p_rcv_date, p_req_date) = p_req_date
$function$
;
CREATE OR REPLACE FUNCTION public.swap_parts_disjoint(a text, b text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select not exists (
    select 1 from regexp_split_to_table(coalesce(a, ''), '') x
    where x in ('ช', 'บ', 'ด') and position(x in coalesce(b, '')) > 0)
$function$
;
CREATE OR REPLACE FUNCTION public.swap_respond(p_id bigint, p_accept boolean, p_sign text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org text; v_nid text; v_row public.shift_swaps;
begin
  select m.org_owner_id, m.nurse_id into v_org, v_nid from public.dr_me() m;
  if not found or v_org is null then raise exception 'not_member'; end if;
  select * into v_row from public.shift_swaps where id = p_id and org_owner_id = v_org for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.rcv_nid is distinct from v_nid then raise exception 'not_receiver'; end if;
  if coalesce(p_reason, '') ~ '[<>]' or length(coalesce(p_reason, '')) > 500 then raise exception 'bad_text'; end if;   -- build .604
  perform public.rl_hit('swrespond', 60, 600);
  if v_row.status <> 'wait_rcv' then raise exception 'bad_status'; end if;
  if p_accept then
    if coalesce(p_sign, '') = '' then raise exception 'need_sign'; end if;
    if not public.swap_sig_ok(p_sign) then raise exception 'bad_sign'; end if;
    update public.shift_swaps set status = 'wait_head', rcv_sign = p_sign, rcv_signed_at = now(), updated_at = now() where id = p_id;
  else
    update public.shift_swaps set status = 'rejected', reason = coalesce(nullif(p_reason, ''), 'ผู้รับแลกเวรไม่สะดวกแลกเวร'), updated_at = now() where id = p_id;
  end if;
  return json_build_object('ok', true);
end $function$
;
CREATE OR REPLACE FUNCTION public.swap_sig_ok(p text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select p is not null and length(p) <= 200000 and (p ~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' or (p like 'typed:%' and length(p) <= 206 and p !~ '[<>"]'))
$function$
;
revoke all on function public.dr_me() from public, anon, authenticated;
grant execute on function public.dr_me() to authenticated;
grant execute on function public.dr_me() to service_role;
revoke all on function public.is_org_admin(org uuid) from public, anon, authenticated;
grant execute on function public.is_org_admin(org uuid) to authenticated;
grant execute on function public.is_org_admin(org uuid) to service_role;
revoke all on function public.set_updated_at() from public, anon, authenticated;
grant execute on function public.set_updated_at() to public;
grant execute on function public.set_updated_at() to anon;
grant execute on function public.set_updated_at() to authenticated;
grant execute on function public.set_updated_at() to service_role;
revoke all on function public.is_org_member(org uuid) from public, anon, authenticated;
grant execute on function public.is_org_member(org uuid) to authenticated;
grant execute on function public.is_org_member(org uuid) to service_role;
revoke all on function public.dr_wo_on(p_data jsonb, p_nid text, p_date date) from public, anon, authenticated;
grant execute on function public.dr_wo_on(p_data jsonb, p_nid text, p_date date) to authenticated;
grant execute on function public.dr_wo_on(p_data jsonb, p_nid text, p_date date) to service_role;
revoke all on function public.swap_mark_applied(p_id bigint) from public, anon, authenticated;
grant execute on function public.swap_mark_applied(p_id bigint) to authenticated;
grant execute on function public.swap_mark_applied(p_id bigint) to service_role;
revoke all on function public.bk_pw_set(p_pw text) from public, anon, authenticated;
grant execute on function public.bk_pw_set(p_pw text) to authenticated;
grant execute on function public.bk_pw_set(p_pw text) to service_role;
revoke all on function public.self_edit_profile(p_username text) from public, anon, authenticated;
grant execute on function public.self_edit_profile(p_username text) to authenticated;
grant execute on function public.self_edit_profile(p_username text) to service_role;
revoke all on function public.swap_head(p_id bigint, p_approve boolean, p_sign text, p_name text, p_reason text) from public, anon, authenticated;
grant execute on function public.swap_head(p_id bigint, p_approve boolean, p_sign text, p_name text, p_reason text) to authenticated;
grant execute on function public.swap_head(p_id bigint, p_approve boolean, p_sign text, p_name text, p_reason text) to service_role;
revoke all on function public.dr_adj_cell(p_data jsonb, p_nid text, p_date date) from public, anon, authenticated;
grant execute on function public.dr_adj_cell(p_data jsonb, p_nid text, p_date date) to authenticated;
grant execute on function public.dr_adj_cell(p_data jsonb, p_nid text, p_date date) to service_role;
revoke all on function public.dm_pin_check(p_pin text) from public, anon, authenticated;
grant execute on function public.dm_pin_check(p_pin text) to authenticated;
grant execute on function public.dm_pin_check(p_pin text) to service_role;
revoke all on function public.swap_head_log(p jsonb) from public, anon, authenticated;
grant execute on function public.swap_head_log(p jsonb) to authenticated;
grant execute on function public.swap_head_log(p jsonb) to service_role;
revoke all on function public.submit_day_request(p_date date, p_code text, p_nurse_id text, p_caps jsonb) from public, anon, authenticated;
grant execute on function public.submit_day_request(p_date date, p_code text, p_nurse_id text, p_caps jsonb) to authenticated;
grant execute on function public.submit_day_request(p_date date, p_code text, p_nurse_id text, p_caps jsonb) to service_role;
revoke all on function public.sig_get() from public, anon, authenticated;
grant execute on function public.sig_get() to authenticated;
grant execute on function public.sig_get() to service_role;
revoke all on function public.seed_day_defaults(p_nurse_id text, p_items jsonb) from public, anon, authenticated;
grant execute on function public.seed_day_defaults(p_nurse_id text, p_items jsonb) to authenticated;
grant execute on function public.seed_day_defaults(p_nurse_id text, p_items jsonb) to service_role;
revoke all on function public.review_day_request(p_nurse_id text, p_date date, p_approve boolean) from public, anon, authenticated;
grant execute on function public.review_day_request(p_nurse_id text, p_date date, p_approve boolean) to authenticated;
grant execute on function public.review_day_request(p_nurse_id text, p_date date, p_approve boolean) to service_role;
revoke all on function public.swap_sig_ok(p text) from public, anon, authenticated;
grant execute on function public.swap_sig_ok(p text) to public;
grant execute on function public.swap_sig_ok(p text) to anon;
grant execute on function public.swap_sig_ok(p text) to authenticated;
grant execute on function public.swap_sig_ok(p text) to service_role;
revoke all on function public.swap_code_ok(p text) from public, anon, authenticated;
grant execute on function public.swap_code_ok(p text) to public;
grant execute on function public.swap_code_ok(p text) to anon;
grant execute on function public.swap_code_ok(p text) to authenticated;
grant execute on function public.swap_code_ok(p text) to service_role;
revoke all on function public.swap_respond(p_id bigint, p_accept boolean, p_sign text, p_reason text) from public, anon, authenticated;
grant execute on function public.swap_respond(p_id bigint, p_accept boolean, p_sign text, p_reason text) to authenticated;
grant execute on function public.swap_respond(p_id bigint, p_accept boolean, p_sign text, p_reason text) to service_role;
revoke all on function public.claim_session(p_sid text, p_device text) from public, anon, authenticated;
grant execute on function public.claim_session(p_sid text, p_device text) to authenticated;
grant execute on function public.claim_session(p_sid text, p_device text) to service_role;
revoke all on function public.swap_close(p_id bigint) from public, anon, authenticated;
grant execute on function public.swap_close(p_id bigint) to authenticated;
grant execute on function public.swap_close(p_id bigint) to service_role;
revoke all on function public.dr_du_ch_guard() from public, anon, authenticated;
grant execute on function public.dr_du_ch_guard() to authenticated;
grant execute on function public.dr_du_ch_guard() to service_role;
revoke all on function public.dr_off_quota_guard() from public, anon, authenticated;
grant execute on function public.dr_off_quota_guard() to authenticated;
grant execute on function public.dr_off_quota_guard() to service_role;
revoke all on function public.dr_off_counted(p_data jsonb, p_nid text, p_date date) from public, anon, authenticated;
grant execute on function public.dr_off_counted(p_data jsonb, p_nid text, p_date date) to public;
grant execute on function public.dr_off_counted(p_data jsonb, p_nid text, p_date date) to anon;
grant execute on function public.dr_off_counted(p_data jsonb, p_nid text, p_date date) to authenticated;
grant execute on function public.dr_off_counted(p_data jsonb, p_nid text, p_date date) to service_role;
revoke all on function public.swap_head_assign(p_id bigint, p_code text) from public, anon, authenticated;
grant execute on function public.swap_head_assign(p_id bigint, p_code text) to authenticated;
grant execute on function public.swap_head_assign(p_id bigint, p_code text) to service_role;
revoke all on function public.dr_grp(p_data jsonb, p_nid text) from public, anon, authenticated;
grant execute on function public.dr_grp(p_data jsonb, p_nid text) to public;
grant execute on function public.dr_grp(p_data jsonb, p_nid text) to anon;
grant execute on function public.dr_grp(p_data jsonb, p_nid text) to authenticated;
grant execute on function public.dr_grp(p_data jsonb, p_nid text) to service_role;
revoke all on function public.swap_cells(p_note text, p_req_nid text, p_req_date date, p_rcv_nid text, p_rcv_date date) from public, anon, authenticated;
grant execute on function public.swap_cells(p_note text, p_req_nid text, p_req_date date, p_rcv_nid text, p_rcv_date date) to anon;
grant execute on function public.swap_cells(p_note text, p_req_nid text, p_req_date date, p_rcv_nid text, p_rcv_date date) to authenticated;
grant execute on function public.swap_cells(p_note text, p_req_nid text, p_req_date date, p_rcv_nid text, p_rcv_date date) to service_role;
revoke all on function public.self_set_info(p jsonb) from public, anon, authenticated;
grant execute on function public.self_set_info(p jsonb) to authenticated;
grant execute on function public.self_set_info(p jsonb) to service_role;
revoke all on function public.dr_fest_idx(p_data jsonb, p_date date) from public, anon, authenticated;
grant execute on function public.dr_fest_idx(p_data jsonb, p_date date) to public;
grant execute on function public.dr_fest_idx(p_data jsonb, p_date date) to anon;
grant execute on function public.dr_fest_idx(p_data jsonb, p_date date) to authenticated;
grant execute on function public.dr_fest_idx(p_data jsonb, p_date date) to service_role;
revoke all on function public.swap_head_reopen(p_id bigint, p_cancel boolean, p_reason text) from public, anon, authenticated;
grant execute on function public.swap_head_reopen(p_id bigint, p_cancel boolean, p_reason text) to authenticated;
grant execute on function public.swap_head_reopen(p_id bigint, p_cancel boolean, p_reason text) to service_role;
revoke all on function public.ot_rates_get() from public, anon, authenticated;
grant execute on function public.ot_rates_get() to authenticated;
grant execute on function public.ot_rates_get() to service_role;
revoke all on function public.ot_rates_put(p jsonb) from public, anon, authenticated;
grant execute on function public.ot_rates_put(p jsonb) to authenticated;
grant execute on function public.ot_rates_put(p jsonb) to service_role;
revoke all on function public.bk_pw_get() from public, anon, authenticated;
grant execute on function public.bk_pw_get() to authenticated;
grant execute on function public.bk_pw_get() to service_role;
revoke all on function public.admin_purge_data(p_kind text, p_before date) from public, anon, authenticated;
grant execute on function public.admin_purge_data(p_kind text, p_before date) to authenticated;
grant execute on function public.admin_purge_data(p_kind text, p_before date) to service_role;
revoke all on function public.swap_part_ok(p_note text, p_req_nid text, p_rcv_nid text, p_req_date date, p_rcv_date date) from public, anon, authenticated;
grant execute on function public.swap_part_ok(p_note text, p_req_nid text, p_rcv_nid text, p_req_date date, p_rcv_date date) to public;
grant execute on function public.swap_part_ok(p_note text, p_req_nid text, p_rcv_nid text, p_req_date date, p_rcv_date date) to anon;
grant execute on function public.swap_part_ok(p_note text, p_req_nid text, p_rcv_nid text, p_req_date date, p_rcv_date date) to authenticated;
grant execute on function public.swap_part_ok(p_note text, p_req_nid text, p_rcv_nid text, p_req_date date, p_rcv_date date) to service_role;
revoke all on function public.swap_parts_disjoint(a text, b text) from public, anon, authenticated;
grant execute on function public.swap_parts_disjoint(a text, b text) to public;
grant execute on function public.swap_parts_disjoint(a text, b text) to anon;
grant execute on function public.swap_parts_disjoint(a text, b text) to authenticated;
grant execute on function public.swap_parts_disjoint(a text, b text) to service_role;
revoke all on function public.swap_create(p jsonb) from public, anon, authenticated;
grant execute on function public.swap_create(p jsonb) to authenticated;
grant execute on function public.swap_create(p jsonb) to service_role;
revoke all on function public.swap_head_edit(p_id bigint, p_reason text) from public, anon, authenticated;
grant execute on function public.swap_head_edit(p_id bigint, p_reason text) to authenticated;
grant execute on function public.swap_head_edit(p_id bigint, p_reason text) to service_role;
revoke all on function public.dr_fest_guard() from public, anon, authenticated;
grant execute on function public.dr_fest_guard() to authenticated;
grant execute on function public.dr_fest_guard() to service_role;
revoke all on function public.is_org_manager(org uuid) from public, anon, authenticated;
grant execute on function public.is_org_manager(org uuid) to authenticated;
grant execute on function public.is_org_manager(org uuid) to service_role;
revoke all on function public.my_org_owner_id() from public, anon, authenticated;
grant execute on function public.my_org_owner_id() to authenticated;
grant execute on function public.my_org_owner_id() to service_role;
revoke all on function public.org_exists(org uuid) from public, anon, authenticated;
grant execute on function public.org_exists(org uuid) to authenticated;
grant execute on function public.org_exists(org uuid) to service_role;
revoke all on function public.org_count() from public, anon, authenticated;
grant execute on function public.org_count() to authenticated;
grant execute on function public.org_count() to service_role;
revoke all on function public.public_logo(p_key text) from public, anon, authenticated;
grant execute on function public.public_logo(p_key text) to anon;
grant execute on function public.public_logo(p_key text) to authenticated;
grant execute on function public.public_logo(p_key text) to service_role;
revoke all on function public.rl_hit(p_fn text, p_max integer, p_secs integer) from public, anon, authenticated;
grant execute on function public.rl_hit(p_fn text, p_max integer, p_secs integer) to service_role;
revoke all on function public.dm_pin_ok(v_org text, p_pin text) from public, anon, authenticated;
grant execute on function public.dm_pin_ok(v_org text, p_pin text) to service_role;
revoke all on function public.dm_pin_set(p_old text, p_new text) from public, anon, authenticated;
grant execute on function public.dm_pin_set(p_old text, p_new text) to authenticated;
grant execute on function public.dm_pin_set(p_old text, p_new text) to service_role;
revoke all on function public.dm_pin_state() from public, anon, authenticated;
grant execute on function public.dm_pin_state() to authenticated;
grant execute on function public.dm_pin_state() to service_role;
revoke all on function public.login_email(p_username text) from public, anon, authenticated;
grant execute on function public.login_email(p_username text) to anon;
grant execute on function public.login_email(p_username text) to authenticated;
grant execute on function public.login_email(p_username text) to service_role;
revoke all on function public.dr_is_hol(p_data jsonb, p_date date) from public, anon, authenticated;
grant execute on function public.dr_is_hol(p_data jsonb, p_date date) to authenticated;
grant execute on function public.dr_is_hol(p_data jsonb, p_date date) to service_role;
revoke all on function public.dr_head_cnt(p_data jsonb, p_nid text, p_date date, p_part text) from public, anon, authenticated;
grant execute on function public.dr_head_cnt(p_data jsonb, p_nid text, p_date date, p_part text) to authenticated;
grant execute on function public.dr_head_cnt(p_data jsonb, p_nid text, p_date date, p_part text) to service_role;
revoke all on function public.sig_save(p_sig text) from public, anon, authenticated;
grant execute on function public.sig_save(p_sig text) to authenticated;
grant execute on function public.sig_save(p_sig text) to service_role;
revoke all on function public.nsd_get(p_ts_only boolean) from public, anon, authenticated;
grant execute on function public.nsd_get(p_ts_only boolean) to authenticated;
grant execute on function public.nsd_get(p_ts_only boolean) to service_role;
revoke all on function public.pres_ping() from public, anon, authenticated;
grant execute on function public.pres_ping() to authenticated;
grant execute on function public.pres_ping() to service_role;
revoke all on function public.pres_leave() from public, anon, authenticated;
grant execute on function public.pres_leave() to authenticated;
grant execute on function public.pres_leave() to service_role;
revoke all on function public.pres_list() from public, anon, authenticated;
grant execute on function public.pres_list() to authenticated;
grant execute on function public.pres_list() to service_role;
revoke all on function public.dr_log_trg() from public, anon, authenticated;
grant execute on function public.dr_log_trg() to service_role;

-- สิทธิ์ (RLS)
alter table public.app_users enable row level security;
alter table public.day_request_log enable row level security;
alter table public.day_requests enable row level security;
alter table public.dm_pins enable row level security;
alter table public.nurse_photos enable row level security;
alter table public.nurse_schedule_data enable row level security;
alter table public.org_secrets enable row level security;
alter table public.ot_rates enable row level security;
alter table public.rl_hits enable row level security;
alter table public.shift_swaps enable row level security;
alter table public.user_presence enable row level security;
alter table public.user_sessions enable row level security;
alter table public.user_signatures enable row level security;
alter table public.username_directory enable row level security;
drop policy if exists app_users_delete on public.app_users;
create policy app_users_delete on public.app_users as permissive for delete to public using (is_org_admin(org_owner_id));
drop policy if exists app_users_insert on public.app_users;
create policy app_users_insert on public.app_users as permissive for insert to public with check ((is_org_admin(org_owner_id) AND (org_exists(org_owner_id) OR (org_count() = 0))));
drop policy if exists app_users_select on public.app_users;
create policy app_users_select on public.app_users as permissive for select to public using (((id = ( SELECT auth.uid() AS uid)) OR (org_owner_id = ( SELECT auth.uid() AS uid)) OR (org_owner_id = ( SELECT my_org_owner_id() AS my_org_owner_id))));
drop policy if exists app_users_update on public.app_users;
create policy app_users_update on public.app_users as permissive for update to public using (is_org_admin(org_owner_id)) with check (is_org_admin(org_owner_id));
drop policy if exists drl_delete on public.day_request_log;
create policy drl_delete on public.day_request_log as permissive for delete to authenticated using (is_org_manager((org_owner_id)::uuid));
drop policy if exists drl_select on public.day_request_log;
create policy drl_select on public.day_request_log as permissive for select to authenticated using (is_org_manager((org_owner_id)::uuid));
drop policy if exists dr_select on public.day_requests;
create policy dr_select on public.day_requests as permissive for select to authenticated using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE (m.org_owner_id = day_requests.org_owner_id))));
drop policy if exists np_delete on public.nurse_photos;
create policy np_delete on public.nurse_photos as permissive for delete to authenticated using ((is_org_manager(org_owner_id) AND org_exists(org_owner_id)));
drop policy if exists np_insert on public.nurse_photos;
create policy np_insert on public.nurse_photos as permissive for insert to authenticated with check ((is_org_manager(org_owner_id) AND org_exists(org_owner_id)));
drop policy if exists np_select on public.nurse_photos;
create policy np_select on public.nurse_photos as permissive for select to authenticated using (is_org_member(org_owner_id));
drop policy if exists np_update on public.nurse_photos;
create policy np_update on public.nurse_photos as permissive for update to authenticated using ((is_org_manager(org_owner_id) AND org_exists(org_owner_id))) with check ((is_org_manager(org_owner_id) AND org_exists(org_owner_id)));
drop policy if exists nsd_insert on public.nurse_schedule_data;
create policy nsd_insert on public.nurse_schedule_data as permissive for insert to authenticated with check ((is_org_manager(user_id) AND (org_count() = 0) AND (NOT (data ? '__filtered'::text))));
drop policy if exists nsd_select on public.nurse_schedule_data;
create policy nsd_select on public.nurse_schedule_data as permissive for select to authenticated using (is_org_manager(user_id));
drop policy if exists nsd_update on public.nurse_schedule_data;
create policy nsd_update on public.nurse_schedule_data as permissive for update to authenticated using (is_org_manager(user_id)) with check ((is_org_manager(user_id) AND (NOT (data ? '__filtered'::text))));
drop policy if exists sw_select on public.shift_swaps;
create policy sw_select on public.shift_swaps as permissive for select to authenticated using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE (m.org_owner_id = shift_swaps.org_owner_id))));
drop policy if exists us_select_own on public.user_sessions;
create policy us_select_own on public.user_sessions as permissive for select to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
drop policy if exists username_directory_delete on public.username_directory;
create policy username_directory_delete on public.username_directory as permissive for delete to public using (is_org_admin(org_owner_id));
drop policy if exists username_directory_insert on public.username_directory;
create policy username_directory_insert on public.username_directory as permissive for insert to public with check ((is_org_admin(org_owner_id) AND (org_exists(org_owner_id) OR (org_count() = 0))));
drop policy if exists username_directory_select on public.username_directory;
create policy username_directory_select on public.username_directory as permissive for select to authenticated using (((org_owner_id = ( SELECT auth.uid() AS uid)) OR (org_owner_id = ( SELECT my_org_owner_id() AS my_org_owner_id)) OR (lower(email) = lower(COALESCE((( SELECT auth.jwt() AS jwt) ->> 'email'::text), ''::text)))));
drop policy if exists username_directory_update on public.username_directory;
create policy username_directory_update on public.username_directory as permissive for update to public using (is_org_admin(org_owner_id)) with check ((is_org_admin(org_owner_id) AND org_exists(org_owner_id)));
revoke all on table public.app_users from anon, authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.app_users to authenticated;
revoke all on table public.day_request_log from anon, authenticated;
grant DELETE, REFERENCES, SELECT, TRIGGER, TRUNCATE on table public.day_request_log to authenticated;
revoke all on table public.day_requests from anon, authenticated;
grant REFERENCES, SELECT, TRIGGER, TRUNCATE on table public.day_requests to authenticated;
revoke all on table public.dm_pins from anon, authenticated;

revoke all on table public.nurse_photos from anon, authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.nurse_photos to authenticated;
revoke all on table public.nurse_schedule_data from anon, authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.nurse_schedule_data to authenticated;
revoke all on table public.org_secrets from anon, authenticated;

revoke all on table public.ot_rates from anon, authenticated;

revoke all on table public.rl_hits from anon, authenticated;

revoke all on table public.shift_swaps from anon, authenticated;
grant REFERENCES, SELECT, TRIGGER, TRUNCATE on table public.shift_swaps to authenticated;
revoke all on table public.user_presence from anon, authenticated;

revoke all on table public.user_sessions from anon, authenticated;
grant REFERENCES, SELECT, TRIGGER, TRUNCATE on table public.user_sessions to authenticated;
revoke all on table public.user_signatures from anon, authenticated;

revoke all on table public.username_directory from anon, authenticated;
grant DELETE, INSERT, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE on table public.username_directory to authenticated;
grant usage, select on sequence public.rl_hits_id_seq to authenticated;
grant usage, select on sequence public.day_requests_id_seq to authenticated;
grant usage, select on sequence public.day_request_log_id_seq to authenticated;
grant usage, select on sequence public.shift_swaps_id_seq to authenticated;

-- ทริกเกอร์
drop trigger if exists day_requests_log on public.day_requests;
CREATE TRIGGER day_requests_log AFTER INSERT OR DELETE OR UPDATE ON public.day_requests FOR EACH ROW EXECUTE FUNCTION dr_log_trg();
drop trigger if exists trg_dr_du_ch on public.day_requests;
CREATE TRIGGER trg_dr_du_ch BEFORE INSERT OR UPDATE OF code, req_date ON public.day_requests FOR EACH ROW EXECUTE FUNCTION dr_du_ch_guard();
drop trigger if exists trg_dr_fest on public.day_requests;
CREATE TRIGGER trg_dr_fest BEFORE INSERT OR UPDATE OF code, req_date ON public.day_requests FOR EACH ROW EXECUTE FUNCTION dr_fest_guard();
drop trigger if exists trg_dr_off_quota on public.day_requests;
CREATE TRIGGER trg_dr_off_quota BEFORE INSERT OR UPDATE OF code, req_date ON public.day_requests FOR EACH ROW EXECUTE FUNCTION dr_off_quota_guard();
drop trigger if exists trg_nurse_schedule_updated_at on public.nurse_schedule_data;
CREATE TRIGGER trg_nurse_schedule_updated_at BEFORE UPDATE ON public.nurse_schedule_data FOR EACH ROW EXECUTE FUNCTION set_updated_at();
do $x$ begin alter publication supabase_realtime add table public.nurse_schedule_data; exception when others then null; end $x$;
do $x$ begin alter publication supabase_realtime add table public.day_requests; exception when others then null; end $x$;
do $x$ begin alter publication supabase_realtime add table public.user_sessions; exception when others then null; end $x$;
do $x$ begin alter publication supabase_realtime add table public.day_request_log; exception when others then null; end $x$;


-- ════════════════════════════════════════════════════════════════════
-- เมนู KPI · ทะเบียนแผลกดทับ (Pressure Injury) + ประเมินบุคลากร — 1 แถว = การนอนรักษา 1 ครั้ง (AN)
-- ใช้ทั้งส่วนที่ 1 (Hospital) และส่วนที่ 2 (NurseApp) · รันซ้ำได้ ไม่ลบข้อมูลเดิม
-- สิทธิ์: สมาชิกในหน่วยงานเดียวกัน อ่าน/เพิ่ม/แก้ได้ · ลบได้เฉพาะ admin/head/deputy
-- ════════════════════════════════════════════════════════════════════
create table if not exists public.pi_records (
  id uuid primary key default gen_random_uuid(),
  org_owner_id text not null,
  an text not null,
  hn text,
  pt_name text,
  admit_date date not null,
  bi smallint check (bi between 0 and 20),
  braden smallint check (braden between 6 and 23),
  old_src text not null default 'ไม่มี' check (old_src in ('ไม่มี','บ้าน','รพ.อื่น','หน่วยงานอื่นใน รพ.')),
  old_stage text,
  old_site text,
  watched boolean,
  prevent text check (prevent in ('ครบ','ไม่ครบ')),
  new_status text not null default 'ติดตามอยู่' check (new_status in ('ติดตามอยู่','ไม่เกิด','เกิด')),
  new_date date,
  new_stage text,
  new_site text,
  discharge_date date,
  nurse_id text,
  note text,
  created_by uuid default auth.uid(),
  updated_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists pi_records_org_admit on public.pi_records (org_owner_id, admit_date);
create index if not exists pi_records_org_new on public.pi_records (org_owner_id, new_date);
create index if not exists pi_records_org_dc on public.pi_records (org_owner_id, discharge_date);

create or replace function public.pi_touch() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now(); new.updated_by := auth.uid();
  if tg_op = 'UPDATE' then new.org_owner_id := old.org_owner_id; new.created_by := old.created_by; new.created_at := old.created_at; end if;
  return new;
end $$;
drop trigger if exists pi_records_touch on public.pi_records;
create trigger pi_records_touch before insert or update on public.pi_records for each row execute function public.pi_touch();

alter table public.pi_records enable row level security;
drop policy if exists pi_select on public.pi_records;
create policy pi_select on public.pi_records for select to authenticated
  using (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_records.org_owner_id));
drop policy if exists pi_insert on public.pi_records;
create policy pi_insert on public.pi_records for insert to authenticated
  with check (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_records.org_owner_id));
drop policy if exists pi_update on public.pi_records;
create policy pi_update on public.pi_records for update to authenticated
  using (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_records.org_owner_id))
  with check (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_records.org_owner_id));
drop policy if exists pi_delete on public.pi_records;
create policy pi_delete on public.pi_records for delete to authenticated
  using (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_records.org_owner_id and (m.role in ('admin','head','deputy') or (m.nurse_id is not null and pi_records.nurse_id = m.nurse_id))));
revoke all on public.pi_records from anon;
grant select, insert, update, delete on public.pi_records to authenticated;
do $x$ begin alter publication supabase_realtime add table public.pi_records; exception when others then null; end $x$;   -- .724: KPI ซิงค์สด
alter table public.pi_records add column if not exists wound_eval text check (wound_eval in ('ดีขึ้น','คงที่','แย่ลง','หายแล้ว'));   -- .726: ผลการประเมินแผลล่าสุด
alter table public.pi_records add column if not exists wound_eval_date date;   -- .726: วันที่ประเมินแผล
-- .728: ประเมินผู้ป่วยรายวัน (วันละ 1 ครั้ง) + โรค/ภาวะที่ติดตาม
alter table public.pi_records add column if not exists diseases jsonb not null default '[]'::jsonb;
alter table public.pi_records add column if not exists hapi jsonb not null default '{}'::jsonb;   -- .732 HAPI: เกณฑ์คัดออก · PPSv2 · แผลจากอุปกรณ์
create table if not exists public.pi_daily (
  id uuid primary key default gen_random_uuid(),
  org_owner_id text not null,
  record_id uuid not null references public.pi_records(id) on delete cascade,
  d date not null,
  at timestamptz not null default now(),
  nurse_id text,
  bi smallint check (bi between 0 and 20),
  braden smallint check (braden between 6 and 23),
  wound text,
  stage text,
  wound_eval text,
  prevent text,
  dz jsonb not null default '{}'::jsonb,
  note text,
  created_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  unique (record_id, d)
);
create index if not exists pi_daily_org_d on public.pi_daily (org_owner_id, d);
alter table public.pi_daily enable row level security;
drop policy if exists pd_select on public.pi_daily;
create policy pd_select on public.pi_daily for select to authenticated
  using (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_daily.org_owner_id));
drop policy if exists pd_insert on public.pi_daily;
create policy pd_insert on public.pi_daily for insert to authenticated
  with check (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_daily.org_owner_id));
drop policy if exists pd_update on public.pi_daily;
create policy pd_update on public.pi_daily for update to authenticated
  using (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_daily.org_owner_id))
  with check (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_daily.org_owner_id));
drop policy if exists pd_delete on public.pi_daily;
create policy pd_delete on public.pi_daily for delete to authenticated
  using (exists (select 1 from public.dr_me() m where m.org_owner_id = pi_daily.org_owner_id and (m.role in ('admin','head','deputy') or (m.nurse_id is not null and exists (select 1 from public.pi_records r where r.id = pi_daily.record_id and r.nurse_id = m.nurse_id)))));
revoke all on public.pi_daily from anon;
grant select, insert, update, delete on public.pi_daily to authenticated;
do $x$ begin alter publication supabase_realtime add table public.pi_daily; exception when others then null; end $x$;

-- ═══ ตั้งบัญชี admin ที่สร้างไว้แล้ว ให้เป็นแอดมินของหน่วยงาน ═══
insert into public.app_users (id, org_owner_id, username, role, display_name, active)
select u.id, u.id, 'admin', 'admin', 'ผู้ดูแลระบบ', true
from auth.users u
where lower(split_part(u.email, '@', 1)) = 'admin'
  and not exists (select 1 from public.app_users a where a.role = 'admin')
order by u.created_at
limit 1
on conflict (id) do update set role = 'admin', org_owner_id = excluded.org_owner_id, active = true;
insert into public.username_directory (username_lower, email, org_owner_id)
select 'admin', u.email, u.id
from auth.users u
where u.id = (select a.id from public.app_users a where a.role = 'admin' and a.username = 'admin' order by a.created_at limit 1)
on conflict (username_lower) do update set email = excluded.email, org_owner_id = excluded.org_owner_id;
notify pgrst, 'reload schema';

-- ผลลัพธ์: tables ควรเป็น 14 · admins ควรเป็น 1
select (select count(*) from information_schema.tables where table_schema = 'public') as tables,
       (select count(*) from public.app_users where role = 'admin') as admins;

-- 7) ตารางคลังจัดเก็บไฟล์กลางของหน่วยงาน (Apps Script ⇄ Supabase: เก็บ · ดึง · แก้ไข · ลบ)
--    รองรับทุกหมวดไฟล์: ตารางเวร · ตารางโอที · RequestDay · แลกเวร · KPI · เวชระเบียน_IC
create table if not exists public.ward_files (
  id uuid primary key default gen_random_uuid(),
  org_owner_id text not null,
  drive_file_id text not null,
  filename text not null,
  category text not null default 'เอกสารทั่วไป',
  period_ym text,
  mime_type text,
  size_bytes bigint not null default 0,
  folder_name text,
  drive_url text,
  note text,
  ward text,
  uploaded_by text,
  updated_by text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create unique index if not exists ward_files_org_drive_uidx
  on public.ward_files (org_owner_id, drive_file_id);
create index if not exists ward_files_org_cat_at
  on public.ward_files (org_owner_id, category, updated_at desc)
  where deleted_at is null;

alter table public.ward_files enable row level security;
alter table public.ward_files force row level security;

revoke all on public.ward_files from public, anon;
grant select, insert, update on public.ward_files to authenticated;

drop policy if exists wf_select on public.ward_files;
create policy wf_select on public.ward_files for select to authenticated
  using (
    deleted_at is null
    and exists (select 1 from public.dr_me() m where m.org_owner_id = ward_files.org_owner_id)
  );

drop policy if exists wf_insert on public.ward_files;
create policy wf_insert on public.ward_files for insert to authenticated
  with check (
    exists (select 1 from public.dr_me() m where m.org_owner_id = ward_files.org_owner_id)
  );

drop policy if exists wf_update on public.ward_files;
create policy wf_update on public.ward_files for update to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = ward_files.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  )
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = ward_files.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'ward_files'
     ) then
    execute 'alter publication supabase_realtime add table public.ward_files';
  end if;
exception when others then
  null;
end $$;

notify pgrst, 'reload schema';
