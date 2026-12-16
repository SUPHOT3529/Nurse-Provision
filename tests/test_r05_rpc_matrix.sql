-- ============================================================================
-- Test Suite: tests/test_r05_rpc_matrix.sql (Phase 2 · WO-1: R-05 52-RPC Matrix)
-- Runs on PostgreSQL 16 after all migrations including part1_a11_active_role_2569-12.sql
-- ============================================================================
begin;

do $test$
declare
  v_org_a   uuid := '00000000-0000-0000-0000-0000000c0501'; -- admin (owner org A)
  v_head    uuid := '00000000-0000-0000-0000-0000000c0502'; -- head org A
  v_deputy  uuid := '00000000-0000-0000-0000-0000000c0503'; -- deputy org A
  v_nurse   uuid := '00000000-0000-0000-0000-0000000c0504'; -- nurse org A (owner of case & swap req)
  v_nurse2  uuid := '00000000-0000-0000-0000-0000000c0505'; -- nurse2 org A (swap rcv, not case owner)
  v_inact   uuid := '00000000-0000-0000-0000-0000000c0506'; -- inactive nurse org A
  v_n_pw    uuid := '00000000-0000-0000-0000-0000000c0507'; -- nurse org A with pw_must_change = true
  v_other   uuid := '00000000-0000-0000-0000-0000000c0510'; -- admin org B (otherorg)

  v_case_id uuid;
  v_case    public.pi_records;
  v_swap_id bigint;
  v_role    text;
  v_uid     uuid;
  v_err     text;
  v_bool    boolean;
  v_txt     text;
  v_cnt     bigint;
  v_cnt_a   bigint;
  v_cnt_b   bigint;
  v_arr_a   text[];
  v_arr_b   text[];
  v_swap_app_id bigint;
  v_tested  text[] := array[]::text[];
  v_actual  text[];
  v_missing text[];
  v_extra   text[];

  -- Helper: check if error message is a permission-gate DENY
  v_is_deny boolean;
