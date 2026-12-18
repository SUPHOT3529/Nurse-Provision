-- ═══════════════════════════════════════════════════════════════════════════
-- Part 1: KPI Phase 1 Workflow, 10+ Year Support, 4-Step Approval, 2-Step Fix & Audit
-- ไฟล์: Nurse-Provision/kpi_phase1_workflow_2569-12.sql (รอบ .897)
-- เป้าหมาย: Supabase ของ Part 1 (SUPHOT3529/Hospital · mpuvzknihminrxoxkeas)
-- คุณสมบัติ: Idempotent (รันซ้ำได้ปลอดภัย) · ไม่แก้ไฟล์ SQL เดิม · ไม่ลบข้อมูลเดิม
-- ลำดับ Deploy: รันไฟล์ SQL นี้ใน Supabase SQL Editor ก่อน แล้วจึงอัปโหลด Hospital/index.html (.897)
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1. คอลัมน์บันทึกเวลาจำหน่ายจริง (วัดจำหน่ายช้า >= 7 วันฝั่งเซิร์ฟเวอร์) ──
alter table public.pi_records
  add column if not exists discharge_logged_at timestamptz;

create or replace function public.pi_stamp_discharge_logged_at()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if new.discharge_date is not null
     and (tg_op = 'INSERT' or old.discharge_date is null) then
    new.discharge_logged_at := coalesce(new.discharge_logged_at, now());
  elsif new.discharge_date is null then
    new.discharge_logged_at := null;
  end if;
  return new;
end
$fn$;

drop trigger if exists trg_pi_stamp_discharge_logged_at on public.pi_records;
create trigger trg_pi_stamp_discharge_logged_at
  before insert or update of discharge_date on public.pi_records
  for each row
  execute function public.pi_stamp_discharge_logged_at();

-- ── 2. ตารางตั้งค่า KPI รายหน่วยงาน (กำหนดวันส่ง · เตือนล่วงหน้า · รองรับ 10 ปี+) ──
create table if not exists public.kpi_doc_settings (
  org_owner_id    text primary key,
  default_due_day integer not null default 10 check (default_due_day between 1 and 28),
  warn_days       integer not null default 3  check (warn_days between 0 and 14),
  late_dc_days    integer not null default 7  check (late_dc_days between 1 and 30),
  admit_exempt_d  integer not null default 3  check (admit_exempt_d between 0 and 10),
  dc_exempt_d     integer not null default 3  check (dc_exempt_d between 0 and 10),
  fy_retention_yr integer not null default 10 check (fy_retention_yr between 6 and 30),
  extra_json      jsonb   not null default '{}'::jsonb,
  updated_by      uuid    default auth.uid(),
  updated_at      timestamptz not null default now()
);

alter table public.kpi_doc_settings enable row level security;
alter table public.kpi_doc_settings force row level security;

revoke all on table public.kpi_doc_settings from public, anon, authenticated;
grant select, insert, update on table public.kpi_doc_settings to authenticated;

drop policy if exists kds_select on public.kpi_doc_settings;
create policy kds_select on public.kpi_doc_settings
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_settings.org_owner_id
    )
  );

drop policy if exists kds_insert on public.kpi_doc_settings;
create policy kds_insert on public.kpi_doc_settings
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_settings.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  );

drop policy if exists kds_update on public.kpi_doc_settings;
create policy kds_update on public.kpi_doc_settings
  for update to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_settings.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  )
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_settings.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  );

-- ── 3. ตารางส่งตรวจและอนุมัติเอกสารตัวชี้วัด 12 ชุด (4 ขั้นตอน + รองรับ 10 ปี+) ──
-- status: 'draft' | 'waiting' | 'rejected' | 'approved' | 'sent'
create table if not exists public.kpi_doc_submissions (
  org_owner_id               text not null,
  perm_key                   text not null,
  period_key                 text not null check (period_key ~ '^\d{4}-\d{2}$'),
  fy_be                      integer not null check (fy_be between 2560 and 2650),
  status                     text not null default 'draft'
                             check (status in ('draft', 'waiting', 'rejected', 'approved', 'sent')),
  version_no                 integer not null default 1 check (version_no >= 1),
  template_version           text not null default 'v1',
  is_zero_case               boolean not null default false,
  due_date                   date,
  first_submitted_at         timestamptz,
  submitted_at               timestamptz,
  submitted_by               text,
  reviewed_at                timestamptz,
  reviewed_by                text,
  reject_reason              text,
  data_changed_after_approve boolean not null default false,
  central_sent_at            timestamptz,
  central_sent_by            text,
  drive_file_id              text,
  drive_url                  text,
  snapshot_json              jsonb not null default '{}'::jsonb,
  updated_by                 uuid default auth.uid(),
  updated_at                 timestamptz not null default now(),
  primary key (org_owner_id, perm_key, period_key)
);

