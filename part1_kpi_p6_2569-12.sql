-- part1_kpi_p6_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p5_2569-12.sql · รันซ้ำได้ (idempotent)
-- ความปลอดภัยข้อมูล KPI (.931) · ไม่แก้และไม่ลบข้อมูล KPI ในทะเบียน
-- 1) รายการไฟล์ KPI/เวชระเบียนใน ward_files: เห็นเฉพาะแอดมิน หัวหน้าหอ และผู้รับผิดชอบเอกสารนั้น · ไฟล์ทั่วไป (ตารางเวร โอที) เห็นทั้งหอเหมือนเดิม
-- 2) เพิ่มรายการไฟล์ได้เฉพาะผู้จัดการหอ และลิงก์ต้องเป็น Google Drive/Docs เท่านั้น (กันลิงก์ปลอม) · สะพาน Drive ใช้ service key ไม่กระทบ
-- 3) สำเนากู้คืนของการล้างข้อมูล KPI (มีข้อมูลผู้ป่วย) ลบเองทุกวันเมื่อเกิน 30 วัน · เดิมลบเฉพาะเมื่อมีการล้างครั้งถัดไป
-- 4) ปิดฟังก์ชัน trigger ที่ผู้ไม่ล็อกอินเรียกได้
-- ย้อนกลับ: Reference/rollback_part1_kpi_p6.sql
begin;

drop policy if exists wf_select on public.ward_files;
create policy wf_select on public.ward_files for select to authenticated using (
  deleted_at is null
  and exists (
    select 1 from public.dr_me() m
     where m.org_owner_id = ward_files.org_owner_id
       and (m.role in ('admin', 'head')
            or (ward_files.perm_key is null
                and ward_files.category !~ '^(FILE KPI|KPI$|เวชระเบียน_IC$|Archive_Yearly$)'
                and ward_files.filename !~ '^Backup_Snapshot_')
            or (ward_files.perm_key is not null and public.kpi_can_read_doc(ward_files.org_owner_id, ward_files.perm_key))))
);

drop policy if exists wf_insert on public.ward_files;
create policy wf_insert on public.ward_files for insert to authenticated with check (
  exists (select 1 from public.dr_me() m where m.org_owner_id = ward_files.org_owner_id and m.role in ('admin', 'head', 'deputy'))
  and (drive_url is null or drive_url ~ '^https://(drive|docs)\.google\.com/')
);

revoke all on function public.pi_stamp_discharge_logged_at() from public, anon, authenticated;

do $do$
begin
  if to_regnamespace('cron') is null then
    raise notice 'KPI_P6: ไม่มี pg_cron ในฐานนี้ · ข้ามการตั้งเวลา';
    return;
  end if;
  perform cron.schedule('kpi-reset-purge', '27 20 * * *', $q$delete from public.kpi_reset_log where at < now() - interval '30 days'$q$);
end
$do$;

commit;
notify pgrst, 'reload schema';
