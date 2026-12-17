-- Reference/bo_af05_mutant_shared_key.sql (AF-05 · Reviewer fixture · ทดสอบกลับ)
-- เหมือน backoffice_af05_2569-12.sql แต่ app_submit_payment ใช้ตัวนับร่วมทั้งระบบ (pay|shared) · test_bo_af05.sql ต้องล้มที่ T4
-- Target: Back-office Supabase (tpzvdkniinxvqdgjewzi) ONLY · ต้องรันหลัง backoffice_a09_n2_2569-12.sql · รันซ้ำได้
-- app_signup_line : เช็ก bo_rl_check() ก่อน · ทุกกรณีที่ไม่สำเร็จบันทึก resolve_attempts(ok=false, k=IP) จึงนับร่วมกับ 5 ฟังก์ชันของ A-09 (20 ครั้ง/10 นาที/IP)
-- app_submit_payment : เช็ก bo_rl_check() ก่อน · ส่งสำเร็จได้ไม่เกิน 5 ครั้ง/ชั่วโมง/IP (บันทึก k = 'pay|'||IP, ok=true) · คงเพดานรวม 30 ครั้ง/ชั่วโมงไว้
begin;

CREATE OR REPLACE FUNCTION public.app_signup_line(p_ref text, p_email text, p_lt text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t uuid; u text; rid uuid;
begin
  perform public.bo_rl_check();
  begin t := nullif(trim(coalesce(p_lt, '')), '')::uuid; exception when others then t := null; end;
  if t is not null then
    select user_id into u from public.line_customers where token = t and followed;
  end if;
  if u is not null then
    update public.registrations set line_user_id = u
     where ref_no = upper(trim(coalesce(p_ref, ''))) and lower(email) = lower(trim(coalesce(p_email, '')))
       and line_user_id is null and created_at > now() - interval '2 hours'
    returning id into rid;
  end if;
  if rid is null then
    insert into public.resolve_attempts(ok, k) values (false, public.bo_rl_key());
    return false;
  end if;
  insert into public.resolve_attempts(ok, k) values (true, public.bo_rl_key());
  perform public.line_oa_call(jsonb_build_object('kind', 'reg', 'id', rid));
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.app_submit_payment(p_url text, p_code text, p_plan uuid, p_slip text, p_ref text DEFAULT NULL::text, p_payer text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departments; pl public.plans; n int; new_id uuid; v_k text := 'pay|shared';
begin
  perform public.bo_rl_check();
  d := public.app_find_dept(p_url, p_code);
  if d.id is null then raise exception 'dept_not_found'; end if;
  select * into pl from public.plans where id = p_plan and is_active;
  if pl.id is null then raise exception 'plan_not_found'; end if;
  if p_slip is null or p_slip !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' then raise exception 'bad_slip'; end if;
  if length(p_slip) > 600000 then raise exception 'slip_too_large'; end if;
  select count(*) into n from public.payments where department_id = d.id and status = 'pending';
  if n >= 3 then raise exception 'too_many_pending'; end if;
  select count(*) into n from public.resolve_attempts where k = v_k and at > now() - interval '1 hour';
  if n >= 5 then raise exception 'rate_limited'; end if;
  select count(*) into n from public.payments where source = 'app' and created_at > now() - interval '1 hour';
  if n >= 30 then raise exception 'rate_limited'; end if;
  insert into public.payments (department_id, department_label, plan_id, plan_label, amount, method, ref_no, slip_data, payer_name, source, status, paid_at)
  values (d.id, (select name from public.hospitals where id = d.hospital_id) || ' · ' || d.name, pl.id, pl.name, pl.price, 'promptpay',
          nullif(left(trim(coalesce(p_ref,'')),60),''), p_slip, nullif(left(trim(coalesce(p_payer,'')),100),''), 'app', 'pending', now())
  returning id into new_id;
  insert into public.resolve_attempts(ok, k) values (true, v_k);
  insert into public.audit_log (actor, action, target, target_id, detail)
  values (null, 'app_submit_payment', 'payments', new_id, jsonb_build_object('dept', d.code, 'plan', pl.name, 'amount', pl.price));
  return new_id;
end $function$;

-- สิทธิ์เดิมคงอยู่ (CREATE OR REPLACE ไม่เปลี่ยนสิทธิ์) · ยืนยันซ้ำให้ชัด
revoke all on function public.app_signup_line(text,text,text), public.app_submit_payment(text,text,uuid,text,text,text) from public;
grant execute on function public.app_signup_line(text,text,text), public.app_submit_payment(text,text,uuid,text,text,text) to anon, authenticated;

commit;
