-- WO-3 Reviewer fixture · A-09 (rate-limit ราย IP ของ 5 ฟังก์ชัน anon หลังบ้าน) + N-2 (service_role insert audit_log)
-- รันบน DB test_bo หลัง supabase_stub_db_for_pg16.sql -> bo_stub_for_pg16.sql -> migration ของ Gemini (2 รอบ)
-- ผ่าน = "ALL BO-09 CASES PASSED" · ล้ม = "BO09_FAIL T<n> ..."
begin;
do $t$
declare r jsonb; e text; i int; n int; f text; d text;
begin
  -- T0 โครงสร้าง: คอลัมน์ k + helper 2 ตัว (SECURITY DEFINER, search_path=public) + anon/authenticated เรียก helper ไม่ได้
  if not exists (select 1 from information_schema.columns where table_schema='public' and table_name='resolve_attempts' and column_name='k') then
    raise exception 'BO09_FAIL T0: resolve_attempts.k missing'; end if;
  foreach f in array array['bo_rl_key','bo_rl_check'] loop
    if not exists (select 1 from pg_proc p join pg_namespace s on s.oid=p.pronamespace
                   where s.nspname='public' and p.proname=f and p.prosecdef and 'search_path=public' = any(p.proconfig)) then
      raise exception 'BO09_FAIL T0: %() missing / not SECURITY DEFINER / no search_path=public', f; end if;
    if has_function_privilege('anon', 'public.'||f||'()', 'EXECUTE') or has_function_privilege('authenticated', 'public.'||f||'()', 'EXECUTE') then
      raise exception 'BO09_FAIL T0: %() executable by anon/authenticated', f; end if;
  end loop;
  -- T0b ทั้ง 5 ฟังก์ชันใช้ bo_rl_check และไม่มีเพดานรวมแบบเก่า (n >= 60) · anon ยังเรียกได้
  foreach f in array array['app_bind(text,text,text)','app_join(text)','app_login_lookup(text)','app_reg_pay(text,text,text,text,text)','app_signup_status(text,text)'] loop
    select pg_get_functiondef(('public.'||f)::regprocedure) into d;
    if position('bo_rl_check()' in d) = 0 then raise exception 'BO09_FAIL T0b: % does not call bo_rl_check()', f; end if;
    if d ~ 'n >= 60' then raise exception 'BO09_FAIL T0b: % still has global n >= 60 counter', f; end if;
    if not has_function_privilege('anon', 'public.'||f, 'EXECUTE') then raise exception 'BO09_FAIL T0b: anon lost EXECUTE on %', f; end if;
  end loop;

  delete from public.resolve_attempts;
  set local role anon;
  -- T1 IP A (cf-connecting-ip) ล้ม 20 ครั้ง -> ครั้งที่ 21 rate_limited (XFF เปลี่ยนทุกครั้งต้องไม่ช่วยหลบ)
  for i in 1..20 loop
    perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.1","x-forwarded-for":"203.0.113.'||i||'"}', true);
    r := public.app_login_lookup('nouser_'||i);
  end loop;
  e := null; begin perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.1"}', true); r := public.app_login_lookup('x'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'BO09_FAIL T1: IP A not limited after 20 failures (got %)', coalesce(e,'ok'); end if;
  -- T1c IP A ถูกล็อกในฟังก์ชันอื่นด้วย (นับร่วมทั้ง 5 ฟังก์ชัน)
  e := null; begin r := public.app_signup_status('NOREF', 'no@x.test'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'BO09_FAIL T1c: IP A not limited in app_signup_status (got %)', coalesce(e,'ok'); end if;
  -- T2 IP B ไม่โดนลากไปด้วย
  e := null; begin perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.2"}', true); r := public.app_login_lookup('y'); exception when others then e := sqlerrm; end;
  if e is not null then raise exception 'BO09_FAIL T2: IP B blocked by IP A (%)', e; end if;
  -- T3 ไม่มี cf-connecting-ip -> ใช้ค่าแรกของ x-forwarded-for
  for i in 1..20 loop
    perform set_config('request.headers', '{"x-forwarded-for":"192.0.2.7, 10.0.0.'||i||'"}', true);
    r := public.app_join('zzzzzzzzzzzzzzzz'||i);
  end loop;
  e := null; begin perform set_config('request.headers', '{"x-forwarded-for":"192.0.2.7, 10.9.9.9"}', true); r := public.app_join('zzzzzzzzzzzzzzzzq'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'BO09_FAIL T3: XFF first hop not used as key (got %)', coalesce(e,'ok'); end if;
  -- T4 ไม่มี header เลย -> คีย์ 'anon-noip' (ล็อกกลุ่มเดียวกัน)
  perform set_config('request.headers', '', true);
  for i in 1..20 loop r := public.app_login_lookup('noip_'||i); end loop;
  e := null; begin r := public.app_login_lookup('noip_x'); exception when others then e := sqlerrm; end;
  if e is distinct from 'rate_limited' then raise exception 'BO09_FAIL T4: no-header key not limited (got %)', coalesce(e,'ok'); end if;
  reset role;
  select count(*) into n from public.resolve_attempts where k = 'anon-noip';
  if n <> 20 then raise exception 'BO09_FAIL T4b: expected 20 rows with k=anon-noip, got %', n; end if;
  select count(*) into n from public.resolve_attempts where k = '192.0.2.7';
  if n <> 20 then raise exception 'BO09_FAIL T3b: expected 20 rows with k=192.0.2.7, got %', n; end if;

  -- T5 เพดานรวมทั้งระบบ 600 ครั้ง/10 นาที (กันสุ่มจากหลาย IP)
  delete from public.resolve_attempts;
  insert into public.resolve_attempts(ok, k) select false, 'bulk-'||g from generate_series(1,600) g;
  set local role anon;
  e := null; begin perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.99"}', true); r := public.app_login_lookup('fresh'); exception when others then e := sqlerrm; end;
  reset role;
  if e is distinct from 'rate_limited' then raise exception 'BO09_FAIL T5: global ceiling 600 not enforced (got %)', coalesce(e,'ok'); end if;
  -- T5b 599 ยังผ่าน
  delete from public.resolve_attempts where id = (select min(id) from public.resolve_attempts);
  set local role anon;
  e := null; begin r := public.app_login_lookup('fresh2'); exception when others then e := sqlerrm; end;
  reset role;
  if e is not null then raise exception 'BO09_FAIL T5b: 599 global failures already blocks (%)', e; end if;
  -- T6 ความล้มเหลวเก่ากว่า 10 นาทีไม่นับ
  delete from public.resolve_attempts;
  insert into public.resolve_attempts(ok, k, at) select false, '198.51.100.5', now() - interval '11 minutes' from generate_series(1,25);
  set local role anon;
  e := null; begin perform set_config('request.headers', '{"cf-connecting-ip":"198.51.100.5"}', true); r := public.app_login_lookup('old'); exception when others then e := sqlerrm; end;
  reset role;
  if e is not null then raise exception 'BO09_FAIL T6: failures older than 10 min still counted (%)', e; end if;
  raise notice 'PASS T0-T6 (A-09)';

  -- T7 N-2: service_role insert audit_log ได้เฉพาะ 5 คอลัมน์ · ไม่ได้สิทธิ์ทั้งตาราง · ไม่ได้ select/update/delete
  foreach f in array array['actor','action','target','target_id','detail'] loop
    if not has_column_privilege('service_role', 'public.audit_log', f, 'INSERT') then raise exception 'BO09_FAIL T7: service_role lacks INSERT(%)', f; end if;
  end loop;
  if has_column_privilege('service_role', 'public.audit_log', 'id', 'INSERT') or has_column_privilege('service_role', 'public.audit_log', 'created_at', 'INSERT') then
    raise exception 'BO09_FAIL T7: service_role may insert id/created_at'; end if;
  if has_table_privilege('service_role', 'public.audit_log', 'UPDATE') or has_table_privilege('service_role', 'public.audit_log', 'DELETE')
     or has_table_privilege('service_role', 'public.audit_log', 'SELECT') then
    raise exception 'BO09_FAIL T7: service_role got extra table rights on audit_log'; end if;
  if has_table_privilege('anon', 'public.audit_log', 'INSERT') or has_table_privilege('authenticated', 'public.audit_log', 'INSERT') then
    raise exception 'BO09_FAIL T7: anon/authenticated got INSERT on audit_log'; end if;
  set local role service_role;
  insert into public.audit_log (actor, action, target, target_id, detail) values (null, 'dept_session', 'departments', null, '{"t":7}'::jsonb);
  reset role;
  raise notice 'PASS T7 (N-2)';
  raise notice 'ALL BO-09 CASES PASSED';
end $t$;
rollback;
