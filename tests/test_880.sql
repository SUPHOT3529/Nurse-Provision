-- ═══════════════════════════════════════════════════════════════════════════
-- ชุดทดสอบเกณฑ์ผ่าน รอบ .880 (F2 + F3): สิทธิ์ลบและโอนเคสระหว่างโอนชั่วคราว
-- วิธีใช้: รันบน Postgres 16 จำลองหรือ Supabase SQL Editor หลังรัน
--   setup.sql -> part1_hardening_2569-12.sql -> part1_case_access_2569-12.sql
--   -> part1_pi_xfer_reset_2569-12.sql -> part1_kpi_editor_emails_2569-12.sql
--   -> part1_case_guard_2569-12.sql (รันซ้ำ 2 รอบเพื่อตรวจ idempotency)
-- รันใน BEGIN ... ROLLBACK ไม่ทิ้งข้อมูลทดสอบ
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $t880$
declare
  v_org        uuid := '11111111-8800-0000-0000-000000000001';
  v_head       uuid := 'aaaaaaaa-8800-0000-0000-000000000001';
  v_owner      uuid := 'aaaaaaaa-8800-0000-0000-000000000002';
  v_nurse_b    uuid := 'aaaaaaaa-8800-0000-0000-000000000003';
  v_nurse_a    uuid := 'aaaaaaaa-8800-0000-0000-000000000004';
  v_inactive   uuid := 'aaaaaaaa-8800-0000-0000-000000000005';
  v_no_nid     uuid := 'aaaaaaaa-8800-0000-0000-000000000006';
  v_case1      uuid;
  v_case2      uuid;
  v_case3      uuid;
  v_case_exp   uuid;
  v_rec        public.pi_records;
  v_cnt        int;
  v_caught     boolean;
