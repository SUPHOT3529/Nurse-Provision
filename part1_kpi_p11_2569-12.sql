-- part1_kpi_p11_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p10_2569-12.sql · รันซ้ำได้ (idempotent) · ไม่ลบและไม่แก้ข้อมูล
-- ขึ้นเว็บ .950 ก่อน แล้วจึงรันไฟล์นี้ (เว็บ .950 ใช้ได้ทั้งก่อนและหลังรัน)
-- 1) แอดมินหอดูได้ทุกเคสและทุกเอกสาร แต่เพิ่ม/แก้/ลบเคส ผลรายวัน และตัวเลขในเอกสารไม่ได้ · แอดมินที่เป็นเจ้าของเคสหรือผู้รับผิดชอบเอกสารเองยังลงงานของตัวเองได้
--    หัวหน้าหอ พยาบาลเจ้าของเคส และพยาบาลผู้รับผิดชอบเอกสาร ทำได้เหมือนเดิม
--    แอดมินยังอนุมัติ/ส่งกลับ มอบหมาย โอนเคส ล้าง/กู้คืนข้อมูล แก้ลิงก์ ส่งออกไฟล์ และปิดปีงบได้เหมือนเดิม
-- 2) ประวัติ "แก้ข้อมูลหลังอนุมัติ" เก็บชื่อและบทบาทของผู้แก้ ใช้ในสถิติรายบุคคล
-- ย้อนกลับ: Reference/rollback_part1_kpi_p11.sql
begin;

-- ---------- ตัวเลขในเอกสาร: แอดมินที่ไม่ใช่ผู้รับผิดชอบ เปลี่ยนได้เฉพาะลิงก์และประวัติไฟล์ ----------
create or replace function public.kpi_admin_view_only(p_org text, p_pk text, p_nid text, p_role text, p_old jsonb, p_new jsonb)
returns void
language plpgsql
stable security definer
set search_path = public
as $$
declare k constant text[] := array['gdocs', 'strokeUrl', 'piSheetUrl', 'icUrl', 'ic70Url', 'noUrl', 'noLinks'];
begin
  if p_role is distinct from 'admin' then return; end if;
  if exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = p_org and o.perm_key = p_pk and o.nurse_id = nullif(btrim(coalesce(p_nid, '')), '')) then return; end if;
  if coalesce(p_old, '{}'::jsonb) - k is distinct from coalesce(p_new, '{}'::jsonb) - k then raise exception 'forbidden_admin_view_only'; end if;
end
$$;
revoke all on function public.kpi_admin_view_only(text, text, text, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.kpi_admin_view_only(text, text, text, text, jsonb, jsonb) to service_role;

-- ---------- แก้ฟังก์ชันเดิมเฉพาะบรรทัดที่เกี่ยวข้อง · ไม่ตรงฉบับที่คาดไว้ = หยุดทั้งไฟล์ ไม่มีอะไรเปลี่ยน ----------
do $do$
declare v_d text; v_r text[]; v_x text[][] := array[
  ['pi_can_edit(public.pi_records)',   $x$if v_role in ('admin', 'head') then$x$, $x$if v_role in ('head') then$x$],
  ['pi_can_delete(public.pi_records)', $x$if v_role in ('admin', 'head') then$x$, $x$if v_role in ('head') then$x$],
  ['kpi_doc_data_save(text,jsonb,text)', $x$    update public.kpi_doc_data d set data = p_data,$x$, $x$    perform public.kpi_admin_view_only(v_org, v_pk, v_nid, v_role, v_cur.data, p_data);
    update public.kpi_doc_data d set data = p_data,$x$],
  ['kpi_doc_data_save(text,jsonb,text)', $x$    insert into public.kpi_doc_data (org_owner_id,$x$, $x$    perform public.kpi_admin_view_only(v_org, v_pk, v_nid, v_role, null, p_data);
    insert into public.kpi_doc_data (org_owner_id,$x$],
  ['kpi_doc_data_save(text,jsonb,text)', $x$'data_changed', auth.uid(), v_nid, '{}'::jsonb)$x$, $x$'data_changed', auth.uid(), v_nid, jsonb_build_object('role', v_role))$x$],
  ['kpi_mark_doc_changed(text,date,date,jsonb)', $x$'data_changed', auth.uid(), null, '{}'::jsonb)$x$, $x$'data_changed', auth.uid(), (select m.nurse_id from public.dr_me() m limit 1), jsonb_build_object('role', (select m.role from public.dr_me() m limit 1)))$x$]];
begin
  foreach v_r slice 1 in array v_x loop
    select pg_get_functiondef(('public.' || v_r[1])::regprocedure) into v_d;
    if strpos(v_d, v_r[3]) > 0 then continue; end if;
    if length(v_d) - length(replace(v_d, v_r[2], '')) <> length(v_r[2]) then raise exception '% ไม่ตรงฉบับที่คาดไว้: %', v_r[1], left(btrim(v_r[2]), 60); end if;
    execute replace(v_d, v_r[2], v_r[3]);
  end loop;
end
$do$;

-- ---------- เพิ่มผู้ป่วย: แอดมินเพิ่มได้เฉพาะเคสของตัวเอง ----------
drop policy if exists pi_insert on public.pi_records;
create policy pi_insert on public.pi_records
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = pi_records.org_owner_id
        and (m.role <> 'admin' or (btrim(m.nurse_id) <> '' and m.nurse_id = pi_records.nurse_id
             and not (coalesce(pi_records.hapi, '{}'::jsonb) ?| array['tempTransfer', 'transfers'])))
    )
  );

-- ---------- Service Profile: แอดมินเปลี่ยนได้เฉพาะช่องงานระบบ (ลิงก์ไฟล์ PDF · ปิดปีงบ) ----------
-- ทำงานเฉพาะเมื่อเขียนตรงจากเว็บ (current_user = authenticated) · ล้าง/กู้คืนของแอดมินเขียนผ่านฟังก์ชัน security definer จึงผ่าน และเว็บปลอมทางผ่านนี้ไม่ได้
create or replace function public.kpi_sp_admin_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  k constant text[] := array['drive_url', 'pdf_exported_at', 'archived', 'archive_drive_url', 'archived_at', 'archived_cases', 'archive'];
  v_old jsonb;
begin
  if current_user <> 'authenticated' or not exists (select 1 from public.dr_me() m where m.role = 'admin') then return new; end if;
  if tg_op = 'UPDATE' then
    if (new.org_owner_id, new.fy_be) is distinct from (old.org_owner_id, old.fy_be) then raise exception 'forbidden_admin_view_only'; end if;
    v_old := old.metrics_json;
  else
    select y.metrics_json into v_old from public.kpi_service_profile_yearly y where y.org_owner_id = new.org_owner_id and y.fy_be = new.fy_be;
  end if;
  if coalesce(v_old, '{}'::jsonb) - k is distinct from coalesce(new.metrics_json, '{}'::jsonb) - k then raise exception 'forbidden_admin_view_only'; end if;
  return new;
end
$$;
revoke all on function public.kpi_sp_admin_guard() from public, anon, authenticated;
drop trigger if exists trg_kpi_sp_admin_guard on public.kpi_service_profile_yearly;
create trigger trg_kpi_sp_admin_guard before insert or update on public.kpi_service_profile_yearly for each row execute function public.kpi_sp_admin_guard();
commit;
notify pgrst, 'reload schema';
