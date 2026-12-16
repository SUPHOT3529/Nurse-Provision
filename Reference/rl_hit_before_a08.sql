create or replace function public.rl_hit(p_fn text, p_max integer, p_secs integer)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_who text;
  v_n int;
begin
  v_who := coalesce(
    auth.uid()::text,
    nullif(btrim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1)), ''),
    'anon-noip'
  );
  if random() < 0.02 then
    delete from public.rl_hits where at < now() - interval '1 day';
  end if;
  select count(*) into v_n
    from public.rl_hits
   where k = p_fn || '|' || v_who
     and at > now() - make_interval(secs => p_secs);
  if v_n >= p_max then
    raise exception 'rate_limited';
  end if;
  insert into public.rl_hits (k) values (p_fn || '|' || v_who);
end
$function$;

revoke all on function public.rl_hit(p_fn text, p_max integer, p_secs integer) from public, anon, authenticated;
grant execute on function public.rl_hit(p_fn text, p_max integer, p_secs integer) to service_role;
