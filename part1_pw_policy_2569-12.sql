-- ============================================================================
-- Phase 2 · Round .884 (F-5): Force Password Change + Self-Change Lock
-- File: Nurse-Provision/part1_pw_policy_2569-12.sql
-- Target: Supabase Part 1 (mpuvzknihminrxoxkeas) — Idempotent (safe to re-run)
-- ============================================================================

-- ── 2.1 คอลัมน์ใหม่ใน public.app_users ───────────────────────────────────────
alter table public.app_users
  add column if not exists pw_must_change boolean not null default false;
alter table public.app_users
  add column if not exists pw_admin_set   boolean not null default false;
alter table public.app_users
  add column if not exists pw_changed_at  timestamptz;

-- ── 2.2 Migration ข้อมูล (Idempotent: รันซ้ำไม่เปลี่ยนผลซ้ำ) ───────────────────
update public.app_users
   set pw_must_change = true
 where role <> 'admin'
   and coalesce(active, true)
   and pw_changed_at is null
   and pw_must_change is distinct from true;

update public.app_users
   set pw_must_change = false
 where role = 'admin'
   and pw_must_change is distinct from false;

-- ── 2.3 Trigger BEFORE UPDATE OF encrypted_password ON auth.users ────────────
create or replace function public.sec_pw_change_guard()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_role           text;
  v_pw_admin_set   boolean;
  v_pw_must_change boolean;
begin
  -- ทำงานเฉพาะเมื่อ encrypted_password เปลี่ยนจริงเท่านั้น
  if new.encrypted_password is not distinct from old.encrypted_password then
    return new;
  end if;

  select u.role, u.pw_admin_set, u.pw_must_change
    into v_role, v_pw_admin_set, v_pw_must_change
    from public.app_users u
   where u.id = new.id
   limit 1;

  -- ไม่มีแถวใน app_users → อนุญาต (บัญชีนอกระบบ/บูต)
  if not found then
    return new;
  end if;

  -- แอดมินแผนก → อนุญาตเสมอ และบันทึกเวลาเปลี่ยนล่าสุด
  if v_role = 'admin' then
    update public.app_users
       set pw_changed_at = now()
     where id = new.id;
    return new;
  end if;

  -- การเปลี่ยนรหัสมาจาก Edge (แอดมินรีเซ็ต/ซ่อม) → ล้าง pw_admin_set แต่คง pw_must_change = true
  if coalesce(v_pw_admin_set, false) then
    update public.app_users
       set pw_admin_set   = false,
           pw_must_change = true
     where id = new.id;
    return new;
  end if;

  -- ผู้ใช้เปลี่ยนเองตามรอบบังคับ → ปลดล็อก pw_must_change, ตั้ง self_edited = true, บันทึกเวลา
  if coalesce(v_pw_must_change, false) then
    update public.app_users
       set pw_must_change = false,
           self_edited    = true,
           pw_changed_at  = now()
     where id = new.id;
    return new;
  end if;

  -- อื่น ๆ → ล็อกห้ามเปลี่ยนเอง (ต้องให้แอดมินรีเซ็ตก่อน)
  raise exception 'pw_change_locked';
end
$function$;

drop trigger if exists trg_sec_pw_change_guard on auth.users;
create trigger trg_sec_pw_change_guard
  before update of encrypted_password on auth.users
  for each row execute function public.sec_pw_change_guard();

revoke all on function public.sec_pw_change_guard() from public, anon, authenticated;

-- ── 2.4 อัปเดต sec_guard_app_users() (ต่อยอดจาก .881 + ล็อกคอลัมน์นโยบายรหัสผ่าน) ─
create or replace function public.sec_guard_app_users()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  caller_role text;
  caller_org  text;
  v_uid       uuid := auth.uid();
