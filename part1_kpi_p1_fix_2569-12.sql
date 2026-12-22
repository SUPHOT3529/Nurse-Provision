-- part1_kpi_p1_fix_2569-12.sql
-- Fix KPI-P1 document workflow (.908) · Claude (Auditor) · 22/12/69 · for build .910
-- Install after part1_kpi_p1_908_2569-12.sql. Idempotent (run twice = same result).
-- Owner decisions referenced as ข้อ N (KPI interview 17/12/69 + 22/12/69).
--   S1/S2  fix request must point at a real case; target nurse = case owner (ข้อ 3-4)
--   S1     mark fixed: only the case owner (or exec), only from 'open'        (ข้อ 5)
--   S3     resolve only after the owner marked fixed                          (ข้อ 5)
--   S4     submit blocked while fix requests of that document are unresolved  (ข้อ 6)
--   S5     data change after approval sets data_changed_after_approve        (ข้อ 7)
--   S6     head acts for a document only when it has no responsible nurse;
--          nobody approves own submission; approve/reject only from 'waiting' (ข้อ 1, 19)
--          central send blocked while data changed after approval            (ข้อ 7)
--   S7     read scope: exec all · responsible nurse own document · case owner
--          own fix requests (ข้อ 9 · กฎ 18)
--   S8     settings: send-to-head due day (default 5) next to central due day (ข้อ 11-12)
--   S9     kpi_sp_purge_old_data(p_fy_be) used by build .909 (did not exist)
--   perm_key ↔ disease via kpi_perm_disease_map (pi · _stroke · _stemi · pc · sepsis · dm · phlebitis)

begin;

-- ── S8: due day for sending to head ─────────────────────────────────────────
alter table public.kpi_doc_settings add column if not exists head_due_day integer not null default 5;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'kpi_doc_settings_head_due_day_check') then
    alter table public.kpi_doc_settings add constraint kpi_doc_settings_head_due_day_check
      check (head_due_day >= 1 and head_due_day <= 28);
  end if;
end $$;

-- ── read helper for policies (caller = exec, or responsible nurse of p_pk) ──
create or replace function public.kpi_can_read_doc(p_org text, p_pk text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.dr_me() m
     where m.org_owner_id = p_org
       and (m.role in ('admin', 'head', 'deputy')
            or exists (select 1 from public.kpi_doc_owners o
                        where o.org_owner_id = p_org and o.perm_key = p_pk
                          and m.nurse_id is not null and o.nurse_id = m.nurse_id))
  );
$$;
revoke all on function public.kpi_can_read_doc(text, text) from public, anon, authenticated;
grant execute on function public.kpi_can_read_doc(text, text) to authenticated;
grant execute on function public.kpi_can_read_doc(text, text) to service_role;

-- ── S7: read scope ──────────────────────────────────────────────────────────
drop policy if exists kdocsub_select on public.kpi_doc_submissions;
create policy kdocsub_select on public.kpi_doc_submissions for select to authenticated
  using (public.kpi_can_read_doc(kpi_doc_submissions.org_owner_id, kpi_doc_submissions.perm_key));

drop policy if exists kde_select_exec on public.kpi_doc_events;
create policy kde_select_exec on public.kpi_doc_events for select to authenticated
  using (public.kpi_can_read_doc(kpi_doc_events.org_owner_id, kpi_doc_events.perm_key));

drop policy if exists kfix_select on public.kpi_case_fix_requests;
create policy kfix_select on public.kpi_case_fix_requests for select to authenticated
  using (public.kpi_can_read_doc(kpi_case_fix_requests.org_owner_id, kpi_case_fix_requests.perm_key)
         or exists (select 1 from public.dr_me() m
                     where m.org_owner_id = kpi_case_fix_requests.org_owner_id
                       and m.nurse_id is not null
                       and m.nurse_id = kpi_case_fix_requests.target_nurse));