create index if not exists kpi_doc_sub_org_fy_idx
  on public.kpi_doc_submissions (org_owner_id, fy_be, period_key);

create index if not exists kpi_doc_sub_org_status_idx
  on public.kpi_doc_submissions (org_owner_id, status);

alter table public.kpi_doc_submissions enable row level security;
alter table public.kpi_doc_submissions force row level security;

revoke all on table public.kpi_doc_submissions from public, anon, authenticated;
grant select on table public.kpi_doc_submissions to authenticated;

drop policy if exists kdocsub_select on public.kpi_doc_submissions;
create policy kdocsub_select on public.kpi_doc_submissions
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_submissions.org_owner_id
    )
  );

-- ── 4. ตารางคำขอแก้ไขเคส 2 ขั้นตอน (เจ้าของเอกสาร/หัวหน้า -> พยาบาลเคส -> ยืนยันปิดงาน) ──
-- status: 'open' | 'fixed_pending_verify' | 'resolved'
create table if not exists public.kpi_case_fix_requests (
  id             bigserial primary key,
  org_owner_id   text not null,
  case_id        text not null,
  perm_key       text not null,
  target_nurse   text,
  requested_by   text not null,
  note           text not null check (length(btrim(note)) > 0),
  status         text not null default 'open'
                 check (status in ('open', 'fixed_pending_verify', 'resolved')),
  fix_reply      text,
  fixed_by       text,
  fixed_at       timestamptz,
  resolved_by    text,
  resolved_at    timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index if not exists kpi_fix_req_org_status_idx
  on public.kpi_case_fix_requests (org_owner_id, status, case_id);

alter table public.kpi_case_fix_requests enable row level security;
alter table public.kpi_case_fix_requests force row level security;

revoke all on table public.kpi_case_fix_requests from public, anon, authenticated;
grant select on table public.kpi_case_fix_requests to authenticated;

drop policy if exists kfix_select on public.kpi_case_fix_requests;
create policy kfix_select on public.kpi_case_fix_requests
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_case_fix_requests.org_owner_id
    )
  );

-- ── 5. ตาราง Audit Log เอกสาร KPI (Append-only · เฉพาะหัวหน้า/รอง/แอดมินอ่านได้) ──
create table if not exists public.kpi_doc_events (
  id           bigserial primary key,
  org_owner_id text not null,
  perm_key     text not null,
  period_key   text not null,
  event_type   text not null check (event_type in (
                 'submit', 'approve', 'reject', 'ack_change',
                 'central_send', 'download_approved', 'data_changed'
               )),
  actor_uid    uuid default auth.uid(),
  actor_nurse  text,
  detail_json  jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now()
);

create index if not exists kpi_doc_events_org_time_idx
  on public.kpi_doc_events (org_owner_id, created_at desc);

alter table public.kpi_doc_events enable row level security;
alter table public.kpi_doc_events force row level security;

revoke all on table public.kpi_doc_events from public, anon, authenticated;
grant select on table public.kpi_doc_events to authenticated;

drop policy if exists kde_select_exec on public.kpi_doc_events;
create policy kde_select_exec on public.kpi_doc_events
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_events.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  );

-- ── 6. ตาราง Service Profile รายปีงบประมาณ (รองรับ 10 ปี+ · แสดง 6 ปีล่าสุดแบบเลื่อนได้) ──
create table if not exists public.kpi_service_profile_yearly (
  org_owner_id     text not null,
  fy_be            integer not null check (fy_be between 2560 and 2650),
  template_version text not null default 'v1',
  metrics_json     jsonb not null default '{}'::jsonb,
  updated_by       uuid default auth.uid(),
  updated_at       timestamptz not null default now(),
  primary key (org_owner_id, fy_be)
);

alter table public.kpi_service_profile_yearly enable row level security;
alter table public.kpi_service_profile_yearly force row level security;

revoke all on table public.kpi_service_profile_yearly from public, anon, authenticated;
grant select, insert, update on table public.kpi_service_profile_yearly to authenticated;

