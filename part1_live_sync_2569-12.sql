-- ═══════════════════════════════════════════════════════════════════════════
-- Part 1 Live Sync + Account Guard + Security Hardening (รอบ .881)
-- ครอบคลุม: A-01 (D1–D11), A-02b (app_users + username_directory triggers),
--           A-07 (D13: smnc_cfg default false), R-09 (revoke EXECUTE trigger fns)
-- ปลายทาง: Supabase โปรแกรมจัดตารางเวรพยาบาล (mpuvzknihminrxoxkeas)
-- Idempotent: รันซ้ำกี่รอบก็ได้โดยไม่เกิด error
-- ═══════════════════════════════════════════════════════════════════════════

-- ── D1. FORCE ROW LEVEL SECURITY ทั้ง 13 ตาราง (ไม่แตะ username_directory) ──
alter table public.app_users           force row level security;
alter table public.day_request_log     force row level security;
alter table public.day_requests        force row level security;
alter table public.dm_pins             force row level security;
alter table public.nurse_photos        force row level security;
alter table public.nurse_schedule_data force row level security;
alter table public.org_secrets         force row level security;
alter table public.ot_rates            force row level security;
alter table public.rl_hits             force row level security;
alter table public.shift_swaps         force row level security;
alter table public.user_presence       force row level security;
alter table public.user_sessions       force row level security;
alter table public.user_signatures     force row level security;

-- ── D2 + A-02b. sec_guard_app_users() + trigger บน public.app_users ──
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
  -- อนุญาตการทำงานผ่าน service_role / postgres โดยตรง (Edge Function / SQL Editor)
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

    -- A-02b: กรณีแก้ไขแถวของตัวเอง
    if old.id = v_uid then
      if new.role is distinct from old.role
         or new.active is distinct from old.active
         or new.org_owner_id is distinct from old.org_owner_id then
        raise exception 'Forbidden: cannot modify own role, active status, or org_owner_id';
      end if;
      -- อนุญาตให้เปลี่ยน username, display_name, self_edited ของตัวเองได้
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

-- ── A-02b. sec_guard_username_directory() + trigger บน public.username_directory ──
create or replace function public.sec_guard_username_directory()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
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
           and (u.role in ('admin', 'superadmin') or u.id = u.org_owner_id)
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
           and (u.role in ('admin', 'superadmin') or u.id = u.org_owner_id)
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

drop trigger if exists trg_sec_guard_username_directory on public.username_directory;
create trigger trg_sec_guard_username_directory
  before insert or update or delete on public.username_directory
  for each row execute function public.sec_guard_username_directory();

-- ── D3. ลบ sec_rate_limit ที่เสียและไม่มีผู้เรียก ──
drop function if exists public.sec_rate_limit(text, integer, integer);

-- ── D4. dept_storage_summary() ตามนิยาม live + ACL ──
create or replace function public.dept_storage_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_org          uuid;
  v_org_txt      text;
  v_payload_b    bigint := 0;
  v_updated_at   timestamptz := null;
  v_photo_b      bigint := 0;
  v_photo_cnt    bigint := 0;
  v_req_cnt      bigint := 0;
  v_swap_cnt     bigint := 0;
  v_drlog_cnt    bigint := 0;
  v_pi_cnt       bigint := 0;
  v_wf_cnt       bigint := 0;
  v_audit_cnt    bigint := 0;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated';
  end if;

  v_org := coalesce(public.my_org_owner_id(), auth.uid());
  if not public.is_org_manager(v_org) then
    raise exception 'not_allowed';
  end if;
  v_org_txt := v_org::text;

  select coalesce(octet_length(data::text), 0), updated_at
    into v_payload_b, v_updated_at
    from public.nurse_schedule_data
   where user_id = v_org
   limit 1;

  select coalesce(sum(octet_length(photo)), 0), count(*)
    into v_photo_b, v_photo_cnt
    from public.nurse_photos
   where org_owner_id = v_org;

  select count(*) into v_req_cnt   from public.day_requests    where org_owner_id = v_org_txt;
  select count(*) into v_swap_cnt  from public.shift_swaps     where org_owner_id = v_org_txt;
  select count(*) into v_drlog_cnt from public.day_request_log where org_owner_id = v_org_txt;
  select count(*) into v_pi_cnt    from public.pi_records      where org_owner_id = v_org_txt;
  select count(*) into v_wf_cnt    from public.ward_files      where org_owner_id = v_org_txt and deleted_at is null;
  select count(*) into v_audit_cnt from public.doc_audit_log   where org_owner_id = v_org_txt;

  return jsonb_build_object(
    'payload_bytes',    coalesce(v_payload_b, 0),
    'photo_bytes',      coalesce(v_photo_b, 0),
    'photo_count',      coalesce(v_photo_cnt, 0),
    'req_count',        coalesce(v_req_cnt, 0),
    'swap_count',       coalesce(v_swap_cnt, 0),
    'drlog_count',      coalesce(v_drlog_cnt, 0),
    'pi_count',         coalesce(v_pi_cnt, 0),
    'ward_files_count', coalesce(v_wf_cnt, 0),
    'doc_audit_count',  coalesce(v_audit_cnt, 0),
    'updated_at',       v_updated_at
  );
