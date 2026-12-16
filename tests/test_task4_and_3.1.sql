-- ═══════════════════════════════════════════════════════════════════════════
-- ชุดทดสอบเกณฑ์ผ่าน งาน 4 (ข้อ 1–16) และ งาน 3.1 (ข้อ A–B)
-- วิธีใช้: รันใน Supabase SQL Editor (รันใน BEGIN ... ROLLBACK ไม่ทิ้งข้อมูลทดสอบ)
-- ═══════════════════════════════════════════════════════════════════════════

-- =========================================================================
-- ส่วนที่ 1: ทดสอบงาน 4 (รันบนฐานข้อมูล Part 1 หลังรัน part1_case_access_2569-12.sql)
-- ตัวละคร: H (head) · A (เจ้าของเคส X) · B (พยาบาลอื่น) · C (ผู้รับผิดชอบ Sepsis) · Z (องค์กรอื่น)
-- =========================================================================
begin;

do $t4$
declare
  v_org1  uuid := '11111111-1111-1111-1111-111111111111';
  v_org2  uuid := '22222222-2222-2222-2222-222222222222';
  v_u_h   uuid := 'aaaaaaaa-0000-0000-0000-000000000001';
  v_u_a   uuid := 'aaaaaaaa-0000-0000-0000-000000000002';
  v_u_b   uuid := 'aaaaaaaa-0000-0000-0000-000000000003';
  v_u_c   uuid := 'aaaaaaaa-0000-0000-0000-000000000004';
  v_u_z   uuid := 'bbbbbbbb-0000-0000-0000-000000000001';
  v_case_x uuid;
  v_case_s uuid;
  v_case_b uuid;
  v_cnt   int;
  v_err   text;
  v_sum   jsonb;
  v_rec   public.pi_records;
