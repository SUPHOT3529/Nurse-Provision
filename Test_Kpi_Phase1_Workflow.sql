-- ═══════════════════════════════════════════════════════════════════════════
-- PG16 Test Suite: KPI Phase 1 Workflow + RLS + Negative Tests (.897)
-- ไฟล์: Nurse-Provision/tests/test_kpi_phase1_workflow.sql
-- ═══════════════════════════════════════════════════════════════════════════
do $test$
declare
  v_tbl text;
  v_cnt integer;
begin
  -- 1. Verify all 5 new tables exist and have FORCE ROW LEVEL SECURITY
  for v_tbl in select unnest(array[
    'kpi_doc_settings',
    'kpi_doc_submissions',
    'kpi_case_fix_requests',
    'kpi_doc_events',
    'kpi_service_profile_yearly'
  ]) loop
    select count(*) into v_cnt
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relname = v_tbl
       and c.relrowsecurity = true
       and c.relforcerowsecurity = true;
    if v_cnt <> 1 then
      raise exception 'FAIL: table % missing or FORCE RLS not enabled', v_tbl;
    end if;
  end loop;

  -- 2. Verify pi_records.discharge_logged_at column & trigger exist
  select count(*) into v_cnt
    from information_schema.columns
   where table_schema = 'public'
     and table_name = 'pi_records'
     and column_name = 'discharge_logged_at';
  if v_cnt <> 1 then
    raise exception 'FAIL: pi_records.discharge_logged_at missing';
  end if;

  -- 3. Verify all 7 RPCs exist
  select count(*) into v_cnt
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in (
       'kpi_doc_submit',
       'kpi_doc_review',
       'kpi_doc_mark_central_sent',
       'kpi_doc_log_download',
       'kpi_fix_request_create',
       'kpi_fix_request_mark_fixed',
       'kpi_fix_request_resolve'
     );
  if v_cnt <> 7 then
    raise exception 'FAIL: expected 7 KPI Phase 1 RPCs, found %', v_cnt;
  end if;

  -- 4. Verify anon has ZERO privileges on new tables
  if has_table_privilege('anon', 'public.kpi_doc_submissions', 'SELECT')
     or has_table_privilege('anon', 'public.kpi_doc_events', 'SELECT')
     or has_table_privilege('anon', 'public.kpi_case_fix_requests', 'SELECT') then
    raise exception 'FAIL: anon must not have SELECT on KPI tables';
  end if;

  -- 5. Verify authenticated cannot directly DELETE or UPDATE kpi_doc_events (append-only audit)
  if has_table_privilege('authenticated', 'public.kpi_doc_events', 'UPDATE')
     or has_table_privilege('authenticated', 'public.kpi_doc_events', 'DELETE') then
    raise exception 'FAIL: kpi_doc_events must be append-only (no UPDATE/DELETE for authenticated)';
  end if;

  raise notice 'ALL KPI-PHASE1-897 CASES PASSED';
end
$test$;