end;
$function$;

revoke all on function public.dept_storage_summary() from public, anon;
grant execute on function public.dept_storage_summary() to authenticated, service_role;

-- ── D5. dm_pin_set() ตามนิยาม live (ปฏิเสธ PIN อ่อน + ลบ retention.pin) ──
create or replace function public.dm_pin_set(p_old text, p_new text)
returns json
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_org  text;
  v_role text;
  v_has  boolean;
begin
  select m.org_owner_id, m.role into v_org, v_role from public.dr_me() m;
  if v_org is null or v_role not in ('admin', 'head', 'deputy') then
    raise exception 'not_allowed';
  end if;

  perform public.rl_hit('pinset', 5, 600);

  if coalesce(p_new, '') !~ '^[0-9]{6}$'
     or p_new in ('123456', '654321', '012345', '123123')
     or p_new ~ '^([0-9])\1{5}$' then
    raise exception 'bad_pin';
  end if;

  v_has := exists (select 1 from public.dm_pins where org_owner_id = v_org::uuid)
        or exists (
          select 1 from public.nurse_schedule_data d
           where d.user_id::text = v_org
             and coalesce(d.data -> 'retention' ->> 'pin', '') <> ''
        );

  if v_has and not public.dm_pin_ok(v_org, p_old) then
    raise exception 'wrong_pin';
  end if;

  insert into public.dm_pins (org_owner_id, hash, set_at)
  values (v_org::uuid, extensions.crypt(p_new, extensions.gen_salt('bf', 8)), now())
  on conflict (org_owner_id) do update
    set hash = excluded.hash, set_at = now();

  -- ลบแฮช PIN แบบเก่าออกจากก้อน JSON เมื่อมีการตั้งรหัสใหม่
  update public.nurse_schedule_data d
     set data = d.data #- '{retention,pin}'
   where d.user_id::text = v_org
     and jsonb_typeof(d.data -> 'retention') = 'object'
     and d.data -> 'retention' ? 'pin';

  return json_build_object('ok', true);
end;
$function$;

