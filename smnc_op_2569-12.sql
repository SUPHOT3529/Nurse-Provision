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
