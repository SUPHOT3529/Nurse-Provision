-- part1_kpi_p4_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p3_2569-12.sql · รันซ้ำได้ (idempotent)
-- 1) คืนเคสโอนชั่วคราวที่ครบกำหนดอัตโนมัติทุก 5 นาทีด้วย pg_cron (ข้อ 25) · 2) ผูก PDF บน Drive กับสำเนาที่อนุมัติ รุ่นละ 1 ไฟล์ แก้ไม่ได้ (ข้อ 21)
-- 3) ตัวชี้วัด Stroke: เสียชีวิต / Refer / หนีกลับ ไม่นับช่องค่าจำหน่าย · "ไม่ทราบเวลา Onset" ไม่นับว่าค้างลง (ข้อ 17)
-- การรันไฟล์นี้ไม่ลบข้อมูลใด ๆ · ย้อนกลับ: Reference/rollback_part1_kpi_p4.sql
begin;

-- ── 1) คืนเคสอัตโนมัติ: ตรรกะเดิมทุกข้อ ย้ายมาอยู่ฟังก์ชันกลาง (p_org = null คือทุกหอ · ใช้เฉพาะ cron) ──
create or replace function public.pi_auto_return_core(p_org text)
returns integer language plpgsql security definer set search_path = public as $fn$
declare
  v_cnt integer := 0; v_rec record; v_hp jsonb; v_tt jsonb; v_xf jsonb; v_frm text; v_ut timestamptz;
begin
  perform set_config('app.pi_xfer', 'on', true);
  for v_rec in
    select id, nurse_id, hapi from public.pi_records
     where (p_org is null or org_owner_id = p_org)
       and jsonb_typeof(coalesce(hapi, '{}'::jsonb) -> 'tempTransfer') = 'object'
     for update skip locked
  loop
    v_hp  := coalesce(v_rec.hapi, '{}'::jsonb);
    v_tt  := v_hp -> 'tempTransfer';
    v_frm := nullif(btrim(v_tt ->> 'from'), '');
    if v_frm is null then continue; end if;
    begin
      v_ut := nullif(btrim(v_tt ->> 'untilAt'), '')::timestamptz;
    exception when others then
      v_ut := null;
    end;
    if v_ut is null or v_ut > now() then continue; end if;
    v_xf := case when jsonb_typeof(v_hp -> 'transfers') = 'array' then v_hp -> 'transfers' else '[]'::jsonb end;
    v_xf := v_xf || jsonb_build_array(jsonb_build_object(
      'at',   to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'mode', 'auto_return',
      'from', coalesce(v_rec.nurse_id, v_tt ->> 'to', ''),
      'to',   v_frm,
      'why',  'ครบกำหนดโอนชั่วคราว — คืนเจ้าของเคสเดิมอัตโนมัติ',
      'by',   'ระบบอัตโนมัติ'));
    update public.pi_records set nurse_id = v_frm, hapi = jsonb_set(v_hp - 'tempTransfer', '{transfers}', v_xf, true) where id = v_rec.id;
    v_cnt := v_cnt + 1;
  end loop;
  perform set_config('app.pi_xfer', 'off', true);
  return v_cnt;
end
$fn$;
revoke all on function public.pi_auto_return_core(text) from public, anon, authenticated;
grant execute on function public.pi_auto_return_core(text) to service_role;

create or replace function public.pi_auto_return()
returns integer language plpgsql security definer set search_path = public as $fn$
declare v_org text;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then return 0; end if;
  return public.pi_auto_return_core(v_org);
end
$fn$;

do $do$
begin
  if not exists (select 1 from pg_available_extensions where name = 'pg_cron') and to_regnamespace('cron') is null then
    raise notice 'KPI_P4: ไม่มี pg_cron ในฐานนี้ · ข้ามการตั้งเวลา';
    return;
  end if;
  if to_regnamespace('cron') is null then create extension if not exists pg_cron; end if;
  perform cron.schedule('kpi-auto-return', '*/5 * * * *', 'select public.pi_auto_return_core(null)');
  perform cron.schedule('kpi-auto-return-log', '17 20 * * *',
    $q$delete from cron.job_run_details d using cron.job j where d.jobid = j.jobid and j.jobname like 'kpi-auto-return%' and d.end_time < now() - interval '7 days'$q$);
end
$do$;

-- ── 2) PDF ของสำเนาที่อนุมัติ ──
alter table public.kpi_doc_events drop constraint if exists kpi_doc_events_event_type_check;
alter table public.kpi_doc_events add constraint kpi_doc_events_event_type_check check (event_type = any (array[
  'submit','approve','reject','ack_change','central_send','download_approved','data_changed','admin_reset','admin_undo','pdf_lock']));

