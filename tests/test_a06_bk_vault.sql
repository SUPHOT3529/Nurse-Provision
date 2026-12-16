-- ============================================================================
-- Test Suite: tests/test_a06_bk_vault.sql (Phase 2 · A-06 T1-T12)
-- Runs on PostgreSQL 16 after vault_stub_for_pg16.sql + test_a06_seed_legacy.sql
-- + part1_bk_vault_2569-12.sql (x2)
-- ============================================================================
begin;

do $test$
declare
  v_org_l   uuid := '00000000-0000-0000-0000-0000000a0601';
  v_org_a   uuid := '00000000-0000-0000-0000-0000000a0610';
  v_head_a  uuid := '00000000-0000-0000-0000-0000000a0611';
  v_dep_a   uuid := '00000000-0000-0000-0000-0000000a0612';
  v_nurse_a uuid := '00000000-0000-0000-0000-0000000a0613';
  v_org_b   uuid := '00000000-0000-0000-0000-0000000a0620';

  v_pw      text;
  v_res     json;
  v_cnt     bigint;
  v_sec1    uuid;
  v_sec2    uuid;
  v_bk_pw   text;
  v_bk_id   uuid;
  v_valid   boolean;
  v_def_get text;
  v_def_set text;
  v_ret_get text;
  v_ret_set text;
  v_role    text;
  v_uid     uuid;
  v_ok      boolean;
  v_err     text;
