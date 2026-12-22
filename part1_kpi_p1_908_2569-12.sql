-- part1_kpi_p1_908_2569-12.sql
-- Baseline of KPI-P1 document workflow as it exists on the live DB (build .908 · 18/12/69).
-- Reconstructed by Claude (Auditor) from the live schema with read-only queries on 22/12/69,
-- because the SQL that created these objects was not committed. Idempotent. Does not change live behaviour.
-- Install order: after part1_a11_active_role_2569-12.sql. Fixes come in part1_kpi_p1_fix_2569-12.sql.

begin;

create table if not exists public.kpi_doc_settings (
  org_owner_id text not null,
  default_due_day integer not null default 10,
  warn_days integer not null default 3,
  late_dc_days integer not null default 7,
  admit_exempt_d integer not null default 3,
  dc_exempt_d integer not null default 3,
  fy_retention_yr integer not null default 10,
  extra_json jsonb not null default '{}'::jsonb,
  updated_by uuid default auth.uid(),
  updated_at timestamp with time zone not null default now(),
  constraint kpi_doc_settings_admit_exempt_d_check CHECK (((admit_exempt_d >= 0) AND (admit_exempt_d <= 10))),
  constraint kpi_doc_settings_dc_exempt_d_check CHECK (((dc_exempt_d >= 0) AND (dc_exempt_d <= 10))),
  constraint kpi_doc_settings_default_due_day_check CHECK (((default_due_day >= 1) AND (default_due_day <= 28))),
  constraint kpi_doc_settings_fy_retention_yr_check CHECK (((fy_retention_yr >= 6) AND (fy_retention_yr <= 30))),
  constraint kpi_doc_settings_late_dc_days_check CHECK (((late_dc_days >= 1) AND (late_dc_days <= 30))),
  constraint kpi_doc_settings_pkey PRIMARY KEY (org_owner_id),
  constraint kpi_doc_settings_warn_days_check CHECK (((warn_days >= 0) AND (warn_days <= 14)))
);
alter table public.kpi_doc_settings enable row level security;
alter table public.kpi_doc_settings force row level security;
revoke all on table public.kpi_doc_settings from public, anon, authenticated;
grant select, insert, update on table public.kpi_doc_settings to authenticated;
grant all on table public.kpi_doc_settings to service_role;
drop policy if exists kds_insert on public.kpi_doc_settings;
create policy kds_insert on public.kpi_doc_settings for insert to authenticated WITH CHECK ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_settings.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));
drop policy if exists kds_select on public.kpi_doc_settings;
create policy kds_select on public.kpi_doc_settings for select to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE (m.org_owner_id = kpi_doc_settings.org_owner_id))));
drop policy if exists kds_update on public.kpi_doc_settings;
create policy kds_update on public.kpi_doc_settings for update to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_settings.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text])))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_settings.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

create table if not exists public.kpi_doc_submissions (
  org_owner_id text not null,
  perm_key text not null,
  period_key text not null,
  fy_be integer not null,
  status text not null default 'draft'::text,
  version_no integer not null default 1,
  template_version text not null default 'v1'::text,
  is_zero_case boolean not null default false,
  due_date date,
  first_submitted_at timestamp with time zone,
  submitted_at timestamp with time zone,
  submitted_by text,
  reviewed_at timestamp with time zone,
  reviewed_by text,
  reject_reason text,
  data_changed_after_approve boolean not null default false,
  central_sent_at timestamp with time zone,
  central_sent_by text,
  drive_file_id text,
  drive_url text,
  snapshot_json jsonb not null default '{}'::jsonb,
  updated_by uuid default auth.uid(),
  updated_at timestamp with time zone not null default now(),
  constraint kpi_doc_submissions_fy_be_check CHECK (((fy_be >= 2560) AND (fy_be <= 2650))),
  constraint kpi_doc_submissions_period_key_check CHECK ((period_key ~ '^\d{4}-\d{2}$'::text)),
  constraint kpi_doc_submissions_pkey PRIMARY KEY (org_owner_id, perm_key, period_key),
  constraint kpi_doc_submissions_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'waiting'::text, 'rejected'::text, 'approved'::text, 'sent'::text]))),
  constraint kpi_doc_submissions_version_no_check CHECK ((version_no >= 1))
);
create index if not exists kpi_doc_sub_org_fy_idx ON public.kpi_doc_submissions USING btree (org_owner_id, fy_be, period_key);
create index if not exists kpi_doc_sub_org_status_idx ON public.kpi_doc_submissions USING btree (org_owner_id, status);
alter table public.kpi_doc_submissions enable row level security;
alter table public.kpi_doc_submissions force row level security;
revoke all on table public.kpi_doc_submissions from public, anon, authenticated;
grant select on table public.kpi_doc_submissions to authenticated;
grant all on table public.kpi_doc_submissions to service_role;
drop policy if exists kdocsub_select on public.kpi_doc_submissions;
create policy kdocsub_select on public.kpi_doc_submissions for select to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE (m.org_owner_id = kpi_doc_submissions.org_owner_id))));

