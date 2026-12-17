-- Reference/bo_af05_before_live.sql (AF-05 · Reviewer fixture)
-- นิยามบนระบบจริงหลังบ้าน (tpzvdkniinxvqdgjewzi) ก่อน AF-05 ดึงเมื่อ 17/12/69 · ใช้เป็นฐานทดสอบและทดสอบกลับ (ต้องล้ม)
CREATE OR REPLACE FUNCTION public.app_signup_line(p_ref text, p_email text, p_lt text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t uuid; u text; rid uuid;
begin
  begin t := nullif(trim(coalesce(p_lt, '')), '')::uuid; exception when others then return false; end;
  if t is null then return false; end if;
  select user_id into u from public.line_customers where token = t and followed;
  if u is null then return false; end if;
  update public.registrations set line_user_id = u
   where ref_no = upper(trim(coalesce(p_ref, ''))) and lower(email) = lower(trim(coalesce(p_email, '')))
     and line_user_id is null and created_at > now() - interval '2 hours'
  returning id into rid;
  if rid is null then return false; end if;
  perform public.line_oa_call(jsonb_build_object('kind', 'reg', 'id', rid));
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.app_submit_payment(p_url text, p_code text, p_plan uuid, p_slip text, p_ref text DEFAULT NULL::text, p_payer text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departments; pl public.plans; n int; new_id uuid;
begin
  d := public.app_find_dept(p_url, p_code);
  if d.id is null then raise exception 'dept_not_found'; end if;
  select * into pl from public.plans where id = p_plan and is_active;
  if pl.id is null then raise exception 'plan_not_found'; end if;
  if p_slip is null or p_slip !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' then raise exception 'bad_slip'; end if;
  if length(p_slip) > 600000 then raise exception 'slip_too_large'; end if;
  select count(*) into n from public.payments where department_id = d.id and status = 'pending';
  if n >= 3 then raise exception 'too_many_pending'; end if;
  select count(*) into n from public.payments where source = 'app' and created_at > now() - interval '1 hour';
  if n >= 30 then raise exception 'rate_limited'; end if;
  insert into public.payments (department_id, department_label, plan_id, plan_label, amount, method, ref_no, slip_data, payer_name, source, status, paid_at)
  values (d.id, (select name from public.hospitals where id = d.hospital_id) || ' · ' || d.name, pl.id, pl.name, pl.price, 'promptpay',
          nullif(left(trim(coalesce(p_ref,'')),60),''), p_slip, nullif(left(trim(coalesce(p_payer,'')),100),''), 'app', 'pending', now())
  returning id into new_id;
  insert into public.audit_log (actor, action, target, target_id, detail)
  values (null, 'app_submit_payment', 'payments', new_id, jsonb_build_object('dept', d.code, 'plan', pl.name, 'amount', pl.price));
  return new_id;
end $function$;

revoke all on function public.app_signup_line(text,text,text), public.app_submit_payment(text,text,uuid,text,text,text) from public;
grant execute on function public.app_signup_line(text,text,text), public.app_submit_payment(text,text,uuid,text,text,text) to anon, authenticated;
