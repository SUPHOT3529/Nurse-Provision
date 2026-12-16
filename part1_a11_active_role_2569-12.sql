-- ============================================================================
-- Migration: part1_a11_active_role_2569-12.sql (Phase 2 · WO-1: A-11 + R-06)
-- D1: sec_is_active(uuid) · D2-D3: 19 functions · D4: 7 policies · D5: FORCE username_directory
-- Idempotent: รันซ้ำได้ปลอดภัย · ไม่สร้างฟังก์ชัน/ตาราง/วิว/trigger อื่น · ห้าม drop
-- ============================================================================
begin;

create or replace function public.sec_is_active(p_uid uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$ select coalesce((select u.active is true from public.app_users u where u.id = p_uid), false) $function$;
revoke all on function public.sec_is_active(uuid) from public, anon, authenticated;
grant execute on function public.sec_is_active(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.acc_update_login(p_user_id uuid, p_new_username text, p_role text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
  -- R1: ผู้เรียกต้องล็อกอิน มีแถวใน app_users และ public.sec_is_active() = true (A-11)
  if v_uid is null then
    raise exception 'not_allowed';
  end if;

  select u.org_owner_id, u.role, public.sec_is_active(u.id)
    into v_caller_org, v_caller_role, v_caller_active
    from public.app_users u
   where u.id = v_uid
   limit 1;

  if not found or v_caller_active is not true then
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

CREATE OR REPLACE FUNCTION public.admin_purge_data(p_kind text, p_before date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text;
  v_org  uuid;
  v_n    integer := 0;
  v_this_month date := date_trunc('month', (now() at time zone 'Asia/Bangkok'))::date;
  has_org boolean;
begin
  -- สิทธิ์: บัญชีในตาราง app_users (admin/head/deputy) หรือเจ้าของข้อมูลหน่วยงาน (แอดมินหลัก)
  select role, org_owner_id into v_role, v_org from app_users where id = auth.uid() and public.sec_is_active(id) limit 1;
  if v_role is null and exists (select 1 from nurse_schedule_data where user_id = auth.uid()) then
    v_role := 'admin'; v_org := auth.uid();
  end if;
  if v_role is null or v_role not in ('admin', 'head', 'deputy') then
    raise exception 'ไม่มีสิทธิ์ลบข้อมูล (เฉพาะแอดมิน / หัวหน้าหน่วยงาน)';
  end if;
  if p_kind in ('req', 'swap') and (p_before is null or p_before > v_this_month) then
    raise exception 'ลบข้อมูลของเดือนปัจจุบันหรืออนาคตไม่ได้';
  end if;

  if p_kind = 'req' then
    select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'day_requests' and column_name = 'org_owner_id') into has_org;
    if has_org then execute 'delete from public.day_requests where req_date < $1 and org_owner_id = $2' using p_before, v_org;
    else execute 'delete from public.day_requests where req_date < $1' using p_before; end if;
    get diagnostics v_n = row_count;

  elsif p_kind = 'swap' then
    select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shift_swaps' and column_name = 'org_owner_id') into has_org;
    if has_org then execute 'delete from public.shift_swaps where req_date < $1 and coalesce(rcv_date, req_date) < $1 and org_owner_id = $2' using p_before, v_org;
    else execute 'delete from public.shift_swaps where req_date < $1 and coalesce(rcv_date, req_date) < $1' using p_before; end if;
    get diagnostics v_n = row_count;

  elsif p_kind = 'sess' then
    -- ประวัติเครื่องที่ล็อกอิน ที่ไม่ได้ใช้เกิน 30 วัน (ของบัญชีในหน่วยงานนี้)
    delete from public.user_sessions
     where updated_at < now() - interval '30 days'
       and (user_id in (select id from app_users where org_owner_id = v_org) or user_id = v_org);
    get diagnostics v_n = row_count;

  else
    raise exception 'ไม่รู้จักประเภทข้อมูล: %', p_kind;
  end if;
  return v_n;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dr_me()
 RETURNS TABLE(org_owner_id text, role text, nurse_id text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select u.org_owner_id::text, u.role::text, u.nurse_id::text
  from public.app_users u
  where u.id = auth.uid() and public.sec_is_active(u.id)
  limit 1
$function$;

CREATE OR REPLACE FUNCTION public.is_org_admin(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select auth.uid() is not null and (
  (org = auth.uid() and not exists (select 1 from public.app_users where id = auth.uid() and org_owner_id <> org) and not exists (select 1 from public.app_users where id = auth.uid() and not public.sec_is_active(id)))
  or exists (select 1 from public.app_users where id = auth.uid() and org_owner_id = org and public.sec_is_active(id) and role = 'admin')) $function$;

CREATE OR REPLACE FUNCTION public.is_org_manager(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select auth.uid() is not null and (
  (org = auth.uid() and not exists (select 1 from public.app_users where id = auth.uid() and org_owner_id <> org) and not exists (select 1 from public.app_users where id = auth.uid() and not public.sec_is_active(id)))
  or exists (select 1 from public.app_users where id = auth.uid() and org_owner_id = org and public.sec_is_active(id) and role in ('admin','head','deputy'))) $function$;

CREATE OR REPLACE FUNCTION public.is_org_member(org uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select auth.uid() is not null and (
  (org = auth.uid() and not exists (select 1 from public.app_users where id = auth.uid() and org_owner_id <> org) and not exists (select 1 from public.app_users where id = auth.uid() and not public.sec_is_active(id)))
  or exists (select 1 from public.app_users where id = auth.uid() and org_owner_id = org and public.sec_is_active(id))) $function$;

CREATE OR REPLACE FUNCTION public.kpi_doc_editor_email_set(p_nurse_id text, p_email text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org      text;
  v_role     text;
  v_nid      text := nullif(btrim(coalesce(p_nurse_id, '')), '');
  v_email    text := lower(btrim(coalesce(p_email, '')));
  v_nurse_ok boolean := false;
begin
  select m.org_owner_id, m.role
    into v_org, v_role
    from public.dr_me() m
   limit 1;

  if v_org is null or v_role not in ('admin', 'head', 'deputy') then
    raise exception 'forbidden_exec_only';
  end if;

  if v_nid is null then
    raise exception 'invalid_nurse_id';
  end if;

  select exists (
    select 1 from public.app_users u
     where u.org_owner_id::text = v_org
       and u.nurse_id = v_nid
  ) or exists (
    select 1
      from public.nurse_schedule_data d,
           jsonb_array_elements(coalesce(d.data -> 'nurses', '[]'::jsonb)) n
     where d.user_id::text = v_org
       and n ->> 'id' = v_nid
  ) into v_nurse_ok;

  if not v_nurse_ok then
    raise exception 'nurse_not_in_org';
  end if;

  if v_email = '' then
    delete from public.kpi_doc_editor_emails
     where org_owner_id = v_org
       and nurse_id = v_nid;
    return;
  end if;

  if v_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then
    raise exception 'invalid_email';
  end if;

  insert into public.kpi_doc_editor_emails (org_owner_id, nurse_id, email, updated_by, updated_at)
  values (v_org, v_nid, v_email, auth.uid(), now())
  on conflict (org_owner_id, nurse_id) do update
    set email      = excluded.email,
        updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;
end
$function$;

CREATE OR REPLACE FUNCTION public.kpi_doc_owners_set(p_perm_key text, p_nurse_ids text[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org  text;
  v_role text;
  v_key  text := nullif(btrim(coalesce(p_perm_key, '')), '');
  v_cnt  integer := 0;
begin
  select m.org_owner_id, m.role
    into v_org, v_role
    from public.dr_me() m
   limit 1;
  if v_org is null or v_role not in ('admin', 'head', 'deputy') then
    raise exception 'forbidden_exec_only';
  end if;
  if v_key is null then
    raise exception 'invalid_perm_key';
  end if;
  delete from public.kpi_doc_owners
   where org_owner_id = v_org
     and perm_key = v_key;
  insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id, updated_by, updated_at)
  select distinct v_org, v_key, btrim(nid), auth.uid(), now()
    from unnest(coalesce(p_nurse_ids, array[]::text[])) as nid
   where nullif(btrim(nid), '') is not null
  on conflict (org_owner_id, perm_key, nurse_id) do update
    set updated_by = excluded.updated_by,
        updated_at = excluded.updated_at;
  get diagnostics v_cnt = row_count;
  return v_cnt;
end
$function$;

CREATE OR REPLACE FUNCTION public.my_org_owner_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select org_owner_id from public.app_users where id = auth.uid() and public.sec_is_active(id)
$function$;

CREATE OR REPLACE FUNCTION public.pi_can_delete(r pi_records)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_perm text;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null or v_org <> r.org_owner_id then
    return false;
  end if;

  if v_role in ('admin', 'head', 'deputy') then
    return true;
  end if;

  if v_nid is null or btrim(v_nid) = '' then
    return false;
  end if;

  if public.pi_has_active_temp_transfer(r) then
    return false;
  end if;

  v_perm := public.pi_permanent_owner(r);
  return v_perm is not null and v_perm = v_nid;
end
$function$;

CREATE OR REPLACE FUNCTION public.pi_can_edit(r pi_records)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org   text;
  v_role  text;
  v_nid   text;
  v_tt    jsonb;
  v_from  text;
  v_utxt  text;
  v_until timestamptz;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;
  if v_org is null or v_org <> r.org_owner_id then
    return false;
  end if;
  if v_role in ('admin', 'head', 'deputy') then
    return true;
  end if;
  if v_nid is null or v_nid = '' then
    return false;
  end if;
  v_tt := coalesce(r.hapi, '{}'::jsonb) -> 'tempTransfer';
  if v_tt is not null and jsonb_typeof(v_tt) = 'object' then
    v_from := nullif(btrim(v_tt ->> 'from'), '');
    v_utxt := nullif(btrim(v_tt ->> 'untilAt'), '');
    if v_utxt is not null then
      begin
        v_until := v_utxt::timestamptz;
      exception when others then
        v_until := null;
      end;
    end if;
  end if;
  if v_from is not null and v_from = v_nid then
    return true;
  end if;
  if r.nurse_id is not null and r.nurse_id = v_nid then
    if v_from is null then
      return true;
    end if;
    if v_until is not null and v_until > now() then
      return true;
    end if;
    return false;
  end if;
  return false;
end
$function$;

CREATE OR REPLACE FUNCTION public.pi_guard_ownership()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org  text;
  v_role text;
  v_nid  text;
begin
  if current_setting('app.pi_xfer', true) = 'on' or auth.uid() is null then
    return new;
  end if;
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;
  if v_org is null then
    raise exception 'unauthorized';
  end if;
  if tg_op = 'INSERT' then
    new.org_owner_id := v_org;
    if v_role not in ('admin', 'head', 'deputy') then
      new.nurse_id := v_nid;
      new.hapi := coalesce(new.hapi, '{}'::jsonb) - 'tempTransfer' - 'transfers';
    end if;
    return new;
  end if;
  if tg_op = 'UPDATE' then
    if new.nurse_id is distinct from old.nurse_id
       or (coalesce(new.hapi, '{}'::jsonb) -> 'tempTransfer') is distinct from (coalesce(old.hapi, '{}'::jsonb) -> 'tempTransfer')
       or (coalesce(new.hapi, '{}'::jsonb) -> 'transfers') is distinct from (coalesce(old.hapi, '{}'::jsonb) -> 'transfers') then
      raise exception 'pi_transfer_rpc_required';
    end if;
    return new;
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.pi_transfer(p_id uuid, p_mode text, p_to text DEFAULT NULL::text, p_until timestamp with time zone DEFAULT NULL::timestamp with time zone, p_reason text DEFAULT NULL::text, p_why text DEFAULT NULL::text)
 RETURNS pi_records
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_org          text;
  v_role         text;
  v_nid          text;
  v_actor        text;
  v_rec          public.pi_records;
  v_hp           jsonb;
  v_tt           jsonb;
  v_xfers        jsonb;
  v_orig         text;
  v_mode         text;
  v_to           text;
  v_why          text;
  v_reason       text;
  v_to_ok        boolean;
  v_to_name      text;
  v_orig_nm      text;
  v_out          public.pi_records;
  v_is_exec      boolean;
  v_perm         text;
  v_is_perm      boolean;
  v_is_temp_rcpt boolean;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null then
    raise exception 'unauthorized';
  end if;

  v_mode := lower(btrim(coalesce(p_mode, '')));
  if v_mode not in ('temp', 'permanent', 'return') then
    raise exception 'invalid_transfer_mode';
  end if;

  select * into v_rec
    from public.pi_records
   where id = p_id
     and org_owner_id = v_org
   for update;

  if not found then
    raise exception 'case_not_found';
  end if;

  v_is_exec := v_role in ('admin', 'head', 'deputy');
  v_perm := public.pi_permanent_owner(v_rec);
  v_is_perm := (v_nid is not null and btrim(v_nid) <> '' and v_perm is not null and v_perm = v_nid);
  v_is_temp_rcpt := (
    v_nid is not null
    and btrim(v_nid) <> ''
    and public.pi_has_active_temp_transfer(v_rec)
    and v_rec.nurse_id = v_nid
  );

  if v_mode in ('temp', 'permanent') then
    if not (v_is_exec or v_is_perm) then
      raise exception 'forbidden_transfer';
    end if;
  else
    if not (v_is_exec or v_is_perm or v_is_temp_rcpt) then
      raise exception 'forbidden_transfer';
    end if;
  end if;

  select coalesce(nullif(btrim(u.display_name), ''), u.username, 'ผู้ใช้งาน')
    into v_actor
    from public.app_users u
   where u.id = auth.uid()
   limit 1;
  v_actor := coalesce(v_actor, 'ผู้ใช้งาน');

  v_hp := coalesce(v_rec.hapi, '{}'::jsonb);
  v_tt := case when jsonb_typeof(v_hp -> 'tempTransfer') = 'object' then v_hp -> 'tempTransfer' else null end;
  v_xfers := case when jsonb_typeof(v_hp -> 'transfers') = 'array' then v_hp -> 'transfers' else '[]'::jsonb end;
  v_orig := coalesce(nullif(btrim(v_tt ->> 'from'), ''), v_rec.nurse_id, '');
  v_to := nullif(btrim(coalesce(p_to, '')), '');
  v_reason := nullif(btrim(coalesce(p_reason, '')), '');
  v_why := nullif(btrim(coalesce(p_why, '')), '');

  if v_mode in ('temp', 'permanent') then
    if v_to is null then
      raise exception 'missing_target_nurse';
    end if;

    select exists (
      select 1 from public.app_users u
       where u.org_owner_id::text = v_org
         and u.nurse_id = v_to
         and public.sec_is_active(u.id)
    ) or exists (
      select 1
        from public.nurse_schedule_data d,
             jsonb_array_elements(coalesce(d.data -> 'nurses', '[]'::jsonb)) n
       where d.user_id::text = v_org
         and n ->> 'id' = v_to
    ) into v_to_ok;

    if not v_to_ok then
      raise exception 'target_nurse_not_in_org';
    end if;

    select coalesce(
      (select nullif(btrim(u.display_name), '') from public.app_users u where u.org_owner_id::text = v_org and u.nurse_id = v_to limit 1),
      (select nullif(btrim(n ->> 'name'), '') from public.nurse_schedule_data d, jsonb_array_elements(coalesce(d.data -> 'nurses', '[]'::jsonb)) n where d.user_id::text = v_org and n ->> 'id' = v_to limit 1),
      v_to
    ) into v_to_name;

    select coalesce(
      (select nullif(btrim(u.display_name), '') from public.app_users u where u.org_owner_id::text = v_org and u.nurse_id = v_orig limit 1),
      (select nullif(btrim(n ->> 'name'), '') from public.nurse_schedule_data d, jsonb_array_elements(coalesce(d.data -> 'nurses', '[]'::jsonb)) n where d.user_id::text = v_org and n ->> 'id' = v_orig limit 1),
      v_orig
    ) into v_orig_nm;
  end if;

  perform set_config('app.pi_xfer', 'on', true);

  if v_mode = 'temp' then
    if p_until is null or p_until <= now() then
      raise exception 'invalid_temp_until';
    end if;

    v_hp := jsonb_set(
      v_hp,
      '{tempTransfer}',
      jsonb_build_object(
        'from',     v_orig,
        'fromName', v_orig_nm,
        'to',       v_to,
        'toName',   v_to_name,
        'startAt',  to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'untilAt',  to_char(p_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'note',     coalesce(v_why, v_reason, ''),
        'by',       v_actor
      ),
      true
    );
    v_xfers := v_xfers || jsonb_build_array(
      jsonb_build_object(
        'at',      to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'mode',    'temp',
        'from',    v_orig,
        'to',      v_to,
        'untilAt', to_char(p_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'why',     coalesce(v_why, v_reason, 'โอนเคสชั่วคราว'),
        'by',      v_actor
      )
    );
    v_hp := jsonb_set(v_hp, '{transfers}', v_xfers, true);

    update public.pi_records
       set nurse_id = v_to,
           hapi     = v_hp
     where id = v_rec.id
     returning * into v_out;

  elsif v_mode = 'permanent' then
    if v_why is null then
      raise exception 'permanent_reason_required';
    end if;

    v_hp := v_hp - 'tempTransfer';
    v_xfers := v_xfers || jsonb_build_array(
      jsonb_build_object(
        'at',     to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'mode',   'permanent',
        'from',   coalesce(v_rec.nurse_id, ''),
        'to',     v_to,
        'reason', coalesce(v_reason, v_why),
        'why',    v_why,
        'by',     v_actor
      )
    );
    v_hp := jsonb_set(v_hp, '{transfers}', v_xfers, true);

    update public.pi_records
       set nurse_id = v_to,
           hapi     = v_hp
     where id = v_rec.id
     returning * into v_out;

  else
    if v_tt is null or nullif(btrim(v_tt ->> 'from'), '') is null then
      raise exception 'no_active_temp_transfer';
    end if;

    v_hp := v_hp - 'tempTransfer';
    v_xfers := v_xfers || jsonb_build_array(
      jsonb_build_object(
        'at',   to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'mode', 'return_early',
        'from', coalesce(v_rec.nurse_id, ''),
        'to',   v_orig,
        'why',  coalesce(v_why, 'เรียกเคสคืนเจ้าของเดิมก่อนครบกำหนด'),
        'by',   v_actor
      )
    );
    v_hp := jsonb_set(v_hp, '{transfers}', v_xfers, true);

    update public.pi_records
       set nurse_id = v_orig,
           hapi     = v_hp
     where id = v_rec.id
     returning * into v_out;
  end if;

  perform set_config('app.pi_xfer', 'off', true);
  return v_out;
end
$function$;

CREATE OR REPLACE FUNCTION public.pres_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid; v_role text;
begin
  if auth.uid() is null then raise exception 'not_member'; end if;
  perform public.rl_hit('pres_list', 30, 60);
  select u.org_owner_id, u.role into v_org, v_role from public.app_users u where u.id = auth.uid() and public.sec_is_active(u.id) limit 1;
  if v_org is null and public.org_exists(auth.uid()) then v_org := auth.uid(); v_role := 'admin'; end if;
  if v_org is null or coalesce(v_role, '') not in ('admin', 'head') then raise exception 'not_allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.user_id, 'name', p.name, 'role', p.role) order by p.name)
                     from public.user_presence p where p.org_owner_id = v_org and p.seen_at > now() - interval '150 seconds'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.pres_ping()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_org uuid; v_role text; v_name text;
begin
  if auth.uid() is null then return; end if;
  perform public.rl_hit('pres_ping', 20, 60);
  select u.org_owner_id, u.role, coalesce(nullif(u.display_name, ''), u.username) into v_org, v_role, v_name
    from public.app_users u where u.id = auth.uid() and public.sec_is_active(u.id) limit 1;
  if v_org is null then
    if public.org_exists(auth.uid()) then v_org := auth.uid(); v_role := 'admin'; v_name := 'แอดมิน'; else return; end if;
  end if;
  insert into public.user_presence (user_id, org_owner_id, name, role, seen_at)
  values (auth.uid(), v_org, left(coalesce(v_name, ''), 120), coalesce(v_role, ''), now())
  on conflict (user_id) do update set org_owner_id = excluded.org_owner_id, name = excluded.name, role = excluded.role, seen_at = now();
  if random() < 0.02 then delete from public.user_presence where seen_at < now() - interval '1 day'; end if;
end $function$;

CREATE OR REPLACE FUNCTION public.sec_guard_app_users()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    if new.role = 'admin' then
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
    if new.role is distinct from old.role and coalesce(caller_role, '') <> 'admin' then
      raise exception 'Forbidden: insufficient role to escalate privileges';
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
    if old.role = 'admin' or old.id = old.org_owner_id then
      raise exception 'Forbidden: cannot modify admin or organization owner account';
    end if;

    -- A-02b: ห้ามตั้งบทบาทผู้อื่นเป็น admin หรือ superadmin
    if new.role = 'admin' then
      raise exception 'Forbidden: cannot promote another user to admin';
    end if;

    return new;
  end if;

  if tg_op = 'DELETE' then
    -- A-02b: ห้ามลบแถวของ admin/superadmin, เจ้าของ org หรือแถวของตัวเอง
    if old.role = 'admin' or old.id = old.org_owner_id or old.id = v_uid then
      raise exception 'Forbidden: cannot delete admin, organization owner, or own account';
    end if;
    return old;
  end if;

  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.sec_guard_username_directory()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid           uuid := auth.uid();
  v_me_email      text;
  v_old_email     text;
  v_new_email     text;
  v_prot_old      boolean := false;
  v_prot_new      boolean := false;
begin
  -- อนุญาตการทำงานผ่าน service_role / postgres โดยตรง (Edge Function / SQL Editor)
  if v_uid is null then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  select lower(btrim(email)) into v_me_email
    from auth.users
   where id = v_uid
   limit 1;

  if tg_op in ('UPDATE', 'DELETE') then
    v_old_email := lower(btrim(coalesce(old.email, '')));
    if v_old_email <> '' then
      select exists (
        select 1
          from auth.users au
          join public.app_users u on u.id = au.id
         where lower(btrim(coalesce(au.email, ''))) = v_old_email
           and (u.role = 'admin' or u.id = u.org_owner_id)
           and u.id <> v_uid
      ) into v_prot_old;
      if v_prot_old then
        raise exception 'Forbidden: cannot modify username_directory of admin or organization owner';
      end if;
    end if;
  end if;

  if tg_op in ('INSERT', 'UPDATE') then
    v_new_email := lower(btrim(coalesce(new.email, '')));
    if v_new_email <> '' then
      select exists (
        select 1
          from auth.users au
          join public.app_users u on u.id = au.id
         where lower(btrim(coalesce(au.email, ''))) = v_new_email
           and (u.role = 'admin' or u.id = u.org_owner_id)
           and u.id <> v_uid
      ) into v_prot_new;
      if v_prot_new then
        raise exception 'Forbidden: cannot target username_directory of admin or organization owner';
      end if;
    end if;
  end if;

  if tg_op = 'UPDATE' then
    -- ห้ามเปลี่ยน email ของแถวเดิม เว้นแต่ทั้งอีเมลเดิมและใหม่เป็นของ auth.uid() เอง
    if v_new_email is distinct from v_old_email then
      if v_me_email is null or v_old_email <> v_me_email or v_new_email <> v_me_email then
        raise exception 'Forbidden: cannot change username_directory email for another account';
      end if;
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.self_edit_profile(p_username text DEFAULT NULL::text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid    uuid := auth.uid();
  v_role   text;
  v_active boolean;
begin
  if v_uid is null then
    raise exception 'not_member';
  end if;

  select u.role, public.sec_is_active(u.id)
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

CREATE OR REPLACE FUNCTION public.self_force_username(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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

  select u.org_owner_id, u.role, public.sec_is_active(u.id), u.pw_must_change, u.username
    into v_org, v_role, v_active, v_pw_must_change, v_old_username
    from public.app_users u
   where u.id = v_uid
   limit 1;

  if not found
     or v_active is not true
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

alter policy dal_select on public.doc_audit_log
  using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = doc_audit_log.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text]))))));

alter policy kdee_delete on public.kpi_doc_editor_emails
  using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_editor_emails.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

alter policy kdee_insert on public.kpi_doc_editor_emails
  with check ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_editor_emails.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

alter policy kdee_select on public.kpi_doc_editor_emails
  using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_editor_emails.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

alter policy kdee_update on public.kpi_doc_editor_emails
  using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_editor_emails.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))))
  with check ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_editor_emails.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

alter policy kdo_delete on public.kpi_doc_owners
  using ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_owners.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

alter policy kdo_insert on public.kpi_doc_owners
  with check ((EXISTS ( SELECT 1
   FROM dr_me() m(org_owner_id, role, nurse_id)
  WHERE ((m.org_owner_id = kpi_doc_owners.org_owner_id) AND (m.role = ANY (ARRAY['admin'::text, 'head'::text, 'deputy'::text]))))));

alter table public.username_directory force row level security;

commit;