create table if not exists public.kpi_case_fix_requests (
  id bigserial,
  org_owner_id text not null,
  case_id text not null,
  perm_key text not null,
  target_nurse text,
  requested_by text not null,
  note text not null,
  status text not null default 'open'::text,
  fix_reply text,
  fixed_by text,
  fixed_at timestamp with time zone,
  resolved_by text,
  resolved_at timestamp with time zone,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now(),
  constraint kpi_case_fix_requests_note_check CHECK ((length(btrim(note)) > 0)),
  constraint kpi_case_fix_requests_pkey PRIMARY KEY (id),
  constraint kpi_case_fix_requests_status_check CHECK ((status = ANY (ARRAY['open'::text, 'fixed_pending_verify'::text, 'resolved'::text])))
);
create index if not exists kpi_fix_req_org_status_idx ON public.kpi_case_fix_requests USING btree (org_owner_id, status, case_id);
alter table public.kpi_case_fix_requests enable row level security;
alter table public.kpi_case_fix_requests force row level security;
revoke all on table public.kpi_case_fix_requests from public, anon, authenticated;
grant select on table public.kpi_case_fix_requests to authenticated;
grant all on table public.kpi_case_fix_requests to service_role;
drop policy if exists kfix_select on public.kpi_case_fix_requests;
create policy kfix_select on public.kpi_case_fix_requests for select to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE (m.org_owner_id = kpi_case_fix_requests.org_owner_id))));

create table if not exists public.kpi_doc_events (
  id bigserial,
  org_owner_id text not null,
  perm_key text not null,
  period_key text not null,
  event_type text not null,
  actor_uid uuid default auth.uid(),
  actor_nurse text,
  detail_json jsonb not null default '{}'::jsonb,
  created_at timestamp with time zone not null default now(),
  constraint kpi_doc_events_event_type_check CHECK ((event_type = ANY (ARRAY['submit'::text, 'approve'::text, 'reject'::text, 'ack_change'::text, 'central_send'::text, 'download_approved'::text, 'data_changed'::text]))),
  constraint kpi_doc_events_pkey PRIMARY KEY (id)
);
create index if not exists kpi_doc_events_org_time_idx ON public.kpi_doc_events USING btree (org_owner_id, created_at DESC);
alter table public.kpi_doc_events enable row level security;
alter table public.kpi_doc_events force row level security;
revoke all on table public.kpi_doc_events from public, anon, authenticated;
grant select on table public.kpi_doc_events to authenticated;
grant all on table public.kpi_doc_events to service_role;
drop policy if exists kde_select_exec on public.kpi_doc_events;
create policy kde_select_exec on public.kpi_doc_events for select to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_events.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