-- ── S1/S2: create fix request on a real case ───────────────────────────────
create or replace function public.kpi_fix_request_create(p_case_id text, p_perm_key text, p_target_nurse text, p_note text)
returns public.kpi_case_fix_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_pk   text := btrim(coalesce(p_perm_key, ''));
  v_rec  public.pi_records;
  v_row  public.kpi_case_fix_requests;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;
  if nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'note_required'; end if;
  if btrim(coalesce(p_case_id, '')) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'case_not_found';
  end if;
  select * into v_rec from public.pi_records r
   where r.id = btrim(p_case_id)::uuid and r.org_owner_id = v_org;
  if not found then raise exception 'case_not_found'; end if;
  if v_pk <> 'pi' and not exists (select 1 from public.kpi_perm_disease_map pm
                                    where pm.perm_key = v_pk
                                      and coalesce(v_rec.diseases, '[]'::jsonb) ? pm.disease_id) then
    raise exception 'case_not_in_document';
  end if;
  if nullif(btrim(coalesce(v_rec.nurse_id, '')), '') is null then raise exception 'case_owner_missing'; end if;

  insert into public.kpi_case_fix_requests (org_owner_id, case_id, perm_key, target_nurse, requested_by, note, status)
  values (v_org, v_rec.id::text, v_pk, v_rec.nurse_id, coalesce(v_nid, v_role), btrim(p_note), 'open')
  returning * into v_row;
  return v_row;
end
$$;

-- ── S1: case owner marks fixed ──────────────────────────────────────────────
create or replace function public.kpi_fix_request_mark_fixed(p_req_id bigint, p_reply text default null)
returns public.kpi_case_fix_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_row  public.kpi_case_fix_requests;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  update public.kpi_case_fix_requests r
     set status     = 'fixed_pending_verify',
         fix_reply  = nullif(btrim(coalesce(p_reply, '')), ''),
         fixed_by   = coalesce(v_nid, v_role),
         fixed_at   = now(),
         updated_at = now()
   where r.id = p_req_id
     and r.org_owner_id = v_org
     and r.status = 'open'
     and ((v_nid is not null and r.target_nurse = v_nid) or v_role in ('admin', 'head', 'deputy'))
  returning * into v_row;
  if not found then raise exception 'fix_request_not_found_or_forbidden'; end if;
  return v_row;
end
$$;

-- ── S3: responsible nurse verifies (resolve) or reopens ────────────────────
create or replace function public.kpi_fix_request_resolve(p_req_id bigint, p_reopen boolean default false)
returns public.kpi_case_fix_requests
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_pk   text;
  v_st   text;
  v_row  public.kpi_case_fix_requests;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  select perm_key, status into v_pk, v_st from public.kpi_case_fix_requests
   where id = p_req_id and org_owner_id = v_org;
  if v_pk is null then raise exception 'fix_request_not_found'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;
  if v_st <> 'fixed_pending_verify' then raise exception 'fix_not_marked_fixed'; end if;
  update public.kpi_case_fix_requests r
     set status      = case when coalesce(p_reopen, false) then 'open' else 'resolved' end,
         resolved_by = case when coalesce(p_reopen, false) then null else coalesce(v_nid, v_role) end,
         resolved_at = case when coalesce(p_reopen, false) then null else now() end,
         updated_at  = now()
   where r.id = p_req_id and r.org_owner_id = v_org
  returning * into v_row;
  return v_row;
end
$$;