begin
  -- 0) เตรียม auth.users + app_users
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at) values
    (v_head,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't880_head@example.local',     '', now(), now(), now()),
    (v_owner,    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't880_owner@example.local',    '', now(), now(), now()),
    (v_nurse_b,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't880_nurse_b@example.local',  '', now(), now(), now()),
    (v_nurse_a,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't880_nurse_a@example.local',  '', now(), now(), now()),
    (v_inactive, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't880_inactive@example.local', '', now(), now(), now()),
    (v_no_nid,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't880_no_nid@example.local',   '', now(), now(), now())
  on conflict (id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (v_head,     v_org, 't880_head',     'head',  'N880_H',  'หัวหน้า 880',    true),
    (v_owner,    v_org, 't880_owner',    'nurse', 'N880_O',  'พยาบาลเจ้าของ',   true),
    (v_nurse_b,  v_org, 't880_nurse_b',  'nurse', 'N880_B',  'พยาบาล B',       true),
    (v_nurse_a,  v_org, 't880_nurse_a',  'nurse', 'N880_A',  'พยาบาล A',       true),
    (v_inactive, v_org, 't880_inactive', 'nurse', 'N880_O',  'พยาบาลปิดบัญชี', false),
    (v_no_nid,   v_org, 't880_no_nid',   'nurse', null,      'บัญชีไร้รหัส',    true)
  on conflict (id) do nothing;

  -- สลับเป็น role authenticated
  perform set_config('role', 'authenticated', true);

  -- ── กรณี 1: หัวหน้าเพิ่มเคส (เจ้าของคือ N880_O) → โอนชั่วคราวให้ B ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_head::text, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, nurse_id, an, hn, pt_name, admit_date, diseases, hapi)
  values (v_org::text, 'N880_O', 'AN880-01', 'HN880-01', 'ผู้ป่วยทดสอบ 1', current_date, '["pi"]'::jsonb, '{}'::jsonb)
  returning id into v_case1;

  v_rec := public.pi_transfer(v_case1, 'temp', 'N880_B', now() + interval '2 days', null, 'ลาพักร้อน');
  if v_rec.nurse_id <> 'N880_B' then
    raise exception 'FAIL #1: expected nurse_id=N880_B, got %', v_rec.nurse_id;
  end if;
  if coalesce(current_setting('app.pi_xfer', true), '') <> 'off' then
    raise exception 'FAIL #1: app.pi_xfer not reset to off';
  end if;
  raise notice 'PASS #1: หัวหน้าเพิ่มเคสและโอนชั่วคราวให้ B สำเร็จ (app.pi_xfer=off)';

  -- ── กรณี 2: B ดู / แก้ / บันทึกประเมินรายวัน ได้ ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse_b::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case1;
  if v_cnt <> 1 then
    raise exception 'FAIL #2a: B cannot view temp-transferred case';
  end if;
  update public.pi_records
     set note = 'B ดูแลชั่วคราว'
   where id = v_case1;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then
    raise exception 'FAIL #2b: B cannot update temp-transferred case';
  end if;
  insert into public.pi_daily (org_owner_id, record_id, d, nurse_id, braden)
  values (v_org::text, v_case1, current_date, 'N880_B', 18);
  raise notice 'PASS #2: B ดู/แก้/บันทึกประเมินรายวันได้';

  -- ── กรณี 3: B ลบเคส → 0 แถว ──
  delete from public.pi_records where id = v_case1;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then
    raise exception 'FAIL #3: B deleted % rows (expected 0)', v_cnt;
  end if;
  raise notice 'PASS #3: B ลบเคสได้ 0 แถว';

  -- ── กรณี 4: B โอนชั่วคราว/ถาวรต่อให้ A → forbidden_transfer ──
  v_caught := false;
  begin
    perform public.pi_transfer(v_case1, 'temp', 'N880_A', now() + interval '1 day', null, 'โอนต่อ');
  exception when others then
    if sqlerrm like '%forbidden_transfer%' then v_caught := true; else raise; end if;
  end;
  if not v_caught then
    raise exception 'FAIL #4a: B was allowed to temp-transfer to A';
  end if;

  v_caught := false;
  begin
    perform public.pi_transfer(v_case1, 'permanent', 'N880_A', null, null, 'โอนถาวรต่อ');
  exception when others then
    if sqlerrm like '%forbidden_transfer%' then v_caught := true; else raise; end if;
  end;
  if not v_caught then
    raise exception 'FAIL #4b: B was allowed to permanent-transfer to A';
  end if;
  raise notice 'PASS #4: B โอนชั่วคราว/ถาวรต่อให้ A ถูกปฏิเสธด้วย forbidden_transfer';

  -- ── กรณี 6 (ตรวจก่อนคืนเคส): เจ้าของเดิม (พยาบาล) ลบระหว่างโอนชั่วคราวค้างอยู่ → 0 แถว ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case1;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then
    raise exception 'FAIL #6: original owner deleted % rows during active temp transfer (expected 0)', v_cnt;
  end if;
  raise notice 'PASS #6: เจ้าของเดิมลบระหว่างโอนชั่วคราวค้างอยู่ได้ 0 แถว';

  -- ── กรณี 9: A (ไม่เกี่ยวข้อง) ดู/แก้/ลบ/โอน → 0 ทุกข้อ + forbidden_transfer ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse_a::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.pi_records where id = v_case1;
  if v_cnt <> 0 then raise exception 'FAIL #9a: unrelated A viewed case'; end if;
  update public.pi_records set pt_name = 'hack' where id = v_case1;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL #9b: unrelated A updated case'; end if;
  delete from public.pi_records where id = v_case1;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL #9c: unrelated A deleted case'; end if;
  v_caught := false;
  begin
    perform public.pi_transfer(v_case1, 'return', null, null, null, 'แอบคืน');
  exception when others then
    if sqlerrm like '%forbidden_transfer%' then v_caught := true; else raise; end if;
  end;
  if not v_caught then raise exception 'FAIL #9d: unrelated A called return'; end if;
  raise notice 'PASS #9: A (ไม่เกี่ยวข้อง) ดู/แก้/ลบ=0 และโอน/คืน=forbidden_transfer';

  -- ── กรณี 5: B return ก่อนกำหนด → สำเร็จ · เจ้าของกลับเป็นคนเดิม ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse_b::text, 'role', 'authenticated')::text, true);
  v_rec := public.pi_transfer(v_case1, 'return', null, null, null, 'คืนก่อนกำหนด');
  if v_rec.nurse_id <> 'N880_O' or (v_rec.hapi ? 'tempTransfer') then
    raise exception 'FAIL #5: return did not restore N880_O / clear tempTransfer';
  end if;
  raise notice 'PASS #5: B คืนเคสก่อนกำหนดสำเร็จ เจ้าของกลับเป็น N880_O';

  -- ── กรณี 7: เจ้าของเดิมลบหลังเรียกคืนแล้ว → 1 แถว ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case1;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then
    raise exception 'FAIL #7: original owner after return deleted % rows (expected 1)', v_cnt;
  end if;
  raise notice 'PASS #7: เจ้าของเดิมลบหลังเรียกคืนแล้วได้ 1 แถว';

  -- ── กรณี 8: โอนถาวรให้ B → B ลบ → 1 แถว ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_head::text, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, nurse_id, an, hn, pt_name, admit_date, diseases, hapi)
  values (v_org::text, 'N880_O', 'AN880-02', 'HN880-02', 'ผู้ป่วยทดสอบ 2', current_date, '["pi"]'::jsonb, '{}'::jsonb)
  returning id into v_case2;

  v_rec := public.pi_transfer(v_case2, 'permanent', 'N880_B', null, null, 'ย้ายเวรรับผิดชอบถาวร');
  if v_rec.nurse_id <> 'N880_B' then
    raise exception 'FAIL #8a: permanent transfer failed';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse_b::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case2;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then
    raise exception 'FAIL #8b: permanent owner B deleted % rows (expected 1)', v_cnt;
  end if;
  raise notice 'PASS #8: โอนถาวรให้ B แล้ว B ลบได้ 1 แถว';

  -- ── กรณี 10: หัวหน้าลบได้ทุกสถานะ (แม้มีโอนชั่วคราวค้างอยู่) → 1 แถว ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_head::text, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, nurse_id, an, hn, pt_name, admit_date, diseases, hapi)
  values (v_org::text, 'N880_O', 'AN880-03', 'HN880-03', 'ผู้ป่วยทดสอบ 3', current_date, '["pi"]'::jsonb, '{}'::jsonb)
  returning id into v_case3;
  perform public.pi_transfer(v_case3, 'temp', 'N880_B', now() + interval '2 days', null, 'ทดสอบหัวหน้าลบ');

  delete from public.pi_records where id = v_case3;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then
    raise exception 'FAIL #10: head deleted % rows during active temp transfer (expected 1)', v_cnt;
  end if;
  raise notice 'PASS #10: หัวหน้าลบเคสได้ทุกสถานะ (1 แถว)';

  -- ── Edge Cases เพิ่มเติม: หมดเวลาแต่ยังไม่ auto_return / active=false / nurse_id=null ──
  reset role;
  perform set_config('app.pi_xfer', 'on', true);
  insert into public.pi_records (org_owner_id, nurse_id, an, hn, pt_name, admit_date, diseases, hapi)
  values (
    v_org::text, 'N880_B', 'AN880-04', 'HN880-04', 'ผู้ป่วยหมดเวลาโอน', current_date, '["pi"]'::jsonb,
    jsonb_build_object('tempTransfer', jsonb_build_object('from', 'N880_O', 'to', 'N880_B', 'untilAt', to_char((now() - interval '1 hour') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')))
  )
  returning id into v_case_exp;
  perform set_config('app.pi_xfer', 'off', true);
  perform set_config('role', 'authenticated', true);

  -- B (หมดเวลาแล้ว) ลบไม่ได้ และ return ไม่ได้
  perform set_config('request.jwt.claims', json_build_object('sub', v_nurse_b::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case_exp;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL Edge-1: expired temp recipient B deleted case'; end if;

  -- active=false และ nurse_id=null ลบไม่ได้
  perform set_config('request.jwt.claims', json_build_object('sub', v_inactive::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case_exp;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL Edge-2: inactive user deleted case'; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_no_nid::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case_exp;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL Edge-3: null nurse_id user deleted case'; end if;

  -- เจ้าของเดิม (N880_O) ลบได้เมื่อโอนชั่วคราวหมดเวลาแล้วแม้ยังไม่ auto_return
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner::text, 'role', 'authenticated')::text, true);
  delete from public.pi_records where id = v_case_exp;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL Edge-4: original owner could not delete after temp expiry'; end if;
  raise notice 'PASS Edge Cases: หมดเวลาโอนชั่วคราว + active=false + nurse_id=null ผ่านครบ';

  raise notice 'ALL test_880.sql CHECKS PASSED';
end $t880$;

rollback;
