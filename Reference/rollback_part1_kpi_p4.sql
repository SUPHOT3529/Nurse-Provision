-- rollback_part1_kpi_p4.sql · ย้อนกลับ part1_kpi_p4_2569-12.sql ให้เหมือนหลังรัน p3 · รันซ้ำได้ · ไม่ลบข้อมูล (ลิงก์ PDF ที่เก็บแล้วยังอยู่ · pg_cron ยังติดตั้งอยู่แต่ไม่มีงานของ KPI)
begin;
do $do$ begin
  if to_regnamespace('cron') is not null then
    perform cron.unschedule(j.jobname) from cron.job j where j.jobname in ('kpi-auto-return', 'kpi-auto-return-log');
  end if;
end $do$;

CREATE OR REPLACE FUNCTION public.pi_auto_return()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org text;
  v_cnt integer := 0;
  v_rec record;
  v_hp  jsonb;
  v_tt  jsonb;
  v_xf  jsonb;
  v_frm text;
  v_ut  timestamptz;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then
    return 0;
  end if;

  perform set_config('app.pi_xfer', 'on', true);

  for v_rec in
    select id, nurse_id, hapi
      from public.pi_records
     where org_owner_id = v_org
       and jsonb_typeof(coalesce(hapi, '{}'::jsonb) -> 'tempTransfer') = 'object'
     for update skip locked
  loop
    v_hp  := coalesce(v_rec.hapi, '{}'::jsonb);
    v_tt  := v_hp -> 'tempTransfer';
    v_frm := nullif(btrim(v_tt ->> 'from'), '');
    if v_frm is null then
      continue;
    end if;
    begin
      v_ut := nullif(btrim(v_tt ->> 'untilAt'), '')::timestamptz;
    exception when others then
      v_ut := null;
    end;
    if v_ut is null or v_ut > now() then
      continue;
    end if;

    v_xf := case when jsonb_typeof(v_hp -> 'transfers') = 'array' then v_hp -> 'transfers' else '[]'::jsonb end;
    v_xf := v_xf || jsonb_build_array(
      jsonb_build_object(
        'at',   to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'mode', 'auto_return',
        'from', coalesce(v_rec.nurse_id, v_tt ->> 'to', ''),
        'to',   v_frm,
        'why',  'ครบกำหนดโอนชั่วคราว — คืนเจ้าของเคสเดิมอัตโนมัติ',
        'by',   'ระบบอัตโนมัติ'
      )
    );
    v_hp := jsonb_set(v_hp - 'tempTransfer', '{transfers}', v_xf, true);

    update public.pi_records
       set nurse_id = v_frm,
           hapi     = v_hp
     where id = v_rec.id;

    v_cnt := v_cnt + 1;
  end loop;

  perform set_config('app.pi_xfer', 'off', true);
  return v_cnt;
end
$function$;

drop function if exists public.pi_auto_return_core(text);
drop function if exists public.kpi_doc_lock_pdf(text, text, integer, text, text);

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
$function$;

