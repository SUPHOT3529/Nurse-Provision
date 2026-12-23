-- tests/test_kpi_p6.sql · Reviewer fixture (.931) · part1_kpi_p6_2569-12.sql · BEGIN … ROLLBACK
-- H1 KPI file rows: admin and head all, a document owner own document only, other nurses and other wards none; general files stay visible to the whole ward   H2 only ward managers add rows, Google links only   H3 reset copies older than 30 days are purged by the schedule, newer ones stay   H4 trigger function not callable
-- Pass = "ALL KPI-P6 SQL CASES PASSED"
begin;
do $t$
declare
  o1 uuid := '71111111-1111-1111-1111-111111111111'; o2 uuid := '72222222-2222-2222-2222-222222222222'; h uuid := 'f1000000-0000-0000-0000-000000000001'; n uuid := 'f1000000-0000-0000-0000-000000000002'; w uuid := 'f1000000-0000-0000-0000-000000000005'; x uuid := 'f1000000-0000-0000-0000-000000000004'; z uuid := 'f1000000-0000-0000-0000-000000000003';
  g text; q text; r record; k int;
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o1,o2,h,n,w,x,z]) y on conflict (id) do nothing;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o1, o1, 'g_a', 'admin', null, 'A', true), (o2, o2, 'g_a2', 'admin', null, 'A2', true), (h, o1, 'g_h', 'head', 'G_H', 'H', true), (n, o1, 'g_n', 'nurse', 'G_N', 'N', true), (w, o1, 'g_w', 'nurse', 'G_W', 'W', true), (x, o2, 'g_x', 'nurse', 'G_X', 'X', true), (z, o1, 'g_z', 'nurse', 'G_Z', 'Z', false);
  insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id) values (o1::text, 'pc', 'G_W');
  insert into public.ward_files (org_owner_id, drive_file_id, filename, category, perm_key, deleted_at) values
    (o1::text, 'F1', 'a', 'FILE KPI 2570', 'pc', null), (o1::text, 'F2', 'b', 'FILE KPI 2570', 'dm', null), (o1::text, 'F3', 'c', 'FILE KPI 2570', null, null), (o1::text, 'F4', 'd', 'KPI', null, null), (o1::text, 'F5', 'e', 'เวชระเบียน_IC', null, null),
    (o1::text, 'F6', 'Backup_Snapshot_x.json', 'เอกสารทั่วไป', null, null), (o1::text, 'F7', 'f', 'ตารางเวร', null, null), (o1::text, 'F8', 'g', 'เอกสารทั่วไป', null, null), (o1::text, 'F9', 'h', 'ตารางเวร', null, now());
  for r in select * from (values (o1, 'F1F2F3F4F5F6F7F8'), (h, 'F1F2F3F4F5F6F7F8'), (w, 'F1F7F8'), (n, 'F7F8'), (x, ''), (o2, ''), (z, '')) v(u, want) loop
    perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', r.u, 'role', 'authenticated')::text, true);
    select coalesce(string_agg(drive_file_id, '' order by drive_file_id), '') into g from public.ward_files; if g <> r.want then raise exception 'H1 % sees % expected %', r.u, g, r.want; end if;
  end loop;
  for r in select * from (values (n, 'https://docs.google.com/forms/x', false), (w, 'https://drive.google.com/x', false), (h, 'https://evil.example/https://docs.google.com/', false), (h, 'https://drive.google.com/file/d/1/view', true), (o1, null, true), (o2, 'https://drive.google.com/x', false)) v(u, url, ok) loop
    perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', r.u, 'role', 'authenticated')::text, true);
    begin insert into public.ward_files (org_owner_id, drive_file_id, filename, category, drive_url) values (o1::text, 'N' || r.u || coalesce(r.url, ''), 'n', 'ตารางเวร', r.url); if not r.ok then raise exception 'H2 accepted % %', r.u, r.url; end if;
    exception when insufficient_privilege then if r.ok then raise exception 'H2 refused % %', r.u, r.url; end if; end;
  end loop;
  foreach g in array array['anon', 'authenticated'] loop if has_function_privilege(g, 'public.pi_stamp_discharge_logged_at()', 'execute') then raise exception 'H4 %', g; end if; end loop;
  perform set_config('role', 'postgres', true); perform set_config('request.jwt.claims', '{}', true);
  insert into public.kpi_reset_log (org_owner_id, by_name, reason, items, at) values (o1::text, 'old', 'ทดสอบสำเนาเก่า', '[]', now() - interval '31 days'), (o1::text, 'new', 'ทดสอบสำเนาใหม่', '[]', now() - interval '29 days');
  execute $q$select count(*), min(command) from cron.job where jobname = 'kpi-reset-purge'$q$ into k, q; if k <> 1 then raise exception 'H3 jobs %', k; end if; execute q;
  select string_agg(by_name, ',') into g from public.kpi_reset_log where org_owner_id = o1::text; if g is distinct from 'new' then raise exception 'H3 left %', g; end if;
  insert into public.pi_records (org_owner_id, an, pt_name, admit_date, discharge_date, nurse_id) values (o1::text, 'G1', 'x', '2026-12-01', '2026-12-02', 'G_N');   -- the trigger itself still runs
  raise notice 'H1 H2 H3 H4 ok'; raise notice 'ALL KPI-P6 SQL CASES PASSED';
end $t$;
rollback;