-- ── D6. nsd_get() ตามนิยาม live (ตัด orgInfo.gdrive.token และ retention.pin จากพยาบาล) ──
create or replace function public.nsd_get(p_ts_only boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_data jsonb;
  v_ts   timestamptz;
  d      jsonb;
begin
  if auth.uid() is null then
    raise exception 'not_member';
  end if;

  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m;

  if v_org is null then
    if public.org_exists(auth.uid()) then
      v_org  := auth.uid()::text;
      v_role := 'admin';
    else
      raise exception 'not_member';
    end if;
  end if;

  select x.data, x.updated_at
    into v_data, v_ts
    from public.nurse_schedule_data x
   where x.user_id::text = v_org
   limit 1;

  if v_data is null then
    return null;
  end if;

  if p_ts_only then
    return jsonb_build_object('updated_at', v_ts);
  end if;

  if v_role in ('admin', 'head', 'deputy') then
    return jsonb_build_object('data', v_data, 'updated_at', v_ts);
  end if;

  d := v_data;
  d := jsonb_set(d, '{otRed}', coalesce((
      select jsonb_object_agg(e.key, e.value)
      from jsonb_each(case when jsonb_typeof(d -> 'otRed') = 'object' then d -> 'otRed' else '{}'::jsonb end) e
      where v_nid is not null and substring(split_part(e.key, '|', 2) from '^(.*)-[0-9]+$') = v_nid
    ), '{}'::jsonb));
  d := jsonb_set(d, '{otSchedule}', coalesce((
      select jsonb_object_agg(e.key, e.value)
      from jsonb_each(case when jsonb_typeof(d -> 'otSchedule') = 'object' then d -> 'otSchedule' else '{}'::jsonb end) e
      where v_nid is not null and substring(split_part(e.key, '|', 2) from '^(.*)-[0-9]+$') = v_nid
    ), '{}'::jsonb));
  d := jsonb_set(d, '{festOT}', coalesce((
      select jsonb_object_agg(e.key, e.value)
      from jsonb_each(case when jsonb_typeof(d -> 'festOT') = 'object' then d -> 'festOT' else '{}'::jsonb end) e
      where v_nid is not null and substring(split_part(e.key, '|', 2) from '^(.*)-[0-9]+$') = v_nid
    ), '{}'::jsonb));
  d := jsonb_set(d, '{headRedOrder}', coalesce((
      select jsonb_object_agg(e.key, e.value)
      from jsonb_each(case when jsonb_typeof(d -> 'headRedOrder') = 'object' then d -> 'headRedOrder' else '{}'::jsonb end) e
      where e.key not like 'sig|%' or (v_nid is not null and split_part(e.key, '|', 2) = v_nid)
    ), '{}'::jsonb));

  if jsonb_typeof(d #> '{orgInfo,gdrive}') = 'object' then
    d := d #- '{orgInfo,gdrive,token}';
  end if;

  if jsonb_typeof(d -> 'retention') = 'object' then
    d := d #- '{retention,pin}';
  end if;

  d := d || '{"__filtered": true}'::jsonb;
  return jsonb_build_object('data', d, 'updated_at', v_ts);
end;
$function$;

-- ── D7 + D8. pi_touch() ฉบับเข้ม (SECURITY DEFINER + ล็อก org/created_by/created_at)
--    รองรับทั้ง pi_records และ pi_daily (pi_daily ไม่มีคอลัมน์ updated_by/created_at) ──
create or replace function public.pi_touch()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.updated_at := now();
  if tg_table_name = 'pi_records' then
    new.updated_by := auth.uid();
    if tg_op = 'UPDATE' then
      new.org_owner_id := old.org_owner_id;
      new.created_by := old.created_by;
      new.created_at := old.created_at;
    end if;
  elsif tg_op = 'UPDATE' then
    new.org_owner_id := old.org_owner_id;
    new.created_by := old.created_by;
  end if;
  return new;
end
$$;

drop trigger if exists trg_pi_records_touch on public.pi_records;
drop trigger if exists trg_pi_daily_touch on public.pi_daily;
create trigger trg_pi_daily_touch
  before update on public.pi_daily
  for each row execute function public.pi_touch();

-- ── D9. policy ward_files.wf_update ตาม live (admin/head/deputy) ──
drop policy if exists wf_update on public.ward_files;
create policy wf_update on public.ward_files
  for update to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
       where m.org_owner_id = ward_files.org_owner_id
         and m.role = any (array['admin'::text, 'head'::text, 'deputy'::text])
    )
  )
  with check (
    exists (
      select 1 from public.dr_me() m
       where m.org_owner_id = ward_files.org_owner_id
         and m.role = any (array['admin'::text, 'head'::text, 'deputy'::text])
    )
  );

-- ── D10. grant ward_files -> authenticated (เอา DELETE ออก ใช้ soft delete) ──
revoke delete on public.ward_files from authenticated;

-- ── D11. index ตาม live 3 ตัว + ลบ index ซ้ำซ้อน 2 ตัว ──
create index if not exists idx_pi_daily_org_date
  on public.pi_daily using btree (org_owner_id, d desc);
create index if not exists idx_doc_audit_log_org_created
  on public.doc_audit_log using btree (org_owner_id, created_at desc);
create index if not exists idx_ward_files_org_updated
  on public.ward_files using btree (org_owner_id, updated_at desc)
  where (deleted_at is null);

drop index if exists public.idx_pi_records_org_admit;
drop index if exists public.ux_ward_files_org_drive;

-- ── D13 (A-07). smnc_cfg default เป็น false ทั้งสองคอลัมน์ (ไม่แตะค่าในแถวที่มีอยู่) ──
alter table public.smnc_cfg
  alter column allow_apply set default false,
  alter column allow_wipe set default false;

-- ── R-09. revoke EXECUTE ฟังก์ชัน trigger จาก public, anon, authenticated ──
revoke execute on function
  public.sec_guard_app_users(),
  public.sec_guard_username_directory(),
  public.pi_guard_ownership(),
  public.pi_touch()
from public, anon, authenticated;
