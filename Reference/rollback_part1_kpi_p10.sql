-- ย้อนกลับ part1_kpi_p10_2569-12.sql ให้เหมือนหลังรัน p9 · รันซ้ำได้ · ไม่แตะข้อมูล
-- หลังย้อนแล้ว ร้อยละ STEMI ของผู้ใช้ที่เห็นเฉพาะยอด จะกลับไปหารด้วยจำนวนผู้ป่วยทั้งหมดเหมือนเดิม
begin;
do $do$
declare v_d text; v_o text;
begin
  select pg_get_functiondef('public.pi_ward_summary(date,date)'::regprocedure) into v_d; v_o := v_d;
  v_d := replace(v_d, $x$
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'ekg10' in ('Y', 'N'))::int as stemi_ekg_d,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'dx20' in ('Y', 'N'))::int as stemi_dx_d,
      count(*) filter (where m ->> 'grp' in ('STEMI', 'NSTEMI') and m ->> 'coc' in ('Y', 'N'))::int as stemi_coc_d,$x$, '');
  v_d := replace(v_d, $x$
    'ekgD',      a.stemi_ekg_d, 'dxD', a.stemi_dx_d, 'cocD', a.stemi_coc_d,$x$, '');
  if v_d ~ 'stemi_(ekg|dx|coc)_d' then raise exception 'pi_ward_summary ไม่ตรงฉบับ p10'; end if;
  if v_d <> v_o then execute v_d; end if;
end
$do$;
commit;
notify pgrst, 'reload schema';