begin
  -- อนุญาตการทำงานผ่าน service_role / postgres / auth trigger (auth.uid() is null)
  if v_uid is null then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  select m.role, m.org_owner_id into caller_role, caller_org from public.dr_me() m limit 1;

  if tg_op = 'INSERT' then
    -- A-02b: ห้าม INSERT บทบาท admin/superadmin ยกเว้น bootstrap เจ้าของ org ตัวเอง
    if new.role in ('admin', 'superadmin') then
      if not (new.role = 'admin' and new.id = v_uid and new.id = new.org_owner_id) then
        raise exception 'Forbidden: cannot insert admin or superadmin account';
      end if;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    -- กติกาเดิม D2: ห้ามเปลี่ยน org_owner_id ข้ามหน่วยงาน
    if new.org_owner_id is distinct from old.org_owner_id then
      raise exception 'Forbidden: cannot change org_owner_id';
    end if;
    -- กติกาเดิม D2: เฉพาะ admin / superadmin เท่านั้นที่เปลี่ยน role ได้
    if new.role is distinct from old.role and coalesce(caller_role, '') not in ('admin', 'superadmin') then
      raise exception 'Forbidden: insufficient role to escalate privileges';
    end if;
    -- กติกาเดิม D2: ห้ามแอดมินหอผู้ป่วยตั้งใครเป็น superadmin
    if new.role = 'superadmin' and coalesce(caller_role, '') <> 'superadmin' then
      raise exception 'Forbidden: cannot assign superadmin role';
    end if;

    -- F5-b (.884): ห้ามผู้ใช้หรือแอดมิน (มี auth.uid()) เปลี่ยนคอลัมน์นโยบายรหัสผ่านของใครก็ตามรวมตัวเองผ่านตาราง
    if new.pw_must_change is distinct from old.pw_must_change
       or new.pw_admin_set is distinct from old.pw_admin_set
       or new.pw_changed_at is distinct from old.pw_changed_at
       or new.self_edited is distinct from old.self_edited then
      raise exception 'Forbidden: password policy columns';
    end if;

    -- A-02b: กรณีแก้ไขแถวของตัวเอง
    if old.id = v_uid then
      if new.role is distinct from old.role
         or new.active is distinct from old.active
         or new.org_owner_id is distinct from old.org_owner_id then
        raise exception 'Forbidden: cannot modify own role, active status, or org_owner_id';
      end if;
      -- อนุญาตให้เปลี่ยน username, display_name ของตัวเอง (ไม่รวมคอลัมน์นโยบายรหัสผ่าน)
      return new;
    end if;

    -- A-02b: ห้ามแก้ไขแถวของผู้อื่นที่เป็น admin/superadmin หรือเจ้าของ org (ทุกคอลัมน์)
    if old.role in ('admin', 'superadmin') or old.id = old.org_owner_id then
      raise exception 'Forbidden: cannot modify admin or organization owner account';
    end if;

    -- A-02b: ห้ามตั้งบทบาทผู้อื่นเป็น admin หรือ superadmin
    if new.role in ('admin', 'superadmin') then
      raise exception 'Forbidden: cannot promote another user to admin';
    end if;

    return new;
  end if;

  if tg_op = 'DELETE' then
    -- A-02b: ห้ามลบแถวของ admin/superadmin, เจ้าของ org หรือแถวของตัวเอง
    if old.role in ('admin', 'superadmin') or old.id = old.org_owner_id or old.id = v_uid then
      raise exception 'Forbidden: cannot delete admin, organization owner, or own account';
    end if;
    return old;
  end if;

  return new;
end
$function$;

drop trigger if exists trg_sec_guard_app_users on public.app_users;
create trigger trg_sec_guard_app_users
  before insert or update or delete on public.app_users
  for each row execute function public.sec_guard_app_users();

revoke all on function public.sec_guard_app_users() from public, anon, authenticated;

