-- tests/test_kpi_p9.sql · Reviewer fixture (.940) · part1_kpi_p9_2569-12.sql · BEGIN … ROLLBACK (fake people and patients)
-- G1 the yearly check is for admin and head of the ward only, the inner function for nobody   G2 it counts exactly the rows the purge deletes
-- G3 purge refused: label without a check, check of another state (record, daily entry or fix request changed or added)   G4 purge works when the check matches, deletes only that year
-- G5 Stroke COC %: patients still in the ward and Dead / Refer never raise it
-- Pass = "ALL KPI-P9 SQL CASES PASSED"
begin;
do $t$
declare
  o uuid := '91111111-1111-1111-1111-111111111111'; o2 uuid := '91111111-1111-1111-1111-111111111112'; h uuid := '91111111-1111-1111-1111-111111111113'; n uuid := '91111111-1111-1111-1111-111111111114';
  c1 uuid := '9c000000-0000-0000-0000-000000000001'; c2 uuid := '9c000000-0000-0000-0000-000000000002'; c3 uuid := '9c000000-0000-0000-0000-000000000003'; j jsonb; e text; i int; u uuid;
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o,o2,h,n]) y;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o, o, 'g_a', 'admin', null, 'A', true), (o2, o2, 'g_b', 'admin', null, 'B', true), (h, o, 'g_h', 'head', 'G_H', 'H', true), (n, o, 'g_n', 'nurse', 'G_N', 'N', true);
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  -- c1 discharged in FY 2566 · c2 admitted in FY 2566, discharged in FY 2567 · c3 other ward
  insert into public.pi_records (id, org_owner_id, an, admit_date, discharge_date, nurse_id) values (c1, o::text, 'G-1', '2023-01-05', '2023-01-20', 'G_N'), (c2, o::text, 'G-2', '2023-09-25', '2023-10-03', 'G_N');
  insert into public.pi_daily (org_owner_id, record_id, d, bi) values (o::text, c1, '2023-01-06', 10), (o::text, c1, '2023-01-07', 11), (o::text, c2, '2023-09-26', 9);
  perform set_config('request.jwt.claims', json_build_object('sub', o2, 'role', 'authenticated')::text, true);
  insert into public.pi_records (id, org_owner_id, an, admit_date, discharge_date) values (c3, o2::text, 'G-1', '2023-01-05', '2023-01-20');
  -- G1
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  begin perform public.kpi_sp_archive_sig(2566); raise exception 'G1 nurse'; exception when others then if sqlerrm <> 'forbidden_admin_head_only' then raise; end if; end;
  begin perform public.kpi_sp_archive_sig_core(o::text, 2566); raise exception 'G1 core'; exception when insufficient_privilege then null; end;
  perform set_config('role', 'anon', true);
  begin perform public.kpi_sp_archive_sig(2566); raise exception 'G1 anon'; exception when insufficient_privilege then null; end;
  -- G2
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  j := public.kpi_sp_archive_sig(2566);
  if (j ->> 'cases', j ->> 'days', j ->> 'fixes') is distinct from ('1', '2', '0') then raise exception 'G2 %', j; end if;
  if (public.kpi_sp_archive_sig(2567) ->> 'cases') <> '1' or public.kpi_sp_archive_sig(2566) <> j then raise exception 'G2 other year / unstable'; end if;
  raise notice 'G1 G2 ok';
  -- G3
  insert into public.kpi_service_profile_yearly (org_owner_id, fy_be, metrics_json) values (o::text, 2566, '{"archived":true,"archive_drive_url":"https://drive.google.com/x"}');
  begin perform public.kpi_sp_purge_old_data(2566); raise exception 'G3 label only'; exception when others then if sqlerrm <> 'archive_outdated' then raise; end if; end;
  for i in 1..4 loop
    begin
      update public.kpi_service_profile_yearly set metrics_json = jsonb_set(metrics_json, '{archive}', public.kpi_sp_archive_sig(2566)) where org_owner_id = o::text and fy_be = 2566;
      if i = 1 then update public.pi_records set note = 'แก้' where id = c1;
      elsif i = 2 then insert into public.pi_daily (org_owner_id, record_id, d, bi) values (o::text, c1, '2023-01-08', 12);
      elsif i = 3 then update public.pi_daily set bi = 5 where record_id = c1 and d = '2023-01-06';
      else update public.pi_records set discharge_date = '2023-09-30' where id = c2; end if;
      perform public.kpi_sp_purge_old_data(2566); raise exception 'G3 purged after change %', i;
    exception when others then e := sqlerrm; if e <> 'archive_outdated' then raise; end if; end;
  end loop;
  if (select count(*) from public.pi_records where id in (c1, c2)) <> 2 or public.kpi_sp_archive_sig(2566) <> j then raise exception 'G3 rows touched'; end if;
  -- G4
  update public.kpi_service_profile_yearly set metrics_json = jsonb_set(metrics_json, '{archive}', j) where org_owner_id = o::text and fy_be = 2566;
  perform set_config('request.jwt.claims', json_build_object('sub', n, 'role', 'authenticated')::text, true);
  begin perform public.kpi_sp_purge_old_data(2566); raise exception 'G4 nurse'; exception when others then if sqlerrm <> 'forbidden_admin_head_only' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', h, 'role', 'authenticated')::text, true);
  j := public.kpi_sp_purge_old_data(2566);
  if (j ->> 'deleted_records', j ->> 'deleted_daily') is distinct from ('1', '2') then raise exception 'G4 %', j; end if;
  perform set_config('role', 'postgres', true);
  if (select array_agg(id order by id) from public.pi_records where id in (c1, c2, c3)) <> array[c2, c3] or (select count(*) from public.pi_daily where record_id = c2) <> 1 then raise exception 'G4 wrong rows deleted'; end if;
  raise notice 'G3 G4 ok';
  -- G5
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, an, admit_date, discharge_date, nurse_id, diseases, hapi) values
    (o::text, 'S-1', '2025-03-01', null, 'G_N', '["_stroke"]', '{"stroke":{"coc":"ส่งต่อเยี่ยมบ้าน (COC)"}}'),
    (o::text, 'S-2', '2025-03-02', '2025-03-08', 'G_N', '["_stroke"]', '{"stroke":{"coc":"ส่งต่อเยี่ยมบ้าน (COC)"},"dc":{"reason":"เสียชีวิต"}}'),
    (o::text, 'S-3', '2025-03-03', '2025-03-08', 'G_N', '["_stroke"]', '{"stroke":{"coc":"นัด F/U ติดตามต่อ"},"dc":{"reason":"ทุเลา"}}');
  j := public.pi_ward_summary('2025-03-01', '2025-03-31') -> 'stroke';
  if (j ->> 'cocPct')::numeric is distinct from 0 or (j ->> 'cocSent') <> '2' then raise exception 'G5 % %', j ->> 'cocPct', j ->> 'cocSent'; end if;
  insert into public.pi_records (org_owner_id, an, admit_date, discharge_date, nurse_id, diseases, hapi) values (o::text, 'S-4', '2025-03-04', '2025-03-09', 'G_N', '["_stroke"]', '{"stroke":{"coc":"ส่งต่อเยี่ยมบ้าน (COC)"},"dc":{"reason":"ทุเลา"}}');
  if (public.pi_ward_summary('2025-03-01', '2025-03-31') #>> '{stroke,cocPct}')::numeric is distinct from 50 then raise exception 'G5 half'; end if;
  raise notice 'G5 ok'; raise notice 'ALL KPI-P9 SQL CASES PASSED';
end
$t$;
rollback;
