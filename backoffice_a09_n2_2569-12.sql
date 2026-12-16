-- Nurse-Provision/backoffice_a09_n2_2569-12.sql
-- WO-3: A-09 per-IP rate-limit + N-2 audit_log column-level INSERT grant for service_role
-- Target: Back-office Supabase (tpzvdkniinxvqdgjewzi) ONLY
begin;

-- D1: resolve_attempts key column & indexes
alter table public.resolve_attempts add column if not exists k text;
create index if not exists resolve_attempts_k_at on public.resolve_attempts (k, at);
create index if not exists resolve_attempts_at on public.resolve_attempts (at);

-- D2: helper key (cf-connecting-ip -> first x-forwarded-for -> anon-noip)
create or replace function public.bo_rl_key()
 returns text
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  with h as (select coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json as j)
  select coalesce(nullif(btrim(j->>'cf-connecting-ip'), ''), nullif(btrim(split_part(coalesce(j->>'x-forwarded-for', ''), ',', 1)), ''), 'anon-noip') from h
$function$;

-- D3: helper check (global 600/10m, per-IP 20/10m, failed attempts only)
create or replace function public.bo_rl_check()
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_k text := public.bo_rl_key(); n int;
begin
  select count(*) into n from public.resolve_attempts where not ok and at > now() - interval '10 minutes';
  if n >= 600 then raise exception 'rate_limited'; end if;
  select count(*) into n from public.resolve_attempts where not ok and k = v_k and at > now() - interval '10 minutes';
  if n >= 20 then raise exception 'rate_limited'; end if;
end $function$;

-- D4: revoke helper execute from public/anon/authenticated
revoke all on function public.bo_rl_key() from public, anon, authenticated;
revoke all on function public.bo_rl_check() from public, anon, authenticated;

