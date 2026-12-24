-- part1_role_p8_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p7_2569-12.sql · รันซ้ำได้ (idempotent)
-- ตัดบทบาทบัญชี "รองหัวหน้า" (deputy) ออก (.938): app_users รับได้เฉพาะ admin · head · nurse
-- ปิดที่ประตูเดียว: ฟังก์ชันและ policy เดิมที่ยังมีคำว่า deputy อ่านบทบาทจาก app_users จึงไม่มีใครเข้าทางนั้นได้อีก
-- ถ้ายังมีบัญชี deputy จะหยุดและไม่แก้อะไร (ไม่เปลี่ยนสิทธิ์ใครเอง)
-- ไม่เกี่ยวกับ "ตำแหน่ง" ในตารางเวร
-- ย้อนกลับ: Reference/rollback_part1_role_p8.sql
begin;
do $$
declare n integer;
begin
  select count(*) into n from public.app_users where role = 'deputy';
  if n > 0 then raise exception 'P8_DEPUTY_ACCOUNTS_EXIST: % บัญชี · เปลี่ยนบทบาทในโปรแกรมก่อน', n; end if;
end
$$;
alter table public.app_users drop constraint if exists app_users_role_check;
alter table public.app_users add constraint app_users_role_check check (role in ('admin', 'head', 'nurse'));
commit;
notify pgrst, 'reload schema';
