-- ============================================================================
-- Test Suite: tests/test_a08_rl_ip.sql (Phase 2 · A-08 T1-T10)
-- Runs on PostgreSQL 16 after part1_rl_ip_2569-12.sql (x2)
-- ============================================================================
begin;

do $test$
declare
  v_org   uuid := '00000000-0000-0000-0000-0000000a0801';
  v_user  uuid := '00000000-0000-0000-0000-0000000a0802';
  v_i     int;
  v_k     text;
  v_em    text;
  v_cnt   bigint;
  v_ok    boolean;
  v_valid boolean;
  v_def   text;
begin
  -- Fixture setup only (no assertions before T1)
  insert into auth.users (id, email, encrypted_password, last_sign_in_at) values
    (v_org,  'org_a08@smnc-nurse-schedule-mpuvzkn.app',  'hash_0', now()),
    (v_user, 'user_a08@smnc-nurse-schedule-mpuvzkn.app', 'hash_1', now())
  on conflict (id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, active) values
    (v_org,  v_org, 'org_a08',  'admin', true),
    (v_user, v_org, 'user_a08', 'nurse', true)
  on conflict (id) do nothing;

  delete from public.rl_hits where left(k, 6) = 'login|';

  -- ── T1: anon · cf-connecting-ip fixed, x-forwarded-for spoofed every call -> 101st = rate_limited
  for v_i in 1..100 loop
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config(
      'request.headers',
      json_build_object(
        'cf-connecting-ip', '198.51.100.10',
        'x-forwarded-for',  '203.0.113.' || v_i::text
      )::text,
      true
    );
    perform public.login_email('u_a08_' || v_i::text);
    reset role;
  end loop;

  v_ok := false;
  begin
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config(
      'request.headers',
      json_build_object(
        'cf-connecting-ip', '198.51.100.10',
        'x-forwarded-for',  '203.0.113.101'
      )::text,
      true
    );
    perform public.login_email('u_a08_101');
    reset role;
    raise exception 'A08_FAIL T1: spoofed x-forwarded-for bypassed limit';
  exception when others then
    reset role;
    if sqlerrm like 'A08_FAIL T1:%' then
      raise;
    end if;
    if position('rate_limited' in sqlerrm) > 0 then
      v_ok := true;
    else
      raise exception 'A08_FAIL T1: unexpected error on 101st call: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A08_FAIL T1: spoofed x-forwarded-for bypassed limit';
  end if;
  raise notice 'PASS [T1] cf-connecting-ip blocks spoofed x-forwarded-for at 101st call';

  -- ── T2: latest login| row in rl_hits must be login|198.51.100.10 ──────────
  select k into v_k
    from public.rl_hits
   where left(k, 6) = 'login|'
   order by id desc
   limit 1;
  if v_k is distinct from 'login|198.51.100.10' then
    raise exception 'A08_FAIL T2: expected login|198.51.100.10, got %', coalesce(v_k, '<null>');
  end if;
  raise notice 'PASS [T2] latest rl_hits key = login|198.51.100.10';

  -- ── T3: no cf-connecting-ip, x-forwarded-for='192.0.2.5, 10.0.0.1' -> 101st = rate_limited, key=login|192.0.2.5
  delete from public.rl_hits where left(k, 6) = 'login|';
  for v_i in 1..100 loop
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.headers', '{"x-forwarded-for":"192.0.2.5, 10.0.0.1"}', true);
    perform public.login_email('u_t3_' || v_i::text);
    reset role;
  end loop;

  v_ok := false;
  begin
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.headers', '{"x-forwarded-for":"192.0.2.5, 10.0.0.1"}', true);
    perform public.login_email('u_t3_101');
    reset role;
  exception when others then
    reset role;
    if position('rate_limited' in sqlerrm) > 0 then
      v_ok := true;
    else
      raise exception 'A08_FAIL T3: unexpected error: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A08_FAIL T3: 101st call without cf-connecting-ip did not raise rate_limited';
  end if;
  select k into v_k from public.rl_hits where left(k, 6) = 'login|' order by id desc limit 1;
  if v_k is distinct from 'login|192.0.2.5' then
    raise exception 'A08_FAIL T3: expected login|192.0.2.5, got %', coalesce(v_k, '<null>');
  end if;
  raise notice 'PASS [T3] fallback to first x-forwarded-for IP works';

  -- ── T4: no cf-connecting-ip and no x-forwarded-for -> key = login|anon-noip
  delete from public.rl_hits where left(k, 6) = 'login|';
  set local role anon;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.headers', '{}', true);
  perform public.login_email('u_t4_1');
  reset role;
  select k into v_k from public.rl_hits where left(k, 6) = 'login|' order by id desc limit 1;
  if v_k is distinct from 'login|anon-noip' then
    raise exception 'A08_FAIL T4: expected login|anon-noip, got %', coalesce(v_k, '<null>');
  end if;
  raise notice 'PASS [T4] missing both headers falls back to login|anon-noip';

  -- ── T5: anon global cap = 600 (599 distinct keys + 1st passes -> 600; 2nd fails without insert)
  delete from public.rl_hits where left(k, 6) = 'login|';
  insert into public.rl_hits (k)
  select 'login|10.9.' || ((g / 250) + 1)::text || '.' || ((g % 250) + 1)::text
    from generate_series(1, 599) as g;

  set local role anon;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.20"}', true);
  perform public.login_email('u_t5_600');
  reset role;

  v_ok := false;
  begin
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.21"}', true);
    perform public.login_email('u_t5_601');
    reset role;
  exception when others then
    reset role;
    if position('rate_limited' in sqlerrm) > 0 then
      v_ok := true;
    else
      raise exception 'A08_FAIL T5: unexpected error on 601st call: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A08_FAIL T5: 601st anon call was not rate_limited';
  end if;
  select count(*) into v_cnt from public.rl_hits where left(k, 6) = 'login|';
  if v_cnt <> 600 then
    raise exception 'A08_FAIL T5: expected 600 rows (no insert on reject), got %', v_cnt;
  end if;
  raise notice 'PASS [T5] anon global cap 600 enforced without inserting rejected row';

  -- ── T6: authenticated user NOT subject to anon global cap (key = login|<uid>)
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_user::text, true);
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.22"}', true);
  perform public.login_email('u_t6_auth');
  reset role;
  select k into v_k from public.rl_hits where left(k, 6) = 'login|' order by id desc limit 1;
  if v_k is distinct from ('login|' || v_user::text) then
    raise exception 'A08_FAIL T6: expected login|%, got %', v_user, coalesce(v_k, '<null>');
  end if;
  raise notice 'PASS [T6] authenticated user bypasses anon global cap and keys by uid';

  -- ── T7: underscore safety (no LIKE): presXlist| x600 must NOT block pres_list; pres_list| x600 MUST block
  delete from public.rl_hits where left(k, 10) in ('presXlist|', 'pres_list|');
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.30"}', true);

  insert into public.rl_hits (k)
  select 'presXlist|10.8.' || ((g / 250) + 1)::text || '.' || ((g % 250) + 1)::text
    from generate_series(1, 600) as g;

  perform public.rl_hit('pres_list', 30, 60);

  insert into public.rl_hits (k)
  select 'pres_list|10.7.' || ((g / 250) + 1)::text || '.' || ((g % 250) + 1)::text
    from generate_series(1, 600) as g;

  v_ok := false;
  begin
    perform public.rl_hit('pres_list', 30, 60);
  exception when others then
    if position('rate_limited' in sqlerrm) > 0 then
      v_ok := true;
    else
      raise exception 'A08_FAIL T7: unexpected error on pres_list cap: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A08_FAIL T7: pres_list was not rate_limited at 600 rows';
  end if;
  raise notice 'PASS [T7] prefix matching ignores presXlist| and caps pres_list|';

  -- ── T8: username_directory_email_sysdomain constraint enforced & validated
  v_ok := false;
  begin
    insert into public.username_directory (username_lower, email, org_owner_id)
    values ('bad_a08_user', 'x@gmail.com', v_org);
  exception when others then
    if position('username_directory_email_sysdomain' in sqlerrm) > 0 then
      v_ok := true;
    else
      raise exception 'A08_FAIL T8: unexpected error: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A08_FAIL T8: non-sysdomain email insert unexpectedly succeeded';
  end if;
  select convalidated into v_valid
    from pg_constraint
   where conname = 'username_directory_email_sysdomain'
     and conrelid = 'public.username_directory'::regclass;
  if v_valid is not true then
    raise exception 'A08_FAIL T8: username_directory_email_sysdomain convalidated is not true';
  end if;
  raise notice 'PASS [T8] username_directory_email_sysdomain enforced & validated';

  -- ── T9: login_email('nobody_a08') (anon) returns system-domain email ──────
  delete from public.rl_hits where left(k, 6) = 'login|';
  set local role anon;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.40"}', true);
  v_em := public.login_email('nobody_a08');
  reset role;
  if v_em not in ('nobody_a08@smnc-nurse-schedule-mpuvzkn.app', 'nobody_a08@smnc-nurse-schedule-__REF7__.app') then
    raise exception 'A08_FAIL T9: unexpected login_email result: %', coalesce(v_em, '<null>');
  end if;
  raise notice 'PASS [T9] login_email fallback preserved (%)', v_em;

  -- ── T10: privileges, functiondef, and rl_hits_at index ────────────────────
  if has_function_privilege('anon', 'public.rl_hit(text,integer,integer)', 'EXECUTE') then
    raise exception 'A08_FAIL T10: anon has EXECUTE on public.rl_hit';
  end if;
  if has_function_privilege('authenticated', 'public.rl_hit(text,integer,integer)', 'EXECUTE') then
    raise exception 'A08_FAIL T10: authenticated has EXECUTE on public.rl_hit';
  end if;
  v_def := pg_get_functiondef('public.rl_hit(text,integer,integer)'::regprocedure);
  if position('SECURITY DEFINER' in v_def) = 0
     or position('search_path TO ''public''' in v_def) = 0
     or position('cf-connecting-ip' in v_def) = 0 then
    raise exception 'A08_FAIL T10: rl_hit definition missing required attributes';
  end if;
  if not exists (
    select 1 from pg_indexes
     where schemaname = 'public' and tablename = 'rl_hits' and indexname = 'rl_hits_at'
  ) then
    raise exception 'A08_FAIL T10: index rl_hits_at missing on public.rl_hits';
  end if;
  raise notice 'PASS [T10] rl_hit privileges, definition, and rl_hits_at index verified';

  raise notice 'ALL A-08 CASES PASSED';
end $test$;

rollback;
