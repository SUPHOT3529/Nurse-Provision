-- ═══════════════════════════════════════════════════════════════════════════
-- ชุดทดสอบ P1-03 (A-04) + A-07: public.smnc_op() และค่า default ของ smnc_cfg
-- รันใน BEGIN ... ROLLBACK ไม่ทิ้งข้อมูลทดสอบ
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $tsmnc$
declare
  v_key       text := 'smnc_test_hmac_secret_key_0123456789abcdef';
  v_now       bigint := extract(epoch from now())::bigint;
  v_res       json;
  v_sig       text;
  v_nonce     text;
  v_sql       text;
  v_sql_hash  text;
  v_cnt       int;
  v_log_fail  int;
  v_def_apply text;
  v_def_wipe  text;
  v_caught    boolean;
begin
  -- 0) ตรวจ A-07: default ของ allow_apply / allow_wipe ต้องเป็น false
  select column_default into v_def_apply
    from information_schema.columns
   where table_schema = 'public' and table_name = 'smnc_cfg' and column_name = 'allow_apply';
  select column_default into v_def_wipe
    from information_schema.columns
   where table_schema = 'public' and table_name = 'smnc_cfg' and column_name = 'allow_wipe';
  if lower(coalesce(v_def_apply, '')) <> 'false' or lower(coalesce(v_def_wipe, '')) <> 'false' then
    raise exception 'FAIL #0: smnc_cfg defaults expected false/false, got %/%', v_def_apply, v_def_wipe;
  end if;
  raise notice 'PASS #0: smnc_cfg allow_apply/allow_wipe defaults = false';

  -- ตั้งค่ากุญแจทดสอบและปิด allow_apply / allow_wipe
  update public.smnc_cfg
     set hmac_key = v_key,
         allow_apply = false,
         allow_wipe = false
   where id = 1;

  -- ล้าง log ชั่วคราวใน transaction นี้เพื่อนับจำนวนแถวที่ถูกปฏิเสธได้แม่นยำ
  delete from public.smnc_log;
  delete from public.smnc_nonce;

  -- สลับเป็น service_role (สิทธิ์เดียวที่เรียก smnc_op ได้)
  perform set_config('role', 'service_role', true);

  -- ── 1) ping ลายมือชื่อถูกต้อง -> ok = true ──
  v_nonce := 'nonce_ping_000000000001';
  v_sig := encode(extensions.hmac(convert_to('ping|' || v_now::text || '|' || v_nonce || '|', 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('ping', v_now, v_nonce, null, v_sig);
  if (v_res ->> 'ok')::boolean is not true
     or (v_res ->> 'allow_apply')::boolean is not false
     or (v_res ->> 'allow_wipe')::boolean is not false then
    raise exception 'FAIL #1: ping unexpected result: %', v_res;
  end if;
  raise notice 'PASS #1: ping with valid HMAC -> ok=true, allow_apply=false, allow_wipe=false';

  -- ── 2) ลายมือชื่อผิด -> bad_sig ──
  v_nonce := 'nonce_badsig_0000000002';
  v_res := public.smnc_op('ping', v_now, v_nonce, null, repeat('0', 64));
  if (v_res ->> 'ok')::boolean is not false or (v_res ->> 'error') <> 'bad_sig' then
    raise exception 'FAIL #2: expected bad_sig, got %', v_res;
  end if;
  raise notice 'PASS #2: bad signature -> bad_sig';

  -- ── 3) เวลาเกิน ±300 วินาที (อดีต -400s และอนาคต +400s) -> stale_ts ──
  v_nonce := 'nonce_stale_past_000003';
  v_sig := encode(extensions.hmac(convert_to('ping|' || (v_now - 400)::text || '|' || v_nonce || '|', 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('ping', v_now - 400, v_nonce, null, v_sig);
  if (v_res ->> 'error') <> 'stale_ts' then
    raise exception 'FAIL #3a: expected stale_ts (past), got %', v_res;
  end if;

  v_nonce := 'nonce_stale_fut_0000004';
  v_sig := encode(extensions.hmac(convert_to('ping|' || (v_now + 400)::text || '|' || v_nonce || '|', 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('ping', v_now + 400, v_nonce, null, v_sig);
  if (v_res ->> 'error') <> 'stale_ts' then
    raise exception 'FAIL #3b: expected stale_ts (future), got %', v_res;
  end if;
  raise notice 'PASS #3: timestamp outside ±300s -> stale_ts';

  -- ── 4) nonce ซ้ำ -> replay ──
  v_nonce := 'nonce_replay_0000000005';
  v_sig := encode(extensions.hmac(convert_to('ping|' || v_now::text || '|' || v_nonce || '|', 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('ping', v_now, v_nonce, null, v_sig);
  if (v_res ->> 'ok')::boolean is not true then
    raise exception 'FAIL #4a: first call with nonce failed: %', v_res;
  end if;
  v_res := public.smnc_op('ping', v_now, v_nonce, null, v_sig);
  if (v_res ->> 'error') <> 'replay' then
    raise exception 'FAIL #4b: expected replay on 2nd call, got %', v_res;
  end if;
  raise notice 'PASS #4: duplicate nonce -> replay';

  -- ── 5) apply_schema เมื่อ allow_apply=false -> op_disabled ──
  v_nonce := 'nonce_apply_00000000006';
  v_sql := 'select 1';
  v_sql_hash := encode(extensions.digest(convert_to(v_sql, 'utf8'), 'sha256'), 'hex');
  v_sig := encode(extensions.hmac(convert_to('apply_schema|' || v_now::text || '|' || v_nonce || '|' || v_sql_hash, 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('apply_schema', v_now, v_nonce, v_sql, v_sig);
  if (v_res ->> 'error') <> 'op_disabled' then
    raise exception 'FAIL #5: expected op_disabled for apply_schema, got %', v_res;
  end if;
  raise notice 'PASS #5: apply_schema when allow_apply=false -> op_disabled';

  -- ── 6) wipe_ward เมื่อ allow_wipe=false -> op_disabled ──
  v_nonce := 'nonce_wipe_000000000007';
  v_sig := encode(extensions.hmac(convert_to('wipe_ward|' || v_now::text || '|' || v_nonce || '|', 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('wipe_ward', v_now, v_nonce, null, v_sig);
  if (v_res ->> 'error') <> 'op_disabled' then
    raise exception 'FAIL #6: expected op_disabled for wipe_ward, got %', v_res;
  end if;
  raise notice 'PASS #6: wipe_ward when allow_wipe=false -> op_disabled';

  -- ── 7) op ไม่รู้จัก -> bad_op ──
  v_nonce := 'nonce_badop_00000000008';
  v_sig := encode(extensions.hmac(convert_to('unknown_op|' || v_now::text || '|' || v_nonce || '|', 'utf8'), convert_to(v_key, 'utf8'), 'sha256'), 'hex');
  v_res := public.smnc_op('unknown_op', v_now, v_nonce, null, v_sig);
  if (v_res ->> 'error') <> 'bad_op' then
    raise exception 'FAIL #7: expected bad_op, got %', v_res;
  end if;
  raise notice 'PASS #7: unknown op -> bad_op';

  -- ── 8) authenticated และ anon เรียก smnc_op ไม่ได้ ──
  perform set_config('role', 'authenticated', true);
  v_caught := false;
  begin
    perform public.smnc_op('ping', v_now, 'nonce_auth_000000000009', null, repeat('0', 64));
  exception when insufficient_privilege then
    v_caught := true;
  end;
  if not v_caught then
    raise exception 'FAIL #8a: authenticated was allowed to execute smnc_op';
  end if;

  perform set_config('role', 'anon', true);
  v_caught := false;
  begin
    perform public.smnc_op('ping', v_now, 'nonce_anon_000000000010', null, repeat('0', 64));
  exception when insufficient_privilege then
    v_caught := true;
  end;
  if not v_caught then
    raise exception 'FAIL #8b: anon was allowed to execute smnc_op';
  end if;
  raise notice 'PASS #8: authenticated and anon rejected with insufficient_privilege';

  -- ── 9) ตรวจ smnc_log: ทุกกรณีปฏิเสธ (7 กรณี: #2, #3a, #3b, #4b, #5, #6, #7) ต้องมีแถว ok=false ──
  reset role;
  select count(*) into v_log_fail from public.smnc_log where ok = false;
  if v_log_fail < 7 then
    raise exception 'FAIL #9: expected >= 7 rejected rows in smnc_log, got %', v_log_fail;
  end if;
  select count(*) into v_cnt from public.smnc_log where ok = false and detail like 'bad_sig%';
  if v_cnt < 1 then raise exception 'FAIL #9: missing bad_sig in smnc_log'; end if;
  select count(*) into v_cnt from public.smnc_log where ok = false and detail like 'stale_ts%';
  if v_cnt < 2 then raise exception 'FAIL #9: missing stale_ts in smnc_log'; end if;
  select count(*) into v_cnt from public.smnc_log where ok = false and detail like 'replay%';
  if v_cnt < 1 then raise exception 'FAIL #9: missing replay in smnc_log'; end if;
  select count(*) into v_cnt from public.smnc_log where ok = false and detail like 'op_disabled%';
  if v_cnt < 2 then raise exception 'FAIL #9: missing op_disabled in smnc_log'; end if;
  select count(*) into v_cnt from public.smnc_log where ok = false and detail like 'bad_op%';
  if v_cnt < 1 then raise exception 'FAIL #9: missing bad_op in smnc_log'; end if;
  raise notice 'PASS #9: smnc_log recorded all % rejected attempts (bad_sig/stale_ts/replay/op_disabled/bad_op)', v_log_fail;

  raise notice 'ALL 9 test_smnc_op.sql CHECKS PASSED';
end $tsmnc$;

rollback;
