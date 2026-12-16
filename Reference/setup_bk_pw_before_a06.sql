CREATE OR REPLACE FUNCTION public.bk_pw_get()
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := coalesce(public.my_org_owner_id(), auth.uid()); v text;
begin
  if auth.uid() is null or not public.is_org_manager(v_org) then raise exception 'not_allowed'; end if;
  select bk_pw into v from public.org_secrets where org_owner_id = v_org;
  return v;
end $function$
;
CREATE OR REPLACE FUNCTION public.bk_pw_set(p_pw text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid := coalesce(public.my_org_owner_id(), auth.uid());
begin
  if auth.uid() is null or not public.is_org_admin(v_org) then raise exception 'not_allowed'; end if;
  if p_pw is null or length(p_pw) < 8 or length(p_pw) > 128 then raise exception 'bad_pw'; end if;
  insert into public.org_secrets (org_owner_id, bk_pw, set_at) values (v_org, p_pw, now())
    on conflict (org_owner_id) do update set bk_pw = excluded.bk_pw, set_at = now();
  return json_build_object('ok', true);
end $function$
;
revoke all on function public.bk_pw_set(p_pw text) from public, anon, authenticated;
grant execute on function public.bk_pw_set(p_pw text) to authenticated;
grant execute on function public.bk_pw_set(p_pw text) to service_role;
revoke all on function public.bk_pw_get() from public, anon, authenticated;
grant execute on function public.bk_pw_get() to authenticated;
grant execute on function public.bk_pw_get() to service_role;
