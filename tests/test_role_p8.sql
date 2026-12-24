-- tests/test_role_p8.sql · Reviewer fixture (.938) · part1_role_p8_2569-12.sql · BEGIN … ROLLBACK
-- R1 admin, head and nurse accounts still work   R2 a deputy account cannot be created or made by an update   R3 the admin's account form (acc_update_login) cannot give the role, the account stays as it was
-- Pass = "ALL ROLE-P8 SQL CASES PASSED"
begin;
do $t$
declare o uuid := '91111111-1111-1111-1111-111111111111'; h uuid := 'b1000000-0000-0000-0000-000000000001'; n uuid := 'b1000000-0000-0000-0000-000000000002'; d uuid := 'b1000000-0000-0000-0000-000000000003'; g text;
begin
  insert into auth.users (id, email) select y, y::text || '@example.local' from unnest(array[o,h,n,d]) y;
  insert into public.app_users (id, org_owner_id, username, role, nurse_id, display_name, active) values (o, o, 'r8_a', 'admin', null, 'A', true), (h, o, 'r8_h', 'head', 'R8_H', 'H', true), (n, o, 'r8_n', 'nurse', 'R8_N', 'N', true);
  begin insert into public.app_users (id, org_owner_id, username, role, display_name, active) values (d, o, 'r8_d', 'deputy', 'D', true); raise exception 'R2 created'; exception when check_violation then if sqlerrm not like '%app_users_role_check%' then raise; end if; end;
  begin update public.app_users set role = 'deputy' where id = n; raise exception 'R2 updated'; exception when check_violation then null; end;
  perform set_config('role', 'authenticated', true); perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  begin perform public.acc_update_login(n, 'r8_n', 'deputy'); g := 'accepted'; exception when others then g := sqlstate; end;
  perform set_config('role', 'postgres', true); perform set_config('request.jwt.claims', '{}', true);
  if g = 'accepted' or (select role from public.app_users where id = n) <> 'nurse' then raise exception 'R3 % %', g, (select role from public.app_users where id = n); end if;
  raise notice 'R1 R2 R3 ok (%)', g; raise notice 'ALL ROLE-P8 SQL CASES PASSED';
end $t$;
rollback;