drop policy if exists kspy_select on public.kpi_service_profile_yearly;
create policy kspy_select on public.kpi_service_profile_yearly
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_service_profile_yearly.org_owner_id
    )
  );

drop policy if exists kspy_upsert_exec on public.kpi_service_profile_yearly;
create policy kspy_upsert_exec on public.kpi_service_profile_yearly
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_service_profile_yearly.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  );

drop policy if exists kspy_update_exec on public.kpi_service_profile_yearly;
create policy kspy_update_exec on public.kpi_service_profile_yearly
  for update to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_service_profile_yearly.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  )
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_service_profile_yearly.org_owner_id
        and m.role in ('admin', 'head', 'deputy')
    )
  );

-- ── 7. Helper ตรวจสิทธิ์ผู้รับผิดชอบเอกสารหรือผู้บริหาร ──
create or replace function public.kpi_is_doc_owner_or_exec(p_org text, p_perm_key text, p_nurse_id text, p_role text)
returns boolean
language sql
stable
security definer
set search_path = public
as $fn$
  select p_role in ('admin', 'head', 'deputy')
      or exists (
           select 1 from public.kpi_doc_owners o
            where o.org_owner_id = p_org
              and o.perm_key = p_perm_key
              and o.nurse_id = p_nurse_id
         );
$fn$;

revoke all on function public.kpi_is_doc_owner_or_exec(text, text, text, text) from public, anon, authenticated;

-- ── 8. RPC ส่งเอกสารให้หัวหน้าตรวจ (เจ้าของเอกสาร หรือ หัวหน้า/รอง/แอดมิน) ──
create or replace function public.kpi_doc_submit(
  p_perm_key        text,
  p_period_key      text,
  p_fy_be           integer,
  p_snapshot_json   jsonb default '{}'::jsonb,
  p_is_zero_case    boolean default false,
  p_template_ver    text default 'v1'
)
returns public.kpi_doc_submissions
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org    text;
  v_role   text;
  v_nid    text;
  v_pk     text := nullif(btrim(coalesce(p_perm_key, '')), '');
  v_ym     text := nullif(btrim(coalesce(p_period_key, '')), '');
  v_row    public.kpi_doc_submissions;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then raise exception 'unauthenticated'; end if;
  if v_pk is null or v_ym is null or v_ym !~ '^\d{4}-\d{2}$' then
    raise exception 'invalid_params';
  end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;

  insert into public.kpi_doc_submissions (
    org_owner_id, perm_key, period_key, fy_be, status, version_no,
    template_version, is_zero_case, first_submitted_at, submitted_at,
    submitted_by, reject_reason, data_changed_after_approve, snapshot_json,
    updated_by, updated_at
  )
  values (
    v_org, v_pk, v_ym, p_fy_be, 'waiting', 1,
    coalesce(nullif(btrim(p_template_ver), ''), 'v1'), coalesce(p_is_zero_case, false),
    now(), now(), coalesce(v_nid, v_role), null, false,
    coalesce(p_snapshot_json, '{}'::jsonb), auth.uid(), now()
  )
  on conflict (org_owner_id, perm_key, period_key) do update
    set status                     = 'waiting',
        fy_be                      = excluded.fy_be,
        version_no                 = case when kpi_doc_submissions.status in ('approved', 'sent')
                                          then kpi_doc_submissions.version_no + 1
                                          else kpi_doc_submissions.version_no end,
        template_version           = excluded.template_version,
        is_zero_case               = excluded.is_zero_case,
        first_submitted_at         = coalesce(kpi_doc_submissions.first_submitted_at, now()),
        submitted_at               = now(),
        submitted_by               = excluded.submitted_by,
        reject_reason              = null,
        data_changed_after_approve = false,
        snapshot_json              = excluded.snapshot_json,
        updated_by                 = auth.uid(),
        updated_at                 = now()
  returning * into v_row;

  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, v_pk, v_ym, 'submit', auth.uid(), coalesce(v_nid, v_role),
          jsonb_build_object('version_no', v_row.version_no, 'is_zero_case', v_row.is_zero_case));

  return v_row;
end
$fn$;

revoke all on function public.kpi_doc_submit(text, text, integer, jsonb, boolean, text) from public, anon;
grant execute on function public.kpi_doc_submit(text, text, integer, jsonb, boolean, text) to authenticated;