begin
  -- เตรียมผู้ใช้จำลองใน auth.users ก่อน (ป้องกันชน FK app_users_id_fkey)
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at) values
    (v_u_h, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test_h@example.local', '', now(), now(), now()),
    (v_u_a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test_a@example.local', '', now(), now(), now()),
    (v_u_b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test_b@example.local', '', now(), now(), now()),
    (v_u_c, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test_c@example.local', '', now(), now(), now()),
    (v_u_z, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'test_z@example.local', '', now(), now(), now())
  on conflict (id) do nothing;

  -- เตรียมผู้ใช้จำลอง 5 บทบาทใน public.app_users
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (v_u_h, v_org1, 'test_h', 'head',  'N_H', 'หัวหน้า H', true),
    (v_u_a, v_org1, 'test_a', 'nurse', 'N_A', 'พยาบาล A',  true),
    (v_u_b, v_org1, 'test_b', 'nurse', 'N_B', 'พยาบาล B',  true),
    (v_u_c, v_org1, 'test_c', 'nurse', 'N_C', 'พยาบาล C',  true),
    (v_u_z, v_org2, 'test_z', 'head',  'N_Z', 'หัวหน้า Z', true)
  on conflict (id) do nothing;

  -- เตรียมเคส X (ของ A, ไม่ใช่ Sepsis) และเคส S (ของ A, เป็น Sepsis)
  insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date, nurse_id, diseases)
  values (v_org1::text, 'AN-X001', 'HN-X001', 'ผู้ป่วย X', current_date, 'N_A', '[]'::jsonb)
  returning id into v_case_x;

  insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date, nurse_id, diseases)
  values (v_org1::text, 'AN-S001', 'HN-S001', 'ผู้ป่วย Sepsis', current_date, 'N_A', '["_sepsis"]'::jsonb)
  returning id into v_case_s;

  -- H มอบหมาย C เป็นผู้รับผิดชอบเอกสาร Sepsis
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_h::text, 'role', 'authenticated')::text, true);
  perform public.kpi_doc_owners_set('sepsis', array['N_C']);

  -- [ข้อ 1] B select เคส X -> ต้องไม่เห็น (0)
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_b::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 0, format('FAIL #1: B saw case X (%s)', v_cnt);
  raise notice 'PASS #1: B select case X = 0';

  -- [ข้อ 2] B update / insert pi_daily ของเคส X -> ถูกปฏิเสธ
  update public.pi_records set note = 'hack' where id = v_case_x;
  get diagnostics v_cnt = row_count;
  assert v_cnt = 0, 'FAIL #2a: B updated case X';
  begin
    insert into public.pi_daily (org_owner_id, record_id, d, nurse_id) values (v_org1::text, v_case_x, current_date, 'N_B');
    raise exception 'FAIL #2b: B inserted pi_daily for case X';
  exception when insufficient_privilege then
    raise notice 'PASS #2: B update case X = 0, insert pi_daily rejected (RLS)';
  end;

  -- [ข้อ 3] B update nurse_id ของเคส X เป็นตัวเอง -> ถูกปฏิเสธ (0 แถวจาก RLS)
  update public.pi_records set nurse_id = 'N_B' where id = v_case_x;
  get diagnostics v_cnt = row_count;
  assert v_cnt = 0, 'FAIL #3: B hijacked nurse_id';
  raise notice 'PASS #3: B hijack nurse_id = 0';

  -- [ข้อ 4] A update hapi.tempTransfer เองโดยไม่ผ่าน RPC -> ถูกปฏิเสธโดย trigger
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_a::text, 'role', 'authenticated')::text, true);
  begin
    update public.pi_records
       set hapi = jsonb_set(coalesce(hapi,'{}'::jsonb), '{tempTransfer}', '{"from":"N_A","to":"N_B"}'::jsonb, true)
     where id = v_case_x;
    raise exception 'FAIL #4: A forged tempTransfer directly';
  exception when others then
    assert sqlerrm like '%pi_transfer_rpc_required%', format('FAIL #4 wrong error: %s', sqlerrm);
    raise notice 'PASS #4: direct hapi.tempTransfer update blocked (%)', sqlerrm;
  end;

  -- [ข้อ 5] A pi_transfer(temp -> B, +1 ชม.) -> A และ B เห็น/แก้/ประเมินได้
  v_rec := public.pi_transfer(v_case_x, 'temp', 'N_B', now() + interval '1 hour', null, 'ฝากดูแลเวรบ่าย');
  assert v_rec.nurse_id = 'N_B', 'FAIL #5a: nurse_id not B';
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 1, 'FAIL #5b: A lost view during temp transfer';
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_b::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 1, 'FAIL #5c: B cannot view during temp transfer';
  insert into public.pi_daily (org_owner_id, record_id, d, nurse_id) values (v_org1::text, v_case_x, current_date, 'N_B');
  raise notice 'PASS #5: temp transfer -> A and B both view/edit/assess';

  -- [ข้อ 6] จำลองเวลาผ่าน untilAt (ตั้งเป็นในอดีต) ก่อนเรียก pi_auto_return -> B หมดสิทธิ์ทันที · A ยังมีสิทธิ์
  reset role;
  perform set_config('app.pi_xfer', 'on', true);
  update public.pi_records
     set hapi = jsonb_set(hapi, '{tempTransfer,untilAt}', to_jsonb(to_char((now() - interval '5 minutes') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')))
   where id = v_case_x;
  perform set_config('app.pi_xfer', 'off', true);
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_b::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 0, format('FAIL #6a: B still sees expired temp case (%s)', v_cnt);
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_a::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 1, 'FAIL #6b: A lost access after expiry';
  raise notice 'PASS #6: expired tempTransfer revokes B immediately at DB level while A keeps access';

  -- [ข้อ 7] pi_auto_return() ครั้งที่ 1 คืน >= 1 · ครั้งที่ 2 คืน 0 (idempotent)
  v_cnt := public.pi_auto_return();
  assert v_cnt >= 1, format('FAIL #7a: first auto_return=%s', v_cnt);
  v_cnt := public.pi_auto_return();
  assert v_cnt = 0, format('FAIL #7b: second auto_return=%s', v_cnt);
  raise notice 'PASS #7: pi_auto_return() 2nd call returned 0';

  -- [ข้อ 8] A pi_transfer(permanent -> B) ไม่ระบุเหตุผล -> ถูกปฏิเสธ
  begin
    perform public.pi_transfer(v_case_x, 'permanent', 'N_B', null, null, null);
    raise exception 'FAIL #8: permanent transfer without reason allowed';
  exception when others then
    assert sqlerrm like '%permanent_reason_required%', format('FAIL #8 wrong error: %s', sqlerrm);
    raise notice 'PASS #8: permanent transfer without reason rejected (%)', sqlerrm;
  end;

  -- [ข้อ 9] A pi_transfer(permanent -> B, เหตุผล) -> B เป็นเจ้าของ · A หมดสิทธิ์
  v_rec := public.pi_transfer(v_case_x, 'permanent', 'N_B', null, 'เปลี่ยนเวรประจำ', 'เปลี่ยนผู้รับผิดชอบหลัก');
  assert v_rec.nurse_id = 'N_B', 'FAIL #9a: permanent owner not B';
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 0, 'FAIL #9b: A still sees case after permanent transfer';
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_b::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 1, 'FAIL #9c: B does not own case';
  raise notice 'PASS #9: permanent transfer -> B owns, A loses access';

  -- [ข้อ 10] B insert เคสใหม่ระบุ nurse_id = 'N_A' -> ถูกบังคับเป็น 'N_B'
  insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date, nurse_id)
  values (v_org1::text, 'AN-B001', 'HN-B001', 'ผู้ป่วย B', current_date, 'N_A')
  returning id into v_case_b;
  select nurse_id into v_err from public.pi_records where id = v_case_b;
  assert v_err = 'N_B', format('FAIL #10: nurse_id=%s expected N_B', v_err);
  raise notice 'PASS #10: spoofed nurse_id forced to N_B';

  -- [ข้อ 11 & 12] C (ผู้รับผิดชอบ Sepsis) เห็นเคส Sepsis ของ A แต่แก้ไม่ได้ · ไม่เห็นเคสอื่น
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_c::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case_s;
  assert v_cnt = 1, 'FAIL #11a: C cannot see Sepsis case';
  update public.pi_records set note = 'c_edit' where id = v_case_s;
  get diagnostics v_cnt = row_count;
  assert v_cnt = 0, 'FAIL #11b: C updated Sepsis case';
  select count(*) into v_cnt from public.pi_records where id = v_case_x;
  assert v_cnt = 0, 'FAIL #12: C saw non-Sepsis case';
  raise notice 'PASS #11 & #12: C sees Sepsis read-only, cannot see non-Sepsis';

  -- [ข้อ 13] H (head) select/update ทุกเคสได้
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_h::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id in (v_case_x, v_case_s, v_case_b);
  assert v_cnt = 3, format('FAIL #13a: H saw %s/3', v_cnt);
  update public.pi_records set note = 'head_ok' where id = v_case_x;
  get diagnostics v_cnt = row_count;
  assert v_cnt = 1, 'FAIL #13b: H cannot update';
  raise notice 'PASS #13: H sees and updates all cases';

  -- [ข้อ 14] B เรียก pi_ward_summary -> ได้ตัวเลขทั้งหอครบทุกกลุ่ม (bento/pi/hapi/hapiAt/stroke/stemi/counts/daily) และไม่มีชื่อ/HN/AN/id/nurse_id
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_b::text, 'role', 'authenticated')::text, true);
  v_sum := public.pi_ward_summary(date_trunc('month', current_date)::date, (date_trunc('month', current_date) + interval '1 month - 1 day')::date);
  assert (v_sum -> 'pi' ->> 'N')::int >= 3, format('FAIL #14a: summary N=%s', v_sum -> 'pi' ->> 'N');
  assert (v_sum -> 'bento' ->> 'active')::int >= 3, format('FAIL #14b: bento.active=%s', v_sum -> 'bento' ->> 'active');
  assert (v_sum -> 'counts' ->> 'sepsis')::int >= 1, format('FAIL #14c: counts.sepsis=%s', v_sum -> 'counts' ->> 'sepsis');
  assert v_sum ? 'stroke' and v_sum ? 'stemi' and v_sum ? 'hapi' and v_sum ? 'hapiAt' and v_sum ? 'daily', 'FAIL #14d: missing summary keys';
  assert v_sum::text !~ '(ผู้ป่วย|HN-X001|AN-X001|HN-S001|AN-S001|N_A|N_B|N_C)', 'FAIL #14e: PII leaked in pi_ward_summary';
  raise notice 'PASS #14: pi_ward_summary (Zero PII, full ward aggregates) = %', v_sum;

  -- [ข้อ 15] Z (องค์กรอื่น) ไม่เห็นข้อมูลองค์กรนี้เลย
  perform set_config('request.jwt.claims', json_build_object('sub', v_u_z::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id in (v_case_x, v_case_s, v_case_b);
  assert v_cnt = 0, format('FAIL #15a: Z saw %s rows', v_cnt);
  v_sum := public.pi_ward_summary(current_date, current_date);
  assert (v_sum -> 'pi' ->> 'N')::int = 0, 'FAIL #15b: Z saw org1 summary';
  raise notice 'PASS #15: Z isolated from org1 completely';
end $t4$;

rollback;

-- =========================================================================
-- ส่วนที่ 2: ทดสอบงาน 3.1-A (รันบนฐานข้อมูลหลังบ้าน Hospital-Admin หลังรัน bo_smnc_2569-12.sql)
-- =========================================================================
-- begin;
--   set local role authenticated;
--   -- ตัวอย่าง: เปลี่ยน <PROTECTED_DEPT_UUID> เป็น id ของแผนก Hospital (protected = true)
--   -- 1) ทดสอบห้ามปลดล็อก protected = false
--   -- update public.departments set protected = false where id = '<PROTECTED_DEPT_UUID>';
--   -- ผลที่ต้องได้: ERROR: protected_department_locked
--   -- 2) ทดสอบห้ามลบแถวที่ protected = true
--   -- delete from public.departments where id = '<PROTECTED_DEPT_UUID>';
--   -- ผลที่ต้องได้: ERROR: protected_department_locked
-- rollback;