begin
  -- Fixture setup only (no assertions before T1)
  insert into auth.users (id, email, encrypted_password, last_sign_in_at) values
    (v_org_a,   'adm_a_a06@ward.local',   'hash_a0', now()),
    (v_head_a,  'head_a_a06@ward.local',  'hash_a1', now()),
    (v_dep_a,   'dep_a_a06@ward.local',   'hash_a2', now()),
    (v_nurse_a, 'nurse_a_a06@ward.local', 'hash_a3', now()),
    (v_org_b,   'adm_b_a06@ward.local',   'hash_b0', now())
  on conflict (id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, active) values
    (v_org_a,   v_org_a, 'adm_a_a06',   'admin',  true),
    (v_head_a,  v_org_a, 'head_a_a06',  'head',   true),
    (v_dep_a,   v_org_a, 'dep_a_a06',   'deputy', true),
    (v_nurse_a, v_org_a, 'nurse_a_a06', 'nurse',  true),
    (v_org_b,   v_org_b, 'adm_b_a06',   'admin',  true)
  on conflict (id) do nothing;

  -- ── T1: admin org A bk_pw_set('Abcdef12!x') then bk_pw_get() ──────────────
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  v_res := public.bk_pw_set('Abcdef12!x');
  v_pw  := public.bk_pw_get();
  reset role;
  if v_pw is distinct from 'Abcdef12!x' then
    raise exception 'A06_FAIL T1: expected Abcdef12!x, got %', coalesce(v_pw, '<null>');
  end if;
  raise notice 'PASS [T1] admin org A set & get';

  -- ── T2: head / deputy / nurse of org A calling bk_pw_get() -> not_allowed ─
  for v_role, v_uid in
    values ('head', v_head_a), ('deputy', v_dep_a), ('nurse', v_nurse_a)
  loop
    v_ok := false;
    v_pw := null;
    begin
      set local role authenticated;
      perform set_config('request.jwt.claim.sub', v_uid::text, true);
      v_pw := public.bk_pw_get();
      reset role;
      raise exception 'A06_FAIL T2: % can read bk_pw', v_role;
    exception when others then
      reset role;
      v_err := sqlerrm;
      if v_err like 'A06_FAIL T2:%' then
        raise;
      end if;
      if position('not_allowed' in v_err) > 0 then
        v_ok := true;
      else
        raise exception 'A06_FAIL T2: % unexpected error: %', v_role, v_err;
      end if;
    end;
    if not v_ok then
      raise exception 'A06_FAIL T2: % did not raise not_allowed', v_role;
    end if;
  end loop;
  raise notice 'PASS [T2] head/deputy/nurse blocked from bk_pw_get';

  -- ── T3: anon calling bk_pw_get and bk_pw_set -> not_allowed / permission denied
  v_ok := false;
  begin
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform public.bk_pw_get();
    reset role;
  exception when others then
    reset role;
    if position('not_allowed' in sqlerrm) > 0 or position('permission denied' in lower(sqlerrm)) > 0 then
      v_ok := true;
    else
      raise exception 'A06_FAIL T3: anon get unexpected error: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A06_FAIL T3: anon bk_pw_get unexpectedly succeeded';
  end if;

  v_ok := false;
  begin
    set local role anon;
    perform set_config('request.jwt.claim.sub', '', true);
    perform public.bk_pw_set('AnonPass12!');
    reset role;
  exception when others then
    reset role;
    if position('not_allowed' in sqlerrm) > 0 or position('permission denied' in lower(sqlerrm)) > 0 then
      v_ok := true;
    else
      raise exception 'A06_FAIL T3: anon set unexpected error: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A06_FAIL T3: anon bk_pw_set unexpectedly succeeded';
  end if;
  raise notice 'PASS [T3] anon blocked from get & set';

  -- ── T4: nurse/head bk_pw_set -> not_allowed; admin len 7 & 129 -> bad_pw ──
  for v_role, v_uid in
    values ('nurse', v_nurse_a), ('head', v_head_a)
  loop
    v_ok := false;
    begin
      set local role authenticated;
      perform set_config('request.jwt.claim.sub', v_uid::text, true);
      perform public.bk_pw_set('TrySet1234!');
      reset role;
    exception when others then
      reset role;
      if position('not_allowed' in sqlerrm) > 0 then
        v_ok := true;
      else
        raise exception 'A06_FAIL T4: % set unexpected error: %', v_role, sqlerrm;
      end if;
    end;
    if not v_ok then
      raise exception 'A06_FAIL T4: % bk_pw_set unexpectedly succeeded', v_role;
    end if;
  end loop;

  for v_pw in values ('1234567'), (repeat('x', 129))
  loop
    v_ok := false;
    begin
      set local role authenticated;
      perform set_config('request.jwt.claim.sub', v_org_a::text, true);
      perform public.bk_pw_set(v_pw);
      reset role;
    exception when others then
      reset role;
      if position('bad_pw' in sqlerrm) > 0 then
        v_ok := true;
      else
        raise exception 'A06_FAIL T4: admin bad length (%) unexpected error: %', length(v_pw), sqlerrm;
      end if;
    end;
    if not v_ok then
      raise exception 'A06_FAIL T4: admin length % unexpectedly succeeded', length(v_pw);
    end if;
  end loop;
  raise notice 'PASS [T4] nurse/head set blocked & bad_pw enforced';

  -- ── T5: after T1 (postgres) -> org_secrets.bk_pw all null & no plaintext in vault.secrets
  select count(*) into v_cnt from public.org_secrets where bk_pw is not null;
  if v_cnt <> 0 then
    raise exception 'A06_FAIL T5: found % row(s) with non-null org_secrets.bk_pw', v_cnt;
  end if;
  select count(*) into v_cnt from vault.secrets where secret = 'Abcdef12!x' or position('Abcdef12!x' in secret) > 0;
  if v_cnt <> 0 then
    raise exception 'A06_FAIL T5: plaintext password found in vault.secrets';
  end if;
  raise notice 'PASS [T5] no plaintext in org_secrets or vault.secrets';

  -- ── T6: admin set 2nd time -> 1 row in vault.secrets, same id, get returns new value
  select id into v_sec1 from vault.secrets where name = 'bk_pw:' || v_org_a::text;
  if v_sec1 is null then
    raise exception 'A06_FAIL T6: missing vault secret for org A before 2nd set';
  end if;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  perform public.bk_pw_set('Zyxwvu98#q');
  v_pw := public.bk_pw_get();
  reset role;
  select count(*), (array_agg(id))[1] into v_cnt, v_sec2 from vault.secrets where name = 'bk_pw:' || v_org_a::text;
  if v_cnt <> 1 or v_sec2 is distinct from v_sec1 or v_pw is distinct from 'Zyxwvu98#q' then
    raise exception 'A06_FAIL T6: cnt=%, sec1=%, sec2=%, pw=%', v_cnt, v_sec1, v_sec2, v_pw;
  end if;
  raise notice 'PASS [T6] update_secret keeps same id and updates value';

  -- ── T7: org L (seeded before migration x2) ────────────────────────────────
  select bk_pw, bk_secret_id into v_bk_pw, v_bk_id from public.org_secrets where org_owner_id = v_org_l;
  if v_bk_pw is not null or v_bk_id is null then
    raise exception 'A06_FAIL T7: org L org_secrets invalid (bk_pw=%, bk_secret_id=%)', v_bk_pw, v_bk_id;
  end if;
  select count(*) into v_cnt from vault.secrets where name = 'bk_pw:' || v_org_l::text;
  if v_cnt <> 1 then
    raise exception 'A06_FAIL T7: org L expected 1 vault.secrets row, got %', v_cnt;
  end if;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_l::text, true);
  v_pw := public.bk_pw_get();
  reset role;
  if v_pw is distinct from 'Legacy#123' then
    raise exception 'A06_FAIL T7: org L expected Legacy#123, got %', coalesce(v_pw, '<null>');
  end if;
  raise notice 'PASS [T7] legacy org L migrated cleanly';

  -- ── T8: update org_secrets set bk_pw = 'x' -> fails with org_secrets_bk_pw_null & convalidated = true
  v_ok := false;
  begin
    update public.org_secrets set bk_pw = 'x' where org_owner_id = v_org_a;
  exception when others then
    if position('org_secrets_bk_pw_null' in sqlerrm) > 0 then
      v_ok := true;
    else
      raise exception 'A06_FAIL T8: unexpected error on bk_pw update: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A06_FAIL T8: update org_secrets set bk_pw=''x'' unexpectedly succeeded';
  end if;
  select convalidated into v_valid
    from pg_constraint
   where conname = 'org_secrets_bk_pw_null'
     and conrelid = 'public.org_secrets'::regclass;
  if v_valid is not true then
    raise exception 'A06_FAIL T8: org_secrets_bk_pw_null convalidated is not true';
  end if;
  raise notice 'PASS [T8] org_secrets_bk_pw_null constraint enforced & validated';

  -- ── T9: admin org B set own value -> org A & org B isolated ───────────────
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_b::text, true);
  perform public.bk_pw_set('OrgBPass#99');
  v_pw := public.bk_pw_get();
  reset role;
  if v_pw is distinct from 'OrgBPass#99' then
    raise exception 'A06_FAIL T9: org B expected OrgBPass#99, got %', coalesce(v_pw, '<null>');
  end if;
  set local role authenticated;
  perform set_config('request.jwt.claim.sub', v_org_a::text, true);
  v_pw := public.bk_pw_get();
  reset role;
  if v_pw is distinct from 'Zyxwvu98#q' then
    raise exception 'A06_FAIL T9: org A expected Zyxwvu98#q, got %', coalesce(v_pw, '<null>');
  end if;
  raise notice 'PASS [T9] multi-org isolation verified';

  -- ── T10: Vault privileges for authenticated & anon -> all false ───────────
  for v_role in values ('authenticated'), ('anon')
  loop
    if has_schema_privilege(v_role, 'vault', 'USAGE') then
      raise exception 'A06_FAIL T10: % has USAGE on schema vault', v_role;
    end if;
    if has_table_privilege(v_role, 'vault.secrets', 'SELECT') then
      raise exception 'A06_FAIL T10: % has SELECT on vault.secrets', v_role;
    end if;
    if has_table_privilege(v_role, 'vault.decrypted_secrets', 'SELECT') then
      raise exception 'A06_FAIL T10: % has SELECT on vault.decrypted_secrets', v_role;
    end if;
    if has_function_privilege(v_role, 'vault.create_secret(text,text,text,uuid)', 'EXECUTE') then
      raise exception 'A06_FAIL T10: % has EXECUTE on vault.create_secret', v_role;
    end if;
  end loop;
  raise notice 'PASS [T10] vault privileges locked down for authenticated & anon';

  -- ── T11: pg_get_functiondef & pg_get_function_result ──────────────────────
  v_def_get := pg_get_functiondef('public.bk_pw_get()'::regprocedure);
  v_def_set := pg_get_functiondef('public.bk_pw_set(text)'::regprocedure);
  v_ret_get := pg_get_function_result('public.bk_pw_get()'::regprocedure);
  v_ret_set := pg_get_function_result('public.bk_pw_set(text)'::regprocedure);
  if position('SECURITY DEFINER' in v_def_get) = 0 or position('SECURITY DEFINER' in v_def_set) = 0 then
    raise exception 'A06_FAIL T11: missing SECURITY DEFINER';
  end if;
  if position('search_path TO ''public'', ''vault''' in v_def_get) = 0 or position('search_path TO ''public'', ''vault''' in v_def_set) = 0 then
    raise exception 'A06_FAIL T11: missing search_path TO ''public'', ''vault''';
  end if;
  if position('STABLE' in v_def_get) = 0 then
    raise exception 'A06_FAIL T11: bk_pw_get missing STABLE';
  end if;
  if v_ret_get <> 'text' or v_ret_set <> 'json' then
    raise exception 'A06_FAIL T11: unexpected return types get=%, set=%', v_ret_get, v_ret_set;
  end if;
  raise notice 'PASS [T11] function definitions & signatures verified';

  -- ── T12: nurse org A select * from public.org_secrets -> permission denied
  v_ok := false;
  begin
    set local role authenticated;
    perform set_config('request.jwt.claim.sub', v_nurse_a::text, true);
    perform * from public.org_secrets;
    reset role;
  exception when others then
    reset role;
    if position('permission denied' in lower(sqlerrm)) > 0 then
      v_ok := true;
    else
      raise exception 'A06_FAIL T12: unexpected error: %', sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'A06_FAIL T12: nurse unexpectedly able to select from org_secrets';
  end if;
  raise notice 'PASS [T12] nurse denied direct select on org_secrets';

  raise notice 'ALL A-06 CASES PASSED';
end $test$;

rollback;
