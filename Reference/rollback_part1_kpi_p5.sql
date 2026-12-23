-- ย้อนกลับ part1_kpi_p5_2569-12.sql · ลบเฉพาะระบบแจ้งเตือน (รายการแจ้งเตือนหายไปด้วย) ไม่แตะข้อมูล KPI
begin;
drop function if exists public.kpi_nudge_send(text, text, text, text, text);
drop function if exists public.kpi_nudge_seen(bigint);
drop table if exists public.kpi_nudges;
commit;
notify pgrst, 'reload schema';
