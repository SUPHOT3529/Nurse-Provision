-- tests/test_kpi_p3.sql · Reviewer fixture (.923) · part1_kpi_p3_2569-12.sql · BEGIN … ROLLBACK
-- A1 only the ward admin (head, deputy, nurse, other ward, inactive refused) · table closed   A2 reason and items checked, one bad item = nothing cleared
-- A3 every kind cleared, only the chosen spot   A4 approved period flagged when its content is cleared   A5 undo gives everything back   A6 undo never overwrites newer data
-- A7 other ward untouched   A8 no patient data in the history list · copies expire after 30 days   A9 item changed by someone else first = refused
-- B1 deputy = nurse in KPI while head keeps everything   B2 stroke percentages and complications ignore blanks + missing count   B3 ward totals for HAPI: numbers visible to all, change after approval flagged, resettable
-- Pass = "ALL KPI-P3 SQL CASES PASSED"
begin;
do $t$
declare
  o1 uuid := '51111111-1111-1111-1111-111111111111'; o2 uuid := '52222222-2222-2222-2222-222222222222';
  h uuid := 'e0000000-0000-0000-0000-000000000001'; dp uuid := 'e0000000-0000-0000-0000-000000000002'; nn uuid := 'e0000000-0000-0000-0000-000000000003'; ia uuid := 'e0000000-0000-0000-0000-000000000004';
  c1 uuid := gen_random_uuid(); c2 uuid := gen_random_uuid(); u uuid; r jsonb; id1 bigint; fx bigint; b0 jsonb; b1 jsonb; dy uuid; tdy text; tsub text; all_items jsonb;
  doc_no jsonb := '{"no":{"2570":{"12":{"med":5},"4":{"med":1}}},"noUrl":"https://keep"}'; doc_ph jsonb := '{"phlebitis":{"2570":[{"name":"ลับ","foundDate":"2026-12-05","grade":1},{"name":"ข","foundDate":"2026-11-02","grade":2}]}}';