create table if not exists public.kpi_service_profile_yearly (
  org_owner_id text not null,
  fy_be integer not null,
  template_version text not null default 'v1'::text,
  metrics_json jsonb not null default '{}'::jsonb,
  updated_by uuid default auth.uid(),
  updated_at timestamp with time zone not null default now(),
  constraint kpi_service_profile_yearly_fy_be_check CHECK (((fy_be >= 2560) AND (fy_be <= 2650))),
  constraint kpi_service_profile_yearly_pkey PRIMARY KEY (org_owner_id, fy_be)
);
alter table public.kpi_service_profile_yearly enable row level security;
alter table public.kpi_service_profile_yearly force row level security;
revoke all on table public.kpi_service_profile_yearly from public, anon, authenticated;
grant select, insert, update on table public.kpi_service_profile_yearly to authenticated;
grant all on table public.kpi_service_profile_yearly to service_role;
drop policy if exists kspy_select on public.kpi_service_profile_yearly;
create policy kspy_select on public.kpi_service_profile_yearly for select to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE (m.org_owner_id = kpi_service_profile_yearly.org_owner_id))));
drop policy if exists kspy_update_exec on public.kpi_service_profile_yearly;
create policy kspy_update_exec on public.kpi_service_profile_yearly for update to authenticated USING ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_service_profile_yearly.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text])))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_service_profile_yearly.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));
drop policy if exists kspy_upsert_exec on public.kpi_service_profile_yearly;
create policy kspy_upsert_exec on public.kpi_service_profile_yearly for insert to authenticated WITH CHECK ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_service_profile_yearly.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

revoke all on sequence public.kpi_case_fix_requests_id_seq, public.kpi_doc_events_id_seq from public, anon, authenticated;

-- pi_records: discharge time stamp (late discharge entry check)
alter table public.pi_records add column if not exists discharge_logged_at timestamp with time zone;

CREATE OR REPLACE FUNCTION public.pi_stamp_discharge_logged_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.discharge_date is not null
     and (tg_op = 'INSERT' or old.discharge_date is null) then
    new.discharge_logged_at := coalesce(new.discharge_logged_at, now());
  elsif new.discharge_date is null then
    new.discharge_logged_at := null;
  end if;
  return new;
end
$function$;
drop trigger if exists trg_pi_stamp_discharge_logged_at on public.pi_records;
CREATE TRIGGER trg_pi_stamp_discharge_logged_at BEFORE INSERT OR UPDATE OF discharge_date ON public.pi_records FOR EACH ROW EXECUTE FUNCTION pi_stamp_discharge_logged_at();

-- kpi_doc_editor_emails: SELECT = exec or own row (live since .908)
drop policy if exists kdee_select on public.kpi_doc_editor_emails;
create policy kdee_select on public.kpi_doc_editor_emails for select to authenticated using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_editor_emails.org_owner_id) AND ((m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text])) OR ((m.nurse_id IS NOT NULL) AND (m.nurse_id = kpi_doc_editor_emails.nurse_id)))))));