begin
  -- Seed fixtures (all emails use @smnc-nurse-schedule-mpuvzkn.app per A-08)
  insert into auth.users (id, email, encrypted_password, last_sign_in_at) values
    (v_org_a,  'adm_r05@smnc-nurse-schedule-mpuvzkn.app',   'h0', now()),
    (v_head,   'head_r05@smnc-nurse-schedule-mpuvzkn.app',  'h1', now()),
    (v_deputy, 'dep_r05@smnc-nurse-schedule-mpuvzkn.app',   'h2', now()),
    (v_nurse,  'n1_r05@smnc-nurse-schedule-mpuvzkn.app',    'h3', now()),
    (v_nurse2, 'n2_r05@smnc-nurse-schedule-mpuvzkn.app',    'h4', now()),
    (v_inact,  'inact_r05@smnc-nurse-schedule-mpuvzkn.app', 'h5', now()),
    (v_n_pw,   'npw_r05@smnc-nurse-schedule-mpuvzkn.app',   'h6', now()),
    (v_other,  'oth_r05@smnc-nurse-schedule-mpuvzkn.app',   'h7', now())
  on conflict (id) do nothing;

  insert into public.nurse_schedule_data (user_id, data) values
    (v_org_a, '{"nurses":[{"id":"NR05_1","name":"N1"},{"id":"NR05_2","name":"N2"}]}'::jsonb),
    (v_other, '{"nurses":[{"id":"NO05_1","name":"O1"}]}'::jsonb)
  on conflict (user_id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active, pw_must_change) values
    (v_org_a,  v_org_a, 'adm_r05',   'admin',  'NR05_0', 'Admin R05',   true,  false),
    (v_head,   v_org_a, 'head_r05',  'head',   'NR05_H', 'Head R05',    true,  false),
    (v_deputy, v_org_a, 'dep_r05',   'deputy', 'NR05_D', 'Deputy R05',  true,  false),
    (v_nurse,  v_org_a, 'n1_r05',    'nurse',  'NR05_1', 'Nurse1 R05',  true,  false),
    (v_nurse2, v_org_a, 'n2_r05',    'nurse',  'NR05_2', 'Nurse2 R05',  true,  false),
    (v_inact,  v_org_a, 'inact_r05', 'nurse',  'NR05_I', 'Inact R05',   false, false),
    (v_n_pw,   v_org_a, 'npw_r05',   'nurse',  'NR05_P', 'NursePW R05', true,  true),
    (v_other,  v_other, 'oth_r05',   'admin',  'NO05_1', 'Other R05',   true,  false)
  on conflict (id) do nothing;

  insert into public.username_directory (username_lower, email, org_owner_id) values
    ('adm_r05',   'adm_r05@smnc-nurse-schedule-mpuvzkn.app',   v_org_a),
    ('head_r05',  'head_r05@smnc-nurse-schedule-mpuvzkn.app',  v_org_a),
    ('dep_r05',   'dep_r05@smnc-nurse-schedule-mpuvzkn.app',   v_org_a),
    ('n1_r05',    'n1_r05@smnc-nurse-schedule-mpuvzkn.app',    v_org_a),
    ('n2_r05',    'n2_r05@smnc-nurse-schedule-mpuvzkn.app',    v_org_a),
    ('inact_r05', 'inact_r05@smnc-nurse-schedule-mpuvzkn.app', v_org_a),
    ('npw_r05',   'npw_r05@smnc-nurse-schedule-mpuvzkn.app',   v_org_a),
    ('oth_r05',   'oth_r05@smnc-nurse-schedule-mpuvzkn.app',   v_other)
  on conflict (username_lower) do nothing;

  insert into public.pi_records (org_owner_id, nurse_id, an, hn, pt_name, admit_date, diseases, hapi)
  values (v_org_a::text, 'NR05_1', 'ANR05-1', 'HNR05-1', 'PT R05', current_date, '["pi"]'::jsonb, '{}'::jsonb)
  returning id into v_case_id;
  select * into v_case from public.pi_records where id = v_case_id;

  insert into public.shift_swaps (org_owner_id, kind, status, req_nid, req_date, rcv_nid, rcv_date)
  values (v_org_a::text, 'swap', 'wait_rcv', 'NR05_1', current_date, 'NR05_2', current_date)
  returning id into v_swap_id;

  insert into public.nurse_photos (org_owner_id, nurse_id, photo)
  values (v_org_a, '__logo_hosp', 'tpl:a1')
  on conflict (org_owner_id, nurse_id) do nothing;

  delete from public.rl_hits;

  -- ==========================================================================
  -- G1: Admin-only (acc_update_login, bk_pw_get, bk_pw_set, self_edit_profile)
  -- ==========================================================================
  -- 1. acc_update_login
  v_tested := array_append(v_tested, 'acc_update_login');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  perform public.acc_update_login(v_nurse, 'n1_r05', null);
  reset role; raise notice 'R05 acc_update_login admin ALLOW ok';

  for v_role, v_uid in values ('head', v_head), ('deputy', v_deputy), ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.acc_update_login(v_nurse, 'n1_r05_x', null);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL acc_update_login % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 acc_update_login % DENY ok', v_role;
  end loop;

  -- 2. bk_pw_get
  v_tested := array_append(v_tested, 'bk_pw_get');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  perform public.bk_pw_get();
  reset role; raise notice 'R05 bk_pw_get admin ALLOW ok';

  for v_role, v_uid in values ('head', v_head), ('deputy', v_deputy), ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.bk_pw_get();
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL bk_pw_get % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 bk_pw_get % DENY ok', v_role;
  end loop;

  -- 3. bk_pw_set
  v_tested := array_append(v_tested, 'bk_pw_set');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  perform public.bk_pw_set('R05VaultPw#1');
  reset role; raise notice 'R05 bk_pw_set admin ALLOW ok';

  for v_role, v_uid in values ('head', v_head), ('deputy', v_deputy), ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.bk_pw_set('R05VaultPw#2');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL bk_pw_set % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 bk_pw_set % DENY ok', v_role;
  end loop;

  -- 4. self_edit_profile
  v_tested := array_append(v_tested, 'self_edit_profile');
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_org_a::text, true);
    perform public.self_edit_profile('adm_r05');
    reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  if v_err is not null and position('already_edited' in v_err) = 0 then
    raise exception 'R05_FAIL self_edit_profile admin (expected ALLOW got %)', v_err;
  end if;
  raise notice 'R05 self_edit_profile admin ALLOW ok';

  for v_role, v_uid in values ('head', v_head), ('deputy', v_deputy), ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.self_edit_profile('try_r05');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('already_edited' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL self_edit_profile % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 self_edit_profile % DENY ok', v_role;
  end loop;

  -- ==========================================================================
  -- G2: Managers (admin, head, deputy) — 17 functions
  -- ==========================================================================
  -- Helper loop for G2 functions
  -- 5. admin_purge_data
  v_tested := array_append(v_tested, 'admin_purge_data');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.admin_purge_data('sess', current_date);
    reset role; raise notice 'R05 admin_purge_data % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.admin_purge_data('sess', current_date);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('ไม่มีสิทธิ์ลบข้อมูล' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL admin_purge_data % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 admin_purge_data % DENY ok', v_role;
  end loop;

  -- 6. dept_storage_summary
  v_tested := array_append(v_tested, 'dept_storage_summary');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.dept_storage_summary();
    reset role; raise notice 'R05 dept_storage_summary % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.dept_storage_summary();
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_authenticated' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL dept_storage_summary % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 dept_storage_summary % DENY ok', v_role;
  end loop;

  -- 7. dm_pin_check
  v_tested := array_append(v_tested, 'dm_pin_check');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    v_bool := public.dm_pin_check('000000');
    reset role; raise notice 'R05 dm_pin_check % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null; v_bool := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      v_bool := public.dm_pin_check('000000');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null and v_bool is not false then
      raise exception 'R05_FAIL dm_pin_check % (expected DENY got %)', v_role, v_bool;
    end if;
    raise notice 'R05 dm_pin_check % DENY ok', v_role;
  end loop;

  -- 8. dm_pin_set
  v_tested := array_append(v_tested, 'dm_pin_set');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.dm_pin_set('000000', '123456'); -- bad_pin after role gate
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('bad_pin' in v_err) = 0 then
      raise exception 'R05_FAIL dm_pin_set % (expected ALLOW/bad_pin got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 dm_pin_set % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.dm_pin_set('000000', '246810');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL dm_pin_set % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 dm_pin_set % DENY ok', v_role;
  end loop;

  -- 9. dm_pin_state
  v_tested := array_append(v_tested, 'dm_pin_state');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.dm_pin_state();
    reset role; raise notice 'R05 dm_pin_state % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.dm_pin_state();
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL dm_pin_state % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 dm_pin_state % DENY ok', v_role;
  end loop;

  -- 10. kpi_doc_editor_email_set
  v_tested := array_append(v_tested, 'kpi_doc_editor_email_set');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.kpi_doc_editor_email_set('NR05_1', 'r05_ed@example.local');
    reset role; raise notice 'R05 kpi_doc_editor_email_set % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid), ('otherorg', v_other) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.kpi_doc_editor_email_set('NR05_1', 'hack@example.local');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('forbidden_exec_only' in v_err)=0 and position('nurse_not_in_org' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL kpi_doc_editor_email_set % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 kpi_doc_editor_email_set % DENY ok', v_role;
  end loop;

  -- 11. kpi_doc_owners_set
  v_tested := array_append(v_tested, 'kpi_doc_owners_set');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.kpi_doc_owners_set('dm', array['NR05_1']);
    reset role; raise notice 'R05 kpi_doc_owners_set % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.kpi_doc_owners_set('dm', array['NR05_1']);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('forbidden_exec_only' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL kpi_doc_owners_set % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 kpi_doc_owners_set % DENY ok', v_role;
  end loop;
  select coalesce(array_agg(nurse_id order by nurse_id), array[]::text[]) into v_arr_a
    from public.kpi_doc_owners where org_owner_id = v_org_a::text and perm_key = 'dm';
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_other::text, true);
    perform public.kpi_doc_owners_set('dm', array['NR05_2']); reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  select coalesce(array_agg(nurse_id order by nurse_id), array[]::text[]) into v_arr_b
    from public.kpi_doc_owners where org_owner_id = v_org_a::text and perm_key = 'dm';
  if v_arr_b is distinct from v_arr_a then
    raise exception 'R05_FAIL kpi_doc_owners_set otherorg (expected DENY got org A changed % -> %)', v_arr_a, v_arr_b;
  end if;
  raise notice 'R05 kpi_doc_owners_set otherorg DENY ok';

  -- 12. ot_rates_put
  v_tested := array_append(v_tested, 'ot_rates_put');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.ot_rates_put('{}'::jsonb);
    reset role; raise notice 'R05 ot_rates_put % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.ot_rates_put('{}'::jsonb);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL ot_rates_put % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 ot_rates_put % DENY ok', v_role;
  end loop;

  -- 13. review_day_request
  v_tested := array_append(v_tested, 'review_day_request');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.review_day_request('NR05_1', current_date, true);
    reset role; raise notice 'R05 review_day_request % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.review_day_request('NR05_1', current_date, true);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL review_day_request % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 review_day_request % DENY ok', v_role;
  end loop;
  insert into public.day_requests (org_owner_id, nurse_id, req_date, code, requested_by, pending, pend_code)
  values (v_org_a::text, 'NR05_1', current_date + 10, 'X', v_nurse, true, 'VA')
  on conflict (org_owner_id, nurse_id, req_date) do update set code = 'X', pending = true, pend_code = 'VA';
  select count(*) into v_cnt_a from public.day_requests
   where org_owner_id = v_org_a::text and nurse_id = 'NR05_1' and req_date = current_date + 10 and pending is true and code = 'X';
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_other::text, true);
    perform public.review_day_request('NR05_1', current_date + 10, true); reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  select count(*) into v_cnt_b from public.day_requests
   where org_owner_id = v_org_a::text and nurse_id = 'NR05_1' and req_date = current_date + 10 and pending is true and code = 'X';
  if v_cnt_a <> 1 or v_cnt_b <> v_cnt_a then
    raise exception 'R05_FAIL review_day_request otherorg (expected DENY got org A pending % -> %)', v_cnt_a, v_cnt_b;
  end if;
  raise notice 'R05 review_day_request otherorg DENY ok';

  -- 14. seed_day_defaults
  v_tested := array_append(v_tested, 'seed_day_defaults');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.seed_day_defaults('NR05_1', '[]'::jsonb);
    reset role; raise notice 'R05 seed_day_defaults % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.seed_day_defaults('NR05_1', '[]'::jsonb);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL seed_day_defaults % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 seed_day_defaults % DENY ok', v_role;
  end loop;
  select count(*) into v_cnt_a from public.day_requests
   where org_owner_id = v_org_a::text and nurse_id = 'NR05_1';
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_other::text, true);
    perform public.seed_day_defaults('NR05_1', jsonb_build_array(jsonb_build_object('d', (current_date + 15)::text, 'c', 'X'))); reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  select count(*) into v_cnt_b from public.day_requests
   where org_owner_id = v_org_a::text and nurse_id = 'NR05_1';
  if v_cnt_b <> v_cnt_a then
    raise exception 'R05_FAIL seed_day_defaults otherorg (expected DENY got org A rows % -> %)', v_cnt_a, v_cnt_b;
  end if;
  raise notice 'R05 seed_day_defaults otherorg DENY ok';

  -- 15. swap_head
  v_tested := array_append(v_tested, 'swap_head');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.swap_head(-1, false); -- not_found after role gate
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('not_found' in v_err)=0 then
      raise exception 'R05_FAIL swap_head % (expected ALLOW/not_found got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid), ('otherorg', v_other) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_head(v_swap_id, false);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('not_found' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_head % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head % DENY ok', v_role;
  end loop;

  -- 16. swap_head_assign (Negative #2 tests mutant allowing nurse here!)
  v_tested := array_append(v_tested, 'swap_head_assign');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.swap_head_assign(-1, 'ช');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('not_found' in v_err)=0 then
      raise exception 'R05_FAIL swap_head_assign % (expected ALLOW/not_found got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_assign % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid), ('otherorg', v_other) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_head_assign(v_swap_id, 'ช');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_role = 'otherorg' then
      if v_err is null or position('not_found' in v_err)=0 then
        raise exception 'R05_FAIL swap_head_assign otherorg (expected DENY/not_found got %)', coalesce(v_err,'OK');
      end if;
    else
      if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
        raise exception 'R05_FAIL swap_head_assign % (expected DENY got %)', v_role, coalesce(v_err,'OK');
      end if;
    end if;
    raise notice 'R05 swap_head_assign % DENY ok', v_role;
  end loop;

  -- 17. swap_head_edit
  v_tested := array_append(v_tested, 'swap_head_edit');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.swap_head_edit(-1, '⟦set:x⟧');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('not_found' in v_err)=0 then
      raise exception 'R05_FAIL swap_head_edit % (expected ALLOW/not_found got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_edit % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid), ('otherorg', v_other) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_head_edit(v_swap_id, '⟦set:x⟧');
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('not_found' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_head_edit % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_edit % DENY ok', v_role;
  end loop;

  -- 18. swap_head_log
  v_tested := array_append(v_tested, 'swap_head_log');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.swap_head_log('{}'::jsonb); -- bad_sign after role gate
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('bad_sign' in v_err)=0 then
      raise exception 'R05_FAIL swap_head_log % (expected ALLOW/bad_sign got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_log % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_head_log('{}'::jsonb);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_head_log % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_log % DENY ok', v_role;
  end loop;

  -- 19. swap_head_reopen
  v_tested := array_append(v_tested, 'swap_head_reopen');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.swap_head_reopen(-1, false, null);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('not_found' in v_err)=0 then
      raise exception 'R05_FAIL swap_head_reopen % (expected ALLOW/not_found got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_reopen % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid), ('otherorg', v_other) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_head_reopen(v_swap_id, false, null);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('not_found' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_head_reopen % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_head_reopen % DENY ok', v_role;
  end loop;

  -- 20. swap_mark_applied
  v_tested := array_append(v_tested, 'swap_mark_applied');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.swap_mark_applied(-1);
    reset role; raise notice 'R05 swap_mark_applied % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_mark_applied(v_swap_id);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_allowed' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_mark_applied % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_mark_applied % DENY ok', v_role;
  end loop;
  insert into public.shift_swaps (org_owner_id, kind, status, applied, req_nid, req_date, rcv_nid, rcv_date)
  values (v_org_a::text, 'swap', 'approved', false, 'NR05_1', current_date + 5, 'NR05_2', current_date + 5)
  returning id into v_swap_app_id;
  select count(*) into v_cnt_a from public.shift_swaps
   where id = v_swap_app_id and org_owner_id = v_org_a::text and applied is false;
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_other::text, true);
    perform public.swap_mark_applied(v_swap_app_id); reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  select count(*) into v_cnt_b from public.shift_swaps
   where id = v_swap_app_id and org_owner_id = v_org_a::text and applied is false;
  if v_cnt_a <> 1 or v_cnt_b <> v_cnt_a then
    raise exception 'R05_FAIL swap_mark_applied otherorg (expected DENY got org A unapplied % -> %)', v_cnt_a, v_cnt_b;
  end if;
  raise notice 'R05 swap_mark_applied otherorg DENY ok';

  -- 21. is_org_manager
  v_tested := array_append(v_tested, 'is_org_manager');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head), ('deputy', v_deputy) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    v_bool := public.is_org_manager(v_org_a);
    reset role;
    if v_bool is not true then raise exception 'R05_FAIL is_org_manager % (expected ALLOW got %)', v_role, v_bool; end if;
    raise notice 'R05 is_org_manager % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid), ('otherorg', v_other) loop
    v_err := null; v_bool := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      v_bool := public.is_org_manager(v_org_a);
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null and v_bool is not false then
      raise exception 'R05_FAIL is_org_manager % (expected DENY got %)', v_role, v_bool;
    end if;
    raise notice 'R05 is_org_manager % DENY ok', v_role;
  end loop;

  -- ==========================================================================
  -- G3: pres_list (admin, head ALLOW; deputy, nurse, inactive DENY)
  -- ==========================================================================
  v_tested := array_append(v_tested, 'pres_list');
  for v_role, v_uid in values ('admin', v_org_a), ('head', v_head) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.pres_list();
    reset role; raise notice 'R05 pres_list % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('deputy', v_deputy), ('nurse', v_nurse), ('inactive', v_inact) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.pres_list();
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('not_allowed' in v_err)=0 then
      raise exception 'R05_FAIL pres_list % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 pres_list % DENY ok', v_role;
  end loop;

  -- ==========================================================================
  -- G4: is_org_admin (admin ALLOW; head, deputy, nurse, inactive, otherorg DENY)
  -- ==========================================================================
  v_tested := array_append(v_tested, 'is_org_admin');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  if not public.is_org_admin(v_org_a) then reset role; raise exception 'R05_FAIL is_org_admin admin (expected ALLOW got false)'; end if;
  reset role; raise notice 'R05 is_org_admin admin ALLOW ok';
  for v_role, v_uid in values ('head', v_head), ('deputy', v_deputy), ('nurse', v_nurse), ('inactive', v_inact), ('otherorg', v_other) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    v_bool := public.is_org_admin(v_org_a);
    reset role;
    if v_bool is not false then raise exception 'R05_FAIL is_org_admin % (expected DENY got %)', v_role, v_bool; end if;
    raise notice 'R05 is_org_admin % DENY ok', v_role;
  end loop;

  -- ==========================================================================
  -- G5: Active members (14 functions)
  -- ==========================================================================
  -- 24. dr_me
  v_tested := array_append(v_tested, 'dr_me');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  select count(*) into v_cnt from public.dr_me(); reset role;
  if v_cnt < 1 then raise exception 'R05_FAIL dr_me nurse (expected ALLOW got 0)'; end if;
  raise notice 'R05 dr_me nurse ALLOW ok';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_inact::text, true);
  select count(*) into v_cnt from public.dr_me(); reset role;
  if v_cnt <> 0 then raise exception 'R05_FAIL dr_me inactive (expected DENY got %)', v_cnt; end if;
  raise notice 'R05 dr_me inactive DENY ok';
  v_err := null; begin set local role anon; perform * from public.dr_me(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL dr_me anon (expected DENY got OK)'; end if;
  raise notice 'R05 dr_me anon DENY ok';

  -- 25. is_org_member
  v_tested := array_append(v_tested, 'is_org_member');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if not public.is_org_member(v_org_a) then reset role; raise exception 'R05_FAIL is_org_member nurse (expected ALLOW got false)'; end if;
  reset role; raise notice 'R05 is_org_member nurse ALLOW ok';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_inact::text, true);
  if public.is_org_member(v_org_a) then reset role; raise exception 'R05_FAIL is_org_member inactive (expected DENY got true)'; end if;
  reset role; raise notice 'R05 is_org_member inactive DENY ok';
  v_err := null; begin set local role anon; perform public.is_org_member(v_org_a); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL is_org_member anon (expected DENY got OK)'; end if;
  raise notice 'R05 is_org_member anon DENY ok';

  -- 26. my_org_owner_id
  v_tested := array_append(v_tested, 'my_org_owner_id');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if public.my_org_owner_id() is distinct from v_org_a then reset role; raise exception 'R05_FAIL my_org_owner_id nurse (expected ALLOW)'; end if;
  reset role; raise notice 'R05 my_org_owner_id nurse ALLOW ok';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_inact::text, true);
  if public.my_org_owner_id() is not null then reset role; raise exception 'R05_FAIL my_org_owner_id inactive (expected DENY/null)'; end if;
  reset role; raise notice 'R05 my_org_owner_id inactive DENY ok';
  v_err := null; begin set local role anon; perform public.my_org_owner_id(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL my_org_owner_id anon (expected DENY got OK)'; end if;
  raise notice 'R05 my_org_owner_id anon DENY ok';

  -- 27. nsd_get
  v_tested := array_append(v_tested, 'nsd_get');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.nsd_get(true); reset role; raise notice 'R05 nsd_get nurse ALLOW ok';
  for v_role, v_uid in values ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.nsd_get(true); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL nsd_get % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 nsd_get % DENY ok', v_role;
  end loop;

  -- 28. ot_rates_get
  v_tested := array_append(v_tested, 'ot_rates_get');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.ot_rates_get(); reset role; raise notice 'R05 ot_rates_get nurse ALLOW ok';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_inact::text, true);
  if public.ot_rates_get() <> '{}'::jsonb then reset role; raise exception 'R05_FAIL ot_rates_get inactive (expected DENY/{})'; end if;
  reset role; raise notice 'R05 ot_rates_get inactive DENY ok';
  v_err := null; begin set local role anon; perform public.ot_rates_get(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL ot_rates_get anon (expected DENY got OK)'; end if;
  raise notice 'R05 ot_rates_get anon DENY ok';

  -- 29. pi_auto_return
  v_tested := array_append(v_tested, 'pi_auto_return');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.pi_auto_return(); reset role; raise notice 'R05 pi_auto_return nurse ALLOW ok';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_inact::text, true);
  if public.pi_auto_return() <> 0 then reset role; raise exception 'R05_FAIL pi_auto_return inactive (expected DENY/0)'; end if;
  reset role; raise notice 'R05 pi_auto_return inactive DENY ok';
  v_err := null; begin set local role anon; perform public.pi_auto_return(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL pi_auto_return anon (expected DENY got OK)'; end if;
  raise notice 'R05 pi_auto_return anon DENY ok';

  -- 30. pi_ward_summary
  v_tested := array_append(v_tested, 'pi_ward_summary');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.pi_ward_summary(current_date, current_date); reset role; raise notice 'R05 pi_ward_summary nurse ALLOW ok';
  for v_role, v_uid in values ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.pi_ward_summary(current_date, current_date); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('unauthorized' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL pi_ward_summary % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 pi_ward_summary % DENY ok', v_role;
  end loop;

  -- 31. pres_ping
  v_tested := array_append(v_tested, 'pres_ping');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.pres_ping(); reset role;
  select count(*) into v_cnt from public.user_presence where user_id = v_nurse;
  if v_cnt <> 1 then raise exception 'R05_FAIL pres_ping nurse (expected ALLOW/inserted)'; end if;
  raise notice 'R05 pres_ping nurse ALLOW ok';
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_inact::text, true);
  perform public.pres_ping(); reset role;
  select count(*) into v_cnt from public.user_presence where user_id = v_inact;
  if v_cnt <> 0 then raise exception 'R05_FAIL pres_ping inactive (expected DENY/no insert)'; end if;
  raise notice 'R05 pres_ping inactive DENY ok';
  v_err := null; begin set local role anon; perform public.pres_ping(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL pres_ping anon (expected DENY got OK)'; end if;
  raise notice 'R05 pres_ping anon DENY ok';

  -- 32. self_set_info
  v_tested := array_append(v_tested, 'self_set_info');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.self_set_info('{}'::jsonb); reset role; raise notice 'R05 self_set_info nurse ALLOW ok';
  for v_role, v_uid in values ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.self_set_info('{}'::jsonb); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL self_set_info % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 self_set_info % DENY ok', v_role;
  end loop;

  -- 33. sig_save
  v_tested := array_append(v_tested, 'sig_save');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.sig_save('typed:Nurse1'); reset role; raise notice 'R05 sig_save nurse ALLOW ok';
  for v_role, v_uid in values ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.sig_save('typed:Inact'); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL sig_save % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 sig_save % DENY ok', v_role;
  end loop;

  -- 34. submit_day_request
  v_tested := array_append(v_tested, 'submit_day_request');
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
    perform public.submit_day_request(current_date, 'INVALID_CODE'); -- bad_code after dr_me gate
    reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null or position('bad_code' in v_err)=0 then
    raise exception 'R05_FAIL submit_day_request nurse (expected ALLOW/bad_code got %)', coalesce(v_err,'OK');
  end if;
  raise notice 'R05 submit_day_request nurse ALLOW ok';
  for v_role, v_uid in values ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.submit_day_request(current_date, 'X'); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL submit_day_request % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 submit_day_request % DENY ok', v_role;
  end loop;

  -- 35. swap_create
  v_tested := array_append(v_tested, 'swap_create');
  v_err := null;
  begin
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
    perform public.swap_create('{}'::jsonb); -- bad_receiver after dr_me gate
    reset role;
  exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null or position('bad_receiver' in v_err)=0 then
    raise exception 'R05_FAIL swap_create nurse (expected ALLOW/bad_receiver got %)', coalesce(v_err,'OK');
  end if;
  raise notice 'R05 swap_create nurse ALLOW ok';
  for v_role, v_uid in values ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_create('{}'::jsonb); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_create % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_create % DENY ok', v_role;
  end loop;

  -- 36. swap_close (requester = v_nurse ALLOW; non-requester v_nurse2 / inactive / anon DENY)
  v_tested := array_append(v_tested, 'swap_close');
  for v_role, v_uid in values ('nurse2', v_nurse2), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_close(v_swap_id); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_requester' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_close % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_close % DENY ok', v_role;
  end loop;
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  perform public.swap_close(v_swap_id); reset role;
  raise notice 'R05 swap_close nurse ALLOW ok';

  -- Re-create swap for swap_respond
  insert into public.shift_swaps (org_owner_id, kind, status, req_nid, req_date, rcv_nid, rcv_date)
  values (v_org_a::text, 'swap', 'wait_rcv', 'NR05_1', current_date, 'NR05_2', current_date)
  returning id into v_swap_id;

  -- 37. swap_respond (receiver = v_nurse2 ALLOW; non-receiver v_nurse / inactive / anon DENY)
  v_tested := array_append(v_tested, 'swap_respond');
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact), ('anon', null::uuid) loop
    v_err := null;
    begin
      if v_role = 'anon' then set local role anon; perform set_config('request.jwt.claim.sub', '', true);
      else set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true); end if;
      perform public.swap_respond(v_swap_id, false); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('not_receiver' in v_err)=0 and position('not_member' in v_err)=0 and position('permission denied' in lower(v_err))=0) then
      raise exception 'R05_FAIL swap_respond % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 swap_respond % DENY ok', v_role;
  end loop;
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse2::text, true);
  perform public.swap_respond(v_swap_id, false); reset role;
  raise notice 'R05 swap_respond nurse2 ALLOW ok';

  -- ==========================================================================
  -- G6: Own-row helpers (claim_session, pres_leave, sig_get)
  -- ==========================================================================
  -- 38. claim_session
  v_tested := array_append(v_tested, 'claim_session');
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.claim_session('sid_r05_12345678', 'dev'); reset role;
    raise notice 'R05 claim_session % ALLOW ok', v_role;
  end loop;
  v_err := null; begin set local role anon; perform public.claim_session('sid_r05_12345678', 'dev'); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL claim_session anon (expected DENY got OK)'; end if;
  raise notice 'R05 claim_session anon DENY ok';

  -- 39. pres_leave
  v_tested := array_append(v_tested, 'pres_leave');
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.pres_leave(); reset role;
    raise notice 'R05 pres_leave % ALLOW ok', v_role;
  end loop;
  v_err := null; begin set local role anon; perform public.pres_leave(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL pres_leave anon (expected DENY got OK)'; end if;
  raise notice 'R05 pres_leave anon DENY ok';

  -- 40. sig_get
  v_tested := array_append(v_tested, 'sig_get');
  for v_role, v_uid in values ('nurse', v_nurse), ('inactive', v_inact) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    perform public.sig_get(); reset role;
    raise notice 'R05 sig_get % ALLOW ok', v_role;
  end loop;
  v_err := null; begin set local role anon; perform public.sig_get(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL sig_get anon (expected DENY got OK)'; end if;
  raise notice 'R05 sig_get anon DENY ok';

  -- ==========================================================================
  -- G7: KPI case access (pi_can_view, pi_can_edit, pi_can_delete, pi_transfer)
  -- ==========================================================================
  -- 41. pi_can_view
  v_tested := array_append(v_tested, 'pi_can_view');
  for v_role, v_uid in values ('nurse', v_nurse), ('head', v_head) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    if not public.pi_can_view(v_case) then reset role; raise exception 'R05_FAIL pi_can_view % (expected ALLOW got false)', v_role; end if;
    reset role; raise notice 'R05 pi_can_view % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse2', v_nurse2), ('inactive', v_inact), ('otherorg', v_other) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    if public.pi_can_view(v_case) then reset role; raise exception 'R05_FAIL pi_can_view % (expected DENY got true)', v_role; end if;
    reset role; raise notice 'R05 pi_can_view % DENY ok', v_role;
  end loop;

  -- 42. pi_can_edit
  v_tested := array_append(v_tested, 'pi_can_edit');
  for v_role, v_uid in values ('nurse', v_nurse), ('head', v_head) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    if not public.pi_can_edit(v_case) then reset role; raise exception 'R05_FAIL pi_can_edit % (expected ALLOW got false)', v_role; end if;
    reset role; raise notice 'R05 pi_can_edit % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse2', v_nurse2), ('inactive', v_inact), ('otherorg', v_other) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    if public.pi_can_edit(v_case) then reset role; raise exception 'R05_FAIL pi_can_edit % (expected DENY got true)', v_role; end if;
    reset role; raise notice 'R05 pi_can_edit % DENY ok', v_role;
  end loop;

  -- 43. pi_can_delete
  v_tested := array_append(v_tested, 'pi_can_delete');
  for v_role, v_uid in values ('nurse', v_nurse), ('head', v_head) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    if not public.pi_can_delete(v_case) then reset role; raise exception 'R05_FAIL pi_can_delete % (expected ALLOW got false)', v_role; end if;
    reset role; raise notice 'R05 pi_can_delete % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse2', v_nurse2), ('inactive', v_inact), ('otherorg', v_other) loop
    set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
    if public.pi_can_delete(v_case) then reset role; raise exception 'R05_FAIL pi_can_delete % (expected DENY got true)', v_role; end if;
    reset role; raise notice 'R05 pi_can_delete % DENY ok', v_role;
  end loop;

  -- 44. pi_transfer
  v_tested := array_append(v_tested, 'pi_transfer');
  for v_role, v_uid in values ('nurse', v_nurse), ('head', v_head) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.pi_transfer(v_case_id, 'return'); -- no_active_temp_transfer after permission gate
      reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('no_active_temp_transfer' in v_err)=0 then
      raise exception 'R05_FAIL pi_transfer % (expected ALLOW/no_active_temp_transfer got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 pi_transfer % ALLOW ok', v_role;
  end loop;
  for v_role, v_uid in values ('nurse2', v_nurse2), ('inactive', v_inact), ('otherorg', v_other) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.pi_transfer(v_case_id, 'return'); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or (position('forbidden_transfer' in v_err)=0 and position('unauthorized' in v_err)=0 and position('case_not_found' in v_err)=0) then
      raise exception 'R05_FAIL pi_transfer % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 pi_transfer % DENY ok', v_role;
  end loop;

  -- ==========================================================================
  -- G7b: Case helpers (pi_effective_owner, pi_permanent_owner, pi_has_active_temp_transfer)
  -- ==========================================================================
  -- 45. pi_effective_owner
  v_tested := array_append(v_tested, 'pi_effective_owner');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if public.pi_effective_owner(v_case) is distinct from 'NR05_1' then reset role; raise exception 'R05_FAIL pi_effective_owner nurse (expected ALLOW/NR05_1)'; end if;
  reset role; raise notice 'R05 pi_effective_owner nurse ALLOW ok';
  v_err := null; begin set local role anon; perform public.pi_effective_owner(v_case); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL pi_effective_owner anon (expected DENY got OK)'; end if;
  raise notice 'R05 pi_effective_owner anon DENY ok';

  -- 46. pi_permanent_owner
  v_tested := array_append(v_tested, 'pi_permanent_owner');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if public.pi_permanent_owner(v_case) is distinct from 'NR05_1' then reset role; raise exception 'R05_FAIL pi_permanent_owner nurse (expected ALLOW/NR05_1)'; end if;
  reset role; raise notice 'R05 pi_permanent_owner nurse ALLOW ok';
  v_err := null; begin set local role anon; perform public.pi_permanent_owner(v_case); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL pi_permanent_owner anon (expected DENY got OK)'; end if;
  raise notice 'R05 pi_permanent_owner anon DENY ok';

  -- 47. pi_has_active_temp_transfer
  v_tested := array_append(v_tested, 'pi_has_active_temp_transfer');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if public.pi_has_active_temp_transfer(v_case) is not false then reset role; raise exception 'R05_FAIL pi_has_active_temp_transfer nurse (expected ALLOW/false)'; end if;
  reset role; raise notice 'R05 pi_has_active_temp_transfer nurse ALLOW ok';
  v_err := null; begin set local role anon; perform public.pi_has_active_temp_transfer(v_case); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL pi_has_active_temp_transfer anon (expected DENY got OK)'; end if;
  raise notice 'R05 pi_has_active_temp_transfer anon DENY ok';

  -- ==========================================================================
  -- G8: org_count, org_exists
  -- ==========================================================================
  -- 48. org_count
  v_tested := array_append(v_tested, 'org_count');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if public.org_count() < 1 then reset role; raise exception 'R05_FAIL org_count nurse (expected ALLOW)'; end if;
  reset role; raise notice 'R05 org_count nurse ALLOW ok';
  v_err := null; begin set local role anon; perform public.org_count(); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL org_count anon (expected DENY got OK)'; end if;
  raise notice 'R05 org_count anon DENY ok';

  -- 49. org_exists
  v_tested := array_append(v_tested, 'org_exists');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_nurse::text, true);
  if not public.org_exists(v_org_a) then reset role; raise exception 'R05_FAIL org_exists nurse (expected ALLOW)'; end if;
  reset role; raise notice 'R05 org_exists nurse ALLOW ok';
  v_err := null; begin set local role anon; perform public.org_exists(v_org_a); reset role; exception when others then reset role; v_err := sqlerrm; end;
  if v_err is null then raise exception 'R05_FAIL org_exists anon (expected DENY got OK)'; end if;
  raise notice 'R05 org_exists anon DENY ok';

  -- ==========================================================================
  -- G9: Public (login_email, public_logo)
  -- ==========================================================================
  -- 50. login_email
  v_tested := array_append(v_tested, 'login_email');
  set local role anon; perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.95"}', true);
  v_txt := public.login_email('n1_r05');
  if v_txt is distinct from 'n1_r05@smnc-nurse-schedule-mpuvzkn.app' then reset role; raise exception 'R05_FAIL login_email anon (expected ALLOW got %)', v_txt; end if;
  v_txt := public.login_email('ab');
  reset role;
  if v_txt is not null then raise exception 'R05_FAIL login_email anon (expected DENY/null got %)', v_txt; end if;
  raise notice 'R05 login_email anon ALLOW ok';
  raise notice 'R05 login_email anon DENY ok';

  -- 51. public_logo
  v_tested := array_append(v_tested, 'public_logo');
  set local role anon; perform set_config('request.jwt.claim.sub', '', true);
  v_txt := public.public_logo('__logo_hosp');
  if v_txt is null then reset role; raise exception 'R05_FAIL public_logo anon (expected ALLOW got null)'; end if;
  v_txt := public.public_logo('bad_key!');
  reset role;
  if v_txt is not null then raise exception 'R05_FAIL public_logo anon (expected DENY/null got %)', v_txt; end if;
  raise notice 'R05 public_logo anon ALLOW ok';
  raise notice 'R05 public_logo anon DENY ok';

  -- ==========================================================================
  -- G10: self_force_username
  -- ==========================================================================
  -- 52. self_force_username
  v_tested := array_append(v_tested, 'self_force_username');
  set local role authenticated; perform set_config('request.jwt.claim.sub', v_n_pw::text, true);
  perform public.self_force_username('npw_r05_new'); reset role;
  raise notice 'R05 self_force_username nurse_pw ALLOW ok';
  for v_role, v_uid in values ('admin', v_org_a), ('inactive', v_inact), ('nurse', v_nurse) loop
    v_err := null;
    begin
      set local role authenticated; perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.self_force_username('try_force_r05'); reset role;
    exception when others then reset role; v_err := sqlerrm; end;
    if v_err is null or position('not_allowed' in v_err)=0 then
      raise exception 'R05_FAIL self_force_username % (expected DENY got %)', v_role, coalesce(v_err,'OK');
    end if;
    raise notice 'R05 self_force_username % DENY ok', v_role;
  end loop;

  -- ==========================================================================
  -- Coverage Check: tested set MUST equal exact 52 SECURITY DEFINER RPCs
  -- ==========================================================================
  select array_agg(p.proname order by p.proname)
    into v_actual
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.prokind = 'f'
     and p.prosecdef
     and has_function_privilege('authenticated', p.oid, 'EXECUTE')
     and p.prorettype <> 'trigger'::regtype;

  select array_agg(x order by x) into v_missing
    from unnest(v_actual) as x
   where not (x = any(v_tested));

  select array_agg(x order by x) into v_extra
    from unnest(v_tested) as x
   where not (x = any(v_actual));

  if coalesce(array_length(v_actual, 1), 0) <> 52
     or coalesce(array_length(v_missing, 1), 0) > 0
     or coalesce(array_length(v_extra, 1), 0) > 0 then
    raise exception 'R05_FAIL coverage (actual_cnt=%, missing=%, extra=%)',
      coalesce(array_length(v_actual, 1), 0), coalesce(v_missing, array[]::text[]), coalesce(v_extra, array[]::text[]);
  end if;

  raise notice 'ALL R-05 CASES PASSED';
end $test$;

rollback;