-- D5: 5 anon functions (from Reference/bo_a09_before_live.sql, R1/R2/R3 only)
CREATE OR REPLACE FUNCTION public.app_bind(p_code text, p_device text, p_label text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departments; n int; hs text; hn text;
begin
  perform public.bo_rl_check();
  if coalesce(p_device,'') !~ '^[A-Za-z0-9-]{16,64}$' then raise exception 'bad_device'; end if;
  d := public.dept_by_code(p_code);
  if d.id is null or d.supabase_url is null or d.supabase_key is null then
    insert into public.resolve_attempts(ok, k) values (false, public.bo_rl_key());
    return jsonb_build_object('found', false);
  end if;
  insert into public.resolve_attempts(ok, k) values (true, public.bo_rl_key());
  delete from public.resolve_attempts where at < now() - interval '1 day';
  select status, name into hs, hn from public.hospitals where id = d.hospital_id;
  if d.status = 'suspended' or hs = 'suspended' then return jsonb_build_object('found', true, 'suspended', true, 'dept', d.name, 'hospital', hn); end if;
  if exists (select 1 from public.dept_devices where dept_id = d.id and device_id = p_device) then
    update public.dept_devices set last_seen = now() where dept_id = d.id and device_id = p_device;
  else
    perform pg_advisory_xact_lock(hashtext('dept_dev_' || d.id::text));
    select count(*) into n from public.dept_devices where dept_id = d.id;
    if n >= 3 then return jsonb_build_object('found', true, 'full', true, 'dept', d.name, 'hospital', hn); end if;
    insert into public.dept_devices(dept_id, device_id, label) values (d.id, p_device, left(coalesce(p_label,''), 120));
  end if;
  if d.key_pending then update public.departments set key_pending = false where id = d.id; end if;
  return jsonb_build_object('found', true, 'code', d.code, 'dept', d.name, 'hospital', hn, 'unlocked', d.key_pending,
    'url', rtrim(d.supabase_url, '/'), 'key', d.supabase_key, 'link', d.nurse_app_url, 'suspended', false);
end $function$;

CREATE OR REPLACE FUNCTION public.app_join(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departments; n int; hs text; hn text;
begin
  perform public.bo_rl_check();
  if coalesce(p_token,'') !~ '^[A-Za-z0-9_-]{16,64}$' then return jsonb_build_object('found', false); end if;
  select * into d from public.departments where invite_token = p_token;
  if d.id is null or d.supabase_url is null or d.supabase_key is null then
    insert into public.resolve_attempts(ok, k) values (false, public.bo_rl_key()); return jsonb_build_object('found', false); end if;
  insert into public.resolve_attempts(ok, k) values (true, public.bo_rl_key());
  select status, name into hs, hn from public.hospitals where id = d.hospital_id;
  return jsonb_build_object('found', true, 'dept', d.name, 'hospital', hn, 'url', rtrim(d.supabase_url, '/'), 'key', d.supabase_key,
    'link', d.nurse_app_url, 'suspended', d.status = 'suspended' or hs = 'suspended');
end $function$;

CREATE OR REPLACE FUNCTION public.app_login_lookup(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departments; n int; hs text; hn text; u text := lower(trim(coalesce(p_username,'')));
begin
  perform public.bo_rl_check();
  select dp.* into d from public.dept_usernames x join public.departments dp on dp.id = x.dept_id where x.username_lower = u;
  if d.id is null or d.supabase_url is null or d.supabase_key is null then
    insert into public.resolve_attempts(ok, k) values (false, public.bo_rl_key());
    return jsonb_build_object('found', false);
  end if;
  insert into public.resolve_attempts(ok, k) values (true, public.bo_rl_key());
  select status, name into hs, hn from public.hospitals where id = d.hospital_id;
  return jsonb_build_object('found', true, 'dept', d.name, 'hospital', hn,
    'url', rtrim(d.supabase_url, '/'), 'key', d.supabase_key, 'link', d.nurse_app_url,
    'suspended', d.status = 'suspended' or hs = 'suspended');
end $function$;

CREATE OR REPLACE FUNCTION public.app_reg_pay(p_ref text, p_email text, p_slip text, p_txref text DEFAULT NULL::text, p_payer text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.registrations; pl public.plans; n int; new_id uuid;
begin
  perform public.bo_rl_check();
  select * into r from public.registrations where ref_no = upper(trim(coalesce(p_ref,''))) and lower(email) = lower(trim(coalesce(p_email,'')));
  if r.id is null then insert into public.resolve_attempts(ok, k) values (false, public.bo_rl_key()); raise exception 'not_found'; end if;
  if r.status = 'rejected' then raise exception 'rejected'; end if;
  if exists (select 1 from public.payments where registration_id = r.id and source = 'signup' and verify_status = 'fail') then raise exception 'pay_failed'; end if;
  if exists (select 1 from public.payments where registration_id = r.id and (status = 'approved' or verify_status = 'ok')) then raise exception 'already_paid'; end if;
  select * into pl from public.plans where id = r.plan_id and is_active;
  if pl.id is null then select * into pl from public.plans where is_active order by sort, created_at limit 1; end if;
  if pl.id is null then raise exception 'plan_not_found'; end if;
  if p_slip is null or p_slip !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' then raise exception 'bad_slip'; end if;
  if length(p_slip) > 600000 then raise exception 'slip_too_large'; end if;
  select count(*) into n from public.payments where registration_id = r.id and status = 'pending';
  if n >= 2 then raise exception 'too_many_pending'; end if;
  select count(*) into n from public.payments where source = 'signup' and created_at > now() - interval '1 hour';
  if n >= 30 then raise exception 'rate_limited'; end if;
  insert into public.payments (department_id, registration_id, department_label, plan_id, plan_label, amount, method, ref_no, slip_data, payer_name, source, status, paid_at)
  values (r.department_id, r.id, r.hospital_name || ' · ' || r.department_name, pl.id, pl.name, pl.price, 'promptpay',
          nullif(left(trim(coalesce(p_txref,'')),60),''), p_slip, nullif(left(trim(coalesce(p_payer,'')),100),''), 'signup', 'pending', now())
  returning id into new_id;
  insert into public.audit_log (actor, action, target, target_id, detail) values (null, 'app_reg_pay', 'payments', new_id, jsonb_build_object('ref', r.ref_no, 'amount', pl.price));
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION public.app_signup_status(p_ref text, p_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.registrations; d public.departments; pl public.plans; b public.billing_settings; paid boolean; pend boolean; failed boolean; n int; tri boolean;
begin
  perform public.bo_rl_check();
  select * into r from public.registrations where ref_no = upper(trim(coalesce(p_ref,''))) and lower(email) = lower(trim(coalesce(p_email,'')));
  if r.id is null then insert into public.resolve_attempts(ok, k) values (false, public.bo_rl_key()); return jsonb_build_object('found', false); end if;
  if r.department_id is not null then select * into d from public.departments where id = r.department_id; end if;
  select * into pl from public.plans where id = r.plan_id;
  tri := pl.id is not null and pl.price = 0;
  if pl.id is null or not pl.is_active then select * into pl from public.plans where is_active and price > 0 order by sort, created_at limit 1; end if;
  select tri or exists (select 1 from public.payments where (registration_id = r.id or (r.department_id is not null and department_id = r.department_id))
                   and (status = 'approved' or (status = 'pending' and verify_status = 'ok'))) into paid;
  select not tri and exists (select 1 from public.payments where registration_id = r.id and status = 'pending' and coalesce(verify_status,'pending') <> 'ok') into pend;
  select not paid and exists (select 1 from public.payments where registration_id = r.id and verify_status = 'fail') into failed;
  select * into b from public.billing_settings where id = 1;
  return jsonb_build_object('found', true, 'status', r.status, 'trial', tri,
    'paid', paid, 'pay_pending', pend, 'pay_failed', failed,
    'reviewed', r.status = 'approved',
    'sent', d.id is not null and d.supabase_url is not null and d.supabase_key is not null,
    'plan', case when pl.id is null then null else jsonb_build_object('name', pl.name, 'price', pl.price, 'interval', pl.billing_interval, 'count', pl.interval_count) end,
    'pay', jsonb_build_object('promptpay', b.promptpay_id, 'name', b.account_name, 'note', b.bank_note),
    'contact', jsonb_build_object('company', b.company_name, 'phone', b.company_phone, 'email', b.email_reply_to));
end $function$;

-- D6: N-2 column-level INSERT grant on audit_log to service_role
grant insert (actor, action, target, target_id, detail) on table public.audit_log to service_role;

commit;
