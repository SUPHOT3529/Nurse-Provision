-- ═══════════════════════════════════════════════════════════════════════════
-- ชุดทดสอบเกณฑ์ผ่าน งาน 5: ช่องอีเมลผู้รับผิดชอบเอกสาร KPI + สิทธิ์ไฟล์ Drive รายเอกสาร
-- วิธีใช้: รันใน Supabase SQL Editor หลังรัน setup.sql -> part1_hardening -> part1_case_access -> part1_kpi_editor_emails_2569-12.sql
-- รันใน BEGIN ... ROLLBACK ไม่ทิ้งข้อมูลทดสอบ
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $t5$
declare
  v_org_a   uuid := '11111111-1111-1111-1111-111111111111';
  v_org_b   uuid := '22222222-2222-2222-2222-222222222222';
  v_head_a  uuid := 'aaaaaaaa-5000-0000-0000-000000000001';
  v_n_dm    uuid := 'aaaaaaaa-5000-0000-0000-000000000002';
  v_n_ic    uuid := 'aaaaaaaa-5000-0000-0000-000000000003';
  v_n_other uuid := 'aaaaaaaa-5000-0000-0000-000000000004';
  v_n_orgb  uuid := 'bbbbbbbb-5000-0000-0000-000000000001';
  v_cnt     int;
  v_emails  text[];
