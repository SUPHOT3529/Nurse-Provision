-- tests/test_kpi_p2.sql · Reviewer fixture (.915) · part1_kpi_p2_2569-12.sql · BEGIN … ROLLBACK
-- P1 direct table access closed   P2 owner/head full · other nurse no identifiers   P3 other nurse / other org cannot save
-- P4 conflict returns latest, never overwrites   P5 delta (known versions)   P6 nsd_get: nurse gets no KPI documents, manager does
-- P7 duplicate AN blocked in the same org (space/case), allowed across orgs, blank allowed   P8 public copy: unknown field / unknown document never passes
-- P9 disease list = document list · every disease document has a ward total   P10 inactive user blocked
-- P11 editing an approved period flags it (only that period · only when content differs)
-- Pass = "ALL KPI-P2 CASES PASSED"
begin;
do $t$
declare
  o1 uuid := '41111111-1111-1111-1111-111111111111'; o2 uuid := '42222222-2222-2222-2222-222222222222';
  h uuid := 'd0000000-0000-0000-0000-000000000001'; o uuid := 'd0000000-0000-0000-0000-000000000003'; b uuid := 'd0000000-0000-0000-0000-000000000005';
  x uuid := 'd0000000-0000-0000-0000-000000000006'; i uuid := 'd0000000-0000-0000-0000-000000000007';
  j jsonb; r jsonb; v text; e text; t text;
  doc jsonb := '{"sepsis":{"2570-01":[{"name":"นาย ลับ มาก","hn":"HN998877","date":"5/1/70","dxType":"shock","dxDetail":"ลับ","newInWard":true,"lactateOk":true,"dcStatus":"dead","dcDetail":"ลับ","secret":true}]}}';
