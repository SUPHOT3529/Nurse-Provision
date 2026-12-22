-- ยกเลิกแล้ว (.915) · ห้ามรัน · ใช้แทน: part1_kpi_p1_908_2569-12.sql → part1_kpi_p1_fix_2569-12.sql → part1_kpi_p2_2569-12.sql
do $$ begin raise exception 'KPI_FILE_RETIRED: Kpi_Owner_Self_Email_2569_12.sql ยกเลิกแล้ว ให้ใช้ part1_kpi_p1_908_2569-12.sql → part1_kpi_p1_fix_2569-12.sql → part1_kpi_p2_2569-12.sql'; end $$;
