-- ย้อนกลับ part1_kpi_p9_2569-12.sql ให้เหมือนหลังรัน p8 · รันซ้ำได้ · ไม่แตะข้อมูล
-- ⚠️ หลังย้อนแล้ว ปุ่ม "ล้าง DATA" จะเชื่อแค่ป้าย archived เหมือนเดิม
begin;
do $do$
declare v_d text; v_o text;
begin
  select pg_get_functiondef('public.kpi_sp_purge_old_data(integer)'::regprocedure) into v_d; v_o := v_d;
  v_d := replace(v_d, $x$
  lock table public.pi_records, public.pi_daily, public.kpi_case_fix_requests in share row exclusive mode;
  if (v_sp #>> '{archive,sig}') is distinct from (public.kpi_sp_archive_sig_core(v_org, p_fy_be) ->> 'sig') then
    raise exception 'archive_outdated';
  end if;$x$, '');
  if v_d like '%archive_outdated%' then raise exception 'kpi_sp_purge_old_data ไม่ตรงฉบับ p9'; end if;
  if v_d <> v_o then execute v_d; end if;
  select pg_get_functiondef('public.pi_ward_summary(date,date)'::regprocedure) into v_d; v_o := v_d;
  v_d := replace(v_d, $x$
      count(*) filter (where s ->> 'coc' = 'ส่งต่อเยี่ยมบ้าน (COC)' and discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead|Refer|ส่งรักษาต่อ|หนีกลับ)'))::int as coc_ok,$x$, '');
  v_d := replace(v_d, 'round((a.coc_ok::numeric / a.coc_f::numeric)', 'round((least(a.coc_sent, a.coc_f)::numeric / a.coc_f::numeric)');
  if v_d like '%coc_ok%' then raise exception 'pi_ward_summary ไม่ตรงฉบับ p9'; end if;
  if v_d <> v_o then execute v_d; end if;
end
$do$;
drop function if exists public.kpi_sp_archive_sig(integer);
drop function if exists public.kpi_sp_archive_sig_core(text, integer);
commit;
notify pgrst, 'reload schema';
