-- ยกเลิกแล้ว (.915) · ห้ามรัน · ใช้แทน: tests/test_kpi_p1_fix.sql · tests/test_kpi_p2.sql
do $$ begin raise exception 'KPI_FILE_RETIRED: Test_Kpi_Phase1_Workflow.sql ยกเลิกแล้ว ให้ใช้ tests/test_kpi_p1_fix.sql · tests/test_kpi_p2.sql'; end $$;