CREATE OR REPLACE FUNCTION public.kpi_is_doc_owner_or_exec(p_org text, p_perm_key text, p_nurse_id text, p_role text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p_role in ('admin', 'head', 'deputy')
      or exists (
           select 1 from public.kpi_doc_owners o
            where o.org_owner_id = p_org
              and o.perm_key = p_perm_key
              and o.nurse_id = p_nurse_id
         );
$function$;
-- grants for kpi_is_doc_owner_or_exec
revoke all on function public.kpi_is_doc_owner_or_exec(p_org text, p_perm_key text, p_nurse_id text, p_role text) from public, anon, authenticated;
grant execute on function public.kpi_is_doc_owner_or_exec(p_org text, p_perm_key text, p_nurse_id text, p_role text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_doc_submit(p_perm_key text, p_period_key text, p_fy_be integer, p_snapshot_json jsonb DEFAULT '{}'::jsonb, p_is_zero_case boolean DEFAULT false, p_template_ver text DEFAULT 'v1'::text)
 RETURNS kpi_doc_submissions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_doc_submit
revoke all on function public.kpi_doc_submit(p_perm_key text, p_period_key text, p_fy_be integer, p_snapshot_json jsonb, p_is_zero_case boolean, p_template_ver text) from public, anon, authenticated;
grant execute on function public.kpi_doc_submit(p_perm_key text, p_period_key text, p_fy_be integer, p_snapshot_json jsonb, p_is_zero_case boolean, p_template_ver text) to authenticated;
grant execute on function public.kpi_doc_submit(p_perm_key text, p_period_key text, p_fy_be integer, p_snapshot_json jsonb, p_is_zero_case boolean, p_template_ver text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_doc_review(p_perm_key text, p_period_key text, p_action text, p_reason text DEFAULT NULL::text)
 RETURNS kpi_doc_submissions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_doc_review
revoke all on function public.kpi_doc_review(p_perm_key text, p_period_key text, p_action text, p_reason text) from public, anon, authenticated;
grant execute on function public.kpi_doc_review(p_perm_key text, p_period_key text, p_action text, p_reason text) to authenticated;
grant execute on function public.kpi_doc_review(p_perm_key text, p_period_key text, p_action text, p_reason text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_doc_mark_central_sent(p_perm_key text, p_period_key text, p_drive_file_id text DEFAULT NULL::text, p_drive_url text DEFAULT NULL::text)
 RETURNS kpi_doc_submissions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_doc_mark_central_sent
revoke all on function public.kpi_doc_mark_central_sent(p_perm_key text, p_period_key text, p_drive_file_id text, p_drive_url text) from public, anon, authenticated;
grant execute on function public.kpi_doc_mark_central_sent(p_perm_key text, p_period_key text, p_drive_file_id text, p_drive_url text) to authenticated;
grant execute on function public.kpi_doc_mark_central_sent(p_perm_key text, p_period_key text, p_drive_file_id text, p_drive_url text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_doc_log_download(p_perm_key text, p_period_key text, p_filename text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_doc_log_download
revoke all on function public.kpi_doc_log_download(p_perm_key text, p_period_key text, p_filename text) from public, anon, authenticated;
grant execute on function public.kpi_doc_log_download(p_perm_key text, p_period_key text, p_filename text) to authenticated;
grant execute on function public.kpi_doc_log_download(p_perm_key text, p_period_key text, p_filename text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_fix_request_create(p_case_id text, p_perm_key text, p_target_nurse text, p_note text)
 RETURNS kpi_case_fix_requests
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_fix_request_create
revoke all on function public.kpi_fix_request_create(p_case_id text, p_perm_key text, p_target_nurse text, p_note text) from public, anon, authenticated;
grant execute on function public.kpi_fix_request_create(p_case_id text, p_perm_key text, p_target_nurse text, p_note text) to authenticated;
grant execute on function public.kpi_fix_request_create(p_case_id text, p_perm_key text, p_target_nurse text, p_note text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_fix_request_mark_fixed(p_req_id bigint, p_reply text DEFAULT NULL::text)
 RETURNS kpi_case_fix_requests
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_fix_request_mark_fixed
revoke all on function public.kpi_fix_request_mark_fixed(p_req_id bigint, p_reply text) from public, anon, authenticated;
grant execute on function public.kpi_fix_request_mark_fixed(p_req_id bigint, p_reply text) to authenticated;
grant execute on function public.kpi_fix_request_mark_fixed(p_req_id bigint, p_reply text) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_fix_request_resolve(p_req_id bigint, p_reopen boolean DEFAULT false)
 RETURNS kpi_case_fix_requests
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_fix_request_resolve
revoke all on function public.kpi_fix_request_resolve(p_req_id bigint, p_reopen boolean) from public, anon, authenticated;
grant execute on function public.kpi_fix_request_resolve(p_req_id bigint, p_reopen boolean) to authenticated;
grant execute on function public.kpi_fix_request_resolve(p_req_id bigint, p_reopen boolean) to service_role;

CREATE OR REPLACE FUNCTION public.kpi_doc_editor_email_set_self(p_email text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;
-- grants for kpi_doc_editor_email_set_self
revoke all on function public.kpi_doc_editor_email_set_self(p_email text) from public, anon, authenticated;
grant execute on function public.kpi_doc_editor_email_set_self(p_email text) to authenticated;
grant execute on function public.kpi_doc_editor_email_set_self(p_email text) to service_role;

commit;