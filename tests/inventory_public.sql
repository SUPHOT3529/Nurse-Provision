-- tests/inventory_public.sql (AF-04 · Reviewer fixture)
-- คืน JSON 1 แถว: สรุปโครงสร้าง schema public แบบเทียบได้ระหว่างฐานที่ติดตั้งใหม่กับระบบจริง
-- ใช้คำสั่งเดียวกันทั้งสองฝั่ง (ระบบจริงรันผ่าน SQL Editor แบบอ่านอย่างเดียว แล้วบันทึกผลเป็น Reference/live_inventory_*.json)
-- นิยามฟังก์ชัน/policy/trigger เทียบด้วย md5 หลังตัด chr(13) (SQL ที่วางจาก iPhone เป็น CRLF)
-- ฟังก์ชัน: ตัดบรรทัดว่างและบรรทัดที่เป็นคอมเมนต์ล้วนก่อน md5 (ระบบจริงบางฟังก์ชันถูกวางแบบตัดคอมเมนต์ · ไม่กระทบการทำงาน)
select jsonb_build_object(
 'tables', (select coalesce(jsonb_agg(jsonb_build_array(c.relname, c.relrowsecurity, c.relforcerowsecurity) order by c.relname), '[]')
   from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','p')),
 'columns', (select coalesce(jsonb_agg(jsonb_build_array(table_name, column_name, data_type, is_nullable, coalesce(column_default,'')) order by table_name, column_name), '[]')
   from information_schema.columns where table_schema = 'public'
     and table_name in (select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','p'))),
 'constraints', (select coalesce(jsonb_agg(jsonb_build_array(r.relname, k.conname, k.contype, md5(replace(pg_get_constraintdef(k.oid), chr(13), ''))) order by r.relname, k.conname), '[]')
   from pg_constraint k join pg_class r on r.oid = k.conrelid join pg_namespace n on n.oid = r.relnamespace where n.nspname = 'public'),
 'indexes', (select coalesce(jsonb_agg(jsonb_build_array(tablename, indexname, md5(indexdef)) order by tablename, indexname), '[]')
   from pg_indexes where schemaname = 'public'),
 'policies', (select coalesce(jsonb_agg(jsonb_build_array(tablename, policyname, cmd, permissive, roles::text,
     md5(replace(coalesce(qual,''), chr(13), '')), md5(replace(coalesce(with_check,''), chr(13), ''))) order by tablename, policyname), '[]')
   from pg_policies where schemaname = 'public'),
 'triggers', (select coalesce(jsonb_agg(jsonb_build_array(c.relname, t.tgname, md5(pg_get_triggerdef(t.oid))) order by c.relname, t.tgname), '[]')
   from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal),
 'functions', (select coalesce(jsonb_agg(jsonb_build_array(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
     p.prosecdef, coalesce(array_to_string(p.proconfig, ','), ''), (select md5(coalesce(string_agg(l, E'\n' order by i), '')) from regexp_split_to_table(replace(pg_get_functiondef(p.oid), chr(13), ''), E'\n') with ordinality t(l, i) where l !~ '^\s*(--.*)?$')) order by 1), '[]')
   from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f','p')),
 'execute', (select coalesce(jsonb_agg(jsonb_build_array(p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
     has_function_privilege('anon', p.oid, 'EXECUTE'), has_function_privilege('authenticated', p.oid, 'EXECUTE'), has_function_privilege('service_role', p.oid, 'EXECUTE')) order by 1), '[]')
   from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f','p')),
 'grants', (select coalesce(jsonb_agg(jsonb_build_array(table_name, grantee, privs) order by table_name, grantee), '[]') from (
     select table_name, grantee, string_agg(privilege_type, ',' order by privilege_type) privs from information_schema.role_table_grants
     where table_schema = 'public' and grantee in ('anon','authenticated','service_role') group by 1, 2) g)
)::text as inventory;
