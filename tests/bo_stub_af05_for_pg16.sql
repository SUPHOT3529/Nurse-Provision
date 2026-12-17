-- tests/bo_stub_af05_for_pg16.sql (AF-05 · Reviewer fixture)
-- ส่วนเพิ่มของฐานทดสอบหลังบ้าน: line_customers · line_oa_call (ไม่ต่อเน็ต · นับจำนวนครั้งใน line_oa_calls) · app_find_dept (ตรงกับระบบจริง)
-- รันหลัง bo_stub_for_pg16.sql และก่อน Reference/bo_af05_before_live.sql
create table if not exists public.line_customers (user_id text not null primary key, token uuid default gen_random_uuid() not null, display_name text, followed boolean default true not null, created_at timestamp with time zone default now() not null, updated_at timestamp with time zone default now() not null);
create table if not exists public.line_oa_calls (id bigserial primary key, body jsonb, at timestamp with time zone default now());
alter table public.line_customers enable row level security;
revoke all on table public.line_customers, public.line_oa_calls from anon, authenticated;
CREATE OR REPLACE FUNCTION public.line_oa_call(p_body jsonb)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ insert into public.line_oa_calls(body) values (p_body) $function$;
CREATE OR REPLACE FUNCTION public.app_find_dept(p_url text, p_code text)
 RETURNS departments
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departments; n int;
begin
  if coalesce(trim(p_code),'') <> '' then return public.dept_by_code(p_code); end if;
  select count(*) into n from public.departments where lower(rtrim(supabase_url,'/')) = lower(rtrim(trim(coalesce(p_url,'')),'/'));
  if n = 1 then select * into d from public.departments where lower(rtrim(supabase_url,'/')) = lower(rtrim(trim(coalesce(p_url,'')),'/')); end if;
  return d;
end $function$;
revoke all on function public.line_oa_call(jsonb), public.app_find_dept(text,text) from public, anon, authenticated;
