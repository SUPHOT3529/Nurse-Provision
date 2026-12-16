-- ═══════════════════════════════════════════════════════════════════════════
-- ชุดทดสอบ A-02b + R-09 (G1–G13): Trigger ป้องกัน app_users & username_directory
-- และตรวจสอบการทำงานของ trigger หลัง revoke EXECUTE จาก authenticated
-- รันใน BEGIN ... ROLLBACK ไม่ทิ้งข้อมูลทดสอบ
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $t881g$
declare
  v_org       uuid := '11111111-8810-0000-0000-000000000001'; -- admin1 (เจ้าของ org)
  v_admin2    uuid := 'aaaaaaaa-8810-0000-0000-000000000002'; -- admin2
  v_head      uuid := 'aaaaaaaa-8810-0000-0000-000000000003'; -- head
  v_nurse     uuid := 'aaaaaaaa-8810-0000-0000-000000000004'; -- nurse
  v_boot_org  uuid := '22222222-8810-0000-0000-000000000001'; -- ผู้ใช้ใหม่ org ว่าง (bootstrap)
  v_case_id   uuid;
  v_cnt       int;
  v_caught    boolean;
begin
  -- 0) เตรียม auth.users, app_users, username_directory
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at) values
    (v_org,      '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'g_owner@org.local',  '', now(), now(), now()),
    (v_admin2,   '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'g_admin2@org.local', '', now(), now(), now()),
    (v_head,     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'g_head@org.local',   '', now(), now(), now()),
    (v_nurse,    '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'g_nurse@org.local',  '', now(), now(), now()),
    (v_boot_org, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'g_boot@org.local',   '', now(), now(), now())
  on conflict (id) do nothing;

  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (v_org,    v_org, 'g_owner',  'admin', null,     'เจ้าของหอ',   true),
    (v_admin2, v_org, 'g_admin2', 'admin', null,     'แอดมิน 2',    true),
    (v_head,   v_org, 'g_head',   'head',  'N881_H', 'หัวหน้า 881', true),
    (v_nurse,  v_org, 'g_nurse',  'nurse', 'N881_N', 'พยาบาล 881',  true)
  on conflict (id) do nothing;

  insert into public.username_directory (username_lower, email, org_owner_id) values
    ('g_owner',  'g_owner@org.local',  v_org),
    ('g_admin2', 'g_admin2@org.local', v_org),
    ('g_head',   'g_head@org.local',   v_org),
    ('g_nurse',  'g_nurse@org.local',  v_org)
  on conflict (username_lower) do nothing;

  insert into public.nurse_schedule_data (user_id, data) values (v_org, '{}'::jsonb), (v_boot_org, '{}'::jsonb)
  on conflict (user_id) do nothing;

  perform set_config('role', 'authenticated', true);

  -- ── G1: admin2 update role / active ของ admin1 (เจ้าของ org) -> exception ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin2::text, 'role', 'authenticated')::text, true);
  v_caught := false;
  begin
    update public.app_users set role = 'nurse' where id = v_org;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G1a: admin2 changed owner role'; end if;

  v_caught := false;
  begin
    update public.app_users set active = false where id = v_org;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G1b: admin2 deactivated owner'; end if;
  raise notice 'PASS G1: admin2 update role/active of owner -> exception';

  -- ── G2: admin2 update username ของ admin1 -> exception ──
  v_caught := false;
  begin
    update public.app_users set username = 'hijacked_owner' where id = v_org;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G2: admin2 changed owner username'; end if;
  raise notice 'PASS G2: admin2 update username of owner -> exception';

  -- ── G3: admin update role / active ของตัวเอง -> exception ──
  v_caught := false;
  begin
    update public.app_users set role = 'nurse' where id = v_admin2;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G3a: admin changed own role'; end if;

  v_caught := false;
  begin
    update public.app_users set active = false where id = v_admin2;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G3b: admin deactivated self'; end if;
  raise notice 'PASS G3: admin update own role/active -> exception';

  -- ── G4: admin update username / display_name ของตัวเอง -> สำเร็จ ──
  update public.app_users
     set username = 'g_admin2_renamed', display_name = 'แอดมิน 2 ใหม่'
   where id = v_admin2;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G4: admin could not update own username/display_name'; end if;
  raise notice 'PASS G4: admin update own username/display_name -> OK';

  -- ── G5: admin update role nurse -> head -> สำเร็จ ──
  update public.app_users set role = 'head' where id = v_nurse;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G5: admin could not change nurse -> head'; end if;
  update public.app_users set role = 'nurse' where id = v_nurse; -- คืนค่าเดิม
  raise notice 'PASS G5: admin update nurse -> head -> OK';

  -- ── G6: admin update role nurse -> admin -> exception ──
  v_caught := false;
  begin
    update public.app_users set role = 'admin' where id = v_nurse;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G6: admin promoted nurse to admin'; end if;
  raise notice 'PASS G6: admin promote nurse -> admin -> exception';

  -- ── G7: admin delete แถวของ admin อื่น / ของตัวเอง -> exception ──
  v_caught := false;
  begin
    delete from public.app_users where id = v_org;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G7a: admin2 deleted owner'; end if;

  v_caught := false;
  begin
    delete from public.app_users where id = v_admin2;
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G7b: admin2 deleted self'; end if;
  raise notice 'PASS G7: admin delete other admin / self -> exception';

  -- ── G8: admin2 แก้ email / ลบแถว username_directory ของ admin1 -> exception ──
  v_caught := false;
  begin
    update public.username_directory set email = 'evil@org.local' where username_lower = 'g_owner';
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G8a: admin2 updated owner username_directory email'; end if;

  v_caught := false;
  begin
    delete from public.username_directory where username_lower = 'g_owner';
  exception when others then v_caught := true; end;
  if not v_caught then raise exception 'FAIL G8b: admin2 deleted owner username_directory row'; end if;
  raise notice 'PASS G8: admin2 update/delete owner username_directory -> exception';

  -- ── G9: admin ลบ + เพิ่มแถว username_directory ของตัวเอง (เปลี่ยนชื่อผู้ใช้ตัวเอง) -> สำเร็จ ──
  delete from public.username_directory where username_lower = 'g_admin2';
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G9a: admin could not delete own username_directory row'; end if;
  insert into public.username_directory (username_lower, email, org_owner_id)
  values ('g_admin2_renamed', 'g_admin2@org.local', v_org);
  raise notice 'PASS G9: admin replace own username_directory row -> OK';

  -- ── G10: ผู้ใช้ใหม่ (org ว่าง) bootstrap insert app_users role=admin ของตัวเอง -> สำเร็จ ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_boot_org::text, 'role', 'authenticated')::text, true);
  insert into public.app_users (id, org_owner_id, username, role, display_name, active)
  values (v_boot_org, v_boot_org, 'g_boot_admin', 'admin', 'แอดมินใหม่', true);
  raise notice 'PASS G10: new org owner bootstrap insert role=admin -> OK';

  -- ── G11: head update app_users -> 0 แถว (RLS เดิม) ──
  perform set_config('request.jwt.claims', json_build_object('sub', v_head::text, 'role', 'authenticated')::text, true);
  update public.app_users set display_name = 'head_hack' where id = v_nurse;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL G11: head updated % rows in app_users (expected 0)', v_cnt; end if;
  raise notice 'PASS G11: head update app_users -> 0 rows (RLS intact)';

  -- ── G12: service_role (auth.uid() null) update admin -> สำเร็จ ──
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('role', 'service_role', true);
  update public.app_users set display_name = 'เจ้าของหอ (service_role)' where id = v_org;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G12: service_role could not update admin row'; end if;
  raise notice 'PASS G12: service_role (auth.uid() is null) update admin -> OK';

  -- ── G13: insert/update pi_records, pi_daily, app_users ทำงานปกติหลัง revoke EXECUTE trigger functions ──
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_head::text, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, nurse_id, an, hn, pt_name, admit_date)
  values (v_org::text, 'N881_N', 'AN881-G13', 'HN881-G13', 'ผู้ป่วยทดสอบ G13', current_date)
  returning id into v_case_id;

  update public.pi_records set note = 'updated_g13' where id = v_case_id;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G13a: pi_records update failed after trigger revoke'; end if;

  insert into public.pi_daily (org_owner_id, record_id, d, nurse_id, braden)
  values (v_org::text, v_case_id, current_date, 'N881_N', 18);

  update public.pi_daily set braden = 19 where record_id = v_case_id and d = current_date;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G13b: pi_daily update failed (pi_touch trigger check)'; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_admin2::text, 'role', 'authenticated')::text, true);
  update public.app_users set display_name = 'พยาบาล 881 อัปเดต' where id = v_nurse;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 1 then raise exception 'FAIL G13c: app_users update failed after trigger revoke'; end if;
  raise notice 'PASS G13: pi_records, pi_daily, app_users insert/update work cleanly after trigger EXECUTE revoke';

  raise notice 'ALL 13 test_881_account_guard.sql CHECKS PASSED';
end $t881g$;

rollback;
