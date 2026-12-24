-- part1_kpi_p9_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_role_p8_2569-12.sql · รันซ้ำได้ (idempotent) · ไม่ลบและไม่แก้ข้อมูล
-- 1) kpi_sp_archive_sig: ยอดและลายนิ้วมือของข้อมูลที่ปุ่ม "ล้าง DATA" จะลบในปีงบนั้น (ใช้ตอนแบ็กอัป .940)
-- 2) kpi_sp_purge_old_data: ล้างได้เฉพาะปีที่ลายนิ้วมือยังตรงกับตอนแบ็กอัป (เดิมเชื่อแค่ป้าย archived)
-- 3) pi_ward_summary: ร้อยละส่งต่อ COC ของ Stroke นับตัวตั้งจากกลุ่มเดียวกับตัวหาร (ตรงกับ kpiStrokeCalcRange ใน .940)
-- ย้อนกลับ: Reference/rollback_part1_kpi_p9.sql
begin;

create or replace function public.kpi_sp_archive_sig_core(p_org text, p_fy_be integer)
returns jsonb language sql stable security definer
set search_path = public set timezone = 'UTC' set datestyle = 'ISO, YMD' as $fn$
  with r as (select x.id, md5(x::text) as h from public.pi_records x
              where x.org_owner_id = p_org and x.discharge_date between make_date(p_fy_be - 544, 10, 1) and make_date(p_fy_be - 543, 9, 30)),
       d as (select x.id::text as id, md5(x::text) as h from public.pi_daily x where x.record_id in (select id from r)),
       f as (select x.id::text as id, md5(x::text) as h from public.kpi_case_fix_requests x where x.org_owner_id = p_org and x.case_id in (select id::text from r))
  select jsonb_build_object('fy_be', p_fy_be,
    'cases', (select count(*) from r), 'days', (select count(*) from d), 'fixes', (select count(*) from f),
    'sig', md5(concat_ws('#', (select string_agg(h, ',' order by id) from r), '|', (select string_agg(h, ',' order by id collate "C") from d), '|', (select string_agg(h, ',' order by id collate "C") from f))));
$fn$;
revoke all on function public.kpi_sp_archive_sig_core(text, integer) from public, anon, authenticated;

create or replace function public.kpi_sp_archive_sig(p_fy_be integer)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare v_org text; v_role text;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m limit 1;
  if v_org is null or v_role not in ('admin', 'head') then raise exception 'forbidden_admin_head_only'; end if;
  if p_fy_be is null or p_fy_be not between 2560 and 2650 then raise exception 'invalid_fy'; end if;
  return public.kpi_sp_archive_sig_core(v_org, p_fy_be);
end
$fn$;
revoke all on function public.kpi_sp_archive_sig(integer) from public, anon, authenticated;
grant execute on function public.kpi_sp_archive_sig(integer) to authenticated, service_role;

do $do$
declare v_d text; v_r text[]; v_x text[][];
begin
  select pg_get_functiondef('public.kpi_sp_purge_old_data(integer)'::regprocedure) into v_d;
  if v_d not like '%archive_outdated%' then
    v_x := array[[$x$    raise exception 'fy_not_archived';
  end if;$x$, $x$    raise exception 'fy_not_archived';
  end if;
  lock table public.pi_records, public.pi_daily, public.kpi_case_fix_requests in share row exclusive mode;
  if (v_sp #>> '{archive,sig}') is distinct from (public.kpi_sp_archive_sig_core(v_org, p_fy_be) ->> 'sig') then
    raise exception 'archive_outdated';
  end if;$x$]];
    foreach v_r slice 1 in array v_x loop
      if length(v_d) - length(replace(v_d, v_r[1], '')) <> length(v_r[1]) then raise exception 'kpi_sp_purge_old_data ไม่ตรงฉบับที่คาดไว้'; end if;
      v_d := replace(v_d, v_r[1], v_r[2]);
    end loop;
    execute v_d;
  end if;

  select pg_get_functiondef('public.pi_ward_summary(date,date)'::regprocedure) into v_d;
  if v_d not like '%as coc_ok%' then
    v_x := array[
      [$x$not (dc_reason ~* '(เสียชีวิต|Dead|Refer|ส่งรักษาต่อ|หนีกลับ)'))::int as coc_f,$x$, $x$not (dc_reason ~* '(เสียชีวิต|Dead|Refer|ส่งรักษาต่อ|หนีกลับ)'))::int as coc_f,
      count(*) filter (where s ->> 'coc' = 'ส่งต่อเยี่ยมบ้าน (COC)' and discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead|Refer|ส่งรักษาต่อ|หนีกลับ)'))::int as coc_ok,$x$],
      ['round((least(a.coc_sent, a.coc_f)::numeric / a.coc_f::numeric)', 'round((a.coc_ok::numeric / a.coc_f::numeric)']];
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