create or replace function public.kpi_doc_lock_pdf(p_perm_key text, p_period_key text, p_version_no integer, p_file_id text, p_url text)
returns public.kpi_doc_submissions language plpgsql security definer set search_path = public as $fn$
declare
  v_org text; v_role text; v_nid text; v_row public.kpi_doc_submissions;
  v_id text := btrim(coalesce(p_file_id, '')); v_url text := btrim(coalesce(p_url, ''));
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null or v_role is null or v_role not in ('admin', 'head') then raise exception 'forbidden_exec_only'; end if;
  if v_id !~ '^[A-Za-z0-9_-]{10,200}$' or length(v_url) > 500 or v_url !~ '^https://(drive|docs)\.google\.com/' then raise exception 'invalid_params'; end if;
  select * into v_row from public.kpi_doc_submissions s where s.org_owner_id = v_org and s.perm_key = p_perm_key and s.period_key = p_period_key for update;
  if not found then raise exception 'submission_not_found'; end if;
  if v_row.status not in ('approved', 'sent') or v_row.version_no is distinct from p_version_no then raise exception 'not_approved_version'; end if;
  if v_row.data_changed_after_approve then raise exception 'data_changed_resubmit'; end if;
  if v_row.snapshot_json ? 'pdf' then raise exception 'pdf_already_locked'; end if;
  update public.kpi_doc_submissions s
     set drive_file_id = v_id, drive_url = v_url, updated_by = auth.uid(), updated_at = now(),
         snapshot_json = s.snapshot_json || jsonb_build_object('pdf', jsonb_build_object('id', v_id, 'url', v_url, 'v', s.version_no, 'at', now()))
   where s.org_owner_id = v_org and s.perm_key = p_perm_key and s.period_key = p_period_key returning * into v_row;
  insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
  values (v_org, p_perm_key, p_period_key, 'pdf_lock', auth.uid(), coalesce(v_nid, v_role), jsonb_build_object('version_no', v_row.version_no, 'drive_file_id', v_id, 'drive_url', v_url));
  return v_row;
end
$fn$;
revoke all on function public.kpi_doc_lock_pdf(text, text, integer, text, text) from public, anon;
grant execute on function public.kpi_doc_lock_pdf(text, text, integer, text, text) to authenticated, service_role;

do $do$
declare v_d text; v_r text[]; v_x text[][];
begin
  -- ส่งตรวจใหม่ = สำเนาใหม่: ถอด PDF ของรุ่นก่อน (ลิงก์รุ่นก่อนยังอยู่ในประวัติ) และไม่รับ PDF ที่เครื่องผู้ส่งแนบมาเอง
  select pg_get_functiondef('public.kpi_doc_submit(text,text,integer,jsonb,boolean,text)'::regprocedure) into v_d;
  if v_d not like '%drive_file_id%' then
    v_x := array[
      ['snapshot_json              = excluded.snapshot_json,', 'snapshot_json              = excluded.snapshot_json,
        drive_file_id              = null,
        drive_url                  = null,'],
      ['coalesce(p_snapshot_json, ''{}''::jsonb), auth.uid(), now()', 'coalesce(p_snapshot_json, ''{}''::jsonb) - ''pdf'', auth.uid(), now()']];
    foreach v_r slice 1 in array v_x loop
      if length(v_d) - length(replace(v_d, v_r[1], '')) <> length(v_r[1]) then raise exception 'kpi_doc_submit ไม่ตรงฉบับที่คาดไว้: %', left(v_r[1], 60); end if;
      v_d := replace(v_d, v_r[1], v_r[2]);
    end loop;
    execute v_d;
  end if;

  -- ── 3) pi_ward_summary (ตรงกับ kpiStrkMiss / kpiStrokeCalcRange ใน .925) ──
  select pg_get_functiondef('public.pi_ward_summary(date,date)'::regprocedure) into v_d;
  if v_d not like '%onsetU%' then
    v_x := array[
      ['discharge_date is not null and not (dc_reason ~* ''(เสียชีวิต|Dead)''))::int as coc_f', 'discharge_date is not null and not (dc_reason ~* ''(เสียชีวิต|Dead|Refer|ส่งรักษาต่อ|หนีกลับ)''))::int as coc_f'],
      ['discharge_date is not null and not (dc_reason ~* ''(เสียชีวิต|Dead)'') and (coalesce(s ->> ''edu''', 'discharge_date is not null and not (dc_reason ~* ''(เสียชีวิต|Dead|Refer|ส่งรักษาต่อ|หนีกลับ)'') and (coalesce(s ->> ''edu'''],
      ['(coalesce(s ->> ''onset'', '''') = '''' or coalesce(s ->> ''rtpa''', '((coalesce(s ->> ''onset'', '''') = '''' and coalesce(s ->> ''onsetU'', '''') <> ''Y'') or coalesce(s ->> ''rtpa''']];
    foreach v_r slice 1 in array v_x loop
      if length(v_d) - length(replace(v_d, v_r[1], '')) <> length(v_r[1]) then raise exception 'pi_ward_summary ไม่ตรงฉบับที่คาดไว้: %', left(v_r[1], 60); end if;
      v_d := replace(v_d, v_r[1], v_r[2]);
    end loop;
    execute v_d;
  end if;
end
$do$;

commit;
notify pgrst, 'reload schema';
