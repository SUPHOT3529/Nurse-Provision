-- tests/test_kpi_p7.sql · Reviewer fixture (.936) · part1_kpi_p7_2569-12.sql · BEGIN … ROLLBACK (fake people and patients)
-- E1 names, HN and AN are unreadable at rest in every KPI table   E2 every active account of the ward reads every patient, nobody else does, the table itself gives cipher text only   E3 other nurses cannot change, delete or transfer a case, its owner can
-- E4 duplicate AN refused whatever the spacing or case, also on update, other wards independent   E5 unchanged identity keeps its cipher text and does not flag documents, foreign or broken cipher text refused   E6 document save, conflict and read round trip   E7 admin reset and undo keep the text
-- E8 access log: one row per person and case in 30 minutes, own to-do list not logged, readable by head and admin only, old rows purged   E9 key and helpers not callable
-- Pass = "ALL KPI-P7 SQL CASES PASSED"
begin;
do $t$
declare
  o1 uuid := '81111111-1111-1111-1111-111111111111'; o2 uuid := '82222222-2222-2222-2222-222222222222'; h uuid := 'e1000000-0000-0000-0000-000000000001'; n uuid := 'e1000000-0000-0000-0000-000000000002'; w uuid := 'e1000000-0000-0000-0000-000000000005'; d uuid := 'e1000000-0000-0000-0000-000000000006'; z uuid := 'e1000000-0000-0000-0000-000000000003'; x uuid := 'e1000000-0000-0000-0000-000000000004';
  c1 uuid := 'e2000000-0000-0000-0000-000000000001'; c2 uuid := 'e2000000-0000-0000-0000-000000000002'; g text; q text; v text; r record; j jsonb; k int; id0 bigint; doc jsonb := '{"sepsis":{"2570":{"12":{"rows":[{"an":"E-77","name":"ผู้ป่วยลับ สาม"}]}}}}';
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o1,o2,h,n,w,d,z,x]) y on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o1, o1, 'e_a', 'admin', null, 'A', true), (o2, o2, 'e_a2', 'admin', null, 'A2', true), (h, o1, 'e_h', 'head', 'E_H', 'H', true), (n, o1, 'e_n', 'nurse', 'E_N', 'N', true),
    (w, o1, 'e_w', 'nurse', 'E_W', 'W', true), (d, o1, 'e_d', 'deputy', 'E_D', 'D', true), (z, o1, 'e_z', 'nurse', 'E_Z', 'Z', false), (x, o2, 'e_x', 'nurse', 'E_X', 'X', true);
  insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id) values (o1::text, 'sepsis', 'E_W');
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  insert into public.pi_records (id, org_owner_id, an, hn, pt_name, admit_date, nurse_id, diseases) values (c1, o1::text, 'E-77', 'HN-E77', 'ผู้ป่วยลับ หนึ่ง', '2026-12-01', 'E_N', '["_sepsis"]'), (c2, o1::text, '-', null, '', '2026-12-02', 'E_N', '[]');
  -- E4
  foreach g in array array['E-77', ' e-77 ', 'E - 77'] loop
    begin insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o1::text, g, '2026-12-03', 'E_N'); raise exception 'E4 accepted %', g;
    exception when unique_violation then if sqlerrm not like '%pi_records_org_an_uq%' then raise; end if; end;
  end loop;
  begin update public.pi_records set an = 'e-77' where id = c2; raise exception 'E4 update accepted'; exception when unique_violation then null; end;
  insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o1::text, '-', '2026-12-03', 'E_N');
  -- E3
  for r in select * from (values (w, 0), (d, 0), (x, 0), (z, 0), (n, 1), (h, 1), (o1, 1)) v(u, want) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.u, 'role', 'authenticated')::text, true);
    update public.pi_records set note = 'z' where id = c1; get diagnostics k = row_count; if k <> r.want then raise exception 'E3 % updates %', r.u, k; end if;
    if r.want = 0 then
      delete from public.pi_records where id = c1; get diagnostics k = row_count; if k <> 0 then raise exception 'E3 % deleted', r.u; end if;
      begin perform public.pi_transfer(c1, 'permanent', 'E_W', null, 'ย้าย', 'ทดสอบ'); raise exception 'E3 % moved', r.u; exception when others then if sqlerrm like 'E3%' then raise; end if; end;
      begin insert into public.pi_daily (org_owner_id, record_id, d, bi) values (o1::text, c1, '2026-12-05', 5); raise exception 'E3 % assessed', r.u; exception when insufficient_privilege then null; end;
    end if;
  end loop;
  -- E2
  for r in select * from (values (o1, 3), (h, 3), (n, 3), (w, 3), (d, 3)) v(u, want) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.u, 'role', 'authenticated')::text, true);
    select count(*), max(case when id = c1 then an || '|' || hn || '|' || pt_name end), max(an_h) into k, g, v from public.pi_read(); if k <> r.want or g <> 'E-77|HN-E77|ผู้ป่วยลับ หนึ่ง' or v is not null then raise exception 'E2 % reads % %', r.u, k, g; end if;
    select max(pt_name) filter (where id = c1), count(*) into g, k from public.pi_records; if g not like 'enc1:%' or k <> r.want then raise exception 'E2 table gives % % to %', g, k, r.u; end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
  if exists (select 1 from public.pi_read()) or exists (select 1 from public.pi_read(null, null, array[c1])) or exists (select 1 from public.pi_records) then raise exception 'E2 other ward reads'; end if;
  begin perform public.pi_log_case(c1); raise exception 'E2 other ward logs'; exception when others then if sqlerrm <> 'case_not_found' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', z, 'role', 'authenticated')::text, true);
  begin perform 1 from public.pi_read(); raise exception 'E2 inactive reads'; exception when others then if sqlerrm <> 'unauthenticated' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  select count(*) into k from public.pi_read('2026-12-01', '2026-12-01'); if k <> 1 then raise exception 'E2 range %', k; end if;
  select count(*) into k from public.pi_read(null, null, null, true); if k <> 3 then raise exception 'E2 mine %', k; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true);
  select count(*) into k from public.pi_read(null, null, null, true); if k <> 0 then raise exception 'E2 mine other %', k; end if;
  -- E6
  j := public.kpi_doc_data_save('sepsis', doc, null); if not (j ->> 'ok')::boolean then raise exception 'E6 save %', j; end if;
  if public.kpi_doc_data_get()::text not like '%ผู้ป่วยลับ สาม%' then raise exception 'E6 owner get %', public.kpi_doc_data_get(); end if;
  if public.kpi_doc_data_save('sepsis', '{}', 'stale')::text not like '%ผู้ป่วยลับ สาม%' then raise exception 'E6 conflict copy'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', d, 'role', 'authenticated')::text, true); if public.kpi_doc_data_get()::text ~ 'ผู้ป่วยลับ|enc1:' then raise exception 'E6 not a document reader %', public.kpi_doc_data_get(); end if;
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true); perform public.kpi_doc_submit('sepsis', '2569-12', 2570, '{"an":["E-77"],"count":1}', false, 'v1');
  -- E5
  perform set_config('role', 'postgres', true); update public.kpi_doc_submissions set status = 'approved', data_changed_after_approve = false where org_owner_id = o1::text; select an, updated_at::text into g, q from public.pi_records where id = c1; perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  update public.pi_records set an = 'E-77', hn = 'HN-E77', pt_name = 'ผู้ป่วยลับ หนึ่ง' where id = c1; select an into v from public.pi_records where id = c1; if v <> g then raise exception 'E5 cipher text replaced'; end if;
  select bool_or(data_changed_after_approve) into strict r from public.kpi_doc_submissions; if r.bool_or then raise exception 'E5 flagged as changed'; end if;
  update public.pi_records set an = g where id = c1;   -- the stored cipher text itself is accepted
  foreach v in array array['enc1:AAAA', 'ENC1:x', ' enc1:zz', 'enc1:', left(g, 60)] loop
    begin update public.pi_records set pt_name = v where id = c1; raise exception 'E5 accepted %', v; exception when others then if sqlerrm <> 'invalid_patient_identity' then raise; end if; end;
  end loop;
  update public.pi_records set pt_name = 'ผู้ป่วยลับ สอง' where id = c1; select pt_name into v from public.pi_read(null, null, array[c1]); if v <> 'ผู้ป่วยลับ สอง' then raise exception 'E5 rename %', v; end if;
  select bool_or(data_changed_after_approve) into strict r from public.kpi_doc_submissions; if not r.bool_or then raise exception 'E5 real change not flagged'; end if;
  perform set_config('app.pi_xfer', '', true); select an into v from public.pi_transfer(c1, 'permanent', 'E_W', null, 'ย้าย', 'ทดสอบ'); if v <> g then raise exception 'E5 transfer changed identity'; end if;
  -- E7
  perform set_config('request.jwt.claims', json_build_object('sub', o1, 'role', 'authenticated')::text, true);
  j := public.kpi_admin_reset('[{"t":"doc","k":"sepsis","path":["sepsis","2570","12"]}]', 'ทดสอบ'); id0 := (j ->> 'id')::bigint; if public.kpi_doc_data_get()::text like '%ผู้ป่วยลับ%' then raise exception 'E7 not cleared'; end if;
  if jsonb_array_length(public.kpi_admin_reset_logs()) <> 1 then raise exception 'E7 logs'; end if;
  -- E1 (all tables, including the reset copy)
  perform set_config('role', 'postgres', true);
  for r in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace where s.nspname = 'public' and c.relkind = 'r' loop
    execute format('select count(*) from public.%I t where to_jsonb(t)::text ~ ''E-77|ผู้ป่วยลับ''', r.relname) into k; if k > 0 then raise exception 'E1 readable text in %', r.relname; end if;
  end loop;
  perform set_config('role', 'authenticated', true);
  j := public.kpi_admin_reset_undo(id0); if j ->> 'restored' <> '1' or public.kpi_doc_data_get()::text not like '%ผู้ป่วยลับ สาม%' then raise exception 'E7 undo %', j; end if;
  -- E8
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true); perform public.pi_log_case(c1); perform public.pi_log_case(c1); perform public.pi_log_case(c2);
  begin perform public.pi_access_logs(30); raise exception 'E8 nurse reads log'; exception when others then if sqlerrm <> 'forbidden_admin_head_only' then raise; end if; end;
  begin perform 1 from public.pi_access_log; raise exception 'E8 table readable'; exception when insufficient_privilege then null; end;
  begin delete from public.pi_access_log; raise exception 'E8 table writable'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', d, 'role', 'authenticated')::text, true); begin perform public.pi_access_logs(30); raise exception 'E8 deputy reads log'; exception when others then if sqlerrm <> 'forbidden_admin_head_only' then raise; end if; end;
  foreach g in array array[h::text, o1::text] loop
    perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true); j := public.pi_access_logs(30);
    select count(*), max((e ->> 'n')::int) into k, id0 from jsonb_array_elements(j) e where e ->> 'nid' = 'E_W' and e ->> 'k' = 'case'; if k <> 2 or id0 <> 2 then raise exception 'E8 cases % %', k, id0; end if;
    select count(*) into k from jsonb_array_elements(j) e where e ->> 'k' = 'list' and e ->> 'nid' = 'E_W'; if k <> 1 then raise exception 'E8 list %', k; end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', o2, 'role', 'authenticated')::text, true); if public.pi_access_logs(30)::text like '%E_W%' then raise exception 'E8 other ward log'; end if;
  perform set_config('role', 'postgres', true); update public.pi_access_log set last_at = now() - interval '31 minutes' where nurse_id = 'E_W'; perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true);
  perform public.pi_log_case(c1); perform set_config('role', 'postgres', true); select count(*) into k from public.pi_access_log where nurse_id = 'E_W' and kind = 'case'; if k <> 3 then raise exception 'E8 new visit %', k; end if;
  update public.pi_access_log set last_at = now() - interval '366 days' where kind = 'case'; execute $q$select count(*), min(command) from cron.job where jobname = 'pi-access-purge'$q$ into k, q; if k <> 1 then raise exception 'E8 jobs %', k; end if; execute q;
  if exists (select 1 from public.pi_access_log where kind = 'case') or not exists (select 1 from public.pi_access_log) then raise exception 'E8 purge'; end if;
  -- E9
  foreach g in array array['anon', 'authenticated'] loop
    foreach v in array array['pi_key()', 'pi_seal(text,text)', 'pi_open(text,text)', 'pi_an_hash(text,text,text)', 'kpi_unseal(jsonb)', 'pi_access_note(text,uuid)', 'pi_records_seal()', 'kpi_doc_data_seal()', 'kpi_doc_sub_seal()', 'kpi_reset_log_seal()'] loop
      if has_function_privilege(g, 'public.' || v, 'execute') then raise exception 'E9 % %', g, v; end if; end loop;
  end loop;
  foreach v in array array['pi_read(date,date,uuid[],boolean,text)', 'pi_log_case(uuid)', 'pi_access_logs(integer)'] loop if has_function_privilege('anon', 'public.' || v, 'execute') then raise exception 'E9 anon %', v; end if; end loop;
  raise notice 'E1 E2 E3 E4 E5 E6 E7 E8 E9 ok'; raise notice 'ALL KPI-P7 SQL CASES PASSED';
end $t$;
rollback;
