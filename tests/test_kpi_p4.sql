-- tests/test_kpi_p4.sql · Reviewer fixture (.925) · part1_kpi_p4_2569-12.sql · BEGIN … ROLLBACK
-- C1 cron core returns expired cases of every ward with no signed-in user, keeps unexpired / broken ones, history kept   C2 staff cannot call the core, the normal button returns only their own ward   C3 schedule registered once
-- L1 only head/admin locks a PDF, only for the approved version, once, Google Drive links only   L2 resubmitting starts a new version without the old PDF, a PDF smuggled in by the sender is dropped   L3 changed data refused, history kept
-- W1 stroke: referred / absconded / dead are outside discharge values, "onset unknown" is not missing · refused treatment still counts
-- Pass = "ALL KPI-P4 SQL CASES PASSED"
begin;
do $t$
declare
  o1 uuid := '61111111-1111-1111-1111-111111111111'; o2 uuid := '62222222-2222-2222-2222-222222222222'; h uuid := 'f0000000-0000-0000-0000-000000000001'; n uuid := 'f0000000-0000-0000-0000-000000000002'; dp uuid := 'f0000000-0000-0000-0000-000000000003';
  c uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()]; u uuid; r jsonb; s public.kpi_doc_submissions; k int; bad text; fid text := '1AbCdEfGhIjKlMnOp'; url text := 'https://drive.google.com/file/d/1AbCdEfGhIjKlMnOp/view';
  st jsonb := '{"type":"Ischemic Stroke (I63)","onset":"2","rtpa":"ได้รับยา rt-PA","swal":"ผ่าน (Normal diet)","pt":"มีข้อห้ามทางการแพทย์","pneu":"N","cauti":"N","pi2":"N","fall":"N"}';
