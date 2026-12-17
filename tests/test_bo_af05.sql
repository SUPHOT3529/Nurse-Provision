-- tests/test_bo_af05.sql (AF-05 · Reviewer fixture)
-- รันบน DB test_bo หลัง supabase_stub_db -> bo_stub -> backoffice_a09_n2 -> bo_stub_af05 -> Reference/bo_af05_before_live -> backoffice_af05 (2 รอบ)
-- ผ่าน = "ALL BO-AF05 CASES PASSED" · ล้ม = "AF05_FAIL T<n> ..."
begin;
do $t$
declare r boolean; e text; i int; n int; f text; d text; hid uuid; dep uuid[] := '{}'; pid uuid; slip text := 'data:image/png;base64,iVBORw0KGgo=';
  tok uuid := gen_random_uuid(); ok_id uuid;
begin
  -- T0 ทั้ง 2 ฟังก์ชันเรียก bo_rl_check() · anon/authenticated ยังเรียกได้ · PUBLIC เรียกไม่ได้ · SECURITY DEFINER + search_path=public
  foreach f in array array['app_signup_line(text,text,text)','app_submit_payment(text,text,uuid,text,text,text)'] loop
    select pg_get_functiondef(('public.'||f)::regprocedure) into d;
    if position('bo_rl_check()' in d) = 0 then raise exception 'AF05_FAIL T0: % does not call bo_rl_check()', f; end if;
    if not has_function_privilege('anon', 'public.'||f, 'EXECUTE') or not has_function_privilege('authenticated', 'public.'||f, 'EXECUTE') then
      raise exception 'AF05_FAIL T0: anon/authenticated lost EXECUTE on %', f; end if;
    if exists (select 1 from pg_proc where oid = ('public.'||f)::regprocedure and (not prosecdef or not ('search_path=public' = any(proconfig)) or proacl::text ~ '[{,]=X')) then
      raise exception 'AF05_FAIL T0: % not SECURITY DEFINER / no search_path / PUBLIC execute', f; end if;
  end loop;

  -- ข้อมูลทดสอบ
  insert into public.hospitals(name) values ('รพ.ทดสอบ AF05') returning id into hid;
  for i in 1..4 loop
    insert into public.departments(hospital_id, name, code) values (hid, 'แผนก '||i, 'AF05DEP'||i) returning id into ok_id; dep := dep || ok_id;
  end loop;
  insert into public.plans(name, billing_interval, price) values ('รายเดือน', 'month', 300) returning id into pid;
  insert into public.line_customers(user_id, token) values ('U-af05', tok);
  insert into public.registrations(email, hospital_name, department_name, contact_name, ref_no) values ('a@x.test', 'h', 'd', 'c', 'REFAF05');
  delete from public.resolve_attempts; delete from public.payments; delete from public.line_oa_calls;

  set local role anon;
  -- T1 app_signup_line: IP A ล้ม 20 ครั้ง (token ผิด/ref ผิด) -> ครั้งที่ 21 rate_limited · XFF เปลี่ยนไม่ช่วย
  for i in 1..20 loop
    perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.11","x-forwarded-for":"203.0.113.'||i||'"}', true);
    r := public.app_signup_line('NOREF'||i, 'z@x.test', case when i % 2 = 0 then 'not-a-uuid' else gen_random_uuid()::text end);
    if r then raise exception 'AF05_FAIL T1: bad attempt % returned true', i; end if;
  end loop;
  e := null; begin perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.11"}', true); r := public.app_signup_line('X', 'x@x.test', 'x'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'AF05_FAIL T1: IP A not limited after 20 failed app_signup_line (got %)', coalesce(e,'ok'); end if;
  -- T1c นับร่วมกับฟังก์ชันของ A-09 (IP A ถูกล็อกใน app_login_lookup ด้วย)
  e := null; begin perform public.app_login_lookup('x'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'AF05_FAIL T1c: IP A not limited in app_login_lookup (got %)', coalesce(e,'ok'); end if;
  -- T2 IP B ไม่โดนลาก และกรณีถูกต้องยังสำเร็จ (ผูก LINE + เรียก line_oa_call 1 ครั้ง)
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.12"}', true);
  r := public.app_signup_line('refaf05', 'A@X.test', tok::text);
  if r is not true then raise exception 'AF05_FAIL T2: valid app_signup_line from IP B returned %', r; end if;
  reset role;
  select count(*) into n from public.line_oa_calls; if n <> 1 then raise exception 'AF05_FAIL T2: line_oa_call count %', n; end if;
  if (select line_user_id from public.registrations where ref_no = 'REFAF05') is distinct from 'U-af05' then raise exception 'AF05_FAIL T2: line_user_id not bound'; end if;
  set local role anon;

  -- T3 app_submit_payment: IP C ส่งสำเร็จ 5 ครั้ง (กระจาย 2 แผนก) -> ครั้งที่ 6 rate_limited
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.13"}', true);
  for i in 1..5 loop
    perform public.app_submit_payment(null, 'AF05DEP'||(case when i <= 3 then 1 else 2 end), pid, slip, 'R'||i, 'payer');
  end loop;
  e := null; begin perform public.app_submit_payment(null, 'AF05DEP3', pid, slip, 'R6', 'payer'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'AF05_FAIL T3: IP C not limited after 5 payments/hour (got %)', coalesce(e,'ok'); end if;
  -- T4 IP D ยังส่งได้ (ตัวนับแยกตาม IP · ไม่ใช่ตัวนับรวม)
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.14"}', true);
  e := null; begin perform public.app_submit_payment(null, 'AF05DEP3', pid, slip, 'R7', 'payer'); exception when others then e := sqlerrm; end;
  if e is not null then raise exception 'AF05_FAIL T4: IP D blocked by IP C (%)', e; end if;
  -- T5 IP ที่ถูกล็อกจากความล้มเหลว 20 ครั้ง (IP A) ส่งสลิปไม่ได้
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.11"}', true);
  e := null; begin perform public.app_submit_payment(null, 'AF05DEP4', pid, slip, 'R8', 'payer'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'AF05_FAIL T5: IP A (20 failures) could still submit payment (got %)', coalesce(e,'ok'); end if;
  -- T6 กติกาเดิมยังอยู่: แผนกเดียวรอตรวจเกิน 3 -> too_many_pending · สลิปผิดรูปแบบ -> bad_slip
  perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.15"}', true);
  e := null; begin perform public.app_submit_payment(null, 'AF05DEP1', pid, slip, 'R9', 'payer'); exception when others then e := sqlerrm; end;
  if e is distinct from 'too_many_pending' then raise exception 'AF05_FAIL T6: too_many_pending rule lost (got %)', coalesce(e,'ok'); end if;
  e := null; begin perform public.app_submit_payment(null, 'AF05DEP4', pid, 'not-an-image', 'R10', 'payer'); exception when others then e := sqlerrm; end;
  if e is distinct from 'bad_slip' then raise exception 'AF05_FAIL T6: bad_slip rule lost (got %)', coalesce(e,'ok'); end if;
  reset role;
  select count(*) into n from public.payments where source = 'app'; if n <> 6 then raise exception 'AF05_FAIL T6: expected 6 payments, got %', n; end if;
  raise notice 'ALL BO-AF05 CASES PASSED';
end $t$;
rollback;
