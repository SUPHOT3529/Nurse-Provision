-- ═══════════════════════════════════════════════════════════════════════════
-- KPI Phase 1 (.900): พยาบาลผู้รับมอบหมายเอกสารกรอกอีเมล Google Drive ของตนเอง
-- ไฟล์: Nurse-Provision/kpi_owner_self_email_2569-12.sql
-- รันซ้ำได้ปลอดภัย (Idempotent) · ไม่แก้ไฟล์ SQL เดิม
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. ปรับ Policy SELECT ให้พยาบาลอ่านแถวอีเมลของตนเองได้ (หัวหน้า/รอง/แอดมินอ่านได้ทั้งองค์กร) ──
drop policy if exists kdee_select on public.kpi_doc_editor_emails;
create policy kdee_select on public.kpi_doc_editor_emails
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_editor_emails.org_owner_id
        and (
          m.role in ('admin', 'head', 'deputy')
          or (m.nurse_id is not null and m.nurse_id = kpi_doc_editor_emails.nurse_id)
        )
    )
  );

-- ── 2. RPC ให้พยาบาลผู้รับมอบหมายบันทึก/แก้ไขอีเมล Google Drive ของตนเองได้ (เฉพาะ nurse_id ของตนเอง) ──
create or replace function public.kpi_doc_editor_email_set_self(p_email text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org   text;
  v_role  text;
  v_nid   text;
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then
    raise exception 'unauthenticated';
  end if;

  if v_nid is null or btrim(v_nid) = '' then
    raise exception 'nurse_id_not_linked';
  end if;

  if v_email = '' or v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then
    raise exception 'invalid_email';
  end if;

  insert into public.kpi_doc_editor_emails (org_owner_id, nurse_id, email, updated_by, updated_at)
  values (v_org, v_nid, v_email, auth.uid(), now())
  on conflict (org_owner_id, nurse_id) do update
    set email      = excluded.email,
        updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;

  return jsonb_build_object(
    'ok', true,
    'nurse_id', v_nid,
    'email', v_email
  );
end
$fn$;

revoke all on function public.kpi_doc_editor_email_set_self(text) from public, anon;
grant execute on function public.kpi_doc_editor_email_set_self(text) to authenticated;

notify pgrst, 'reload schema';