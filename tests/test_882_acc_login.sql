-- ============================================================================
-- Phase 2 · Round .882 SQL Test Suite (L1–L11)
-- Tests public.acc_update_login(uuid, text, text) & F-3 admin username sync
-- Runs inside BEGIN ... ROLLBACK so the database stays clean
-- ============================================================================
\set ON_ERROR_STOP on

begin;

do $t882$
declare
  v_org1     uuid := '88200000-0000-4000-8000-000000000001';
  v_adm2     uuid := '88200000-0000-4000-8000-000000000002';
  v_head1    uuid := '88200000-0000-4000-8000-000000000003';
  v_deputy1  uuid := '88200000-0000-4000-8000-000000000004';
  v_nurse1   uuid := '88200000-0000-4000-8000-000000000005';
  v_org2     uuid := '88200000-0000-4000-8000-000000000011';
  v_nurse2   uuid := '88200000-0000-4000-8000-000000000012';
  v_res      jsonb;
  v_cnt      integer;
  v_u        text;
  v_r        text;
  v_em       text;
  v_err      text;
  v_bad      text;
begin
  -- Seed auth.users (superuser/postgres context)
  insert into auth.users (id, email) values
    (v_org1,    'adm1@ward1.local'),
    (v_adm2,    'adm2@ward1.local'),
    (v_head1,   'head1@ward1.local'),
    (v_deputy1, 'dep1@ward1.local'),
    (v_nurse1,  'nurse1@ward1.local'),
    (v_org2,    'adm_o2@ward2.local'),
    (v_nurse2,  'nurse_o2@ward2.local')
  on conflict (id) do nothing;

  -- Seed nurse_schedule_data so org_exists() is true
  insert into public.nurse_schedule_data (user_id, data) values
    (v_org1, '{}'::jsonb),
    (v_org2, '{}'::jsonb)
  on conflict (user_id) do nothing;

  -- Seed app_users
  insert into public.app_users (id, org_owner_id, username, role, display_name, active) values
    (v_org1,    v_org1, 'adm1_old',    'admin',  'Admin 1',  true),
    (v_adm2,    v_org1, 'adm2_old',    'admin',  'Admin 2',  true),
    (v_head1,   v_org1, 'head1_old',   'head',   'Head 1',   true),
    (v_deputy1, v_org1, 'dep1_old',    'deputy', 'Deputy 1', true),
    (v_nurse1,  v_org1, 'nurse1_old',  'nurse',  'Nurse 1',  true),
    (v_org2,    v_org2, 'admo2_old',   'admin',  'Admin O2', true),
    (v_nurse2,  v_org2, 'nurseo2_old', 'nurse',  'Nurse O2', true);

  -- Seed username_directory
  insert into public.username_directory (username_lower, email, org_owner_id) values
    ('adm1_old',    'adm1@ward1.local',    v_org1),
    ('adm2_old',    'adm2@ward1.local',    v_org1),
    ('head1_old',   'head1@ward1.local',   v_org1),
    ('dep1_old',    'dep1@ward1.local',    v_org1),
    ('nurse1_old',  'nurse1@ward1.local',  v_org1),
    ('admo2_old',   'adm_o2@ward2.local',  v_org2),
    ('nurseo2_old', 'nurse_o2@ward2.local',v_org2);

  -- ── L1: admin เปลี่ยนชื่อตัวเอง ────────────────────────────────────────────
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_org1::text, 'role', 'authenticated')::text, true);

  v_res := public.acc_update_login(v_org1, 'Adm1_New', null);
  if coalesce((v_res ->> 'ok')::boolean, false) is not true then
    raise exception 'L1 FAIL: expected ok=true, got %', v_res;
  end if;

  select count(*) into v_cnt from public.username_directory where email = 'adm1@ward1.local';
  if v_cnt <> 1 then
    raise exception 'L1 FAIL: expected 1 directory row for adm1, got %', v_cnt;
  end if;
  select username into v_u from public.app_users where id = v_org1;
  if v_u <> 'Adm1_New' then
    raise exception 'L1 FAIL: app_users.username expected Adm1_New, got %', v_u;
  end if;
  v_em := public.login_email('adm1_old');
  if v_em = 'adm1@ward1.local' then
    raise exception 'L1 FAIL: login_email(adm1_old) must not resolve to adm1@ward1.local';
  end if;
  v_em := public.login_email('adm1_new');
  if v_em <> 'adm1@ward1.local' then
    raise exception 'L1 FAIL: login_email(adm1_new) expected adm1@ward1.local, got %', v_em;
  end if;
  raise notice 'PASS [L1] admin renamed self atomically; login_email(adm1_old) <> adm1@ward1.local';

  -- ── L2: admin เปลี่ยนชื่อ + role ของ nurse ─────────────────────────────────
  v_res := public.acc_update_login(v_nurse1, 'Nurse1_New', 'head');
  if coalesce((v_res ->> 'ok')::boolean, false) is not true then
    raise exception 'L2 FAIL: expected ok=true, got %', v_res;
  end if;
  select username, role into v_u, v_r from public.app_users where id = v_nurse1;
  if v_u <> 'Nurse1_New' or v_r <> 'head' then
    raise exception 'L2 FAIL: expected Nurse1_New/head, got %/%', v_u, v_r;
  end if;
  select count(*) into v_cnt from public.username_directory where email = 'nurse1@ward1.local' and username_lower = 'nurse1_new';
  if v_cnt <> 1 then
    raise exception 'L2 FAIL: directory not updated for nurse1';
  end if;
  raise notice 'PASS [L2] admin updated nurse username + role';

  -- ── L3: admin เปลี่ยน role ตัวเอง / ตั้ง role = admin → bad_role ──────────
  v_err := null;
  begin
    perform public.acc_update_login(v_org1, 'Adm1_New', 'nurse');
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'bad_role' then
    raise exception 'L3a FAIL: admin self role change expected bad_role, got %', coalesce(v_err, 'NO_ERROR');
  end if;

  v_err := null;
  begin
    perform public.acc_update_login(v_nurse1, 'Nurse1_New', 'admin');
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'bad_role' then
    raise exception 'L3b FAIL: promote nurse to admin expected bad_role, got %', coalesce(v_err, 'NO_ERROR');
  end if;
  raise notice 'PASS [L3] admin self role change & promote to admin rejected with bad_role';

  -- ── L4: head / deputy / nurse เรียก → not_allowed ─────────────────────────
  foreach v_u in array array[v_head1::text, v_deputy1::text, v_nurse1::text] loop
    perform set_config('request.jwt.claims', json_build_object('sub', v_u, 'role', 'authenticated')::text, true);
    v_err := null;
    begin
      perform public.acc_update_login(v_nurse1, 'TryRename', 'nurse');
    exception when others then v_err := sqlerrm;
    end;
    if v_err is distinct from 'not_allowed' then
      raise exception 'L4 FAIL: caller % expected not_allowed, got %', v_u, coalesce(v_err, 'NO_ERROR');
    end if;
  end loop;
  raise notice 'PASS [L4] head / deputy / nurse calls rejected with not_allowed';

  -- ── L5: admin แก้บัญชี org อื่น → not_allowed ─────────────────────────────
  perform set_config('request.jwt.claims', json_build_object('sub', v_org1::text, 'role', 'authenticated')::text, true);
  v_err := null;
  begin
    perform public.acc_update_login(v_nurse2, 'CrossOrgName', 'nurse');
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'not_allowed' then
    raise exception 'L5 FAIL: cross-org expected not_allowed, got %', coalesce(v_err, 'NO_ERROR');
  end if;
  raise notice 'PASS [L5] cross-org update rejected with not_allowed';

  -- ── L6: admin แก้ admin คนอื่น / เจ้าของ org → not_allowed ────────────────
  v_err := null;
  begin
    perform public.acc_update_login(v_adm2, 'Adm2_Hack', null);
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'not_allowed' then
    raise exception 'L6a FAIL: admin editing other admin expected not_allowed, got %', coalesce(v_err, 'NO_ERROR');
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_adm2::text, 'role', 'authenticated')::text, true);
  v_err := null;
  begin
    perform public.acc_update_login(v_org1, 'Owner_Hack', null);
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'not_allowed' then
    raise exception 'L6b FAIL: admin editing org owner expected not_allowed, got %', coalesce(v_err, 'NO_ERROR');
  end if;
  raise notice 'PASS [L6] admin editing other admin / org owner rejected with not_allowed';

  -- ── L7: ชื่อซ้ำกับบัญชีอื่น (org เดียวกัน + org อื่น) → username_taken ──────
  perform set_config('request.jwt.claims', json_build_object('sub', v_org1::text, 'role', 'authenticated')::text, true);
  v_err := null;
  begin
    perform public.acc_update_login(v_nurse1, 'head1_old', 'nurse');
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'username_taken' then
    raise exception 'L7a FAIL: same-org collision expected username_taken, got %', coalesce(v_err, 'NO_ERROR');
  end if;

  v_err := null;
  begin
    perform public.acc_update_login(v_nurse1, 'nurseo2_old', 'nurse');
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'username_taken' then
    raise exception 'L7b FAIL: cross-org collision expected username_taken, got %', coalesce(v_err, 'NO_ERROR');
  end if;
  select username into v_u from public.app_users where id = v_nurse1;
  if v_u <> 'Nurse1_New' then
    raise exception 'L7 FAIL: nurse1 username mutated on collision: %', v_u;
  end if;
  raise notice 'PASS [L7] same-org & cross-org username collision rejected with username_taken';

  -- ── L8: ชื่อผิดรูปแบบ (ab, a b, @x, 31 ตัว) → bad_username ────────────────
  foreach v_bad in array array['ab', 'a b', '@x', repeat('a', 31), 'bad..name', 'badname.'] loop
    v_err := null;
    begin
      perform public.acc_update_login(v_nurse1, v_bad, null);
    exception when others then v_err := sqlerrm;
    end;
    if v_err is distinct from 'bad_username' then
      raise exception 'L8 FAIL: input "%" expected bad_username, got %', v_bad, coalesce(v_err, 'NO_ERROR');
    end if;
  end loop;
  raise notice 'PASS [L8] invalid usernames rejected with bad_username';

  -- ── L9: จำลองล้มกลางทาง (trigger raise ตอน update app_users) → rollback ทั้งหมด
  execute 'reset role';
  execute $trg$
    create or replace function public._test_882_boom() returns trigger language plpgsql as $f$
    begin
      if new.username = 'Boom_Trigger' then
        raise exception 'simulated_mid_tx_failure';
      end if;
      return new;
    end $f$;
    drop trigger if exists trg_test_882_boom on public.app_users;
    create trigger trg_test_882_boom before update on public.app_users
      for each row execute function public._test_882_boom();
  $trg$;

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_org1::text, 'role', 'authenticated')::text, true);
  v_err := null;
  begin
    perform public.acc_update_login(v_nurse1, 'Boom_Trigger', 'nurse');
  exception when others then v_err := sqlerrm;
  end;
  if v_err is distinct from 'simulated_mid_tx_failure' then
    raise exception 'L9 FAIL: expected simulated_mid_tx_failure, got %', coalesce(v_err, 'NO_ERROR');
  end if;
  select count(*) into v_cnt from public.username_directory where username_lower = 'nurse1_new' and email = 'nurse1@ward1.local';
  if v_cnt <> 1 then
    raise exception 'L9 FAIL: username_directory did not roll back to nurse1_new!';
  end if;
  select count(*) into v_cnt from public.username_directory where username_lower = 'boom_trigger';
  if v_cnt <> 0 then
    raise exception 'L9 FAIL: boom_trigger leaked into username_directory!';
  end if;

  execute 'reset role';
  execute 'drop trigger if exists trg_test_882_boom on public.app_users; drop function if exists public._test_882_boom();';
  raise notice 'PASS [L9] mid-transaction failure rolled back username_directory & app_users atomically';

  -- ── L10: anon เรียก → ไม่มีสิทธิ์ execute ──────────────────────────────────
  if has_function_privilege('anon', 'public.acc_update_login(uuid, text, text)', 'EXECUTE') then
    raise exception 'L10 FAIL: anon has EXECUTE privilege on acc_update_login';
  end if;
  execute 'set local role anon';
  v_err := null;
  begin
    perform public.acc_update_login(v_nurse1, 'Anon_Try', null);
  exception when insufficient_privilege then v_err := 'insufficient_privilege';
  end;
  if v_err is distinct from 'insufficient_privilege' then
    raise exception 'L10 FAIL: expected insufficient_privilege for anon, got %', coalesce(v_err, 'NO_ERROR');
  end if;
  execute 'reset role';
  raise notice 'PASS [L10] anon denied EXECUTE on acc_update_login';

  -- ── L11: F-3 ข้อมูล admin ไม่ตรง → รัน logic sync → ตรง · รันซ้ำ → ไม่เปลี่ยน ──
  update public.app_users set username = 'Admin_Mismatch' where id = v_org1;
  -- Run F-3 sync logic #1
  update public.app_users u
     set username = sub.dir_user
    from (
      select u2.id, min(ud.username_lower) as dir_user
        from public.app_users u2
        join auth.users au on au.id = u2.id
        join public.username_directory ud on lower(btrim(coalesce(ud.email, ''))) = lower(btrim(coalesce(au.email, '')))
       where u2.role = 'admin'
       group by u2.id
      having count(*) = 1
    ) sub
   where u.id = sub.id
     and u.username is distinct from sub.dir_user;

  select username into v_u from public.app_users where id = v_org1;
  if v_u <> 'adm1_new' then
    raise exception 'L11 FAIL: F-3 sync expected adm1_new, got %', v_u;
  end if;
  -- Verify username_directory untouched
  select count(*) into v_cnt from public.username_directory where username_lower = 'adm1_new' and email = 'adm1@ward1.local';
  if v_cnt <> 1 then
    raise exception 'L11 FAIL: F-3 modified username_directory unexpectedly';
  end if;
  -- Run F-3 sync logic #2 (idempotent: 0 rows updated)
  update public.app_users u
     set username = sub.dir_user
    from (
      select u2.id, min(ud.username_lower) as dir_user
        from public.app_users u2
        join auth.users au on au.id = u2.id
        join public.username_directory ud on lower(btrim(coalesce(ud.email, ''))) = lower(btrim(coalesce(au.email, '')))
       where u2.role = 'admin'
       group by u2.id
      having count(*) = 1
    ) sub
   where u.id = sub.id
     and u.username is distinct from sub.dir_user;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then
    raise exception 'L11 FAIL: F-3 re-run expected 0 rows updated, got %', v_cnt;
  end if;
  raise notice 'PASS [L11] F-3 admin username synced & idempotent on re-run';

  raise notice 'ALL 11 ROUND .882 ACC_UPDATE_LOGIN SQL TESTS PASSED';
end
$t882$;

rollback;