-- ── 2.5 RPC ใหม่: public.self_force_username(p_username text) returns jsonb ──
-- ใช้เฉพาะในขั้นตอนบังคับเปลี่ยนรหัสผ่าน (ต้องมี pw_must_change = true และไม่ใช่ admin)
create or replace function public.self_force_username(p_username text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_uid             uuid := auth.uid();
  v_org             uuid;
  v_role            text;
  v_active          boolean;
  v_pw_must_change  boolean;
  v_old_username    text;
  v_email           text;
  v_new             text;
  v_new_lower       text;
begin
  if v_uid is null then
    raise exception 'not_allowed';
  end if;

  select u.org_owner_id, u.role, u.active, u.pw_must_change, u.username
    into v_org, v_role, v_active, v_pw_must_change, v_old_username
    from public.app_users u
   where u.id = v_uid
   limit 1;

  if not found
     or v_active is false
     or v_role = 'admin'
     or coalesce(v_pw_must_change, false) is not true then
    raise exception 'not_allowed';
  end if;

  -- R6: กติกาชื่อผู้ใช้เดียวกับ acc_update_login
  v_new := btrim(coalesce(p_username, ''));
  if v_new !~ '^[A-Za-z0-9][A-Za-z0-9._-]{2,29}$'
     or position('..' in v_new) > 0
     or right(v_new, 1) = '.' then
    raise exception 'bad_username';
  end if;
  v_new_lower := lower(v_new);

  select au.email
    into v_email
    from auth.users au
   where au.id = v_uid
   limit 1;

  if not found or btrim(coalesce(v_email, '')) = '' then
    raise exception 'not_found';
  end if;

  -- R7: ชื่อใหม่ต้องไม่ซ้ำกับบัญชีอื่นใน username_directory
  if exists (
    select 1
      from public.username_directory ud
     where ud.username_lower = v_new_lower
       and lower(btrim(ud.email)) <> lower(btrim(v_email))
  ) then
    raise exception 'username_taken';
  end if;

  -- ชื่อเดิม = ชื่อใหม่ (ไม่สนตัวพิมพ์) และสารบบตรงอยู่แล้ว → คืน ok โดยไม่เขียน
  if v_new_lower = lower(coalesce(v_old_username, ''))
     and exists (
       select 1
         from public.username_directory ud
        where ud.username_lower = v_new_lower
          and lower(btrim(ud.email)) = lower(btrim(v_email))
     ) then
    return jsonb_build_object('ok', true, 'username', v_new);
  end if;

  -- อัปเดต username_directory + app_users.username ใน transaction เดียว (ไม่แตะ self_edited / ธงรหัสผ่าน)
  delete from public.username_directory
   where lower(btrim(email)) = lower(btrim(v_email))
     and org_owner_id = v_org
     and username_lower <> v_new_lower;

  insert into public.username_directory (username_lower, email, org_owner_id)
  values (v_new_lower, v_email, v_org)
  on conflict (username_lower) do update
     set email        = excluded.email,
         org_owner_id = excluded.org_owner_id;

  update public.app_users
     set username = v_new
   where id = v_uid;

  return jsonb_build_object('ok', true, 'username', v_new);
end
$function$;

revoke all on function public.self_force_username(text) from public, anon;
grant execute on function public.self_force_username(text) to authenticated;

-- ── 2.5 ปิดเส้นทางเก่า public.self_edit_profile(p_username text) สำหรับ non-admin ─
create or replace function public.self_edit_profile(p_username text default null::text)
returns json
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_uid    uuid := auth.uid();
  v_role   text;
  v_active boolean;
begin
  if v_uid is null then
    raise exception 'not_member';
  end if;

  select u.role, coalesce(u.active, true)
    into v_role, v_active
    from public.app_users u
   where u.id = v_uid
   limit 1;

  if not found or not v_active then
    raise exception 'not_member';
  end if;

  -- ปิดเส้นทางเก่าสำหรับ non-admin เสมอ (ให้เปลี่ยนผ่านขั้นตอนบังคับเปลี่ยนรหัสเท่านั้น)
  if v_role <> 'admin' then
    raise exception 'already_edited';
  end if;

  -- แอดมินควรใช้ acc_update_login แต่คงข้อความไม่ให้หน้าเว็บรุ่นเก่าพัง
  raise exception 'already_edited';
end
$function$;

revoke all on function public.self_edit_profile(text) from public, anon;
grant execute on function public.self_edit_profile(text) to authenticated;