-- ── S4 + S6: submit ─────────────────────────────────────────────────────────
create or replace function public.kpi_doc_submit(p_perm_key text, p_period_key text, p_fy_be integer, p_snapshot_json jsonb default '{}'::jsonb, p_is_zero_case boolean default false, p_template_ver text default 'v1'::text)
returns public.kpi_doc_submissions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org    text;
  v_role   text;
  v_nid    text;
  v_pk     text := nullif(btrim(coalesce(p_perm_key, '')), '');
  v_ym     text := nullif(btrim(coalesce(p_period_key, '')), '');
  v_owner  boolean;
  v_has    boolean;
  v_row    public.kpi_doc_submissions;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if v_pk is null or v_ym is null or v_ym !~ '^\d{4}-\d{2}$' then raise exception 'invalid_params'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;
  select exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = v_org and o.perm_key = v_pk) into v_has;
  select exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = v_org and o.perm_key = v_pk
                   and v_nid is not null and o.nurse_id = v_nid) into v_owner;
  if v_has and not v_owner then raise exception 'forbidden_doc_has_owner'; end if;
  if exists (select 1 from public.kpi_case_fix_requests f
              where f.org_owner_id = v_org and f.perm_key = v_pk and f.status <> 'resolved') then
    raise exception 'open_fix_requests';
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
$$;

-- ── S6: review (approve / reject only from 'waiting' · no self-approval) ───
create or replace function public.kpi_doc_review(p_perm_key text, p_period_key text, p_action text, p_reason text default null)
returns public.kpi_doc_submissions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org    text;
  v_role   text;
  v_nid    text;
  v_act    text := lower(btrim(coalesce(p_action, '')));
  v_rsn    text := nullif(btrim(coalesce(p_reason, '')), '');
  v_pk     text := btrim(coalesce(p_perm_key, ''));
  v_ym     text := btrim(coalesce(p_period_key, ''));
  v_cur    public.kpi_doc_submissions;
  v_row    public.kpi_doc_submissions;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null or v_role not in ('admin', 'head', 'deputy') then raise exception 'forbidden_exec_only'; end if;
  if v_act not in ('approve', 'reject', 'ack_change') then raise exception 'invalid_review_action'; end if;
  if v_act = 'reject' and v_rsn is null then raise exception 'reject_reason_required'; end if;

  select * into v_cur from public.kpi_doc_submissions s
   where s.org_owner_id = v_org and s.perm_key = v_pk and s.period_key = v_ym for update;
  if not found then raise exception 'submission_not_found'; end if;
  if v_act in ('approve', 'reject') and v_cur.status <> 'waiting' then raise exception 'not_waiting'; end if;
  if v_act = 'approve'
     and v_cur.submitted_by = coalesce(v_nid, v_role)
     and exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = v_org and o.perm_key = v_pk) then
    raise exception 'forbidden_self_approve';
  end if;
  if v_act = 'ack_change' and not v_cur.data_changed_after_approve then raise exception 'no_change_to_ack'; end if;

  update public.kpi_doc_submissions s
     set status                     = case when v_act = 'approve' then 'approved'
                                           when v_act = 'reject'  then 'rejected'
                                           else s.status end,
         reviewed_at                = now(),
         reviewed_by                = coalesce(v_nid, v_role),
         reject_reason              = case when v_act = 'reject' then v_rsn else s.reject_reason end,
         data_changed_after_approve = case when v_act in ('approve', 'ack_change') then false else s.data_changed_after_approve end,
         updated_by                 = auth.uid(),
         updated_at                 = now()
   where s.org_owner_id = v_org and s.perm_key = v_pk and s.period_key = v_ym
  returning * into v_row;

  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, v_row.perm_key, v_row.period_key, v_act, auth.uid(), coalesce(v_nid, v_role),
          jsonb_build_object('version_no', v_row.version_no, 'reason', v_rsn));
  return v_row;
end
$$;