-- ── 9. RPC อนุมัติ / ตีกลับ / รับทราบข้อมูลเปลี่ยน (เฉพาะหัวหน้า/รอง/แอดมิน) ──
create or replace function public.kpi_doc_review(
  p_perm_key   text,
  p_period_key text,
  p_action     text,
  p_reason     text default null
)
returns public.kpi_doc_submissions
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org    text;
  v_role   text;
  v_nid    text;
  v_act    text := lower(btrim(coalesce(p_action, '')));
  v_rsn    text := nullif(btrim(coalesce(p_reason, '')), '');
  v_row    public.kpi_doc_submissions;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null or v_role not in ('admin', 'head', 'deputy') then
    raise exception 'forbidden_exec_only';
  end if;
  if v_act not in ('approve', 'reject', 'ack_change') then
    raise exception 'invalid_review_action';
  end if;
  if v_act = 'reject' and v_rsn is null then
    raise exception 'reject_reason_required';
  end if;

  update public.kpi_doc_submissions s
     set status                     = case
                                        when v_act = 'approve' then 'approved'
                                        when v_act = 'reject'  then 'rejected'
                                        else s.status
                                      end,
         version_no                 = case
                                        when v_act = 'approve' and s.data_changed_after_approve then s.version_no + 1
                                        else s.version_no
                                      end,
         reviewed_at                = now(),
         reviewed_by                = coalesce(v_nid, v_role),
         reject_reason              = case when v_act = 'reject' then v_rsn else null end,
         data_changed_after_approve = case when v_act in ('approve', 'ack_change') then false else s.data_changed_after_approve end,
         updated_by                 = auth.uid(),
         updated_at                 = now()
   where s.org_owner_id = v_org
     and s.perm_key     = btrim(coalesce(p_perm_key, ''))
     and s.period_key   = btrim(coalesce(p_period_key, ''))
  returning * into v_row;

  if not found then
    raise exception 'submission_not_found';
  end if;

  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, v_row.perm_key, v_row.period_key, v_act, auth.uid(), coalesce(v_nid, v_role),
          jsonb_build_object('version_no', v_row.version_no, 'reason', v_rsn));

  return v_row;
end
$fn$;

revoke all on function public.kpi_doc_review(text, text, text, text) from public, anon;
grant execute on function public.kpi_doc_review(text, text, text, text) to authenticated;

-- ── 10. RPC บันทึกการส่งส่วนกลาง + ลิงก์ Google Drive (แทน localStorage) ──
create or replace function public.kpi_doc_mark_central_sent(
  p_perm_key      text,
  p_period_key    text,
  p_drive_file_id text default null,
  p_drive_url     text default null
)
returns public.kpi_doc_submissions
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org    text;
  v_role   text;
  v_nid    text;
  v_pk     text := btrim(coalesce(p_perm_key, ''));
  v_ym     text := btrim(coalesce(p_period_key, ''));
  v_row    public.kpi_doc_submissions;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then raise exception 'unauthenticated'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;

  update public.kpi_doc_submissions s
     set status          = 'sent',
         central_sent_at = now(),
         central_sent_by = coalesce(v_nid, v_role),
         drive_file_id   = coalesce(nullif(btrim(p_drive_file_id), ''), s.drive_file_id),
         drive_url       = coalesce(nullif(btrim(p_drive_url), ''), s.drive_url),
         updated_by      = auth.uid(),
         updated_at      = now()
   where s.org_owner_id = v_org
     and s.perm_key     = v_pk
     and s.period_key   = v_ym
     and s.status in ('approved', 'sent')
  returning * into v_row;

  if not found then
    raise exception 'must_be_approved_before_send';
  end if;

  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, v_pk, v_ym, 'central_send', auth.uid(), coalesce(v_nid, v_role),
          jsonb_build_object('drive_file_id', v_row.drive_file_id, 'drive_url', v_row.drive_url));

  return v_row;
end
$fn$;

revoke all on function public.kpi_doc_mark_central_sent(text, text, text, text) from public, anon;
grant execute on function public.kpi_doc_mark_central_sent(text, text, text, text) to authenticated;

