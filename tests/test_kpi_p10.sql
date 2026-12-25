-- tests/test_kpi_p10.sql · fixture (.944) · part1_kpi_p10_2569-12.sql · BEGIN … ROLLBACK (fake people and patients)
-- H1 STEMI percentages: a patient whose result is still blank is not in the denominator   H2 all blank = 0, never a wrong 0 %   H3 the older fields keep their values
-- Pass = "ALL KPI-P10 SQL CASES PASSED"
begin;
do $t$
declare o uuid := 'a1111111-1111-1111-1111-111111111111'; n uuid := 'a1111111-1111-1111-1111-111111111114'; j jsonb;
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o,n]) y;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o, o, 'h_a', 'admin', null, 'A', true), (n, o, 'h_n', 'nurse', 'H_N', 'N', true);
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  insert into public.pi_records (org_owner_id, an, admit_date, discharge_date, nurse_id, diseases, hapi) values
    (o::text, 'H-1', '2025-03-01', '2025-03-05', 'H_N', '["_stemi"]', '{"stemi":{"grp":"STEMI","ekg10":"Y","dx20":"Y","coc":"Y"}}'),
    (o::text, 'H-2', '2025-03-02', '2025-03-06', 'H_N', '["_stemi"]', '{"stemi":{"grp":"STEMI","ekg10":"N","coc":"N"}}'),
    (o::text, 'H-3', '2025-03-03', '2025-03-07', 'H_N', '["_stemi"]', '{"stemi":{"grp":"STEMI","ekg10":"","dx20":""}}'),
    (o::text, 'H-4', '2025-03-04', '2025-03-08', 'H_N', '["_stemi"]', '{"stemi":{"grp":"NSTEMI","ekg10":"Y","dx20":"N","coc":"Y"}}'),
    (o::text, 'H-5', '2025-04-04', '2025-04-08', 'H_N', '["_stemi"]', '{"stemi":{"grp":"STEMI"}}');
  j := public.pi_ward_summary('2025-03-01', '2025-03-31') -> 'stemi';
  if (j ->> 'ekgD', j ->> 'dxD', j ->> 'cocD') is distinct from ('2', '1', '3') then raise exception 'H1 %', j; end if;
  raise notice 'H1 ok';
  if (j ->> 'stemi', j ->> 'nstemi', j ->> 'ekg10', j ->> 'dx20', j ->> 'cocSn') is distinct from ('3', '1', '1', '1', '2') then raise exception 'H3 %', j; end if;
  j := public.pi_ward_summary('2025-04-01', '2025-04-30') -> 'stemi';
  if (j ->> 'stemi', j ->> 'ekgD', j ->> 'dxD', j ->> 'cocD') is distinct from ('1', '0', '0', '0') then raise exception 'H2 %', j; end if;
  raise notice 'H2 H3 ok'; raise notice 'ALL KPI-P10 SQL CASES PASSED';
end
$t$;
rollback;
