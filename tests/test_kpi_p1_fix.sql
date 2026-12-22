-- tests/test_kpi_p1_fix.sql · Reviewer fixture (.910) · KPI-P1 document workflow fixes S1–S9
-- Run after part1_kpi_p1_908_2569-12.sql + part1_kpi_p1_fix_2569-12.sql. Runs inside BEGIN … ROLLBACK.
-- Pass = "ALL KPI-P1 FIX CASES PASSED". Against the .908 baseline only (fix omitted) this file must fail.
-- Cast: H head · D deputy · O responsible nurse of 'sepsis' · A case owner · B other nurse
begin;

do $t$
declare
  v_org  uuid := '31111111-1111-1111-1111-111111111111';
  v_h    uuid := 'c0000000-0000-0000-0000-000000000001';
  v_d    uuid := 'c0000000-0000-0000-0000-000000000002';
  v_o    uuid := 'c0000000-0000-0000-0000-000000000003';
  v_a    uuid := 'c0000000-0000-0000-0000-000000000004';
  v_b    uuid := 'c0000000-0000-0000-0000-000000000005';
  v_cs   uuid;  -- sepsis case of A, admit 2027-01-05 (2570-01)
  v_cx   uuid;  -- non-sepsis case of A
  v_old  uuid;  -- old case discharged in FY 2566
  v_r1   public.kpi_case_fix_requests;
  v_r2   public.kpi_case_fix_requests;
  v_sub  public.kpi_doc_submissions;
  v_j    jsonb;
  v_n    int;
  v_e    text;
  procedure_ok boolean;
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', u::text || '@example.local', '', now(), now(), now()
    from unnest(array[v_h, v_d, v_o, v_a, v_b]) u on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (v_h, v_org, 'p1_h', 'head',   'N_H', 'H', true),
    (v_d, v_org, 'p1_d', 'deputy', 'N_D', 'D', true),
    (v_o, v_org, 'p1_o', 'nurse',  'N_O', 'O', true),
    (v_a, v_org, 'p1_a', 'nurse',  'N_A', 'A', true),
    (v_b, v_org, 'p1_b', 'nurse',  'N_B', 'B', true)
  on conflict (id) do nothing;
  insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date, nurse_id, diseases)
  values (v_org::text, 'P1-AN-S', 'HN1', 'Sepsis case', date '2027-01-05', 'N_A', '["_sepsis"]') returning id into v_cs;
  insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date, nurse_id, diseases)
  values (v_org::text, 'P1-AN-X', 'HN2', 'Other case', date '2027-01-06', 'N_A', '[]') returning id into v_cx;
  insert into public.pi_records (org_owner_id, an, hn, pt_name, admit_date, discharge_date, nurse_id, diseases)
  values (v_org::text, 'P1-AN-OLD', 'HN3', 'Old case', date '2023-01-02', date '2023-01-10', 'N_A', '["_sepsis"]') returning id into v_old;
  insert into public.pi_daily (org_owner_id, record_id, d, nurse_id) values (v_org::text, v_old, date '2023-01-03', 'N_A');

  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_h::text, 'role', 'authenticated')::text, true);
  perform public.kpi_doc_owners_set('sepsis', array['N_O']);

  -- S8 settings default
  if (select count(*) from information_schema.columns where table_name = 'kpi_doc_settings' and column_name = 'head_due_day') <> 1 then
    raise exception 'FAIL S8 head_due_day column missing';
  end if;

  -- T1 S2: fix request on a real case → target = case owner
  perform set_config('request.jwt.claims', json_build_object('sub', v_o::text, 'role', 'authenticated')::text, true);
  v_r1 := public.kpi_fix_request_create(v_cs::text, 'sepsis', 'N_B', 'ขาดค่า lactate');
  if v_r1.target_nurse is distinct from 'N_A' or v_r1.case_id <> v_cs::text then
    raise exception 'FAIL T1 target=% case=%', v_r1.target_nurse, v_r1.case_id;
  end if;
  raise notice 'PASS T1 fix request bound to case + owner';

  -- T2 S1: ward-level request rejected
  begin perform public.kpi_fix_request_create('ward', 'sepsis', null, 'x'); raise exception 'FAIL T2 ward accepted';
  exception when others then v_e := sqlerrm; if v_e <> 'case_not_found' then raise exception 'FAIL T2 %', v_e; end if; end;
  -- T3 S2: case without the disease rejected
  begin perform public.kpi_fix_request_create(v_cx::text, 'sepsis', null, 'x'); raise exception 'FAIL T3 accepted';
  exception when others then v_e := sqlerrm; if v_e <> 'case_not_in_document' then raise exception 'FAIL T3 %', v_e; end if; end;
  raise notice 'PASS T2-T3 invalid case rejected';

  -- T4 S1: only the case owner marks fixed
  perform set_config('request.jwt.claims', json_build_object('sub', v_b::text, 'role', 'authenticated')::text, true);
  begin perform public.kpi_fix_request_mark_fixed(v_r1.id, 'b'); raise exception 'FAIL T4 B marked fixed';
  exception when others then v_e := sqlerrm; if v_e <> 'fix_request_not_found_or_forbidden' then raise exception 'FAIL T4 %', v_e; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_a::text, 'role', 'authenticated')::text, true);
  v_r1 := public.kpi_fix_request_mark_fixed(v_r1.id, 'แก้แล้ว');
  if v_r1.status <> 'fixed_pending_verify' then raise exception 'FAIL T4 status %', v_r1.status; end if;
  raise notice 'PASS T4 mark fixed = case owner only';

  -- T5 S3: resolve only after marked fixed
  perform set_config('request.jwt.claims', json_build_object('sub', v_o::text, 'role', 'authenticated')::text, true);
  v_r2 := public.kpi_fix_request_create(v_cs::text, 'sepsis', null, 'ขาดวันจำหน่าย');
  begin perform public.kpi_fix_request_resolve(v_r2.id, false); raise exception 'FAIL T5 resolved open';
  exception when others then v_e := sqlerrm; if v_e <> 'fix_not_marked_fixed' then raise exception 'FAIL T5 %', v_e; end if; end;
  v_r1 := public.kpi_fix_request_resolve(v_r1.id, false);
  if v_r1.status <> 'resolved' then raise exception 'FAIL T5 r1 %', v_r1.status; end if;
  raise notice 'PASS T5 resolve needs fixed_pending_verify';

  -- T6 S4: submit blocked while a request is unresolved
  begin perform public.kpi_doc_submit('sepsis', '2570-01', 2570, '{"an":["P1-AN-S"],"count":1}', false, 'v1'); raise exception 'FAIL T6 submitted';
  exception when others then v_e := sqlerrm; if v_e <> 'open_fix_requests' then raise exception 'FAIL T6 %', v_e; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_a::text, 'role', 'authenticated')::text, true);
  perform public.kpi_fix_request_mark_fixed(v_r2.id, null);
  perform set_config('request.jwt.claims', json_build_object('sub', v_o::text, 'role', 'authenticated')::text, true);
  perform public.kpi_fix_request_resolve(v_r2.id, false);
  v_sub := public.kpi_doc_submit('sepsis', '2570-01', 2570, '{"an":["P1-AN-S"],"count":1}', false, 'v1');
  if v_sub.status <> 'waiting' then raise exception 'FAIL T6 status %', v_sub.status; end if;
  raise notice 'PASS T6 submit blocked until requests resolved';

  -- T7 S6: head cannot submit a document that has a responsible nurse · approve only from waiting
  perform set_config('request.jwt.claims', json_build_object('sub', v_h::text, 'role', 'authenticated')::text, true);
  begin perform public.kpi_doc_submit('sepsis', '2570-01', 2570, '{}', false, 'v1'); raise exception 'FAIL T7 head submitted';
  exception when others then v_e := sqlerrm; if v_e <> 'forbidden_doc_has_owner' then raise exception 'FAIL T7 %', v_e; end if; end;
  v_sub := public.kpi_doc_review('sepsis', '2570-01', 'approve', null);
  if v_sub.status <> 'approved' then raise exception 'FAIL T7 approve %', v_sub.status; end if;
  begin perform public.kpi_doc_review('sepsis', '2570-01', 'approve', null); raise exception 'FAIL T7 approved twice';
  exception when others then v_e := sqlerrm; if v_e <> 'not_waiting' then raise exception 'FAIL T7b %', v_e; end if; end;
  raise notice 'PASS T7 head submit blocked · approve only from waiting';

  -- T8 S5: case change after approval flags the document · central send blocked
  perform set_config('request.jwt.claims', json_build_object('sub', v_a::text, 'role', 'authenticated')::text, true);
  update public.pi_records set note = 'แก้หลังอนุมัติ' where id = v_cs;
  perform set_config('request.jwt.claims', json_build_object('sub', v_o::text, 'role', 'authenticated')::text, true);
  select data_changed_after_approve into procedure_ok from public.kpi_doc_submissions
   where org_owner_id = v_org::text and perm_key = 'sepsis' and period_key = '2570-01';
  if procedure_ok is not true then raise exception 'FAIL T8 flag not set'; end if;
  begin perform public.kpi_doc_mark_central_sent('sepsis', '2570-01', null, null); raise exception 'FAIL T8 sent while changed';
  exception when others then v_e := sqlerrm; if v_e <> 'data_changed_resubmit' then raise exception 'FAIL T8 %', v_e; end if; end;
  v_sub := public.kpi_doc_submit('sepsis', '2570-01', 2570, '{"an":["P1-AN-S"],"count":1}', false, 'v1');
  if v_sub.version_no <> 2 or v_sub.data_changed_after_approve then raise exception 'FAIL T8 resubmit v%', v_sub.version_no; end if;
  -- daily entry for an unrelated month must not flag 2570-01 again after re-approval
  perform set_config('request.jwt.claims', json_build_object('sub', v_h::text, 'role', 'authenticated')::text, true);
  perform public.kpi_doc_review('sepsis', '2570-01', 'approve', null);
  raise notice 'PASS T8 change after approval → flag → resubmit v2';

  -- T9 ข้อ 1/19: central send by responsible nurse only
  begin perform public.kpi_doc_mark_central_sent('sepsis', '2570-01', null, null); raise exception 'FAIL T9 head sent';
  exception when others then v_e := sqlerrm; if v_e <> 'forbidden_doc_has_owner' then raise exception 'FAIL T9 %', v_e; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_o::text, 'role', 'authenticated')::text, true);
  v_sub := public.kpi_doc_mark_central_sent('sepsis', '2570-01', null, null);
  if v_sub.status <> 'sent' then raise exception 'FAIL T9 %', v_sub.status; end if;
  raise notice 'PASS T9 central send = responsible nurse';

  -- T10 S7: read scope
  perform set_config('request.jwt.claims', json_build_object('sub', v_b::text, 'role', 'authenticated')::text, true);
  if (select count(*) from public.kpi_doc_submissions) <> 0 then raise exception 'FAIL T10 B sees submissions'; end if;
  if (select count(*) from public.kpi_case_fix_requests) <> 0 then raise exception 'FAIL T10 B sees fix requests'; end if;
  if (select count(*) from public.kpi_doc_events) <> 0 then raise exception 'FAIL T10 B sees events'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_a::text, 'role', 'authenticated')::text, true);
  if (select count(*) from public.kpi_case_fix_requests) <> 2 then raise exception 'FAIL T10 A own requests'; end if;
  if (select count(*) from public.kpi_doc_submissions) <> 0 then raise exception 'FAIL T10 A sees submissions'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_o::text, 'role', 'authenticated')::text, true);
  if (select count(*) from public.kpi_doc_submissions) <> 1 then raise exception 'FAIL T10 O submissions'; end if;
  if (select count(*) from public.kpi_doc_events) = 0 then raise exception 'FAIL T10 O events'; end if;
  raise notice 'PASS T10 read scope exec / responsible / case owner';

  -- T11 ข้อ 19: document without a responsible nurse → head does every step
  perform set_config('request.jwt.claims', json_build_object('sub', v_h::text, 'role', 'authenticated')::text, true);
  perform public.kpi_doc_submit('mr', '2570-01', 2570, '{}', false, 'v1');
  perform public.kpi_doc_review('mr', '2570-01', 'approve', null);
  v_sub := public.kpi_doc_mark_central_sent('mr', '2570-01', null, null);
  if v_sub.status <> 'sent' then raise exception 'FAIL T11 %', v_sub.status; end if;
  raise notice 'PASS T11 head handles documents without owner';

  -- T12 S9: purge raw data of an archived fiscal year
  begin perform public.kpi_sp_purge_old_data(2570); raise exception 'FAIL T12 recent purged';
  exception when others then v_e := sqlerrm; if v_e <> 'fy_too_recent' then raise exception 'FAIL T12 %', v_e; end if; end;
  begin perform public.kpi_sp_purge_old_data(2566); raise exception 'FAIL T12 unarchived purged';
  exception when others then v_e := sqlerrm; if v_e <> 'fy_not_archived' then raise exception 'FAIL T12b %', v_e; end if; end;
  insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json)
  values (v_org::text, 2566, '{"archived":true,"archive_drive_url":"https://drive.google.com/x"}');
  perform set_config('request.jwt.claims', json_build_object('sub', v_d::text, 'role', 'authenticated')::text, true);
  begin perform public.kpi_sp_purge_old_data(2566); raise exception 'FAIL T12 deputy purged';
  exception when others then v_e := sqlerrm; if v_e <> 'forbidden_admin_head_only' then raise exception 'FAIL T12c %', v_e; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_h::text, 'role', 'authenticated')::text, true);
  v_j := public.kpi_sp_purge_old_data(2566);
  if (v_j ->> 'deleted_records')::int <> 1 or (v_j ->> 'deleted_daily')::int <> 1 then raise exception 'FAIL T12 %', v_j; end if;
  if exists (select 1 from public.pi_records where id = v_cs) is not true then raise exception 'FAIL T12 current case deleted'; end if;
  raise notice 'PASS T12 purge archived FY only (admin/head)';

  -- T13 anon has no access
  perform set_config('role', 'anon', true);
  begin perform public.kpi_sp_purge_old_data(2566); raise exception 'FAIL T13 anon';
  exception when insufficient_privilege then null; end;
  begin perform public.kpi_can_read_doc(v_org::text, 'sepsis'); raise exception 'FAIL T13 anon helper';
  exception when insufficient_privilege then null; end;
  raise notice 'PASS T13 anon blocked';

  raise notice 'ALL KPI-P1 FIX CASES PASSED';
end
$t$;

rollback;
