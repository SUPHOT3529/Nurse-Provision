-- ย้อนกลับ part1_kpi_p11_2569-12.sql ให้เหมือนหลังรัน p10 · รันซ้ำได้ · ไม่แตะข้อมูล
-- หลังย้อนแล้ว แอดมินหอแก้เคสและตัวเลขเอกสารผ่านฐานข้อมูลได้เหมือนเดิม (ปุ่มบนเว็บ .950 ยังซ่อนอยู่)
begin;
do $do$
declare v_d text; v_r text[]; v_x text[][] := array[
  ['pi_can_edit(public.pi_records)',   $x$if v_role in ('admin', 'head') then$x$, $x$if v_role in ('head') then$x$],
  ['pi_can_delete(public.pi_records)', $x$if v_role in ('admin', 'head') then$x$, $x$if v_role in ('head') then$x$],
  ['kpi_doc_data_save(text,jsonb,text)', '', $x$    perform public.kpi_admin_view_only(v_org, v_pk, v_nid, v_role, v_cur.data, p_data);
$x$],
  ['kpi_doc_data_save(text,jsonb,text)', '', $x$    perform public.kpi_admin_view_only(v_org, v_pk, v_nid, v_role, null, p_data);
$x$],
  ['kpi_doc_data_save(text,jsonb,text)', $x$'data_changed', auth.uid(), v_nid, '{}'::jsonb)$x$, $x$'data_changed', auth.uid(), v_nid, jsonb_build_object('role', v_role))$x$],
  ['kpi_mark_doc_changed(text,date,date,jsonb)', $x$'data_changed', auth.uid(), null, '{}'::jsonb)$x$, $x$'data_changed', auth.uid(), (select m.nurse_id from public.dr_me() m limit 1), jsonb_build_object('role', (select m.role from public.dr_me() m limit 1)))$x$]];
begin
  foreach v_r slice 1 in array v_x loop
    select pg_get_functiondef(('public.' || v_r[1])::regprocedure) into v_d;
    if strpos(v_d, v_r[3]) > 0 then execute replace(v_d, v_r[3], v_r[2]);
    elsif v_r[2] <> '' and strpos(v_d, v_r[2]) = 0 then raise exception '% ไม่ตรงฉบับ p11', v_r[1]; end if;
  end loop;
end
$do$;
drop policy if exists pi_insert on public.pi_records;
create policy pi_insert on public.pi_records
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = pi_records.org_owner_id
    )
  );
drop trigger if exists trg_kpi_sp_admin_guard on public.kpi_service_profile_yearly;
drop function if exists public.kpi_sp_admin_guard();
drop function if exists public.kpi_admin_view_only(text, text, text, text, jsonb, jsonb);
commit;
notify pgrst, 'reload schema';
