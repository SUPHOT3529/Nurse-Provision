-- ย้อนกลับ part1_kpi_p6_2569-12.sql ให้เหมือนหลังรัน p5 · รันซ้ำได้ · ไม่ลบข้อมูล
begin;
drop policy if exists wf_select on public.ward_files;
create policy wf_select on public.ward_files for select to authenticated
  using (deleted_at is null and exists (select 1 from public.dr_me() m where m.org_owner_id = ward_files.org_owner_id));
drop policy if exists wf_insert on public.ward_files;
create policy wf_insert on public.ward_files for insert to authenticated
  with check (exists (select 1 from public.dr_me() m where m.org_owner_id = ward_files.org_owner_id));
grant execute on function public.pi_stamp_discharge_logged_at() to public, anon, authenticated;
do $do$ begin
  if to_regnamespace('cron') is not null then
    perform cron.unschedule(j.jobname) from cron.job j where j.jobname = 'kpi-reset-purge';
  end if;
end $do$;
commit;
notify pgrst, 'reload schema';
