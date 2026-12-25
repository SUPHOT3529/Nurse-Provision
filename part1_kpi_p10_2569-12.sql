-- part1_kpi_p10_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p9_2569-12.sql · รันซ้ำได้ (idempotent) · ไม่ลบและไม่แก้ข้อมูล
-- pi_ward_summary: ร้อยละของ STEMI ไม่นับรายที่ยังเว้นว่าง (ตรงกับ kpiStemiCalcRange ใน .944)
--   เพิ่ม 3 ตัวหารในก้อน stemi: ekgD (ลงผล EKG ≤ 10 นาทีแล้ว) · dxD (ลงผล Door to Dx ≤ 20 นาทีแล้ว) · cocD (STEMI/NSTEMI ที่ลงผลส่งต่อ COC แล้ว)
--   ค่าเดิมทุกตัวไม่เปลี่ยน หน้าเว็บรุ่นเก่าจึงใช้งานได้ตามเดิม
-- ย้อนกลับ: Reference/rollback_part1_kpi_p10.sql
begin;
do $do$
declare v_d text; v_r text[]; v_x text[][];
begin
  select pg_get_functiondef('public.pi_ward_summary(date,date)'::regprocedure) into v_d;
  if v_d not like '%as stemi\_ekg\_d%' then
    v_x := array[
      [$x$count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'dx20' = 'Y')::int as dx20,$x$, $x$count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'dx20' = 'Y')::int as dx20,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'ekg10' in ('Y', 'N'))::int as stemi_ekg_d,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'dx20' in ('Y', 'N'))::int as stemi_dx_d,
      count(*) filter (where m ->> 'grp' in ('STEMI', 'NSTEMI') and m ->> 'coc' in ('Y', 'N'))::int as stemi_coc_d,$x$],
      [$x$'dx20',      a.dx20,$x$, $x$'dx20',      a.dx20,
    'ekgD',      a.stemi_ekg_d, 'dxD', a.stemi_dx_d, 'cocD', a.stemi_coc_d,$x$]];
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
