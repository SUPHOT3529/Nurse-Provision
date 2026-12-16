-- ============================================================================
-- Migration: part1_bk_vault_2569-12.sql (Phase 2 · A-06 Backup Password -> Supabase Vault)
-- ย้ายรหัสไฟล์สำรอง (org_secrets.bk_pw) เข้า Supabase Vault (vault.secrets)
-- Idempotent: รันซ้ำได้ปลอดภัย · ไม่สร้างฟังก์ชัน/วิว/ตารางใหม่ใน public · ไม่ grant บน vault
-- ============================================================================
begin;

-- D3: เพิ่มคอลัมน์ bk_secret_id uuid (ห้ามใส่ FOREIGN KEY ไป vault.secrets)
alter table public.org_secrets add column if not exists bk_secret_id uuid;

-- D6: ย้ายค่าเดิมทั้งหมดที่มี bk_pw is not null เข้า Vault แล้วล้าง bk_pw = null
do $migrate$
declare
  v_row    record;
  v_name   text;
  v_sec_id uuid;
begin
  for v_row in
    select org_owner_id, bk_pw, bk_secret_id
      from public.org_secrets
     where bk_pw is not null
  loop
    v_name := 'bk_pw:' || v_row.org_owner_id::text;
    v_sec_id := coalesce(
      v_row.bk_secret_id,
      (select id from vault.secrets where name = v_name limit 1)
    );
    if v_sec_id is null then
      v_sec_id := vault.create_secret(v_row.bk_pw, v_name, '');
    else
      perform vault.update_secret(v_sec_id, v_row.bk_pw);
    end if;
    update public.org_secrets
       set bk_secret_id = v_sec_id,
           bk_pw = null
     where org_owner_id = v_row.org_owner_id;
  end loop;
end $migrate$;

-- D7: constraint org_secrets_bk_pw_null check (bk_pw is null) แบบ validated (ห้าม not valid)
do $chk$
begin
  if not exists (
    select 1
      from pg_constraint
     where conname = 'org_secrets_bk_pw_null'
       and conrelid = 'public.org_secrets'::regclass
  ) then
    alter table public.org_secrets
      add constraint org_secrets_bk_pw_null check (bk_pw is null);
  end if;
end $chk$;

-- D4 + D8: bk_pw_get() — admin เท่านั้น · STABLE · SECURITY DEFINER · search_path = public, vault
CREATE OR REPLACE FUNCTION public.bk_pw_get()
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'vault'
AS $function$
declare
  v_org    uuid := coalesce(public.my_org_owner_id(), auth.uid());
  v_sec_id uuid;
  v_pw     text;
begin
  if auth.uid() is null or not public.is_org_admin(v_org) then
    raise exception 'not_allowed';
  end if;
  select bk_secret_id into v_sec_id
    from public.org_secrets
   where org_owner_id = v_org;
  if v_sec_id is null then
    return null;
  end if;
  select decrypted_secret into v_pw
    from vault.decrypted_secrets
   where id = v_sec_id;
  return v_pw;
end $function$;

-- D5 + D8: bk_pw_set(text) — เงื่อนไขเดิมทุกตัวอักษร · create/update ใน Vault · upsert org_secrets (bk_pw = null)
CREATE OR REPLACE FUNCTION public.bk_pw_set(p_pw text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'vault'
AS $function$
declare
  v_org    uuid := coalesce(public.my_org_owner_id(), auth.uid());
  v_name   text;
  v_sec_id uuid;
begin
  if auth.uid() is null or not public.is_org_admin(v_org) then
    raise exception 'not_allowed';
  end if;
  if p_pw is null or length(p_pw) < 8 or length(p_pw) > 128 then
    raise exception 'bad_pw';
  end if;
  v_name := 'bk_pw:' || v_org::text;
  select coalesce(
           (select bk_secret_id from public.org_secrets where org_owner_id = v_org),
           (select id from vault.secrets where name = v_name limit 1)
         )
    into v_sec_id;
  if v_sec_id is null then
    v_sec_id := vault.create_secret(p_pw, v_name, '');
  else
    perform vault.update_secret(v_sec_id, p_pw);
  end if;
  insert into public.org_secrets (org_owner_id, bk_pw, bk_secret_id, set_at)
    values (v_org, null, v_sec_id, now())
    on conflict (org_owner_id) do update
      set bk_pw = null,
          bk_secret_id = excluded.bk_secret_id,
          set_at = now();
  return json_build_object('ok', true);
end $function$;

-- D8: สิทธิ์ EXECUTE เหมือนเดิมทุกประการ
revoke all on function public.bk_pw_set(p_pw text) from public, anon, authenticated;
grant execute on function public.bk_pw_set(p_pw text) to authenticated, service_role;
revoke all on function public.bk_pw_get() from public, anon, authenticated;
grant execute on function public.bk_pw_get() to authenticated, service_role;

commit;
