-- tests/test_kpi_p5.sql · Reviewer fixture (.928) · part1_kpi_p5_2569-12.sql · BEGIN … ROLLBACK
-- G1 admin and head send to anyone in the ward but themselves, a document owner only to the nurse of a case and only for their own document, other nurses never; only to an active account of the same ward, a case only to its own nurse, once per 30 minutes   G2 the receiver sees and acknowledges only their own, a document owner also reads their own document, others and other wards see nothing, nobody writes the table directly
-- Pass = "ALL KPI-P5 SQL CASES PASSED"
begin;
do $t$
declare
  o1 uuid := '71111111-1111-1111-1111-111111111111'; o2 uuid := '72222222-2222-2222-2222-222222222222'; h uuid := 'f1000000-0000-0000-0000-000000000001'; n uuid := 'f1000000-0000-0000-0000-000000000002'; z uuid := 'f1000000-0000-0000-0000-000000000003'; x uuid := 'f1000000-0000-0000-0000-000000000004'; w uuid := 'f1000000-0000-0000-0000-000000000005';
  c uuid := gen_random_uuid(); u uuid; a bigint; b bigint; k int; e text; q text[];
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o1,o2,h,n,z,x,w]) y on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o1, o1, 'g_a', 'admin', null, 'A', true), (o2, o2, 'g_a2', 'admin', null, 'A2', true), (h, o1, 'g_h', 'head', 'G_H', 'H', true), (n, o1, 'g_n', 'nurse', 'G_N', 'N', true), (z, o1, 'g_z', 'nurse', 'G_Z', 'Z', false), (x, o2, 'g_x', 'nurse', 'G_X', 'X', true), (w, o1, 'g_w', 'nurse', 'G_W', 'W', true);
  insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id) values (o1::text, 'pc', 'G_W');
  insert into public.pi_records (id, org_owner_id, an, pt_name, admit_date, nurse_id, diseases) values (c, o1::text, 'G1', 'x', '2026-12-01', 'G_N', '["_dm"]');
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', o1, 'role', 'authenticated')::text, true);
  a := public.kpi_nudge_send('G_N', 'dm', '2569-12', c::text, 'รีบหน่อย'); b := public.kpi_nudge_send('G_H', 'dm', '2569-12');
  foreach q slice 1 in array array[['G_N','dm','2569-12','','nudged_recently'], ['G_Z','dm','2569-12','','target_no_account'], ['G_X','dm','2569-12','','target_no_account'], ['G_H','pc','2569-12',c::text,'case_not_of_target'], ['G_H','pc','69-12','','invalid_params'], ['G_H','p c','2569-12','','invalid_params']] loop
    begin perform public.kpi_nudge_send(q[1], q[2], q[3], q[4], null); raise exception 'G1 accepted %', q; exception when others then get stacked diagnostics e = message_text; if e <> q[5] then raise exception 'G1 % -> %', q, e; end if; end;
  end loop;
  begin perform public.kpi_nudge_send('G_H', 'pc', '2569-12', null, repeat('x', 201)); raise exception 'G1 long note'; exception when others then get stacked diagnostics e = message_text; if e <> 'invalid_params' then raise exception 'G1 long %', e; end if; end;
  if (select count(*) from public.kpi_nudges) <> 2 then raise exception 'G2 admin view'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true);
  foreach q slice 1 in array array[['G_N','dm','2569-12',c::text,'forbidden_out_of_scope'], ['G_N','pc','2569-12','','forbidden_out_of_scope'], ['G_H','pc','2569-12','','forbidden_out_of_scope'], ['G_H','pc','2569-12',c::text,'case_not_of_target'], ['G_W','pc','2569-12',c::text,'invalid_params']] loop
    begin perform public.kpi_nudge_send(q[1], q[2], q[3], q[4], null); raise exception 'G1 owner accepted %', q; exception when others then get stacked diagnostics e = message_text; if e <> q[5] then raise exception 'G1 owner % -> %', q, e; end if; end;
  end loop;
  if (select count(*) from public.kpi_nudges) <> 0 then raise exception 'G2 owner sees other documents'; end if;
  k := public.kpi_nudge_send('G_N', 'pc', '2569-12', c::text); if (select array_agg(by_nurse || perm_key) from public.kpi_nudges) <> array['G_Wpc'] or public.kpi_nudge_seen(k) then raise exception 'G2 owner view'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  perform public.kpi_nudge_send('G_W', 'stat', '2569-12'); if (select count(*) from public.kpi_nudges) <> 4 then raise exception 'G2 head view'; end if;
  begin perform public.kpi_nudge_send('G_H', 'stat', '2569-12'); raise exception 'G1 head self'; exception when others then get stacked diagnostics e = message_text; if e <> 'invalid_params' then raise exception 'G1 head self %', e; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  begin perform public.kpi_nudge_send('G_H', 'dm', '2570-01', c::text); raise exception 'G1 staff sent'; exception when others then get stacked diagnostics e = message_text; if e <> 'forbidden_out_of_scope' then raise exception 'G1 staff %', e; end if; end;
  if (select array_agg(id order by id) from public.kpi_nudges) <> array[a, k] or public.kpi_nudge_seen(b) or not public.kpi_nudge_seen(a) then raise exception 'G2 nurse'; end if;
  begin insert into public.kpi_nudges (org_owner_id, target_nurse, perm_key, period_key, created_by) values (o1::text, 'G_N', 'dm', '2569-12', n); raise exception 'G2 direct write'; exception when insufficient_privilege then null; end;
  begin update public.kpi_nudges set note = 'x'; raise exception 'G2 direct update'; exception when insufficient_privilege then null; end;
  foreach u in array array[o2, x, z] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true); select count(*) into k from public.kpi_nudges; if k <> 0 then raise exception 'G2 leak % %', u, k; end if;
  end loop;
  perform set_config('role', 'anon', true); begin perform count(*) from public.kpi_nudges; raise exception 'G2 anon'; exception when insufficient_privilege then null; end;
  perform set_config('role', 'postgres', true); perform set_config('request.jwt.claims', '{}', true);
  if (select seen_at is null from public.kpi_nudges where id = a) or (select seen_at is not null from public.kpi_nudges where id = b) then raise exception 'G2 seen'; end if;
  raise notice 'G1 G2 ok'; raise notice 'ALL KPI-P5 SQL CASES PASSED';
end $t$;
rollback;
