-- ============================================================================
-- Test Suite: tests/test_884_pw_policy.sql (Round .884 · F-5 S1–S13)
-- Runs on real PostgreSQL 16 after all migrations + part1_pw_policy_2569-12.sql
-- ============================================================================
begin;

do $test$
declare
  v_org       uuid := '00000000-0000-0000-0000-000000008840';
  v_admin     uuid := '00000000-0000-0000-0000-000000008840';
  v_nurse     uuid := '00000000-0000-0000-0000-000000008841';
  v_nurse2    uuid := '00000000-0000-0000-0000-000000008842';
  v_inactive  uuid := '00000000-0000-0000-0000-000000008843';
  v_external  uuid := '00000000-0000-0000-0000-000000008844';
  v_must      boolean;
  v_adm_set   boolean;
  v_self_ed   boolean;
  v_chg_at    timestamptz;
  v_pw        text;
  v_res       jsonb;
  v_err       text;
  v_ok        boolean;
  v_has_priv  boolean;
begin
  -- Seed auth.users (service_role / postgres context: auth.uid() is null)
  insert into auth.users (id, email, encrypted_password, last_sign_in_at) values
    (v_admin,    'adm884@ward.local',  'hash_adm_0', now()),
    (v_nurse,    'nur884@ward.local',  'hash_nur_0', now()),
    (v_nurse2,   'nur2884@ward.local', 'hash_n2_0',  now()),
    (v_inactive, 'inact884@ward.local','hash_in_0',  now()),
    (v_external, 'ext884@ward.local',  'hash_ex_0',  now());

  insert into public.app_users (id, org_owner_id, username, role, active, self_edited, pw_must_change, pw_admin_set, pw_changed_at) values
    (v_admin,    v_org, 'adm884',   'admin', true,  false, true,  false, null),
    (v_nurse,    v_org, 'nur884',   'nurse', true,  false, false, false, null),
    (v_nurse2,   v_org, 'nur2884',  'nurse', true,  false, false, false, null),
    (v_inactive, v_org, 'inact884', 'nurse', false, false, false, false, null);

  insert into public.username_directory (username_lower, email, org_owner_id) values
    ('adm884',   'adm884@ward.local',   v_org),
    ('nur884',   'nur884@ward.local',   v_org),
    ('nur2884',  'nur2884@ward.local',  v_org),
    ('inact884', 'inact884@ward.local', v_org);

  -- ── S1: Migration idempotency ──────────────────────────────────────────────
  update public.app_users
     set pw_must_change = true
   where role <> 'admin' and coalesce(active, true) and pw_changed_at is null and pw_must_change is distinct from true;
  update public.app_users
     set pw_must_change = false
   where role = 'admin' and pw_must_change is distinct from false;

  select pw_must_change into v_must from public.app_users where id = v_nurse;
  if v_must is not true then raise exception 'S1 FAIL: active non-admin must have pw_must_change=true'; end if;
  select pw_must_change into v_must from public.app_users where id = v_admin;
  if v_must is not false then raise exception 'S1 FAIL: admin must have pw_must_change=false'; end if;
  select pw_must_change into v_must from public.app_users where id = v_inactive;
  if v_must is not false then raise exception 'S1 FAIL: inactive user must stay pw_must_change=false'; end if;
  raise notice 'PASS S1: migration sets non-admin active=true, admin=false, inactive=false';

  -- ── S2: nurse (pw_must_change=true) changes encrypted_password ─────────────
  update auth.users set encrypted_password = 'hash_nur_1' where id = v_nurse;
  select pw_must_change, self_edited, pw_changed_at
    into v_must, v_self_ed, v_chg_at
    from public.app_users where id = v_nurse;
  if v_must is not false or v_self_ed is not true or v_chg_at is null then
    raise exception 'S2 FAIL: expected pw_must_change=false, self_edited=true, pw_changed_at not null';
  end if;
  -- Re-running migration must NOT flip v_nurse back to true (pw_changed_at is not null)
  update public.app_users
     set pw_must_change = true
   where role <> 'admin' and coalesce(active, true) and pw_changed_at is null and pw_must_change is distinct from true;
  select pw_must_change into v_must from public.app_users where id = v_nurse;
  if v_must is not false then raise exception 'S1/S2 FAIL: re-running migration flipped already-changed user'; end if;
  raise notice 'PASS S2: nurse first self-change succeeds, clears pw_must_change, sets self_edited=true and pw_changed_at';

  -- ── S3: same nurse tries changing password again → pw_change_locked ────────
  v_ok := false;
  begin
    update auth.users set encrypted_password = 'hash_nur_2' where id = v_nurse;
  exception when others then
    v_err := sqlerrm;
    if v_err like '%pw_change_locked%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S3 FAIL: expected pw_change_locked, got %', coalesce(v_err, 'NO_ERROR'); end if;
  select encrypted_password into v_pw from auth.users where id = v_nurse;
  if v_pw <> 'hash_nur_1' then raise exception 'S3 FAIL: password should not have changed'; end if;
  raise notice 'PASS S3: second self-change blocked with pw_change_locked and password unchanged';

  -- ── S4: Simulate Edge reset (pw_admin_set=true, pw_must_change=true) ───────
  update public.app_users set pw_admin_set = true, pw_must_change = true where id = v_nurse;
  update auth.users set encrypted_password = 'hash_nur_reset' where id = v_nurse;
  select pw_admin_set, pw_must_change into v_adm_set, v_must from public.app_users where id = v_nurse;
  if v_adm_set is not false or v_must is not true then
    raise exception 'S4 FAIL: expected pw_admin_set=false and pw_must_change=true after Edge reset';
  end if;
  raise notice 'PASS S4: Edge reset clears pw_admin_set and keeps pw_must_change=true';

  -- ── S5: After S4, user changes once (OK) and second time (locked) ──────────
  update auth.users set encrypted_password = 'hash_nur_after_reset' where id = v_nurse;
  select pw_must_change into v_must from public.app_users where id = v_nurse;
  if v_must is not false then raise exception 'S5 FAIL: pw_must_change must be false after user change'; end if;

  v_ok := false;
  begin
    update auth.users set encrypted_password = 'hash_nur_after_reset_2' where id = v_nurse;
  exception when others then
    if sqlerrm like '%pw_change_locked%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S5 FAIL: second change after reset must raise pw_change_locked'; end if;
  raise notice 'PASS S5: post-reset user change succeeds once then locks again';

  -- ── S6: admin changes own password 3 times → succeeds every time ───────────
  update auth.users set encrypted_password = 'hash_adm_1' where id = v_admin;
  update auth.users set encrypted_password = 'hash_adm_2' where id = v_admin;
  update auth.users set encrypted_password = 'hash_adm_3' where id = v_admin;
  select pw_changed_at, pw_must_change into v_chg_at, v_must from public.app_users where id = v_admin;
  if v_chg_at is null or v_must is not false then raise exception 'S6 FAIL: admin password change check failed'; end if;
  raise notice 'PASS S6: admin changed password 3 times cleanly';

  -- ── S7: authenticated user updating own pw policy columns → forbidden ──────
  perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse::text, 'role', 'authenticated')::text, true);

  for v_err in select unnest(array['pw_must_change', 'pw_admin_set', 'self_edited', 'pw_changed_at']) loop
    v_ok := false;
    begin
      if v_err = 'pw_must_change' then
        update public.app_users set pw_must_change = true where id = v_nurse;
      elsif v_err = 'pw_admin_set' then
        update public.app_users set pw_admin_set = true where id = v_nurse;
      elsif v_err = 'self_edited' then
        update public.app_users set self_edited = false where id = v_nurse;
      elsif v_err = 'pw_changed_at' then
        update public.app_users set pw_changed_at = null where id = v_nurse;
      end if;
    exception when others then
      if sqlerrm like '%Forbidden: password policy columns%' then v_ok := true; end if;
    end;
    if not v_ok then raise exception 'S7 FAIL: self update of % was not blocked', v_err; end if;
  end loop;
  raise notice 'PASS S7: authenticated user blocked from editing all 4 own password policy columns';

  -- ── S8: authenticated admin updating nurse pw policy columns → forbidden ───
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin::text, 'role', 'authenticated')::text, true);

  for v_err in select unnest(array['pw_must_change', 'pw_admin_set', 'self_edited', 'pw_changed_at']) loop
    v_ok := false;
    begin
      if v_err = 'pw_must_change' then
        update public.app_users set pw_must_change = true where id = v_nurse;
      elsif v_err = 'pw_admin_set' then
        update public.app_users set pw_admin_set = true where id = v_nurse;
      elsif v_err = 'self_edited' then
        update public.app_users set self_edited = false where id = v_nurse;
      elsif v_err = 'pw_changed_at' then
        update public.app_users set pw_changed_at = null where id = v_nurse;
      end if;
    exception when others then
      if sqlerrm like '%Forbidden: password policy columns%' then v_ok := true; end if;
    end;
    if not v_ok then raise exception 'S8 FAIL: admin table update of % on nurse was not blocked', v_err; end if;
  end loop;
  raise notice 'PASS S8: authenticated admin blocked from editing nurse password policy columns via table';

  -- Reset JWT to null for auth.users system updates
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);

  -- ── S9: Updating auth.users.last_sign_in_at on locked nurse → succeeds ─────
  update auth.users set last_sign_in_at = now() + interval '1 minute' where id = v_nurse;
  raise notice 'PASS S9: auth.users.last_sign_in_at update on locked nurse unaffected by trigger';

  -- ── S10: auth.users without app_users row changes password → succeeds ──────
  update auth.users set encrypted_password = 'hash_ex_1' where id = v_external;
  raise notice 'PASS S10: auth.users without app_users row allowed to change password';

  -- ── S11: self_force_username tests ─────────────────────────────────────────
  -- 11a) nurse2 has pw_must_change=true -> valid rename succeeds (without touching pw_must_change/self_edited)
  perform set_config('request.jwt.claim.sub', v_nurse2::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse2::text, 'role', 'authenticated')::text, true);

  v_res := public.self_force_username('nur2_new');
  if (v_res->>'ok')::boolean is not true or v_res->>'username' <> 'nur2_new' then
    raise exception 'S11a FAIL: unexpected result %', v_res;
  end if;
  select pw_must_change, self_edited into v_must, v_self_ed from public.app_users where id = v_nurse2;
  if v_must is not true or v_self_ed is not false then
    raise exception 'S11a FAIL: self_force_username must NOT alter pw_must_change or self_edited';
  end if;

  -- 11b) duplicate username -> username_taken
  v_ok := false;
  begin
    perform public.self_force_username('nur884');
  exception when others then
    if sqlerrm like '%username_taken%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S11b FAIL: expected username_taken'; end if;

  -- 11c) bad format -> bad_username
  v_ok := false;
  begin
    perform public.self_force_username('ab..cd');
  exception when others then
    if sqlerrm like '%bad_username%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S11c FAIL: expected bad_username'; end if;

  -- 11d) nurse without pw_must_change (v_nurse) -> not_allowed
  perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse::text, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin
    perform public.self_force_username('nur_try2');
  exception when others then
    if sqlerrm like '%not_allowed%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S11d FAIL: expected not_allowed when pw_must_change=false'; end if;

  -- 11e) admin -> not_allowed
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin::text, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin
    perform public.self_force_username('adm_try2');
  exception when others then
    if sqlerrm like '%not_allowed%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S11e FAIL: expected not_allowed for admin'; end if;
  raise notice 'PASS S11: self_force_username enforces pw_must_change, non-admin, R6 format, R7 uniqueness';

  -- ── S12: self_edit_profile (non-admin) → already_edited always ─────────────
  perform set_config('request.jwt.claim.sub', v_nurse2::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse2::text, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin
    perform public.self_edit_profile('nur2_legacy');
  exception when others then
    if sqlerrm like '%already_edited%' then v_ok := true; end if;
  end;
  if not v_ok then raise exception 'S12 FAIL: expected already_edited from self_edit_profile'; end if;
  raise notice 'PASS S12: self_edit_profile always raises already_edited for non-admin';

  -- ── S13: anon has NO execute privilege on self_force_username / sec_pw_change_guard ─
  select has_function_privilege('anon', 'public.self_force_username(text)', 'EXECUTE') into v_has_priv;
  if v_has_priv then raise exception 'S13 FAIL: anon must NOT have EXECUTE on self_force_username'; end if;
  select has_function_privilege('anon', 'public.sec_pw_change_guard()', 'EXECUTE') into v_has_priv;
  if v_has_priv then raise exception 'S13 FAIL: anon must NOT have EXECUTE on sec_pw_change_guard'; end if;
  select has_function_privilege('authenticated', 'public.sec_pw_change_guard()', 'EXECUTE') into v_has_priv;
  if v_has_priv then raise exception 'S13 FAIL: authenticated must NOT have EXECUTE on sec_pw_change_guard'; end if;
  raise notice 'PASS S13: anon/authenticated execute privileges properly revoked';

  raise notice 'ALL 13 ROUND .884 PW POLICY SQL TESTS PASSED';
end
$test$;

rollback;