-- ── 11. RPC บันทึก Audit Log การดาวน์โหลดเอกสารที่อนุมัติแล้ว (Strict Mode) ──
create or replace function public.kpi_doc_log_download(
  p_perm_key   text,
  p_period_key text,
  p_filename   text
)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_pk   text := btrim(coalesce(p_perm_key, ''));
  v_ym   text := btrim(coalesce(p_period_key, ''));
  v_ok   boolean := false;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then raise exception 'unauthenticated'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;

  if v_role not in ('admin', 'head', 'deputy') then
    select exists (
      select 1 from public.kpi_doc_submissions s
       where s.org_owner_id = v_org
         and s.perm_key = v_pk
         and s.period_key = v_ym
         and s.status in ('approved', 'sent')
    ) into v_ok;
    if not v_ok then
      raise exception 'download_requires_approved_doc';
    end if;
  end if;

  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, v_pk, v_ym, 'download_approved', auth.uid(), coalesce(v_nid, v_role),
          jsonb_build_object('filename', left(coalesce(p_filename, ''), 180)));
end
$fn$;

revoke all on function public.kpi_doc_log_download(text, text, text) from public, anon;
grant execute on function public.kpi_doc_log_download(text, text, text) to authenticated;

-- ── 12. RPC คำขอแก้ไขเคส 2 ขั้นตอน (สร้าง -> พยาบาลเคสยืนยันแก้แล้ว -> ปิดงาน) ──
create or replace function public.kpi_fix_request_create(
  p_case_id      text,
  p_perm_key     text,
  p_target_nurse text,
  p_note         text
)
returns public.kpi_case_fix_requests
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_row  public.kpi_case_fix_requests;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then raise exception 'unauthenticated'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, btrim(coalesce(p_perm_key, '')), coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;
  if nullif(btrim(coalesce(p_note, '')), '') is null then
    raise exception 'note_required';
  end if;

  insert into public.kpi_case_fix_requests (
    org_owner_id, case_id, perm_key, target_nurse, requested_by, note, status
  )
  values (
    v_org, btrim(p_case_id), btrim(p_perm_key), nullif(btrim(coalesce(p_target_nurse, '')), ''),
    coalesce(v_nid, v_role), btrim(p_note), 'open'
  )
  returning * into v_row;

  return v_row;
end
$fn$;

revoke all on function public.kpi_fix_request_create(text, text, text, text) from public, anon;
grant execute on function public.kpi_fix_request_create(text, text, text, text) to authenticated;

create or replace function public.kpi_fix_request_mark_fixed(
  p_req_id bigint,
  p_reply  text default null
)
returns public.kpi_case_fix_requests
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_row  public.kpi_case_fix_requests;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then raise exception 'unauthenticated'; end if;

  update public.kpi_case_fix_requests r
     set status     = 'fixed_pending_verify',
         fix_reply  = nullif(btrim(coalesce(p_reply, '')), ''),
         fixed_by   = coalesce(v_nid, v_role),
         fixed_at   = now(),
         updated_at = now()
   where r.id = p_req_id
     and r.org_owner_id = v_org
     and (r.target_nurse is null or r.target_nurse = v_nid or v_role in ('admin', 'head', 'deputy'))
  returning * into v_row;

  if not found then
    raise exception 'fix_request_not_found_or_forbidden';
  end if;
  return v_row;
end
$fn$;

revoke all on function public.kpi_fix_request_mark_fixed(bigint, text) from public, anon;
grant execute on function public.kpi_fix_request_mark_fixed(bigint, text) to authenticated;

create or replace function public.kpi_fix_request_resolve(
  p_req_id bigint,
  p_reopen boolean default false
)
returns public.kpi_case_fix_requests
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_pk   text;
  v_row  public.kpi_case_fix_requests;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then raise exception 'unauthenticated'; end if;

  select perm_key into v_pk
    from public.kpi_case_fix_requests
   where id = p_req_id and org_owner_id = v_org;

  if v_pk is null then raise exception 'fix_request_not_found'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;

  update public.kpi_case_fix_requests r
     set status      = case when coalesce(p_reopen, false) then 'open' else 'resolved' end,
         resolved_by = case when coalesce(p_reopen, false) then null else coalesce(v_nid, v_role) end,
         resolved_at = case when coalesce(p_reopen, false) then null else now() end,
         updated_at  = now()
   where r.id = p_req_id
     and r.org_owner_id = v_org
  returning * into v_row;

  return v_row;
end
$fn$;

revoke all on function public.kpi_fix_request_resolve(bigint, boolean) from public, anon;
grant execute on function public.kpi_fix_request_resolve(bigint, boolean) to authenticated;

notify pgrst, 'reload schema';