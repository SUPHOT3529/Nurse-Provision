-- tests/test_kpi_p11.sql · fixture (.950) · part1_kpi_p11_2569-12.sql · BEGIN … ROLLBACK (fake people and patients)
-- K1 ward admin cannot add, change or delete cases and daily rows, not even with another nurse's name   K2 an admin who owns a case follows the nurse rules   K3 admin still reads everything, transfers, resets and restores
-- K4 document figures: admin refused, links and file history accepted, conflict answer first, responsible admin / nurse / head accepted   K5 Service Profile: admin only system fields, head all   K6 change after approval keeps person and role   K7 helpers not callable, texts stay sealed
-- Pass = "ALL KPI-P11 SQL CASES PASSED"
begin;
do $t$
declare
  o uuid := 'a1111111-1111-1111-1111-111111111111'; a uuid := 'a1111111-1111-1111-1111-111111111112'; h uuid := 'a1111111-1111-1111-1111-111111111113'; n uuid := 'a1111111-1111-1111-1111-111111111114'; w uuid := 'a1111111-1111-1111-1111-111111111115';
  c1 uuid := 'a2000000-0000-0000-0000-000000000001'; c2 uuid := 'a2000000-0000-0000-0000-000000000002'; d1 uuid := 'a3000000-0000-0000-0000-000000000001'; k int; j jsonb; r record; v text; id0 bigint; g text;
  doc jsonb := '{"sepsis":{"2570-01":[{"an":"K-1","name":"ผู้ป่วยลับ"}]}}'; sp jsonb := '{"wl":{"beds":"30","adl":"5"},"ind":{"a":{"v":"1"}}}';
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o, a, h, n, w]) y;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values
    (o, o, 'k_o', 'admin', null, 'O', true), (a, o, 'k_a', 'admin', 'K_A', 'A', true), (h, o, 'k_h', 'head', 'K_H', 'H', true), (n, o, 'k_n', 'nurse', 'K_N', 'N', true), (w, o, 'k_w', 'nurse', 'K_W', 'W', true);
  insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id) values (o::text, 'sepsis', 'K_W'), (o::text, 'dm', 'K_A');
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  insert into public.pi_records (id, org_owner_id, an, admit_date, nurse_id, diseases, hapi) values (c1, o::text, 'K-1', '2027-01-02', 'K_N', '["_sepsis"]', '{"sepsis":{"x":"1"}}');
  insert into public.pi_daily (id, org_owner_id, record_id, d, bi) values (d1, o::text, c1, '2027-01-03', 5);
  -- K1
  foreach g in array array[o::text, a::text] loop
    perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true);
    update public.pi_records set note = 'z' where id = c1; get diagnostics k = row_count; if k <> 0 then raise exception 'K1 admin changes a case'; end if;
    delete from public.pi_records where id = c1; get diagnostics k = row_count; if k <> 0 then raise exception 'K1 admin deletes a case'; end if;
    update public.pi_daily set bi = 9 where id = d1; get diagnostics k = row_count; if k <> 0 then raise exception 'K1 admin changes a day'; end if;
    delete from public.pi_daily where id = d1; get diagnostics k = row_count; if k <> 0 then raise exception 'K1 admin deletes a day'; end if;
    begin insert into public.pi_daily (org_owner_id, record_id, d, bi) values (o::text, c1, '2027-01-04', 5); raise exception 'K1 admin adds a day'; exception when insufficient_privilege then null; end;
    foreach v in array array['K_N', '', null] loop
      begin insert into public.pi_records (org_owner_id, an, admit_date, nurse_id) values (o::text, 'K-9', '2027-01-04', v); raise exception 'K1 admin adds a case for %', v; exception when insufficient_privilege then null; end;
    end loop;
    -- K3 reads
    select count(*) into k from public.pi_read(); if k <> 1 then raise exception 'K3 admin reads % cases', k; end if;
    select count(*) into k from public.pi_daily; if k <> 1 then raise exception 'K3 admin reads % days', k; end if;
  end loop;
  -- K2 (a = admin with a nurse id)
  begin insert into public.pi_records (org_owner_id, an, admit_date, nurse_id, hapi) values (o::text, 'K-8', '2027-01-04', 'K_A', '{"tempTransfer":{"from":"K_N"}}'); raise exception 'K2 forged transfer accepted'; exception when insufficient_privilege then null; end;
  insert into public.pi_records (id, org_owner_id, an, admit_date, nurse_id) values (c2, o::text, 'K-2', '2027-01-04', 'K_A');
  insert into public.pi_daily (org_owner_id, record_id, d, bi) values (o::text, c2, '2027-01-05', 5);
  update public.pi_records set note = 'z' where id = c2; get diagnostics k = row_count; if k <> 1 then raise exception 'K2 own case not editable'; end if;
  delete from public.pi_daily where record_id = c2; delete from public.pi_records where id = c2; get diagnostics k = row_count; if k <> 1 then raise exception 'K2 own case not deletable'; end if;
  -- K1 head and owner as before
  foreach g in array array[h::text, n::text] loop
    perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true);
    update public.pi_records set note = g where id = c1; get diagnostics k = row_count; if k <> 1 then raise exception 'K1 % cannot change', g; end if;
    update public.pi_daily set bi = 6 where id = d1; get diagnostics k = row_count; if k <> 1 then raise exception 'K1 % cannot change a day', g; end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true);
  update public.pi_records set note = 'w' where id = c1; get diagnostics k = row_count; if k <> 0 then raise exception 'K1 other nurse changes a case'; end if;
  -- K4
  j := public.kpi_doc_data_save('sepsis', doc, null); if not (j ->> 'ok')::boolean then raise exception 'K4 owner %', j; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  if public.kpi_doc_data_get()::text not like '%ผู้ป่วยลับ%' then raise exception 'K4 admin cannot read'; end if;
  if not (public.kpi_doc_data_save('sepsis', '{}', 'stale') ->> 'conflict')::boolean then raise exception 'K4 conflict'; end if;
  foreach v in array array['{}', '{"sepsis":{"2570-01":[]}}', (doc || '{"central":[{"n":1}]}')::text, (doc || '{"dzSub":{"x":1}}')::text] loop
    begin perform public.kpi_doc_data_save('sepsis', v::jsonb, j ->> 'v'); raise exception 'K4 admin saves %', v; exception when others then if sqlerrm <> 'forbidden_admin_view_only' then raise; end if; end;
  end loop;
  j := public.kpi_doc_data_save('sepsis', doc || '{"gdocs":{"sepsis_2570":{"url":"https://x"}}}', j ->> 'v'); if not (j ->> 'ok')::boolean then raise exception 'K4 file history %', j; end if;
  begin perform public.kpi_doc_data_save('mr', '{"mr":{"2570":{"1":{"n":"1"}}}}', null); raise exception 'K4 admin fills an unassigned document'; exception when others then if sqlerrm <> 'forbidden_admin_view_only' then raise; end if; end;
  if not (public.kpi_doc_data_save('no', '{"noUrl":"https://x","noLinks":{"a":"https://y"}}', null) ->> 'ok')::boolean then raise exception 'K4 links'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  if not (public.kpi_doc_data_save('dm', '{"dm":{"2570":{"1":{"n":"1"}}}}', null) ->> 'ok')::boolean then raise exception 'K4 responsible admin'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  if not (public.kpi_doc_data_save('mr', '{"mr":{"2570":{"1":{"n":"1"}}}}', null) ->> 'ok')::boolean then raise exception 'K4 head, unassigned document'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  begin perform public.kpi_doc_data_save('sepsis', '{}', j ->> 'v'); raise exception 'K4 other nurse saves'; exception when others then if sqlerrm <> 'forbidden_doc_owner_only' then raise; end if; end;
  -- K5
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  begin insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o::text, 2570, sp); raise exception 'K5 admin creates figures'; exception when others then if sqlerrm <> 'forbidden_admin_view_only' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o::text, 2570, sp);
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  begin update public.kpi_service_profile_yearly set metrics_json = jsonb_set(metrics_json, '{wl,beds}', '"99"') where fy_be = 2570; raise exception 'K5 admin changes figures'; exception when others then if sqlerrm <> 'forbidden_admin_view_only' then raise; end if; end;
  begin update public.kpi_service_profile_yearly set fy_be = 2571 where fy_be = 2570; raise exception 'K5 admin moves a year'; exception when others then if sqlerrm <> 'forbidden_admin_view_only' then raise; end if; end;
  begin insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o::text, 2570, '{"archived":true}') on conflict (org_owner_id, fy_be) do update set metrics_json = excluded.metrics_json; raise exception 'K5 admin drops figures'; exception when others then if sqlerrm <> 'forbidden_admin_view_only' then raise; end if; end;
  insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o::text, 2570, sp || '{"drive_url":"https://x","pdf_exported_at":"t"}') on conflict (org_owner_id, fy_be) do update set metrics_json = excluded.metrics_json;
  insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o::text, 2569, '{"archived":true,"archive":{"n":1}}');
  select metrics_json into j from public.kpi_service_profile_yearly where fy_be = 2570; if j ->> 'drive_url' <> 'https://x' or j #>> '{wl,beds}' <> '30' then raise exception 'K5 system fields %', j; end if;
  -- K3 reset and undo, transfer
  j := public.kpi_admin_reset(jsonb_build_array('{"t":"sp","fy":2570,"path":["wl","beds"]}'::jsonb, '{"t":"doc","k":"sepsis","path":["sepsis","2570-01"]}'::jsonb, jsonb_build_object('t', 'hp', 'id', c1, 'k', 'sepsis'),
    jsonb_build_object('t', 'day', 'id', d1, 'v', (select updated_at from public.pi_daily where id = d1))), 'ทดสอบ'); id0 := (j ->> 'id')::bigint;
  if j ->> 'n' <> '4' or exists (select 1 from public.pi_daily where id = d1) or (select metrics_json #> '{wl,beds}' from public.kpi_service_profile_yearly where fy_be = 2570) is not null then raise exception 'K3 reset %', j; end if;
  j := public.kpi_admin_reset_undo(id0); if j ->> 'restored' <> '4' then raise exception 'K3 undo %', j; end if;
  if (select metrics_json #>> '{wl,beds}' from public.kpi_service_profile_yearly where fy_be = 2570) <> '30' or not exists (select 1 from public.pi_daily where id = d1) or (select hapi #>> '{sepsis,x}' from public.pi_records where id = c1) <> '1' then raise exception 'K3 undo values'; end if;
  perform set_config('app.pi_xfer', '', true); perform public.pi_transfer(c1, 'permanent', 'K_W', null, 'ย้าย', 'ทดสอบ'); if (select nurse_id from public.pi_records where id = c1) <> 'K_W' then raise exception 'K3 transfer'; end if; perform set_config('app.pi_xfer', '', true);
  -- K6
  perform set_config('role', 'postgres', true); delete from public.kpi_doc_events where org_owner_id = o::text;
  insert into public.kpi_doc_submissions (org_owner_id, perm_key, period_key, fy_be, status) values (o::text, 'sepsis', '2570-01', 2570, 'approved'), (o::text, 'pi', '2570-01', 2570, 'approved') on conflict (org_owner_id, perm_key, period_key) do update set status = 'approved', data_changed_after_approve = false;
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true);
  update public.pi_records set note = 'แก้' where id = c1;
  perform set_config('role', 'postgres', true); select string_agg(perm_key || ':' || coalesce(actor_nurse, '-') || ':' || coalesce(detail_json ->> 'role', '-'), ',' order by perm_key) into v from public.kpi_doc_events where event_type = 'data_changed'; if v is distinct from 'pi:K_W:nurse,sepsis:K_W:nurse' then raise exception 'K6 case %', v; end if;
  perform set_config('role', 'postgres', true); update public.kpi_doc_submissions set data_changed_after_approve = false; delete from public.kpi_doc_events where org_owner_id = o::text; perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  select e.value ->> 'v' into v from jsonb_each(public.kpi_doc_data_get()) e where e.key = 'sepsis'; j := public.kpi_doc_data_save('sepsis', '{"sepsis":{"2570-01":[]}}', v); if not (j ->> 'ok')::boolean then raise exception 'K6 save %', j; end if;
  perform set_config('role', 'postgres', true); select string_agg(perm_key || ':' || coalesce(actor_nurse, '-') || ':' || coalesce(detail_json ->> 'role', '-'), ',') into v from public.kpi_doc_events where event_type = 'data_changed'; if v is distinct from 'sepsis:K_H:head' then raise exception 'K6 document %', v; end if;
  -- K7
  foreach g in array array['anon', 'authenticated'] loop
    foreach v in array array['kpi_admin_view_only(text,text,text,text,jsonb,jsonb)', 'kpi_sp_admin_guard()'] loop if has_function_privilege(g, 'public.' || v, 'execute') then raise exception 'K7 % %', g, v; end if; end loop;
  end loop;
  perform set_config('role', 'postgres', true); if exists (select 1 from public.kpi_doc_data d where d.data::text like '%ผู้ป่วยลับ%') then raise exception 'K7 readable text'; end if;
  raise notice 'K1 K2 K3 K4 K5 K6 K7 ok'; raise notice 'ALL KPI-P11 SQL CASES PASSED';
end
$t$;
rollback;