begin
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
  select u, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', u::text || '@example.local', '', now(), now(), now() from unnest(array[h,o,b,x,i,o1,o2]) u on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (h, o1, 'p2_h', 'head', 'N_H', 'H', true), (o, o1, 'p2_o', 'nurse', 'N_O', 'O', true), (b, o1, 'p2_b', 'nurse', 'N_B', 'B', true), (x, o2, 'p2_x', 'head', 'N_X', 'X', true), (i, o1, 'p2_i', 'head', 'N_I', 'I', false);
  insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id) values (o1::text, 'sepsis', 'N_O');
  insert into public.nurse_schedule_data (user_id, data) values (o1, jsonb_build_object('orgInfo', jsonb_build_object('ward', 'W', 'kpiDocs', doc || '{"piFormUrl":"https://f","phlebitis":{"2570":[{"name":"ลับ"}]}}'::jsonb)))
    on conflict (user_id) do update set data = excluded.data;
  perform set_config('role', 'authenticated', true);

  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  begin perform 1 from public.kpi_doc_data; raise exception 'P1 table readable'; exception when insufficient_privilege then null; end;
  begin insert into public.kpi_doc_data values (o1::text, 'sepsis', '{}'); raise exception 'P1 table writable'; exception when insufficient_privilege then null; end;
  begin perform public.kpi_doc_public('sepsis', doc); raise exception 'P1 helper callable'; exception when insufficient_privilege then null; end;
  raise notice 'P1 ok';

  r := public.kpi_doc_data_save('sepsis', doc, null); if not (r ->> 'ok')::boolean then raise exception 'P2 owner save %', r; end if; v := r ->> 'v';
  j := public.kpi_doc_data_get(); if j #>> '{sepsis,data,sepsis,2570-01,0,hn}' <> 'HN998877' or (j #>> '{sepsis,full}') <> 'true' then raise exception 'P2 owner read %', j; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  j := public.kpi_doc_data_get(); t := j::text;
  if t ~ 'ลับ|998877|5/1/70|secret|N_O' or (j #>> '{sepsis,full}') <> 'false' then raise exception 'P2 leak %', t; end if;
  if (j #> '{sepsis,data,sepsis,2570-01,0}') <> '{"dxType":"shock","newInWard":true,"lactateOk":true,"dcStatus":"dead"}'::jsonb then raise exception 'P2 totals lost %', t; end if;
  raise notice 'P2 ok';

  begin perform public.kpi_doc_data_save('sepsis', '{}', v); raise exception 'P3 other nurse saved'; exception when others then if sqlerrm <> 'forbidden_doc_owner_only' then raise; end if; end;
  begin perform public.kpi_doc_data_save('dm', '{}', null); raise exception 'P3 other nurse saved'; exception when others then if sqlerrm <> 'forbidden_doc_owner_only' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
  if public.kpi_doc_data_get() <> '{}'::jsonb then raise exception 'P3 other org reads'; end if;
  r := public.kpi_doc_data_save('sepsis', '{"sepsis":{}}', null); if not (r ->> 'ok')::boolean then raise exception 'P3 own org'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  if public.kpi_doc_data_get() #>> '{sepsis,data,sepsis,2570-01,0,hn}' <> 'HN998877' then raise exception 'P3 cross-org write'; end if;
  begin perform public.kpi_doc_data_save('sepsis', '[]', v); raise exception 'P3 array'; exception when others then if sqlerrm <> 'invalid_data' then raise; end if; end;
  begin perform public.kpi_doc_data_save('a b', '{}', v); raise exception 'P3 key'; exception when others then if sqlerrm <> 'invalid_perm_key' then raise; end if; end;
  raise notice 'P3 ok';

  r := public.kpi_doc_data_save('sepsis', '{"sepsis":{"2570-01":[]}}', null);
  if (r ->> 'ok')::boolean or r #>> '{data,sepsis,2570-01,0,hn}' <> 'HN998877' or r ->> 'v' <> v then raise exception 'P4 %', r; end if;
  r := public.kpi_doc_data_save('sepsis', doc || '{"x":1}', v); if not (r ->> 'ok')::boolean then raise exception 'P4 save'; end if;
  raise notice 'P4 ok';

  if public.kpi_doc_data_get(jsonb_build_object('sepsis', r ->> 'v')) <> '{}'::jsonb then raise exception 'P5 not delta'; end if;
  if not public.kpi_doc_data_get(jsonb_build_object('sepsis', v)) ? 'sepsis' then raise exception 'P5 stale kept'; end if;
  if not public.kpi_doc_data_get(jsonb_build_object('sepsis', replace(r ->> 'v', 'f', 'r'))) ? 'sepsis' then raise exception 'P5 access change'; end if;
  raise notice 'P5 ok';

  if public.nsd_get() #>> '{data,orgInfo,kpiDocs,sepsis,2570-01,0,hn}' <> 'HN998877' then raise exception 'P6 manager lost data'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  j := public.nsd_get(); if j::text ~ 'ลับ|998877' or j #>> '{data,orgInfo,kpiDocs,piFormUrl}' <> 'https://f' or j #>> '{data,orgInfo,ward}' <> 'W' then raise exception 'P6 %', j; end if;
  raise notice 'P6 ok';

  insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o1::text, 'AN-77 1a', date '2027-01-05', 'N_B');
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  begin insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o1::text, ' an-771A', date '2027-01-06', 'N_O'); raise exception 'P7 duplicate AN saved';
  exception when unique_violation then get stacked diagnostics e = pg_exception_detail; if e ~ 'N_B|2027-01-05' then raise exception 'P7 detail leaks %', e; end if; end;
  insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o1::text, '-', date '2027-01-06', 'N_O'), (o1::text, '-', date '2027-01-06', 'N_O');
  perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o2::text, 'AN-771A', date '2027-01-05', 'N_X');
  raise notice 'P7 ok';

  perform set_config('role', 'postgres', true);
  if public.kpi_doc_public('phlebitis', '{"phlebitis":{"2570":[{"name":"ลับ","hnAn":"12/34","grade":3,"ivfDays":4,"site":"ลับ"}]}}') <> '{"phlebitis":{"2570":[{"grade":3,"ivfDays":4}]}}'::jsonb then raise exception 'P8 phlebitis'; end if;
  if public.kpi_doc_public('ic', '{"icByDept":{"W":{"2570":{"1":{"dc":3,"days":90,"hai":1,"haiCase":"998877","by":"ลับ"}}}},"icUrl":"u"}') <> '{"ic":{},"icByDept":{"W":{"2570":{"1":{"dc":3,"days":90,"hai":1}}}}}'::jsonb then raise exception 'P8 ic'; end if;
  if public.kpi_doc_public('no', '{"no":{"2570":{"1":{"med":"2","fall":"0","note":"123456","by":"ลับ","sat":"91.5"}}}}') <> '{"no":{"2570":{"1":{"med":"2","fall":"0","sat":"91.5"}}}}'::jsonb then raise exception 'P8 no %', public.kpi_doc_public('no', '{"no":{"2570":{"1":{"med":"2","fall":"0","note":"123456","by":"ลับ","sat":"91.5"}}}}'); end if;
  if public.kpi_doc_public('risk', '{"risk":{"2570":{"matrix":{"1":{"E":2}},"top5":{"clinical":["ลับ"]}}}}') <> '{"risk":{"2570":{"matrix":{"1":{"E":2}}}}}'::jsonb then raise exception 'P8 risk'; end if;
  if public.kpi_doc_public('mr', '{"mr":{"2570-Q1":{"auditBy":"ลับ","rows":[{"na":"","c":["1","NA","HN12"],"note":"ลับ"}]}}}') <> '{"mr":{"2570-Q1":{"rows":[{"na":"","c":["1","NA",""]}]}}}'::jsonb then raise exception 'P8 mr'; end if;
  if public.kpi_doc_public('pc', '{"pc":{"2570":{"coord":"ลับ","months":{"1":{"acp":2,"satTxt":"081"}}}}}') <> '{"pc":{"2570":{"months":{"1":{"acp":2}}}}}'::jsonb then raise exception 'P8 pc'; end if;
  if public.kpi_doc_public('_stemi', '{"stemiDoc":{"a":1}}') <> '{}'::jsonb or public.kpi_doc_public('dzx', '{"a":1}') <> '{}'::jsonb then raise exception 'P8 unknown'; end if;
  raise notice 'P8 ok';

  if (select array_agg(perm_key || '=' || disease_id order by perm_key collate "C") from public.kpi_perm_disease_map)
     <> array['_stemi=_stemi','_stroke=_stroke','dm=_dm','pc=_pc','phlebitis=_phlebitis','pi=pi','sepsis=_sepsis'] then raise exception 'P9 map'; end if;
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, an, admit_date, nurse_id, diseases) values (o1::text, 'Z1', date '2027-03-05', 'N_B', '["_stroke","_stemi","_pc","_sepsis","_dm","_phlebitis"]');
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  j := public.pi_ward_summary(date '2027-03-01', date '2027-03-31');
  if j #> '{counts,byDz}' <> '{"_stroke":1,"_stemi":1,"_pc":1,"_sepsis":1,"_dm":1,"_phlebitis":1}'::jsonb then raise exception 'P9 ward totals %', j -> 'counts'; end if;
  raise notice 'P9 ok';

  perform set_config('request.jwt.claims', json_build_object('sub', i, 'role', 'authenticated')::text, true);
  begin perform public.kpi_doc_data_get(); raise exception 'P10 inactive reads'; exception when others then if sqlerrm <> 'unauthenticated' then raise; end if; end;
  perform set_config('role', 'anon', true);
  begin perform public.kpi_doc_data_get(); raise exception 'P10 anon'; exception when insufficient_privilege then null; end;
  raise notice 'P10 ok';
  perform set_config('role', 'postgres', true);
  insert into public.kpi_doc_submissions (org_owner_id, perm_key, period_key, fy_be, status) values (o1::text, 'sepsis', '2570-01', 2570, 'approved'), (o1::text, 'sepsis', '2570-02', 2570, 'sent');
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  v := public.kpi_doc_data_get() #>> '{sepsis,v}'; r := public.kpi_doc_data_save('sepsis', doc || '{"gdocs":{"a":1}}', v);
  if exists (select 1 from public.kpi_doc_submissions where data_changed_after_approve) then raise exception 'P11 flagged without change'; end if;
  r := public.kpi_doc_data_save('sepsis', jsonb_set(doc, '{sepsis,2570-01,0,dxType}', '"sepsis"'), r ->> 'v');
  if (select string_agg(period_key, ',') from public.kpi_doc_submissions where data_changed_after_approve) is distinct from '2570-01' then raise exception 'P11 wrong period'; end if;
  perform set_config('role', 'postgres', true);
  if public.kpi_doc_period_part('phlebitis', '{"phlebitis":{"2570":[{"foundDate":"2026-12-05","grade":1},{"foundDate":"2027-01-05","grade":2}]}}', '2569-12') <> '[{"foundDate":"2026-12-05","grade":1}]'::jsonb
     or public.kpi_doc_period_part('dm', '{"dm":{"2570":{"11":{"a":1}}}}', '2569-11') <> '{"a":1}'::jsonb or public.kpi_doc_period_part('mr', '{"mr":{"2570-Q2":{"b":1,"savedAt":"x"}}}', '2570-03') <> '{"b":1}'::jsonb then raise exception 'P11 parts'; end if;
  raise notice 'P11 ok';
  raise notice 'ALL KPI-P2 CASES PASSED';
end
$t$;
rollback;
