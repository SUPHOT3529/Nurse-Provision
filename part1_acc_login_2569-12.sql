-- ============================================================================
-- Phase 2 · Round .882 (F-2 + F-3): Atomic Login Update RPC + Admin Sync
-- File: Nurse-Provision/part1_acc_login_2569-12.sql
-- Target: Supabase Part 1 (mpuvzknihminrxoxkeas) — Idempotent (safe to re-run)
-- ============================================================================

-- ── F-2: public.acc_update_login(p_user_id, p_new_username, p_role) ─────────
-- เปลี่ยนชื่อผู้ใช้ (และ/หรือบทบาท) ใน transaction เดียว ผ่าน trigger ป้องกันตามปกติ
create or replace function public.acc_update_login(
  p_user_id      uuid,
  p_new_username text,
  p_role         text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_uid             uuid := auth.uid();
  v_caller_org      uuid;
  v_caller_role     text;
  v_caller_active   boolean;
  v_target_org      uuid;
  v_target_role     text;
  v_target_username text;
  v_target_email    text;
  v_role            text := null;
  v_new             text;
  v_new_lower       text;
begin
  -- R1: ผู้เรียกต้องล็อกอิน มีแถวใน app_users และ active is not false
  if v_uid is null then
    raise exception 'not_allowed';
  end if;

  select u.org_owner_id, u.role, u.active
    into v_caller_org, v_caller_role, v_caller_active
    from public.app_users u
   where u.id = v_uid
   limit 1;

  if not found or v_caller_active is false then
    raise exception 'not_allowed';
  end if;

  -- R2: ผู้เรียกต้องเป็น role = 'admin'
  if v_caller_role <> 'admin' then
    raise exception 'not_allowed';
  end if;

  -- ตรวจเป้าหมายใน app_users
  if p_user_id is null then
    raise exception 'not_found';
  end if;

  select u.org_owner_id, u.role, u.username
    into v_target_org, v_target_role, v_target_username
    from public.app_users u
   where u.id = p_user_id
   limit 1;

  if not found then
    raise exception 'not_found';
  end if;

  -- R3: เป้าหมายต้องอยู่ org เดียวกับผู้เรียก
  if v_target_org is distinct from v_caller_org then
    raise exception 'not_allowed';
  end if;

  -- R4: ถ้าเป้าหมาย ≠ ผู้เรียก ต้องเป็น head/deputy/nurse และไม่ใช่เจ้าของ org
  if p_user_id <> v_uid then
    if v_target_role not in ('head', 'deputy', 'nurse')
       or p_user_id = v_target_org then
      raise exception 'not_allowed';
    end if;
  end if;

  -- R5: p_role (ถ้าส่งมา) ต้องอยู่ใน head/deputy/nurse · ห้ามเปลี่ยน role ตัวเอง · ห้ามตั้ง admin
  if p_role is not null then
    v_role := btrim(p_role);
    if p_user_id = v_uid or v_role not in ('head', 'deputy', 'nurse') then
      raise exception 'bad_role';
    end if;
  end if;

  -- R6: ตรวจรูปแบบชื่อผู้ใช้ใหม่ (ตรงกับ validateUsername ในฝั่งเว็บ)
  v_new := btrim(coalesce(p_new_username, ''));
  if v_new !~ '^[A-Za-z0-9][A-Za-z0-9._-]{2,29}$'
     or position('..' in v_new) > 0
     or right(v_new, 1) = '.' then
    raise exception 'bad_username';
  end if;
  v_new_lower := lower(v_new);

  -- R8: อีเมลเป้าหมายดึงจาก auth.users.email ของ p_user_id เท่านั้น
  select au.email
    into v_target_email
    from auth.users au
   where au.id = p_user_id
   limit 1;

  if not found or btrim(coalesce(v_target_email, '')) = '' then
    raise exception 'not_found';
  end if;

  -- R7: ชื่อใหม่ต้องไม่ซ้ำกับบัญชีอื่นใน username_directory (ทั้งในและข้าม org)
  if exists (
    select 1
      from public.username_directory ud
     where ud.username_lower = v_new_lower
       and lower(btrim(ud.email)) <> lower(btrim(v_target_email))
  ) then
    raise exception 'username_taken';
  end if;

  -- ถ้าชื่อใหม่ = ชื่อเดิม (ไม่สนตัวพิมพ์) และ role ไม่เปลี่ยน และสารบบตรงอยู่แล้ว → คืน ok โดยไม่เขียน
  if v_new_lower = lower(coalesce(v_target_username, ''))
     and (v_role is null or v_role = v_target_role)
     and exists (
       select 1
         from public.username_directory ud
        where ud.username_lower = v_new_lower
          and lower(btrim(ud.email)) = lower(btrim(v_target_email))
     ) then
    return jsonb_build_object('ok', true, 'username', v_new);
  end if;

  -- Transaction เดียว (ผ่าน trg_sec_guard_username_directory & trg_sec_guard_app_users ตามปกติ):
  -- 1) ล้างชื่อเก่าทุกตัวของอีเมลเป้าหมายใน org นี้ก่อน เพื่อไม่ให้ชน UNIQUE(email) ของ username_directory
  delete from public.username_directory
   where lower(btrim(email)) = lower(btrim(v_target_email))
     and org_owner_id = v_caller_org
     and username_lower <> v_new_lower;

  -- 2) บันทึกชื่อใหม่ลง username_directory
  insert into public.username_directory (username_lower, email, org_owner_id)
  values (v_new_lower, v_target_email, v_caller_org)
  on conflict (username_lower) do update
     set email        = excluded.email,
         org_owner_id = excluded.org_owner_id;

  -- 3) อัปเดต app_users (หากขั้นนี้ล้ม PostgreSQL rollback ทั้งฟังก์ชันรวมขั้นตอน 1–2)
  update public.app_users
     set username = v_new,
         role     = coalesce(v_role, role)
   where id = p_user_id;

  return jsonb_build_object('ok', true, 'username', v_new);
end
$function$;

revoke all on function public.acc_update_login(uuid, text, text) from public, anon;
grant execute on function public.acc_update_login(uuid, text, text) to authenticated;

-- ── F-3: ปรับ app_users.username ของ admin ให้ตรงกับ username_directory ──────
-- ทำเฉพาะเมื่อมีชื่อในสารบบของอีเมลตัวเอง 1 แถวพอดี (ไม่แตะ username_directory)
do $f3$
declare
  r          record;
  v_cnt      integer;
  v_dir_user text;
begin
  for r in
    select u.id, u.username, lower(btrim(coalesce(au.email, ''))) as email_lower
      from public.app_users u
      join auth.users au on au.id = u.id
     where u.role = 'admin'
  loop
    if r.email_lower = '' then
      raise notice 'F-3: skipped admin % (empty auth.users.email)', r.id;
      continue;
    end if;

    select count(*)::integer, min(ud.username_lower)
      into v_cnt, v_dir_user
      from public.username_directory ud
     where lower(btrim(coalesce(ud.email, ''))) = r.email_lower;

    if v_cnt = 1 then
      if r.username is distinct from v_dir_user then
        update public.app_users
           set username = v_dir_user
         where id = r.id;
        raise notice 'F-3: synced admin % app_users.username (%) -> %', r.id, r.username, v_dir_user;
      end if;
    else
      raise notice 'F-3: skipped admin % (username_directory count for email = %)', r.id, v_cnt;
    end if;
  end loop;
end
$f3$;
