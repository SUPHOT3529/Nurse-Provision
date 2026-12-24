-- ย้อนกลับ part1_role_p8_2569-12.sql ให้เหมือนหลังรัน p7 · รันซ้ำได้ · ไม่แตะข้อมูล
begin;
alter table public.app_users drop constraint if exists app_users_role_check;
alter table public.app_users add constraint app_users_role_check check (role in ('admin', 'head', 'deputy', 'nurse'));
commit;
notify pgrst, 'reload schema';