-- ── ข้อ 1/7/19: central send by responsible nurse (head only if no owner) ──
create or replace function public.kpi_doc_mark_central_sent(p_perm_key text, p_period_key text, p_drive_file_id text default null, p_drive_url text default null)
returns public.kpi_doc_submissions
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org    text;
  v_role   text;
  v_nid    text;
  v_pk     text := btrim(coalesce(p_perm_key, ''));
  v_ym     text := btrim(coalesce(p_period_key, ''));
  v_cur    public.kpi_doc_submissions;
  v_row    public.kpi_doc_submissions;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then
    raise exception 'forbidden_doc_owner_only';
  end if;
  if exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = v_org and o.perm_key = v_pk)
     and not exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = v_org and o.perm_key = v_pk
                       and v_nid is not null and o.nurse_id = v_nid) then
    raise exception 'forbidden_doc_has_owner';
  end if;
  select * into v_cur from public.kpi_doc_submissions s
   where s.org_owner_id = v_org and s.perm_key = v_pk and s.period_key = v_ym for update;
  if not found or v_cur.status not in ('approved', 'sent') then raise exception 'must_be_approved_before_send'; end if;
  if v_cur.data_changed_after_approve then raise exception 'data_changed_resubmit'; end if;

  update public.kpi_doc_submissions s
     set status          = 'sent',
         central_sent_at = now(),
         central_sent_by = coalesce(v_nid, v_role),
         drive_file_id   = coalesce(nullif(btrim(p_drive_file_id), ''), s.drive_file_id),
         drive_url       = coalesce(nullif(btrim(p_drive_url), ''), s.drive_url),
         updated_by      = auth.uid(),
         updated_at      = now()
   where s.org_owner_id = v_org and s.perm_key = v_pk and s.period_key = v_ym
  returning * into v_row;

  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, v_pk, v_ym, 'central_send', auth.uid(), coalesce(v_nid, v_role),
          jsonb_build_object('drive_file_id', v_row.drive_file_id, 'drive_url', v_row.drive_url));
  return v_row;
end
$$;