begin
  insert into auth.users (id, email) select x, x::text || '@example.local' from unnest(array[o1,o2,h,dp,nn,ia]) x on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o1, o1, 'r_a', 'admin', null, 'ADM', true), (o2, o2, 'r_a2', 'admin', null, 'ADM2', true),
    (h, o1, 'r_h', 'head', 'N_H', 'H', true), (dp, o1, 'r_d', 'deputy', 'N_D', 'D', true), (nn, o1, 'r_n', 'nurse', 'N_N', 'N', true), (ia, o1, 'r_i', 'admin', null, 'I', false);
  insert into public.pi_records (id, org_owner_id, an, pt_name, admit_date, nurse_id, diseases, hapi, wound_eval, wound_eval_date) values
    (c1, o1::text, 'R1', 'คนไข้ลับ', '2026-12-01', 'N_N', '["_sepsis"]', '{"sepsis":{"sev":"shock"},"stroke":{"nih":4}}', 'ดีขึ้น', '2026-12-10'), (c2, o2::text, 'R2', 'x', '2026-12-01', null, '[]', '{"sepsis":{"sev":"sepsis"}}', null, null);
  insert into public.pi_daily (org_owner_id, record_id, d, bi, dz) values (o1::text, c1, '2026-12-10', 7, '{"_lv":"stable"}'), (o1::text, c1, '2026-12-11', 8, '{}'), (o2::text, c2, '2026-12-10', 9, '{}');
  select id, updated_at::text into dy, tdy from public.pi_daily where record_id = c1 and d = '2026-12-10';
  insert into public.kpi_doc_data (org_owner_id, perm_key, data) values (o1::text, 'no', doc_no), (o1::text, 'phlebitis', doc_ph), (o1::text, 'mr', '{"mr":{"2570-Q1":{"rows":[],"submittedToHead":{"at":"x"}}}}'), (o2::text, 'no', doc_no);
  insert into public.kpi_doc_submissions (org_owner_id, perm_key, period_key, fy_be, status, version_no) values (o1::text, 'no', '2569-12', 2570, 'sent', 3), (o1::text, 'dm', '2569-12', 2570, 'waiting', 1), (o2::text, 'dm', '2569-12', 2570, 'waiting', 1);
  select updated_at::text into tsub from public.kpi_doc_submissions where org_owner_id = o1::text and perm_key = 'dm';
  insert into public.kpi_case_fix_requests (org_owner_id, case_id, perm_key, requested_by, note) values (o1::text, c1::text, 'sepsis', 'N_H', 'ผิด') returning id into fx;
  insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o1::text, 2570, '{"wl":{"bed":30,"los":1},"ind":{"a":2}}'), (o1::text, 2566, '{"archived":true,"wl":{"bed":9}}');
  select jsonb_agg(to_jsonb(x)) into b0 from (select * from public.pi_records where id = c1) x;
  perform set_config('role', 'authenticated', true);
  all_items := jsonb_build_array(jsonb_build_object('t','sub','k','dm','p','2569-12','v',tsub), jsonb_build_object('t','fix','id',fx), jsonb_build_object('t','day','id',dy,'v',tdy), jsonb_build_object('t','hp','id',c1,'k','sepsis'),
    '{"t":"doc","k":"no","path":["no","2570","12"]}'::jsonb, '{"t":"doc","k":"phlebitis","path":["phlebitis","2570"],"m":"2026-12"}'::jsonb, '{"t":"doc","k":"mr","path":["mr","2570-Q1","submittedToHead"]}'::jsonb, '{"t":"sp","fy":2570,"path":["wl","los"]}'::jsonb);

  foreach u in array array[h, dp, nn, ia, o2] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    begin perform public.kpi_admin_reset(all_items, 'ทดสอบ'); raise exception 'A1 % cleared', u;
    exception when others then if sqlerrm not in ('forbidden_admin_only', 'stale_item') or (u <> o2 and sqlerrm = 'stale_item') then raise; end if; end;
    if u <> o2 then
      begin perform public.kpi_admin_reset_logs(); raise exception 'A1 % read history', u; exception when others then if sqlerrm <> 'forbidden_admin_only' then raise; end if; end;
      begin perform public.kpi_admin_reset_undo(1); raise exception 'A1 % undo', u; exception when others then if sqlerrm <> 'forbidden_admin_only' then raise; end if; end;
    end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', o1, 'role', 'authenticated')::text, true);
  begin perform 1 from public.kpi_reset_log; raise exception 'A1 table readable'; exception when insufficient_privilege then null; end;
  begin perform public.kpi_reset_doc_write(o1::text, 'no', '{}', '{}'); raise exception 'A1 helper callable'; exception when insufficient_privilege then null; end;
  raise notice 'A1 ok';

  begin perform public.kpi_admin_reset(all_items, ' '); raise exception 'A2 no reason'; exception when others then if sqlerrm <> 'reason_required' then raise; end if; end;
  begin perform public.kpi_admin_reset('[]', 'ทดสอบ'); raise exception 'A2 empty'; exception when others then if sqlerrm <> 'invalid_items' then raise; end if; end;
  foreach r in array array['{"t":"doc","k":"no","path":["noUrl"]}'::jsonb, '{"t":"doc","k":"no","path":["no"]}', '{"t":"hp","id":"x","k":"tempTransfer"}', '{"t":"zz"}', '{"t":"sp","fy":2570,"path":["archived"]}', '{"t":"doc","k":"no","path":["no","2570"],"m":"2026-12"}'] loop
    begin perform public.kpi_admin_reset(all_items || r, 'ทดสอบ'); raise exception 'A2 accepted %', r; exception when others then if sqlerrm <> 'invalid_items' then raise; end if; end;
  end loop;
  begin perform public.kpi_admin_reset('[{"t":"sp","fy":2566,"path":["wl","bed"]}]', 'ทดสอบ'); raise exception 'A2 archived'; exception when others then if sqlerrm <> 'fy_archived' then raise; end if; end;
  begin perform public.kpi_admin_reset(jsonb_build_array(jsonb_build_object('t','day','id',dy,'v','2020-01-01')), 'ทดสอบ'); raise exception 'A9 stale'; exception when others then if sqlerrm <> 'stale_item' then raise; end if; end;
  perform set_config('role', 'postgres', true);
  if (select count(*) from public.pi_daily where record_id = c1) <> 2 or (select data from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'no') <> doc_no then raise exception 'A2 partly cleared'; end if;
  perform set_config('role', 'authenticated', true);
  raise notice 'A2 A9 ok';

  r := public.kpi_admin_reset(all_items, 'กดผิดตอนทดลอง'); id1 := (r ->> 'id')::bigint; if (r ->> 'n')::int <> 8 then raise exception 'A3 n %', r; end if;
  perform set_config('role', 'postgres', true);
  if exists (select 1 from public.kpi_doc_submissions where org_owner_id = o1::text and perm_key = 'dm') or exists (select 1 from public.kpi_case_fix_requests where id = fx) or exists (select 1 from public.pi_daily where id = dy)
     or (select count(*) from public.pi_daily where record_id = c1) <> 1 then raise exception 'A3 status/day'; end if;
  if (select hapi from public.pi_records where id = c1) <> '{"stroke":{"nih":4}}' or (select wound_eval_date from public.pi_records where id = c1) is not null then raise exception 'A3 case'; end if;
  if (select data from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'no') <> '{"no":{"2570":{"4":{"med":1}}},"noUrl":"https://keep"}' then raise exception 'A3 no'; end if;
  if (select data from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'phlebitis') <> '{"phlebitis":{"2570":[{"name":"ข","foundDate":"2026-11-02","grade":2}]}}' then raise exception 'A3 phlebitis'; end if;
  if (select data from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'mr') <> '{"mr":{"2570-Q1":{"rows":[]}}}' then raise exception 'A3 mr'; end if;
  if (select metrics_json from public.kpi_service_profile_yearly where org_owner_id = o1::text and fy_be = 2570) <> '{"wl":{"bed":30},"ind":{"a":2}}' then raise exception 'A3 sp'; end if;
  if not exists (select 1 from public.kpi_doc_events where org_owner_id = o1::text and event_type = 'admin_reset' and perm_key = 'dm' and detail_json ->> 'reason' = 'กดผิดตอนทดลอง') then raise exception 'A3 event'; end if;
  if not (select data_changed_after_approve from public.kpi_doc_submissions where org_owner_id = o1::text and perm_key = 'no') then raise exception 'A4 not flagged'; end if;
  if (select count(*) from public.kpi_doc_submissions where org_owner_id = o2::text) <> 1 or (select data from public.kpi_doc_data where org_owner_id = o2::text) <> doc_no or (select count(*) from public.pi_daily where record_id = c2) <> 1 then raise exception 'A7'; end if;
  perform set_config('role', 'authenticated', true);
  if public.kpi_admin_reset_logs()::text ~ 'ลับ|R1|shock' or public.kpi_admin_reset_logs() #>> '{0,n}' <> '8' then raise exception 'A8 leak'; end if;
  raise notice 'A3 A4 A7 A8 ok';

  perform set_config('request.jwt.claims', json_build_object('sub', o2, 'role', 'authenticated')::text, true);
  begin perform public.kpi_admin_reset_undo(id1); raise exception 'A7 other ward undo'; exception when others then if sqlerrm <> 'reset_not_found' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', o1, 'role', 'authenticated')::text, true);
  r := public.kpi_admin_reset_undo(id1); if r <> '{"restored":8,"skipped":0}' then raise exception 'A5 %', r; end if;
  begin perform public.kpi_admin_reset_undo(id1); raise exception 'A5 twice'; exception when others then if sqlerrm <> 'already_undone' then raise; end if; end;
  perform set_config('role', 'postgres', true);
  select jsonb_agg(to_jsonb(x)) into b1 from (select * from public.pi_records where id = c1) x;
  if ((b0 -> 0) - 'updated_at' - 'updated_by') <> ((b1 -> 0) - 'updated_at' - 'updated_by') or (select bi from public.pi_daily where id = dy) <> 7 then raise exception 'A5 case % %', b0, b1; end if;
  if (select data from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'no') <> doc_no or (select status from public.kpi_doc_submissions where org_owner_id = o1::text and perm_key = 'dm') <> 'waiting'
     or not exists (select 1 from public.kpi_case_fix_requests where id = fx) or (select metrics_json #>> '{wl,los}' from public.kpi_service_profile_yearly where org_owner_id = o1::text and fy_be = 2570) <> '1' then raise exception 'A5 rest'; end if;
  if (select jsonb_array_length(data #> '{phlebitis,2570}') from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'phlebitis') <> 2 then raise exception 'A5 phlebitis'; end if;
  raise notice 'A5 ok';

  perform set_config('role', 'authenticated', true);
  r := public.kpi_admin_reset(jsonb_build_array('{"t":"doc","k":"no","path":["no","2570","12"]}'::jsonb, jsonb_build_object('t','hp','id',c1,'k','sepsis')), 'กดผิดอีก'); id1 := (r ->> 'id')::bigint;
  perform set_config('role', 'postgres', true);
  update public.kpi_doc_data set data = jsonb_set(data, '{no,2570,12}', '{"med":99}') where org_owner_id = o1::text and perm_key = 'no';
  perform set_config('role', 'authenticated', true);
  r := public.kpi_admin_reset_undo(id1); if r <> '{"restored":1,"skipped":1}' then raise exception 'A6 %', r; end if;
  perform set_config('role', 'postgres', true);
  if (select data #>> '{no,2570,12,med}' from public.kpi_doc_data where org_owner_id = o1::text and perm_key = 'no') <> '99' then raise exception 'A6 overwritten'; end if;
  update public.kpi_reset_log set at = now() - interval '31 days';
  perform set_config('role', 'authenticated', true);
  if public.kpi_admin_reset_logs() <> '[]' then raise exception 'A8 expired shown'; end if;
  perform public.kpi_admin_reset(jsonb_build_array(jsonb_build_object('t','hp','id',c1,'k','stroke')), 'กดผิดอีก');
  perform set_config('role', 'postgres', true);
  if (select count(*) from public.kpi_reset_log) <> 1 then raise exception 'A8 not purged'; end if;
  raise notice 'A6 A8 ok';
  -- B1
  update public.pi_records set nurse_id = 'N_N' where id = c1;
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', dp, 'role', 'authenticated')::text, true);
  if exists (select 1 from public.pi_records) then raise exception 'B1 deputy sees other cases'; end if;
  if exists (select 1 from public.kpi_doc_submissions) then raise exception 'B1 deputy sees submissions'; end if;
  begin perform public.kpi_doc_review('dm', '2569-12', 'approve', null); raise exception 'B1 deputy reviewed'; exception when others then if sqlerrm <> 'forbidden_exec_only' then raise; end if; end;
  begin insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id) values (o1::text, 'dm', 'N_D'); raise exception 'B1 deputy assigns'; exception when insufficient_privilege then null; end;
  insert into public.pi_records (org_owner_id, an, admit_date, nurse_id, diseases) values (o1::text, 'D1', '2026-12-02', 'N_D', '["_dm"]');
  if (select count(*) from public.pi_records) <> 1 then raise exception 'B1 deputy own case'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  if (select count(*) from public.pi_records) <> 2 or not exists (select 1 from public.kpi_doc_submissions) then raise exception 'B1 head lost access'; end if;
  perform public.kpi_doc_review('dm', '2569-12', 'approve', null);
  raise notice 'B1 ok';
  -- B2
  perform set_config('role', 'postgres', true);
  insert into public.pi_records (org_owner_id, an, admit_date, discharge_date, nurse_id, diseases, hapi) values
    (o1::text, 'S1', '2026-02-01', '2026-02-05', 'N_N', '["_stroke"]', '{"stroke":{"type":"Ischemic Stroke (I63)","onset":3,"rtpa":"ได้รับยา rt-PA","swal":"คัดกรองแล้ว","pt":"ได้รับกายภาพบำบัด ภายใน 72 ชม.หลังรับไว้","edu":"Y","coc":"ส่งต่อเยี่ยมบ้าน (COC)","bi0":5,"bi1":9,"pneu":"N","cauti":"N","pi2":"N","fall":"N"}}'),
    (o1::text, 'S2', '2026-02-01', '2026-02-05', 'N_N', '["_stroke"]', '{"stroke":{"type":"Ischemic Stroke (I63)"}}'), (o1::text, 'S3', '2026-03-01', null, 'N_N', '["_stroke"]', '{}');
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', nn, 'role', 'authenticated')::text, true);
  r := public.pi_ward_summary('2026-02-01', '2026-02-28') -> 'stroke';
  if exists (select 1 from unnest(array['on45Pct','rtpaPct','swalPct','ptPct','eduPct','cocPct']) k where (r ->> k)::numeric is distinct from 100) or r ->> 'miss' <> '1' or r ->> 'n' <> '2' then raise exception 'B2 %', r; end if;
  r := public.pi_ward_summary('2026-03-01', '2026-03-31') -> 'stroke';
  if exists (select 1 from unnest(array['on45Pct','rtpaPct','swalPct','ptPct','eduPct','cocPct']) k where r ->> k is not null) or r ->> 'miss' <> '1' then raise exception 'B2 blank month %', r; end if;
  if exists (select 1 from unnest(array['pneu','cauti','pi2','fall']) k where r ->> k is not null) then raise exception 'B2 blank complications %', r; end if;
  if (public.pi_ward_summary('2026-04-01', '2026-04-30') #>> '{stroke,pneu}') <> '0' then raise exception 'B2 empty month'; end if;
  perform set_config('role', 'postgres', true);
  update public.pi_records set hapi = jsonb_set(hapi, '{stroke}', '{"type":"Hemorrhagic Stroke (I60-I62)","swal":"คัดกรองแล้ว","pt":"x","pneu":"N","cauti":"Y"}') where an = 'S3' and org_owner_id = o1::text;
  perform set_config('role', 'authenticated', true); r := public.pi_ward_summary('2026-03-01', '2026-03-31') -> 'stroke';
  if r ->> 'pneu' <> '0' or r ->> 'cauti' <> '1' or r ->> 'fall' is not null or r ->> 'miss' <> '0' then raise exception 'B2 filled %', r; end if;
  raise notice 'B2 ok';
  -- B3
  perform set_config('role', 'postgres', true);
  insert into public.kpi_doc_data (org_owner_id, perm_key, data) values (o1::text, 'pi', '{"piTot":{"2570":{"12":{"el":100,"rk":20,"rd":150}}},"piSheetUrl":"https://secret","gdocs":{"x":"ลับ"}}');
  insert into public.kpi_doc_submissions (org_owner_id, perm_key, period_key, fy_be, status, version_no) values (o1::text, 'pi', '2569-12', 2570, 'approved', 1), (o1::text, 'pi', '2569-11', 2570, 'approved', 1);
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', nn, 'role', 'authenticated')::text, true);
  if public.kpi_doc_data_get() #> '{pi,data}' <> '{"piTot":{"2570":{"12":{"el":100,"rk":20,"rd":150}}}}' then raise exception 'B3 nurse view %', public.kpi_doc_data_get() -> 'pi'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  r := public.kpi_doc_data_get() -> 'pi'; perform public.kpi_doc_data_save('pi', jsonb_set(r -> 'data', '{piTot,2570,12,el}', '101'), r ->> 'v');
  perform set_config('role', 'postgres', true);
  if (select string_agg(period_key || data_changed_after_approve, ',' order by period_key) from public.kpi_doc_submissions where org_owner_id = o1::text and perm_key = 'pi') <> '2569-11false,2569-12true' then raise exception 'B3 flag'; end if;
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o1, 'role', 'authenticated')::text, true);
  perform public.kpi_admin_reset('[{"t":"doc","k":"pi","path":["piTot","2570","12"]}]', 'ลงผิดเดือน');
  if public.kpi_doc_data_get('{}') #> '{pi,data,piTot,2570}' <> '{}' then raise exception 'B3 reset'; end if;
  raise notice 'B3 ok';
  raise notice 'ALL KPI-P3 SQL CASES PASSED';
end
$t$;
rollback;
