-- ═══════════════════════════════════════════════════════════════════════════
-- Part 1: อีเมลพยาบาลผู้รับผิดชอบเอกสาร KPI + สิทธิ์ไฟล์ Google Drive รายเอกสาร
-- ไฟล์: Nurse-Provision/part1_kpi_editor_emails_2569-12.sql (Task 5 — 2569-12)
-- เป้าหมาย: Supabase ของ Part 1 (SUPHOT3529/Hospital)
-- คุณสมบัติ: Idempotent (รันซ้ำได้ปลอดภัย) · ไม่แก้ setup.sql · ไม่ลบข้อมูลเดิม
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. ตารางเก็บอีเมล Google ของพยาบาลผู้รับผิดชอบเอกสาร (เฉพาะผู้บริหารขององค์กร) ──
create table if not exists public.kpi_doc_editor_emails (
  org_owner_id text not null,
  nurse_id     text not null,
  email        text not null,
  updated_by   uuid default auth.uid(),
  updated_at   timestamptz not null default now(),
  primary key (org_owner_id, nurse_id),
  constraint kdee_email_lower_trim check (email = lower(btrim(email))),
  constraint kdee_email_format check (email ~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$')
);

alter table public.kpi_doc_editor_emails enable row level security;
alter table public.kpi_doc_editor_emails force row level security;

revoke all on table public.kpi_doc_editor_emails from public, anon, authenticated;
grant select, insert, update, delete on table public.kpi_doc_editor_emails to authenticated;

drop policy if exists kdee_select on public.kpi_doc_editor_emails;
create policy kdee_select on public.kpi_doc_editor_emails
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_editor_emails.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

drop policy if exists kdee_insert on public.kpi_doc_editor_emails;
create policy kdee_insert on public.kpi_doc_editor_emails
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_editor_emails.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

drop policy if exists kdee_update on public.kpi_doc_editor_emails;
create policy kdee_update on public.kpi_doc_editor_emails
  for update to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_editor_emails.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  )
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_editor_emails.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

drop policy if exists kdee_delete on public.kpi_doc_editor_emails;
create policy kdee_delete on public.kpi_doc_editor_emails
  for delete to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_editor_emails.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

-- ── 2. RPC บันทึก/ลบอีเมลของพยาบาลในองค์กรเดียวกัน (เฉพาะผู้บริหาร) ──
create or replace function public.kpi_doc_editor_email_set(p_nurse_id text, p_email text)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org      text;
  v_role     text;
  v_nid      text := nullif(btrim(coalesce(p_nurse_id, '')), '');
  v_email    text := lower(btrim(coalesce(p_email, '')));
  v_nurse_ok boolean := false;
begin
  select m.org_owner_id, m.role
    into v_org, v_role
    from public.dr_me() m
   limit 1;

  if v_org is null or v_role not in ('admin', 'head', 'deputy', 'superadmin') then
    raise exception 'forbidden_exec_only';
  end if;

  if v_nid is null then
    raise exception 'invalid_nurse_id';
  end if;

  -- ตรวจว่า p_nurse_id เป็นพยาบาลในองค์กรเดียวกันจริง (จาก app_users หรือ nurse_schedule_data.nurses)
  select exists (
    select 1 from public.app_users u
     where u.org_owner_id::text = v_org
       and u.nurse_id = v_nid
  ) or exists (
    select 1
      from public.nurse_schedule_data d,
           jsonb_array_elements(coalesce(d.data -> 'nurses', '[]'::jsonb)) n
     where d.user_id::text = v_org
       and n ->> 'id' = v_nid
  ) into v_nurse_ok;

  if not v_nurse_ok then
    raise exception 'nurse_not_in_org';
  end if;

  if v_email = '' then
    delete from public.kpi_doc_editor_emails
     where org_owner_id = v_org
       and nurse_id = v_nid;
    return;
  end if;

  if v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then
    raise exception 'invalid_email';
  end if;

  insert into public.kpi_doc_editor_emails (org_owner_id, nurse_id, email, updated_by, updated_at)
  values (v_org, v_nid, v_email, auth.uid(), now())
  on conflict (org_owner_id, nurse_id) do update
    set email      = excluded.email,
        updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;
end
$fn$;

revoke all on function public.kpi_doc_editor_email_set(text, text) from public, anon;
grant execute on function public.kpi_doc_editor_email_set(text, text) to authenticated;

-- ── 3. RPC ดึงรายชื่ออีเมลผู้รับผิดชอบตาม perm_key (เฉพาะ service_role / Apps Script) ──
create or replace function public.kpi_doc_editor_emails_for(p_org text, p_perm_key text)
returns table(email text)
language sql
stable
security definer
set search_path = public
as $fn$
  select distinct e.email
    from public.kpi_doc_owners o
    join public.kpi_doc_editor_emails e
      on e.org_owner_id = o.org_owner_id
     and e.nurse_id = o.nurse_id
   where o.org_owner_id = btrim(coalesce(p_org, ''))
     and o.perm_key = btrim(coalesce(p_perm_key, ''))
   order by e.email;
$fn$;

revoke all on function public.kpi_doc_editor_emails_for(text, text) from public, anon, authenticated;
grant execute on function public.kpi_doc_editor_emails_for(text, text) to service_role;

-- ── 4. เพิ่มคอลัมน์ perm_key และ index บน ward_files ──
alter table public.ward_files add column if not exists perm_key text;

create index if not exists ward_files_org_perm_key_idx
  on public.ward_files (org_owner_id, perm_key);

notify pgrst, 'reload schema';
