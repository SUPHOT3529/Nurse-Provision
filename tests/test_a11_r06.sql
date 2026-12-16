-- ============================================================================
-- Test Suite: tests/test_a11_r06.sql (Phase 2 · WO-1: A-11 + R-06, T1-T9)
-- Runs on PostgreSQL 16 after part1_a11_active_role_2569-12.sql (x2)
-- ============================================================================
begin;

do $test$
declare
  v_org_a   uuid := '00000000-0000-0000-0000-0000000a1101';
  v_head_a  uuid := '00000000-0000-0000-0000-0000000a1102';
  v_dep_a   uuid := '00000000-0000-0000-0000-0000000a1103';
  v_n1_a    uuid := '00000000-0000-0000-0000-0000000a1104';
  v_n2_a    uuid := '00000000-0000-0000-0000-0000000a1105';
  v_org_b   uuid := '00000000-0000-0000-0000-0000000a1110';

  v_cnt     bigint;
  v_cnt2    bigint;
  v_cnt3    bigint;
  v_bool    boolean;
  v_uid     uuid;
  v_txt     text;
  v_res     jsonb;
  v_ok      boolean;
  v_rec     record;
  v_md5     text;
  v_cfg     text[];
begin
  -- Fixture setup only (no assertions before T1)
  insert into auth.users (id, email, encrypted_password, last_sign_in_at) values
    (v_org_a,  'adm_a_a11@smnc-nurse-schedule-mpuvzkn.app',  'hash_a0', now()),
    (v_head_a, 'head_a_a11@smnc-nurse-schedule-mpuvzkn.app', 'hash_a1', now()),
    (v_dep_a,  'dep_a_a11@smnc-nurse-schedule-mpuvzkn.app',  'hash_a2', now()),
    (v_n1_a,   'n1_a_a11@smnc-nurse-schedule-mpuvzkn.app',   'hash_a3', now()),
    (v_n2_a,   'n2_a_a11@smnc-nurse-schedule-mpuvzkn.app',   'hash_a4', now()),
    (v_org_b,  'adm_b_a11@smnc-nurse-schedule-mpuvzkn.app',  'hash_b0', now())
  on conflict (id) do nothing;

  insert into public.nurse_schedule_data (user_id, data) values
    (v_org_a, '{}'::jsonb),
    (v_org_b, '{}'::jsonb)
  on conflict (user_id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active, pw_must_change) values
    (v_org_a,  v_org_a, 'adm_a_a11',  'admin',  'NA11_0', 'Admin A11',  true, false),
    (v_head_a, v_org_a, 'head_a_a11', 'head',   'NA11_1', 'Head A11',   true, false),
    (v_dep_a,  v_org_a, 'dep_a_a11',  'deputy', 'NA11_2', 'Deputy A11', true, false),
    (v_n1_a,   v_org_a, 'n1_a_a11',   'nurse',  'NA11_3', 'Nurse1 A11', true, true),
    (v_n2_a,   v_org_a, 'n2_a_a11',   'nurse',  'NA11_4', 'Nurse2 A11', true, false),
    (v_org_b,  v_org_b, 'adm_b_a11',  'admin',  'NB11_0', 'Admin B11',  true, false)
  on conflict (id) do nothing;

  insert into public.username_directory (username_lower, email, org_owner_id) values
    ('adm_a_a11',  'adm_a_a11@smnc-nurse-schedule-mpuvzkn.app',  v_org_a),
    ('head_a_a11', 'head_a_a11@smnc-nurse-schedule-mpuvzkn.app', v_org_a),
    ('dep_a_a11',  'dep_a_a11@smnc-nurse-schedule-mpuvzkn.app',  v_org_a),
    ('n1_a_a11',   'n1_a_a11@smnc-nurse-schedule-mpuvzkn.app',   v_org_a),
    ('n2_a_a11',   'n2_a_a11@smnc-nurse-schedule-mpuvzkn.app',   v_org_a),
    ('adm_b_a11',  'adm_b_a11@smnc-nurse-schedule-mpuvzkn.app',  v_org_b)
  on conflict (username_lower) do nothing;

  -- ── T1: nurse org A active = null -> dr_me()=0, is_org_member(A)=false, my_org_owner_id()=null
  alter table public.app_users alter column active drop not null;
  alter table public.app_users disable trigger user;
  update public.app_users set active = null where id = v_n1_a;
  alter table public.app_users enable trigger user;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_n1_a::text, true);
  select count(*) into v_cnt from public.dr_me();
  v_bool := public.is_org_member(v_org_a);
  v_uid  := public.my_org_owner_id();
  reset role;

  if v_cnt <> 0 or v_bool is not false or v_uid is not null then
    raise exception 'A11_FAIL T1: active=null nurse got dr_me=%, is_org_member=%, my_org_owner_id=%', v_cnt, v_bool, v_uid;
  end if;

  alter table public.app_users disable trigger user;
  update public.app_users set active = true where id = v_n1_a;
  alter table public.app_users enable trigger user;
  alter table public.app_users alter column active set not null;
  raise notice 'PASS [T1] active=null nurse denied in dr_me/is_org_member/my_org_owner_id';

  -- ── T2: admin owner org A active = false -> is_org_*=false, bk_pw_get/acc_update_login=not_allowed
  alter table public.app_users disable trigger user;
  update public.app_users set active = false where id = v_org_a;
  alter table public.app_users enable trigger user;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  if public.is_org_admin(v_org_a) or public.is_org_manager(v_org_a) or public.is_org_member(v_org_a) then
    reset role;
    raise exception 'A11_FAIL T2: inactive org owner still passed is_org_*';
  end if;

  v_ok := false;
  begin
    perform public.bk_pw_get();
  exception when others then
    if position('not_allowed' in sqlerrm) > 0 then v_ok := true; end if;
  end;
  if not v_ok then
    reset role;
    raise exception 'A11_FAIL T2: inactive org owner bk_pw_get did not raise not_allowed';
  end if;

  v_ok := false;
  begin
    perform public.acc_update_login(v_n2_a, 'n2_a_try', null);
  exception when others then
    if position('not_allowed' in sqlerrm) > 0 then v_ok := true; end if;
  end;
  reset role;
  if not v_ok then
    raise exception 'A11_FAIL T2: inactive org owner acc_update_login did not raise not_allowed';
  end if;

  alter table public.app_users disable trigger user;
  update public.app_users set active = true where id = v_org_a;
  alter table public.app_users enable trigger user;
  raise notice 'PASS [T2] inactive org owner blocked in is_org_*, bk_pw_get, acc_update_login';

  -- ── T3: nurse org A active = false -> my_org_owner_id=null, app_users=1, username_directory<=1
  alter table public.app_users disable trigger user;
  update public.app_users set active = false where id = v_n2_a;
  alter table public.app_users enable trigger user;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_n2_a::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_n2_a::text, 'email', 'n2_a_a11@smnc-nurse-schedule-mpuvzkn.app')::text, true);
  v_uid := public.my_org_owner_id();
  select count(*) into v_cnt  from public.app_users;
  select count(*) into v_cnt2 from public.username_directory;
  reset role;

  if v_uid is not null or v_cnt <> 1 or v_cnt2 > 1 then
    raise exception 'A11_FAIL T3: inactive nurse got my_org_owner_id=%, app_users=%, username_directory=%', v_uid, v_cnt, v_cnt2;
  end if;

  alter table public.app_users disable trigger user;
  update public.app_users set active = true where id = v_n2_a;
  alter table public.app_users enable trigger user;
  raise notice 'PASS [T3] inactive nurse isolated from org app_users & username_directory';

  -- ── T4: normal active=true roles ──────────────────────────────────────────
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  if not public.is_org_admin(v_org_a) then
    reset role; raise exception 'A11_FAIL T4: admin is_org_admin false';
  end if;

  perform set_config('request.jwt.claim.sub', v_head_a::text, true);
  if not public.is_org_manager(v_org_a) or public.is_org_admin(v_org_a) then
    reset role; raise exception 'A11_FAIL T4: head role check failed';
  end if;

  perform set_config('request.jwt.claim.sub', v_dep_a::text, true);
  if not public.is_org_manager(v_org_a) or public.is_org_admin(v_org_a) then
    reset role; raise exception 'A11_FAIL T4: deputy role check failed';
  end if;

  perform set_config('request.jwt.claim.sub', v_n1_a::text, true);
  if not public.is_org_member(v_org_a) or public.is_org_manager(v_org_a) then
    reset role; raise exception 'A11_FAIL T4: nurse role check failed';
  end if;

  perform set_config('request.jwt.claim.sub', v_org_b::text, true);
  if public.is_org_member(v_org_a) then
    reset role; raise exception 'A11_FAIL T4: org B admin is_org_member(A) true';
  end if;
  reset role;
  raise notice 'PASS [T4] normal active=true role checks passed';

  -- ── T5: static check for forbidden patterns in public functions & policies ─
  for v_rec in
    select p.proname, pg_get_functiondef(p.oid) as def
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.prokind = 'f'
  loop
    if v_rec.def ~ '''superadmin''' then
      raise exception 'A11_FAIL T5: function % still contains superadmin', v_rec.proname;
    end if;
    if v_rec.def ~* 'coalesce\([a-z_.]*active,\s*true\)' then
      raise exception 'A11_FAIL T5: function % still contains coalesce(*active, true)', v_rec.proname;
    end if;
    if v_rec.def ~* 'active\s+is\s+not\s+false' or v_rec.def ~* 'active\s+is\s+false' then
      raise exception 'A11_FAIL T5: function % still contains active is [not] false', v_rec.proname;
    end if;
  end loop;

  select count(*) into v_cnt
    from pg_policies
   where schemaname = 'public'
     and (coalesce(qual, '') ~* 'superadmin' or coalesce(with_check, '') ~* 'superadmin');
  if v_cnt <> 0 then
    raise exception 'A11_FAIL T5: found % policy(s) in public still referencing superadmin', v_cnt;
  end if;
  raise notice 'PASS [T5] static check clean (no superadmin / legacy active checks)';

  -- ── T6: exact md5 lock for 20 functions + 7 policies ──────────────────────
  for v_rec in
    values
      ('acc_update_login',             '1d51c75c5b50aefc8255653013dbd2f0'),
      ('admin_purge_data',             'b512b8483dc2403bec6ca80dfa4196ea'),
      ('dr_me',                        '904ad22e8f7ef1010ec845b67d7b4821'),
      ('is_org_admin',                 'e80de7b514a5700825bd197588c031c4'),
      ('is_org_manager',               '36997f7936c25afc7c004a4b5a5fb0ed'),
      ('is_org_member',                '2ab9b02419da746b3e90ee99ca0f6c7b'),
      ('kpi_doc_editor_email_set',     '6f6467627b4723f7742eb66e5d2abe19'),
      ('kpi_doc_owners_set',           '4f69b96839f4cd5bd86c88feaededb2c'),
      ('my_org_owner_id',              '7ea93698caf69665cafec96d49004432'),
      ('pi_can_delete',                '0d0c0bdeb68a60a910a0c7206233aa70'),
      ('pi_can_edit',                  '266c0d8af6cf1574e32f1c29aca91f38'),
      ('pi_guard_ownership',           '5c2e3a3fc45e53e1958df12876db42e1'),
      ('pi_transfer',                  '190502b40823b3dadf56b2e4665d07ed'),
      ('pres_list',                    'a5c8e9985601e14c99da0c26cf6be467'),
      ('pres_ping',                    'ca85f02eb3c80c20c5accb8aca4561f9'),
      ('sec_guard_app_users',          '5efa22745085dafd80cec50981890a6e'),
      ('sec_guard_username_directory', 'fd8b65f7848358d0ed086c10d68897d8'),
      ('sec_is_active',                '7edd6479d3270b1dea236a701b2efb75'),
      ('self_edit_profile',            'dbaa610b7c9f917b4a557b7033c18d60'),
      ('self_force_username',          'a6bb1f2bacdb3984f75fa71369ac390e')
  loop
    select md5(replace(pg_get_functiondef(p.oid), chr(13), ''))
      into v_md5
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.proname = v_rec.column1
     limit 1;
    if v_md5 is distinct from v_rec.column2 then
      raise exception 'A11_FAIL T6: function % md5 mismatch (expected %, got %)', v_rec.column1, v_rec.column2, coalesce(v_md5, '<null>');
    end if;
  end loop;

  for v_rec in
    values
      ('doc_audit_log',         'dal_select',  '21a999aa31c602f175c6f359db3f2113'),
      ('kpi_doc_editor_emails', 'kdee_delete', 'cd42164ff75ec710f0e3cf9a0ee23813'),
      ('kpi_doc_editor_emails', 'kdee_insert', 'a3231bce3b59dc73c7df599fe5bfabc5'),
      ('kpi_doc_editor_emails', 'kdee_select', 'cd42164ff75ec710f0e3cf9a0ee23813'),
      ('kpi_doc_editor_emails', 'kdee_update', 'ede8dfea32ec885f3de7a45a0507cf1d'),
      ('kpi_doc_owners',        'kdo_delete',  'e24a0ea00a8ca8ee2f2d806a1a2011f7'),
      ('kpi_doc_owners',        'kdo_insert',  '369e591f9fb2f63bf315937bf23eff89')
  loop
    select md5(coalesce(qual, '') || '|' || coalesce(with_check, ''))
      into v_md5
      from pg_policies
     where schemaname = 'public'
       and tablename = v_rec.column1
       and policyname = v_rec.column2;
    if v_md5 is distinct from v_rec.column3 then
      raise exception 'A11_FAIL T6: policy %.% md5 mismatch (expected %, got %)', v_rec.column1, v_rec.column2, v_rec.column3, coalesce(v_md5, '<null>');
    end if;
  end loop;
  raise notice 'PASS [T6] 20 functions + 7 policies md5 verified';

  -- ── T7: sec_is_active privileges & definition ─────────────────────────────
  if has_function_privilege('anon', 'public.sec_is_active(uuid)', 'EXECUTE') then
    raise exception 'A11_FAIL T7: anon has EXECUTE on sec_is_active';
  end if;
  if has_function_privilege('authenticated', 'public.sec_is_active(uuid)', 'EXECUTE') then
    raise exception 'A11_FAIL T7: authenticated has EXECUTE on sec_is_active';
  end if;
  if not has_function_privilege('service_role', 'public.sec_is_active(uuid)', 'EXECUTE') then
    raise exception 'A11_FAIL T7: service_role missing EXECUTE on sec_is_active';
  end if;
  select prosecdef, proconfig into v_bool, v_cfg
    from pg_proc
   where oid = 'public.sec_is_active(uuid)'::regprocedure;
  if v_bool is not true or not ('search_path=public' = any(coalesce(v_cfg, array[]::text[]))) then
    raise exception 'A11_FAIL T7: sec_is_active prosecdef=% proconfig=%', v_bool, v_cfg;
  end if;
  raise notice 'PASS [T7] sec_is_active privileges & security definer verified';

  -- ── T8: R-06 FORCE RLS on username_directory & all public tables ──────────
  select relrowsecurity, relforcerowsecurity into v_bool, v_ok
    from pg_class
   where oid = 'public.username_directory'::regclass;
  if v_bool is not true or v_ok is not true then
    raise exception 'A11_FAIL T8: username_directory RLS=% FORCE=%', v_bool, v_ok;
  end if;

  select count(*),
         count(*) filter (where relrowsecurity),
         count(*) filter (where relforcerowsecurity)
    into v_cnt, v_cnt2, v_cnt3
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public'
     and c.relkind = 'r';
  if v_cnt <> v_cnt2 or v_cnt <> v_cnt3 then
    raise exception 'A11_FAIL T8: public tables total=%, rls=%, force=%', v_cnt, v_cnt2, v_cnt3;
  end if;
  raise notice 'PASS [T8] R-06 FORCE RLS enabled on username_directory & all % public tables', v_cnt;

  -- ── T9: R-06 functional flows (login_email / acc_update_login / self_force_username)
  set local role anon;
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.91"}', true);
  v_txt := public.login_email('n1_a_a11');
  reset role;
  if v_txt is distinct from 'n1_a_a11@smnc-nurse-schedule-mpuvzkn.app' then
    raise exception 'A11_FAIL T9: login_email expected fixture email, got %', coalesce(v_txt, '<null>');
  end if;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  v_res := public.acc_update_login(v_n1_a, 'n1_a_a11_adm', null);
  reset role;
  if coalesce((v_res ->> 'ok')::boolean, false) is not true then
    raise exception 'A11_FAIL T9: acc_update_login failed: %', v_res;
  end if;
  select email into v_txt from public.username_directory where username_lower = 'n1_a_a11_adm';
  if v_txt is distinct from 'n1_a_a11@smnc-nurse-schedule-mpuvzkn.app' then
    raise exception 'A11_FAIL T9: username_directory not updated after acc_update_login';
  end if;

  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_n1_a::text, true);
  v_res := public.self_force_username('n1_a_a11_self');
  reset role;
  if coalesce((v_res ->> 'ok')::boolean, false) is not true then
    raise exception 'A11_FAIL T9: self_force_username failed: %', v_res;
  end if;
  raise notice 'PASS [T9] R-06 functional flows (login_email, acc_update_login, self_force_username) passed';

  raise notice 'ALL A-11 CASES PASSED';
end $test$;

rollback;