begin
  -- 0) สร้าง auth.users ก่อน public.app_users (ไม่ชน FK app_users_id_fkey)
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at) values
    (v_head_a,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't5_head_a@example.local',  '', now(), now(), now()),
    (v_n_dm,    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't5_n_dm@example.local',    '', now(), now(), now()),
    (v_n_ic,    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't5_n_ic@example.local',    '', now(), now(), now()),
    (v_n_other, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't5_n_other@example.local', '', now(), now(), now()),
    (v_n_orgb,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 't5_n_orgb@example.local',  '', now(), now(), now())
  on conflict (id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (v_head_a,  v_org_a, 't5_head_a',  'head',  'T5_H',  'หัวหน้า A',    true),
    (v_n_dm,    v_org_a, 't5_n_dm',    'nurse', 'T5_DM', 'พยาบาล DM',   true),
    (v_n_ic,    v_org_a, 't5_n_ic',    'nurse', 'T5_IC', 'พยาบาล IC',   true),
    (v_n_other, v_org_a, 't5_n_other', 'nurse', 'T5_O',  'พยาบาลทั่วไป', true),
    (v_n_orgb,  v_org_b, 't5_n_orgb',  'nurse', 'T5_B1', 'พยาบาล B',    true)
  on conflict (id) do nothing;

  -- 1) หัวหน้า A มอบหมายผู้รับผิดชอบ dm = T5_DM, ic = T5_IC และบันทึกอีเมล
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_head_a::text, 'role', 'authenticated')::text, true);

  perform public.kpi_doc_owners_set('dm', array['T5_DM']);
  perform public.kpi_doc_owners_set('ic', array['T5_IC']);
  perform public.kpi_doc_editor_email_set('T5_DM', '  Nurse.DM@Gmail.com  ');
  perform public.kpi_doc_editor_email_set('T5_IC', 'nurse.ic@gmail.com');

  select count(*) into v_cnt from public.kpi_doc_editor_emails where org_owner_id = v_org_a::text;
  assert v_cnt = 2, format('FAIL #1a: head A expected 2 emails, got %s', v_cnt);

  -- ตรวจ normalize เป็นตัวพิมพ์เล็ก + ตัดช่องว่าง
  select count(*) into v_cnt from public.kpi_doc_editor_emails
   where org_owner_id = v_org_a::text and nurse_id = 'T5_DM' and email = 'nurse.dm@gmail.com';
  assert v_cnt = 1, 'FAIL #1b: email not lower/trimmed';
  raise notice 'PASS #1: head A saved and normalized editor emails (count=2)';

  -- 2) พยาบาลทั่วไป select ตาราง kpi_doc_editor_emails ได้ 0 แถว และ insert/update/delete ไม่ได้
  perform set_config('request.jwt.claims', json_build_object('sub', v_n_other::text, 'role', 'authenticated')::text, true);
  select count(*) into v_cnt from public.kpi_doc_editor_emails;
  assert v_cnt = 0, format('FAIL #2a: nurse saw %s rows in kpi_doc_editor_emails', v_cnt);

  begin
    insert into public.kpi_doc_editor_emails (org_owner_id, nurse_id, email)
    values (v_org_a::text, 'T5_O', 'hack@gmail.com');
    raise exception 'FAIL #2b: nurse inserted into kpi_doc_editor_emails';
  exception when insufficient_privilege then
    null;
  end;

  update public.kpi_doc_editor_emails set email = 'hack2@gmail.com' where nurse_id = 'T5_DM';
  get diagnostics v_cnt = row_count;
  assert v_cnt = 0, 'FAIL #2c: nurse updated kpi_doc_editor_emails';

  delete from public.kpi_doc_editor_emails where nurse_id = 'T5_DM';
  get diagnostics v_cnt = row_count;
  assert v_cnt = 0, 'FAIL #2d: nurse deleted kpi_doc_editor_emails';

  begin
    perform public.kpi_doc_editor_email_set('T5_O', 'hack3@gmail.com');
    raise exception 'FAIL #2e: nurse called kpi_doc_editor_email_set';
  exception when others then
    assert sqlerrm like '%forbidden_exec_only%', format('FAIL #2e wrong error: %s', sqlerrm);
  end;
  raise notice 'PASS #2: regular nurse cannot select/insert/update/delete or call kpi_doc_editor_email_set';

  -- 3) หัวหน้าองค์กร A ตั้งอีเมลให้พยาบาลองค์กร B ไม่ได้
  perform set_config('request.jwt.claims', json_build_object('sub', v_head_a::text, 'role', 'authenticated')::text, true);
  begin
    perform public.kpi_doc_editor_email_set('T5_B1', 'cross.org@gmail.com');
    raise exception 'FAIL #3: head A set email for org B nurse';
  exception when others then
    assert sqlerrm like '%nurse_not_in_org%', format('FAIL #3 wrong error: %s', sqlerrm);
  end;
  raise notice 'PASS #3: head A blocked from setting email for org B nurse (nurse_not_in_org)';

  -- 4) authenticated เรียก kpi_doc_editor_emails_for ไม่ได้ (permission denied)
  begin
    perform * from public.kpi_doc_editor_emails_for(v_org_a::text, 'dm');
    raise exception 'FAIL #4: authenticated called kpi_doc_editor_emails_for';
  exception when insufficient_privilege then
    raise notice 'PASS #4: authenticated denied calling kpi_doc_editor_emails_for';
  end;

  -- 5) service_role เรียก kpi_doc_editor_emails_for ได้ และแยกตาม perm_key (dm ไม่คืนอีเมลของ ic)
  reset role;
  perform set_config('role', 'service_role', true);

  select coalesce(array_agg(email), array[]::text[])
    into v_emails
    from public.kpi_doc_editor_emails_for(v_org_a::text, 'dm');
  assert v_emails = array['nurse.dm@gmail.com'], format('FAIL #5a: dm emails=%s', v_emails);
  assert not ('nurse.ic@gmail.com' = any(v_emails)), 'FAIL #5b: ic email leaked into dm';

  select coalesce(array_agg(email), array[]::text[])
    into v_emails
    from public.kpi_doc_editor_emails_for(v_org_a::text, 'ic');
  assert v_emails = array['nurse.ic@gmail.com'], format('FAIL #5c: ic emails=%s', v_emails);
  raise notice 'PASS #5: service_role kpi_doc_editor_emails_for isolated by perm_key (dm=% / ic=%)', array['nurse.dm@gmail.com'], v_emails;

  -- 6) ลบอีเมลด้วยการส่งค่าว่าง + ตรวจคอลัมน์ ward_files.perm_key
  reset role;
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_head_a::text, 'role', 'authenticated')::text, true);
  perform public.kpi_doc_editor_email_set('T5_DM', '');
  select count(*) into v_cnt from public.kpi_doc_editor_emails where org_owner_id = v_org_a::text and nurse_id = 'T5_DM';
  assert v_cnt = 0, 'FAIL #6a: empty email did not delete row';

  select count(*) into v_cnt
    from information_schema.columns
   where table_schema = 'public' and table_name = 'ward_files' and column_name = 'perm_key';
  assert v_cnt = 1, 'FAIL #6b: ward_files.perm_key missing';
  raise notice 'PASS #6: empty email deletes row & ward_files.perm_key exists';
end $t5$;

rollback;