-- ── S5: mark approved documents as changed when case data changes ─────────
-- period_key = พ.ศ.-เดือน (เช่น 2570-01) · ช่วงเดือนที่ผู้ป่วยนอน admit → discharge (หรือวันนี้)
create or replace function public.kpi_mark_doc_changed(p_org text, p_admit date, p_dc date, p_dz jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_lo text;
  v_hi text;
  r    record;
begin
  if p_org is null or p_admit is null then return; end if;
  v_lo := (extract(year from p_admit)::int + 543)::text || '-' || lpad(extract(month from p_admit)::int::text, 2, '0');
  v_hi := (extract(year from coalesce(p_dc, (now() at time zone 'Asia/Bangkok')::date))::int + 543)::text || '-'
          || lpad(extract(month from coalesce(p_dc, (now() at time zone 'Asia/Bangkok')::date))::int::text, 2, '0');
  if v_hi < v_lo then v_hi := v_lo; end if;
  for r in
    update public.kpi_doc_submissions s
       set data_changed_after_approve = true, updated_at = now()
     where s.org_owner_id = p_org
       and s.status in ('approved', 'sent')
       and not s.data_changed_after_approve
       and s.period_key between v_lo and v_hi
       and (s.perm_key = 'pi'
            or exists (select 1 from public.kpi_perm_disease_map pm
                        where pm.perm_key = s.perm_key and coalesce(p_dz, '[]'::jsonb) ? pm.disease_id))
    returning s.perm_key, s.period_key
  loop
    insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
    values (p_org, r.perm_key, r.period_key, 'data_changed', auth.uid(), null, '{}'::jsonb);
  end loop;
end
$$;
revoke all on function public.kpi_mark_doc_changed(text, date, date, jsonb) from public, anon, authenticated;
grant execute on function public.kpi_mark_doc_changed(text, date, date, jsonb) to service_role;

create or replace function public.kpi_trg_pi_records_changed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(current_setting('app.kpi_purge', true), '') = 'on' then return null; end if;
  if tg_op in ('UPDATE', 'DELETE') then
    if tg_op = 'UPDATE'
       and (to_jsonb(new) - 'updated_at' - 'updated_by' - 'discharge_logged_at')
           is not distinct from (to_jsonb(old) - 'updated_at' - 'updated_by' - 'discharge_logged_at') then
      return null;
    end if;
    perform public.kpi_mark_doc_changed(old.org_owner_id, old.admit_date, old.discharge_date, old.diseases);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    perform public.kpi_mark_doc_changed(new.org_owner_id, new.admit_date, new.discharge_date, new.diseases);
  end if;
  return null;
end
$$;
revoke all on function public.kpi_trg_pi_records_changed() from public, anon, authenticated;

create or replace function public.kpi_trg_pi_daily_changed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rid uuid;
  v_rec public.pi_records;
begin
  if coalesce(current_setting('app.kpi_purge', true), '') = 'on' then return null; end if;
  if tg_op = 'DELETE' then v_rid := old.record_id; else v_rid := new.record_id; end if;
  if tg_op = 'UPDATE' and (to_jsonb(new) - 'at' - 'updated_at') is not distinct from (to_jsonb(old) - 'at' - 'updated_at') then
    return null;
  end if;
  select * into v_rec from public.pi_records where id = v_rid;
  if found then
    perform public.kpi_mark_doc_changed(v_rec.org_owner_id, v_rec.admit_date, v_rec.discharge_date, v_rec.diseases);
  end if;
  return null;
end
$$;
revoke all on function public.kpi_trg_pi_daily_changed() from public, anon, authenticated;

drop trigger if exists trg_kpi_pi_records_changed on public.pi_records;
create trigger trg_kpi_pi_records_changed after insert or update or delete on public.pi_records
  for each row execute function public.kpi_trg_pi_records_changed();
drop trigger if exists trg_kpi_pi_daily_changed on public.pi_daily;
create trigger trg_kpi_pi_daily_changed after insert or update or delete on public.pi_daily
  for each row execute function public.kpi_trg_pi_daily_changed();

-- ── S9: purge raw data of an archived fiscal year (admin/head only) ────────
create or replace function public.kpi_sp_purge_old_data(p_fy_be integer)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_org   text;
  v_role  text;
  v_nid   text;
  v_now   date := (now() at time zone 'Asia/Bangkok')::date;
  v_cur   integer;
  v_lo    date;
  v_hi    date;
  v_sp    jsonb;
  v_ids   uuid[];
  v_nday  integer := 0;
  v_nrec  integer := 0;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null or v_role not in ('admin', 'head') then raise exception 'forbidden_admin_head_only'; end if;
  v_cur := extract(year from v_now)::int + 543 + case when extract(month from v_now) >= 10 then 1 else 0 end;
  if p_fy_be is null or p_fy_be > v_cur - 3 then raise exception 'fy_too_recent'; end if;
  select metrics_json into v_sp from public.kpi_service_profile_yearly
   where org_owner_id = v_org and fy_be = p_fy_be;
  if v_sp is null or coalesce((v_sp ->> 'archived')::boolean, false) is not true
     or nullif(btrim(coalesce(v_sp ->> 'archive_drive_url', '')), '') is null then
    raise exception 'fy_not_archived';
  end if;
  v_lo := make_date(p_fy_be - 544, 10, 1);
  v_hi := make_date(p_fy_be - 543, 9, 30);
  select coalesce(array_agg(r.id), '{}') into v_ids from public.pi_records r
   where r.org_owner_id = v_org and r.discharge_date between v_lo and v_hi;
  perform set_config('app.kpi_purge', 'on', true);
  delete from public.pi_daily d where d.record_id = any (v_ids);
  get diagnostics v_nday = row_count;
  delete from public.kpi_case_fix_requests f where f.org_owner_id = v_org and f.case_id = any (array(select x::text from unnest(v_ids) x));
  delete from public.pi_records r where r.id = any (v_ids) and r.org_owner_id = v_org;
  get diagnostics v_nrec = row_count;
  perform set_config('app.kpi_purge', '', true);
  return jsonb_build_object('fy_be', p_fy_be, 'deleted_records', v_nrec, 'deleted_daily', v_nday);
end
$$;
revoke all on function public.kpi_sp_purge_old_data(integer) from public, anon, authenticated;
grant execute on function public.kpi_sp_purge_old_data(integer) to authenticated;
grant execute on function public.kpi_sp_purge_old_data(integer) to service_role;

commit;