CREATE OR REPLACE FUNCTION public.pi_ward_summary(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org     text;
  v_lo      date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_hi      date := coalesce(p_to, (date_trunc('month', current_date) + interval '1 month - 1 day')::date);
  v_today   date := (now() at time zone 'Asia/Bangkok')::date;
  v_cap     date;
  v_cfg     jsonb := '{}'::jsonb;
  v_brk     numeric := 16;
  v_onset_h numeric := 4.5;
  v_bento   jsonb;
  v_pi      jsonb;
  v_hapi    jsonb;
  v_hapi_at jsonb;
  v_stroke  jsonb;
  v_stemi   jsonb;
  v_counts  jsonb;
  v_by_dz   jsonb;
  v_daily   jsonb;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then
    raise exception 'unauthorized';
  end if;

  if v_lo > v_hi then
    v_cap := v_lo;
    v_lo  := v_hi;
    v_hi  := v_cap;
  end if;
  v_cap := least(v_today, v_hi);

  -- อ่านเกณฑ์ตั้งต้นของหอ (Braden risk threshold, Stroke onset hours)
  select coalesce(d.data -> 'kpiCfg', '{}'::jsonb)
    into v_cfg
    from public.nurse_schedule_data d
   where d.user_id::text = v_org
   limit 1;

  if v_cfg is not null then
    if coalesce(v_cfg ->> 'brk', '') ~ '^\d+(\.\d+)?$' then
      v_brk := (v_cfg ->> 'brk')::numeric;
    end if;
    if coalesce(v_cfg -> 'stroke' ->> 'onsetH', '') ~ '^\d+(\.\d+)?$' then
      v_onset_h := (v_cfg -> 'stroke' ->> 'onsetH')::numeric;
    end if;
  end if;

  -- 0) สรุปแถบบน (Bento) + ความครบถ้วนการประเมินรายวันระดับผู้ป่วย (ตรงกับ kpiTopBentoHTML & kpiMonStat)
  with act as (
    select
      id,
      admit_date,
      discharge_date
    from public.pi_records
    where org_owner_id = v_org
      and admit_date <= v_hi
      and (discharge_date is null or discharge_date >= v_lo)
  ),
  mon as (
    select
      a.id,
      a.admit_date,
      a.discharge_date,
      count(d.id)::int as log_cnt
    from act a
    left join public.pi_daily d
      on d.record_id = a.id
     and d.org_owner_id = v_org
     and d.d between v_lo and v_hi
    group by a.id, a.admit_date, a.discharge_date
  )
  select
    jsonb_build_object(
      'active', count(*)::int,
      'adm',    count(*) filter (where admit_date between v_lo and v_hi)::int,
      'dc',     count(*) filter (where discharge_date is not null and discharge_date between v_lo and v_hi)::int,
      'logs',   coalesce(sum(log_cnt), 0)::int,
      'noMon',  count(*) filter (where discharge_date is null and log_cnt = 0)::int
    ),
    jsonb_build_object(
      'done', count(*) filter (where log_cnt > 0)::int,
      'need', count(*)::int,
      'pct',  case when count(*) > 0 then round((count(*) filter (where log_cnt > 0)::numeric / count(*)::numeric) * 100, 1) else null end
    )
  into v_bento, v_daily
  from mon;

  -- 1) ตัวชี้วัดแผลกดทับ (PI / HAPI) — ตรงกับ kpiCalc(ym) และ kpiHapiFY()
  with base as (
    select
      admit_date,
      discharge_date,
      bi,
      braden,
      old_src,
      watched,
      prevent,
      new_status,
      new_date,
      case when new_stage = 'DTI' then 'DTPI' else new_stage end as norm_stage,
      coalesce(hapi, '{}'::jsonb) as hapi,
      (admit_date <= v_hi and (discharge_date is null or discharge_date >= v_lo)) as is_active,
      (admit_date between v_lo and v_hi) as is_adm,
      (braden is not null and braden <= v_brk) as is_risk,
      (old_src = 'บ้าน' or coalesce(nullif(btrim(coalesce(hapi ->> 'ex', '')), ''), '0') not in ('0', 'false')) as is_excl,
      case
        when new_status = 'เกิด' then new_date
        when new_status = 'ไม่เกิด' then discharge_date
        else null
      end as end_d
    from public.pi_records
    where org_owner_id = v_org
      and (
        admit_date <= v_hi
        and (discharge_date is null or discharge_date >= v_lo or (new_date between v_lo and v_hi))
      )
  ),
  pdays_calc as (
    select
      coalesce(sum(
        case
          when is_active and greatest(admit_date, v_lo) <= least(coalesce(discharge_date, v_cap), v_cap) then
            case
              when discharge_date is not null and discharge_date <= v_cap then
                greatest(1, (discharge_date - greatest(admit_date, v_lo)))
              else
                (v_cap - greatest(admit_date, v_lo)) + 1
            end
          else 0
        end
      ), 0)::int as pdays,
      coalesce(sum(
        case
          when is_active and not is_excl and is_risk and greatest(admit_date, v_lo) <= least(coalesce(discharge_date, v_cap), v_cap) then
            greatest(0, (least(coalesce(discharge_date, v_cap), v_cap) - greatest(admit_date, v_lo))
              + case when discharge_date is not null and discharge_date <= v_cap then 0 else 1 end)
          else 0
        end
      ), 0)::int as hapi_rd
    from base
  ),
  agg as (
    select
      count(*) filter (where is_adm)::int as n_adm,
      count(*) filter (where is_adm and is_risk)::int as n_risk,
      count(*) filter (where is_active)::int as n_active,
      count(*) filter (where is_active and new_status = 'ติดตามอยู่')::int as n_follow,
      count(*) filter (where is_adm and old_src = 'บ้าน')::int as n_home,
      count(*) filter (where is_adm and old_src = 'รพ.อื่น')::int as n_other,
      count(*) filter (where is_adm and old_src = 'หน่วยงานอื่นใน รพ.')::int as n_unit,
      count(*) filter (where new_status = 'เกิด' and new_date between v_lo and v_hi)::int as n_new,
      count(*) filter (where is_adm and is_risk and watched is distinct from false)::int as n_watched,
      count(*) filter (where is_adm and is_risk and prevent = 'ครบ')::int as n_prevent,
      count(*) filter (where is_risk and new_status <> 'ติดตามอยู่' and end_d between v_lo and v_hi)::int as n_ended,
      count(*) filter (where is_risk and new_status = 'เกิด' and end_d between v_lo and v_hi)::int as n_ended_new,
      count(*) filter (where is_risk and new_status = 'ไม่เกิด' and end_d between v_lo and v_hi)::int as n_ended_ok,
      count(*) filter (where new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage in ('2','3','4','Unstageable','DTPI'))::int as n_severe,
      -- HAPI FY monthly row
      count(*) filter (where is_active and not is_excl)::int as h_el,
      count(*) filter (where is_active and not is_excl and is_risk)::int as h_rk,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '1')::int as st_1,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '2')::int as st_2,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '3')::int as st_3,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '4')::int as st_4,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = 'Unstageable')::int as st_u,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = 'DTPI')::int as st_dtpi,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = 'MMPI')::int as st_mmpi
    from base
  )
  select
    jsonb_build_object(
      'N',        a.n_adm,
      'risk',     a.n_risk,
      'active',   a.n_active,
      'follow',   a.n_follow,
      'home',     a.n_home,
      'other',    a.n_other,
      'unit',     a.n_unit,
      'newIn',    a.n_new,
      'watched',  a.n_watched,
      'prevent',  a.n_prevent,
      'endedN',   a.n_ended,
      'endedNew', a.n_ended_new,
      'endedOk',  a.n_ended_ok,
      'severe',   a.n_severe,
      'pdays',    p.pdays,
      'rate',     case when p.pdays > 0 then round((a.n_new::numeric / p.pdays::numeric) * 1000, 2) else null end
    ),
    jsonb_build_object(
      'el',  a.h_el,
      'rk',  a.h_rk,
      'rd',  p.hapi_rd,
      'st',  jsonb_build_object(
               '1', a.st_1, '2', a.st_2, '3', a.st_3, '4', a.st_4,
               'Unstageable', a.st_u, 'DTPI', a.st_dtpi, 'MMPI', a.st_mmpi
             ),
      's24', (a.st_2 + a.st_3 + a.st_4),
      'pct', case when a.h_el > 0 then round(((a.st_2 + a.st_3 + a.st_4)::numeric / a.h_el::numeric) * 100, 2) else null end
    )
  into v_pi, v_hapi
  from agg a cross join pdays_calc p;

  -- HAPI ณ วันสำรวจ (สำหรับ kpiHapiAt(d) เมื่อ p_from = p_to)
  select jsonb_build_object(
    'n',   count(*) filter (
             where new_status = 'เกิด'
               and new_date is not null and new_date <= v_lo
               and new_stage in ('2','3','4','Unstageable','DTPI','DTI')
           )::int,
    'den', count(*)::int,
    'pct', case
             when count(*) > 0 then round((
               count(*) filter (
                 where new_status = 'เกิด'
                   and new_date is not null and new_date <= v_lo
                   and new_stage in ('2','3','4','Unstageable','DTPI','DTI')
               )::numeric / count(*)::numeric
             ) * 100, 2)
             else null
           end
  ) into v_hapi_at
  from public.pi_records
  where org_owner_id = v_org
    and admit_date <= v_lo
    and (discharge_date is null or discharge_date > v_lo)
    and coalesce(old_src, '') <> 'บ้าน'
    and coalesce(nullif(btrim(coalesce(coalesce(hapi, '{}'::jsonb) ->> 'ex', '')), ''), '0') in ('0', 'false');

  -- 2) ตัวชี้วัด Stroke HA (34 ข้อ · ตรงกับ kpiStrokeCalcRange(R) ทุกฟิลด์ · กรอง admit_date between v_lo and v_hi)
  with st_act as (
    select count(*)::int as cur_active
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stroke'
      and discharge_date is null
  ),
  st as (
    select
      admit_date,
      discharge_date,
      coalesce(hapi -> 'stroke', '{}'::jsonb) as s,
      coalesce(hapi -> 'dc' ->> 'reason', '') as dc_reason,
      (
        coalesce(hapi -> 'stroke' ->> 'pi2', '') = 'Y'
        or (new_status = 'เกิด' and new_stage in ('2','3','4','Unstageable','DTPI','DTI'))
      ) as eff_pi2,
      case
        when coalesce(hapi -> 'stroke' ->> 'los', '') ~ '^\d+(\.\d+)?$' then (hapi -> 'stroke' ->> 'los')::numeric
        when discharge_date is not null then greatest(1, (discharge_date - admit_date) + 1)::numeric
        else null
      end as eff_los
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stroke'
      and admit_date between v_lo and v_hi
  ),
  st_agg as (
    select
      count(*)::int as n,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)')::int as isch,
      count(*) filter (where s ->> 'type' = 'Hemorrhagic Stroke (I60-I62)')::int as hem,
      count(*) filter (where s ->> 'src' = 'Step-down care (รพ.ชลบุรี)')::int as step,
      count(*) filter (where s ->> 'hist' = 'Recurrent Stroke (เป็นซ้ำ)')::int as rec,
      coalesce(sum(eff_los), 0) as bed_days,
      avg(eff_los) as alos,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and coalesce(s ->> 'onset', '') ~ '^\d+(\.\d+)?$' and (s ->> 'onset')::numeric <= v_onset_h)::int as on45,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA')::int as rtpa,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0)::int as dtn_cnt,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0 and (s ->> 'dtn')::numeric <= 60)::int as dtn60,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0 and (s ->> 'dtn')::numeric <= 45)::int as dtn45,
      avg(case when s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0 then (s ->> 'dtn')::numeric end) as dtn_avg,
      avg(case when coalesce(s ->> 'dtl', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtl')::numeric > 0 then (s ->> 'dtl')::numeric end) as lab_avg,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and s ->> 'bleed' = 'Y')::int as bleed,
      count(*) filter (where s ->> 'mt' = 'ทำ Mechanical Thrombectomy')::int as mt,
      avg(case when coalesce(s ->> 'dtr', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtr')::numeric > 0 then (s ->> 'dtr')::numeric end) as ref_avg,
      count(*) filter (where s ->> 'ht' = 'Y')::int as ht,
      count(*) filter (where s ->> 'dm' = 'Y')::int as dm,
      count(*) filter (where s ->> 'ht' = 'Y' and s ->> 'dm' = 'Y')::int as htdm,
      count(*) filter (where s ->> 'hd' = 'Y')::int as hd,
      count(*) filter (where s ->> 'bmi' = 'Y')::int as bmi,
      count(*) filter (where s ->> 'smoke' = 'Y')::int as smoke,
      count(*) filter (where s ->> 'smoke' = 'Y' and s ->> 'quit' = 'Y')::int as quit,
      count(*) filter (where nullif(coalesce(s ->> 'swal', ''), '') is not null and s ->> 'swal' <> 'ไม่ได้คัดกรอง')::int as swal_done,
      count(*) filter (where nullif(coalesce(s ->> 'pt', ''), '') is not null and s ->> 'pt' <> 'มีข้อห้ามทางการแพทย์')::int as pt_elig,
      count(*) filter (where s ->> 'pt' = 'ได้รับกายภาพบำบัด ภายใน 72 ชม.หลังรับไว้')::int as pt_done,
      count(*) filter (where s ->> 'edu' = 'Y')::int as edu,
      count(*) filter (where s ->> 'pneu' = 'Y')::int as pneu,
      count(*) filter (where s ->> 'cauti' = 'Y')::int as cauti,
      count(*) filter (where eff_pi2)::int as pi2,
      count(*) filter (where s ->> 'fall' = 'Y')::int as fall,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and dc_reason ~* '(เสียชีวิต|Dead)')::int as dead_isch,
      count(*) filter (where s ->> 'palli' = 'Y')::int as palli,
      count(*) filter (where s ->> 'readm' = 'Y')::int as readm,
      count(*) filter (where coalesce(s ->> 'bi0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'bi1', '') ~ '^-?\d+(\.\d+)?$')::int as bi_pair,
      count(*) filter (where coalesce(s ->> 'bi0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'bi1', '') ~ '^-?\d+(\.\d+)?$' and (s ->> 'bi1')::numeric >= (s ->> 'bi0')::numeric)::int as bi_ok,
      count(*) filter (where coalesce(s ->> 'nih0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'nih1', '') ~ '^-?\d+(\.\d+)?$')::int as nih_pair,
      count(*) filter (where coalesce(s ->> 'nih0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'nih1', '') ~ '^-?\d+(\.\d+)?$' and (s ->> 'nih1')::numeric <= (s ->> 'nih0')::numeric)::int as nih_ok,
      count(*) filter (where coalesce(s ->> 'mrs0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'mrs1', '') ~ '^-?\d+(\.\d+)?$')::int as mrs_pair,
      count(*) filter (where coalesce(s ->> 'mrs0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'mrs1', '') ~ '^-?\d+(\.\d+)?$' and (s ->> 'mrs1')::numeric <= (s ->> 'mrs0')::numeric)::int as mrs_ok,
      count(*) filter (where s ->> 'imc' = 'Y' or s ->> 'coc' = 'ส่งเข้า IMC')::int as imc,
      count(*) filter (where discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead)'))::int as dc_alive,
      count(*) filter (where s ->> 'coc' = 'ส่งต่อเยี่ยมบ้าน (COC)')::int as coc_sent,
      count(*) filter (where s ->> 'coc' = 'ส่งต่อเยี่ยมบ้าน (COC)' and s ->> 'cocRep' = 'Y')::int as coc_rep,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and coalesce(s ->> 'onset', '') <> '')::int as on_f,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and coalesce(s ->> 'rtpa', '') <> '')::int as rtpa_f,
      count(*) filter (where coalesce(s ->> 'swal', '') <> '')::int as swal_f,
      count(*) filter (where coalesce(s ->> 'edu', '') <> '')::int as edu_f,
      count(*) filter (where coalesce(s ->> 'coc', '') <> '' and discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead)'))::int as coc_f,
      count(*) filter (where coalesce(s ->> 'type', '') = '' or coalesce(s ->> 'swal', '') = ''
        or (s ->> 'type' = 'Ischemic Stroke (I63)' and (coalesce(s ->> 'onset', '') = '' or coalesce(s ->> 'rtpa', '') = ''))
        or (coalesce(s ->> 'pt', '') = '' and (discharge_date is not null or (now() at time zone 'Asia/Bangkok')::date - admit_date >= 3))
        or (discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead)') and (coalesce(s ->> 'edu', '') = '' or coalesce(s ->> 'coc', '') = '' or coalesce(s ->> 'bi1', '') = ''))
        or (discharge_date is not null and (coalesce(s ->> 'pneu', '') = '' or coalesce(s ->> 'cauti', '') = '' or coalesce(s ->> 'fall', '') = '' or (coalesce(s ->> 'pi2', '') = '' and eff_pi2 is not true))))::int as st_miss,
      count(*) filter (where coalesce(s ->> 'pneu', '') <> '')::int as pneu_f,
      count(*) filter (where coalesce(s ->> 'cauti', '') <> '')::int as cauti_f,
      count(*) filter (where coalesce(s ->> 'pi2', '') <> '')::int as pi2_f,
      count(*) filter (where coalesce(s ->> 'fall', '') <> '')::int as fall_f
    from st
  )
  select jsonb_build_object(
    'n',          a.n,
    'active',     sa.cur_active,
    'isch',       a.isch,
    'hem',        a.hem,
    'step',       a.step,
    'rec',        a.rec,
    'bedDays',    round(a.bed_days::numeric, 1),
    'alos',       case when a.alos is not null then round(a.alos::numeric, 2) else null end,
    'on45Pct',    case when a.on_f > 0 then round((a.on45::numeric / a.on_f::numeric) * 100, 1) else null end,
    'rtpa',       a.rtpa,
    'rtpaPct',    case when a.rtpa_f > 0 then round((a.rtpa::numeric / a.rtpa_f::numeric) * 100, 1) else null end,
    'dtn60Pct',   case when a.dtn_cnt > 0 then round((a.dtn60::numeric / a.dtn_cnt::numeric) * 100, 1) else null end,
    'dtn45Pct',   case when a.dtn_cnt > 0 then round((a.dtn45::numeric / a.dtn_cnt::numeric) * 100, 1) else null end,
    'dtnAvg',     case when a.dtn_avg is not null then round(a.dtn_avg::numeric, 1) else null end,
    'labAvg',     case when a.lab_avg is not null then round(a.lab_avg::numeric, 1) else null end,
    'bleedPct',   case when a.rtpa > 0 then round((a.bleed::numeric / a.rtpa::numeric) * 100, 1) else null end,
    'mt',         a.mt,
    'refAvg',     case when a.ref_avg is not null then round(a.ref_avg::numeric, 1) else null end,
    'ht',         a.ht,
    'dm',         a.dm,
    'htdm',       a.htdm,
    'hd',         a.hd,
    'bmi',        a.bmi,
    'smoke',      a.smoke,
    'quit',       a.quit,
    'quitPct',    case when a.smoke > 0 then round((a.quit::numeric / a.smoke::numeric) * 100, 1) else null end,
    'swalPct',    case when a.swal_f > 0 then round((a.swal_done::numeric / a.swal_f::numeric) * 100, 1) else null end,
    'ptPct',      case when a.pt_elig > 0 then round((a.pt_done::numeric / a.pt_elig::numeric) * 100, 1) else null end,
    'eduPct',     case when a.edu_f > 0 then round((a.edu::numeric / a.edu_f::numeric) * 100, 1) else null end,
    'pneu',       case when a.pneu > 0 or a.n = 0 or a.pneu_f > 0 then a.pneu end,
    'cauti',      case when a.cauti > 0 or a.n = 0 or a.cauti_f > 0 then a.cauti end,
    'pi2',        case when a.pi2 > 0 or a.n = 0 or a.pi2_f > 0 then a.pi2 end,
    'fall',       case when a.fall > 0 or a.n = 0 or a.fall_f > 0 then a.fall end,
    'deadIschPct',case when a.isch > 0 then round((a.dead_isch::numeric / a.isch::numeric) * 100, 1) else null end,
    'palli',      a.palli,
    'readm',      a.readm,
    'biPct',      case when a.bi_pair > 0 then round((a.bi_ok::numeric / a.bi_pair::numeric) * 100, 1) else null end,
    'nihPct',     case when a.nih_pair > 0 then round((a.nih_ok::numeric / a.nih_pair::numeric) * 100, 1) else null end,
    'mrsPct',     case when a.mrs_pair > 0 then round((a.mrs_ok::numeric / a.mrs_pair::numeric) * 100, 1) else null end,
    'imc',        a.imc,
    'miss',       a.st_miss,
    'cocSent',    a.coc_sent,
    'cocPct',     case when a.coc_f > 0 then round((least(a.coc_sent, a.coc_f)::numeric / a.coc_f::numeric) * 100, 1) else null end,
    'cocRepPct',  case when a.coc_sent > 0 then round((a.coc_rep::numeric / a.coc_sent::numeric) * 100, 1) else null end
  ) into v_stroke
  from st_agg a cross join st_act sa;

  -- 3) ตัวชี้วัด STEMI / ACS (17 ข้อ · ตรงกับ kpiStemiCalcRange(R) ทุกฟิลด์ · ไม่มี cases/PII)
  with sm_act as (
    select count(*)::int as cur_active
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stemi'
      and discharge_date is null
  ),
  sm as (
    select
      coalesce(hapi -> 'stemi', '{}'::jsonb) as m,
      coalesce(hapi -> 'dc' ->> 'reason', '') as dc_reason
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stemi'
      and admit_date between v_lo and v_hi
  ),
  sm_agg as (
    select
      count(*)::int as n,
      count(*) filter (where m ->> 'grp' = 'STEMI')::int as stemi,
      count(*) filter (where m ->> 'grp' = 'NSTEMI')::int as nstemi,
      count(*) filter (where m ->> 'grp' = 'Unstable angina')::int as ua,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'gold' = 'Y')::int as gold,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'ekg10' = 'Y')::int as ekg10,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'dx20' = 'Y')::int as dx20,
      count(*) filter (where m ->> 'grp' = 'STEMI' and (m ->> 'dead' = 'Y' or dc_reason ~* '(เสียชีวิต|Dead)'))::int as dead,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'sk' = 'Y')::int as sk,
      avg(case when m ->> 'grp' = 'STEMI' and m ->> 'sk' = 'Y' and coalesce(m ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtn')::numeric > 0 then (m ->> 'dtn')::numeric end) as dtn_avg,
      count(*) filter (where m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' <> 'ไม่ได้ทำ')::int as pci,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.ชลบุรี')::int as pci_cb,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.พญาไท')::int as pci_pt,
      count(*) filter (where m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' not in ('ไม่ได้ทำ', 'รพ.ชลบุรี', 'รพ.พญาไท'))::int as pci_oth,
      avg(case when m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' <> 'ไม่ได้ทำ' and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_avg,
      avg(case when m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.ชลบุรี' and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_cb,
      avg(case when m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.พญาไท' and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_pt,
      avg(case when m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' not in ('ไม่ได้ทำ', 'รพ.ชลบุรี', 'รพ.พญาไท') and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_oth,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'reg' = 'Y')::int as reg_stemi,
      count(*) filter (where m ->> 'grp' = 'Unstable angina' and m ->> 'reg' = 'Y')::int as reg_ua,
      count(*) filter (where m ->> 'grp' = 'NSTEMI' and m ->> 'reg' = 'Y')::int as reg_nstemi,
      count(*) filter (where m ->> 'grp' in ('STEMI', 'NSTEMI') and m ->> 'coc' = 'Y')::int as coc_sn,
      count(*) filter (where m ->> 'grp' in ('STEMI', 'NSTEMI') and m ->> 'vis' = 'Y')::int as vis_sn,
      count(*) filter (where m ->> 'grp' = 'Unstable angina' and m ->> 'coc' = 'Y')::int as coc_ua,
      count(*) filter (where m ->> 'grp' = 'Unstable angina' and m ->> 'vis' = 'Y')::int as vis_ua
    from sm
  )
  select jsonb_build_object(
    'n',         a.n,
    'active',    sa.cur_active,
    'stemi',     a.stemi,
    'nstemi',    a.nstemi,
    'ua',        a.ua,
    'gold',      a.gold,
    'ekg10',     a.ekg10,
    'dx20',      a.dx20,
    'dead',      a.dead,
    'deadPct',   case when a.stemi > 0 then round((a.dead::numeric / a.stemi::numeric) * 100, 1) else null end,
    'sk',        a.sk,
    'dtnAvg',    case when a.dtn_avg is not null then round(a.dtn_avg::numeric, 1) else null end,
    'pci',       a.pci,
    'pciCb',     a.pci_cb,
    'pciPt',     a.pci_pt,
    'pciOth',    a.pci_oth,
    'dtbAvg',    case when a.dtb_avg is not null then round(a.dtb_avg::numeric, 1) else null end,
    'dtbCb',     case when a.dtb_cb  is not null then round(a.dtb_cb::numeric, 1) else null end,
    'dtbPt',     case when a.dtb_pt  is not null then round(a.dtb_pt::numeric, 1) else null end,
    'dtbOth',    case when a.dtb_oth is not null then round(a.dtb_oth::numeric, 1) else null end,
    'regStemi',  a.reg_stemi,
    'regUa',     a.reg_ua,
    'regNstemi', a.reg_nstemi,
    'cocSn',     a.coc_sn,
    'visSn',     a.vis_sn,
    'cocUa',     a.coc_ua,
    'visUa',     a.vis_ua
  ) into v_stemi
  from sm_agg a cross join sm_act sa;

  -- 4) ยอดกลุ่มภาวะทั้งหมดในช่วงเวลา (ตรงกับ kpiGvCnt(R) และ dzn ใน kpiDashAllHTML)
  with dz_exp as (
    select d_id, count(*)::int as cnt
    from public.pi_records r
    cross join lateral jsonb_array_elements_text(
      case when jsonb_typeof(coalesce(r.diseases, '[]'::jsonb)) = 'array' then r.diseases else '[]'::jsonb end
    ) as d_id
    where r.org_owner_id = v_org
      and r.admit_date <= v_hi
      and (r.discharge_date is null or r.discharge_date >= v_lo)
    group by d_id
  )
  select coalesce(jsonb_object_agg(d_id, cnt), '{}'::jsonb) into v_by_dz from dz_exp;

  select jsonb_build_object(
    'pi',        count(*)::int,
    'stroke',    count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_stroke')::int,
    'stemi',     count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_stemi')::int,
    'pc',        count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_pc')::int,
    'sepsis',    count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_sepsis')::int,
    'dm',        count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_dm')::int,
    'phlebitis', count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_phlebitis')::int,
    'dzActive',  count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and jsonb_array_length(coalesce(diseases, '[]'::jsonb)) > 0)::int,
    'byDz',      v_by_dz
  ) into v_counts
  from public.pi_records
  where org_owner_id = v_org
    and admit_date <= v_hi
    and (discharge_date is null or discharge_date >= v_lo);

  return jsonb_build_object(
    'from',   v_lo,
    'to',     v_hi,
    'bento',  v_bento,
    'pi',     v_pi,
    'hapi',   v_hapi,
    'hapiAt', v_hapi_at,
    'stroke', v_stroke,
    'stemi',  v_stemi,
    'counts', v_counts,
    'daily',  v_daily
  );
end
$function$;

commit;
notify pgrst, 'reload schema';
