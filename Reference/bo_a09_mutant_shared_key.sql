-- WO-3 negative mutant (Reviewer): bo_rl_key() returns one shared key -> every IP shares one counter
-- test_bo_a09.sql MUST fail with "BO09_FAIL T2"
create or replace function public.bo_rl_key()
 returns text language sql stable security definer set search_path to 'public'
as $function$ select 'shared'::text $function$;
revoke all on function public.bo_rl_key() from public, anon, authenticated;