begin
  insert into auth.users (id, email) select x, x::text || '@example.local' from unnest(array[o1,o2,h,n,dp]) x on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o1, o1, 'q_a', 'admin', null, 'A', true), (o2, o2, 'q_a2', 'admin', null, 'A2', true), (h, o1, 'q_h', 'head', 'N_H', 'H', true), (n, o1, 'q_n', 'nurse', 'N_N', 'N', true), (dp, o1, 'q_d', 'deputy', 'N_D', 'D', true);
  insert into public.pi_records (id, org_owner_id, an, pt_name, admit_date, nurse_id, diseases, hapi)
  select c[i], case when i = 2 then o2 else o1 end::text, 'Q' || i, 'x', '2026-12-01', 'N_TO', '["_dm"]', jsonb_build_object('transfers', '[{"mode":"temp"}]'::jsonb, 'tempTransfer', jsonb_build_object('from', 'N_FROM', 'to', 'N_TO', 'untilAt', case i when 3 then to_char(now() + interval '1 day', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') when 4 then 'bad' else '2026-12-02T00:00:00Z' end)) from generate_series(1, 4) i;

  -- C2: ปุ่มเดิมคืนเฉพาะหอตัวเอง
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o2, 'role', 'authenticated')::text, true);
  begin perform public.pi_auto_return_core(null); raise exception 'C2 core callable'; exception when insufficient_privilege then null; end;
  if public.pi_auto_return() <> 1 then raise exception 'C2 own ward'; end if;
  perform set_config('role', 'postgres', true); perform set_config('request.jwt.claims', '{}', true);
  if (select nurse_id from public.pi_records where id = c[1]) <> 'N_TO' or (select nurse_id from public.pi_records where id = c[2]) <> 'N_FROM' then raise exception 'C2 crossed wards'; end if;
  update public.pi_records set hapi = hapi || '{"tempTransfer":{"from":"N_FROM","to":"N_TO","untilAt":"2026-12-02T00:00:00Z"}}', nurse_id = 'N_TO' where id = c[2];
  -- C1: cron (ไม่มีผู้ล็อกอิน)
  if public.pi_auto_return_core(null) <> 2 or public.pi_auto_return_core(null) <> 0 then raise exception 'C1 count'; end if;
  if (select array_agg(nurse_id order by an) from public.pi_records where id = any (c)) <> array['N_FROM', 'N_FROM', 'N_TO', 'N_TO'] then raise exception 'C1 owners'; end if;
  select hapi into r from public.pi_records where id = c[1];
  if r ? 'tempTransfer' or jsonb_array_length(r -> 'transfers') <> 2 or r #>> '{transfers,1,mode}' <> 'auto_return' or r #>> '{transfers,1,from}' <> 'N_TO' then raise exception 'C1 history %', r; end if;
  if coalesce(current_setting('app.pi_xfer', true), '') = 'on' then raise exception 'C1 guard left open'; end if;
  raise notice 'C1 C2 ok';
  if to_regclass('cron.job') is null then raise exception 'C3 no cron stub'; end if;
  execute $q$select count(*) from cron.job where jobname in ('kpi-auto-return', 'kpi-auto-return-log')$q$ into k; if k <> 2 then raise exception 'C3 jobs %', k; end if;
  execute $q$select command from cron.job where jobname = 'kpi-auto-return' and schedule = '*/5 * * * *'$q$ into bad; execute bad;
  execute $q$select command from cron.job where jobname = 'kpi-auto-return-log'$q$ into bad; execute bad;
  raise notice 'C3 ok';

  -- L1
  insert into public.kpi_doc_submissions (org_owner_id, perm_key, period_key, fy_be, status, version_no, snapshot_json) values (o1::text, 'dm', '2569-12', 2570, 'approved', 2, '{"count":3}'), (o1::text, 'pc', '2569-12', 2570, 'waiting', 1, '{}'), (o2::text, 'dm', '2569-12', 2570, 'approved', 2, '{}');
  perform set_config('role', 'authenticated', true);
  foreach u in array array[n, dp] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    begin perform public.kpi_doc_lock_pdf('dm', '2569-12', 2, fid, url); raise exception 'L1 % locked', u; exception when others then if sqlerrm <> 'forbidden_exec_only' then raise; end if; end;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  foreach bad in array array['http://drive.google.com/x', 'https://evil.example/drive.google.com/', 'javascript:alert(1)', ''] loop
    begin perform public.kpi_doc_lock_pdf('dm', '2569-12', 2, fid, bad); raise exception 'L1 url %', bad; exception when others then if sqlerrm <> 'invalid_params' then raise; end if; end;
  end loop;
  begin perform public.kpi_doc_lock_pdf('dm', '2569-12', 1, fid, url); raise exception 'L1 old version'; exception when others then if sqlerrm <> 'not_approved_version' then raise; end if; end;
  begin perform public.kpi_doc_lock_pdf('pc', '2569-12', 1, fid, url); raise exception 'L1 waiting'; exception when others then if sqlerrm <> 'not_approved_version' then raise; end if; end;
  s := public.kpi_doc_lock_pdf('dm', '2569-12', 2, fid, url);
  if s.drive_url <> url or s.snapshot_json #>> '{pdf,id}' <> fid or s.snapshot_json #>> '{pdf,v}' <> '2' or s.snapshot_json ->> 'count' <> '3' or s.status <> 'approved' then raise exception 'L1 row %', to_jsonb(s); end if;
  begin perform public.kpi_doc_lock_pdf('dm', '2569-12', 2, fid || 'x', url); raise exception 'L1 replaced'; exception when others then if sqlerrm <> 'pdf_already_locked' then raise; end if; end;
  perform set_config('role', 'postgres', true);
  if (select drive_file_id from public.kpi_doc_submissions where org_owner_id = o2::text and perm_key = 'dm') is not null then raise exception 'L1 other ward'; end if;
  perform set_config('role', 'authenticated', true); raise notice 'L1 ok';

  -- L2
  s := public.kpi_doc_submit('dm', '2569-12', 2570, '{"count":4,"pdf":{"id":"fake"}}');
  if s.version_no <> 3 or s.status <> 'waiting' or s.drive_file_id is not null or s.drive_url is not null or s.snapshot_json <> '{"count":4}' then raise exception 'L2 %', to_jsonb(s); end if;
  s := public.kpi_doc_submit('risk', '2569-12', 2570, '{"pdf":{"id":"fake"}}'); if s.snapshot_json ? 'pdf' then raise exception 'L2 first submit'; end if;
  perform set_config('role', 'postgres', true);
  if (select detail_json ->> 'drive_url' from public.kpi_doc_events where org_owner_id = o1::text and event_type = 'pdf_lock') is distinct from url then raise exception 'L2 history'; end if;
  -- L3
  update public.kpi_doc_submissions set status = 'approved', data_changed_after_approve = true where org_owner_id = o1::text and perm_key = 'dm';
  perform set_config('role', 'authenticated', true);
  begin perform public.kpi_doc_lock_pdf('dm', '2569-12', 3, fid, url); raise exception 'L3 changed data'; exception when others then if sqlerrm <> 'data_changed_resubmit' then raise; end if; end;
  raise notice 'L2 L3 ok';

  -- W1
  perform set_config('role', 'postgres', true); perform set_config('request.jwt.claims', '{}', true); delete from public.pi_records where org_owner_id = o1::text;
  insert into public.pi_records (org_owner_id, an, pt_name, admit_date, discharge_date, nurse_id, diseases, hapi)
  select o1::text, 'W' || i, 'x', '2026-11-02', '2026-11-09', 'N_N', '["_stroke"]', jsonb_build_object('stroke', case when i = 3 then (st - 'onset') || '{"onsetU":"Y"}' else st end, 'dc', jsonb_build_object('reason', x))
    from unnest(array['ส่งรักษาต่อ (Refer out)', 'เสียชีวิต (Dead)', 'หนีกลับ / ไม่สมัครใจ', 'ปฏิเสธการรักษา / ขอกลับบ้าน']) with ordinality z(x, i);
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  r := public.pi_ward_summary('2026-11-01', '2026-11-30') -> 'stroke';
  if r ->> 'n' <> '4' or r ->> 'miss' <> '1' or r ->> 'cocPct' is not null or (r ->> 'on45Pct')::numeric <> 100 then raise exception 'W1 %', r; end if;
  raise notice 'W1 ok'; raise notice 'ALL KPI-P4 SQL CASES PASSED';
end
$t$;
rollback;
