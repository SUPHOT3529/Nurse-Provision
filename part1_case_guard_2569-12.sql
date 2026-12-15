-- ═══════════════════════════════════════════════════════════════════════════
-- Part 1: F2 + F3 — ปิดช่องโหว่ผู้รับโอนชั่วคราวลบเคส / โอนเคสต่อให้ผู้อื่น
-- ไฟล์: Nurse-Provision/part1_case_guard_2569-12.sql (รอบ .880)
-- เป้าหมาย: Supabase ของ Part 1 (SUPHOT3529/Hospital · mpuvzknihminrxoxkeas)
-- คุณสมบัติ: Idempotent (รันซ้ำได้ปลอดภัย) · ห้ามแก้ไฟล์ SQL เดิม
-- คง perform set_config('app.pi_xfer', 'off', true) จาก .878 ใน pi_transfer และ pi_auto_return
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 1) คำนวณ "เจ้าของถาวร" ของเคส (ไม่เปลี่ยนตามการโอนชั่วคราว) ──
-- โครงสร้าง hapi->'tempTransfer':
--   ขณะโอนชั่วคราว: r.nurse_id = ผู้รับโอนชั่วคราว · r.hapi->'tempTransfer'->>'from' = เจ้าของถาวร
--   หลังโอนถาวร หรือหลังคืนเคส: ลบ key 'tempTransfer' ออกจาก hapi · r.nurse_id = เจ้าของถาวร
create or replace function public.pi_permanent_owner(r public.pi_records)
returns text
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_tt   jsonb;
  v_from text;
begin
  v_tt := coalesce(r.hapi, '{}'::jsonb) -> 'tempTransfer';
  if v_tt is not null and jsonb_typeof(v_tt) = 'object' then
    v_from := nullif(btrim(v_tt ->> 'from'), '');
    if v_from is not null then
      return v_from;
    end if;
  end if;
  return nullif(btrim(r.nurse_id), '');
end
$fn$;

-- ── 2) ตรวจว่ามีการโอนชั่วคราวที่ยังไม่หมดเวลาค้างอยู่หรือไม่ ──
-- หาก untilAt หมดเวลาแล้ว (<= now()) หรือรูปแบบวันที่ไม่ถูกต้อง แม้ pi_auto_return ยังไม่ทำงาน ให้ถือว่าไม่ค้าง (false)
create or replace function public.pi_has_active_temp_transfer(r public.pi_records)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_tt    jsonb;
  v_from  text;
  v_utxt  text;
  v_until timestamptz;
begin
  v_tt := coalesce(r.hapi, '{}'::jsonb) -> 'tempTransfer';
  if v_tt is null or jsonb_typeof(v_tt) <> 'object' then
    return false;
  end if;

  v_from := nullif(btrim(v_tt ->> 'from'), '');
  v_utxt := nullif(btrim(v_tt ->> 'untilAt'), '');
  if v_from is null or v_utxt is null then
    return false;
  end if;

  begin
    v_until := v_utxt::timestamptz;
  exception when others then
    return false;
  end;

  return v_until is not null and v_until > now();
end
$fn$;

-- ── 3) F2: pi_can_delete — ผู้บริหารลบได้เสมอ · พยาบาลลบได้เฉพาะเจ้าของถาวรและไม่มีโอนชั่วคราวค้างอยู่ ──
create or replace function public.pi_can_delete(r public.pi_records)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $fn$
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

  -- ผู้บริหารลบได้ทุกสถานะ
  if v_role in ('admin', 'head', 'deputy', 'superadmin') then
    return true;
  end if;

  if v_nid is null or btrim(v_nid) = '' then
    return false;
  end if;

  -- ระหว่างมีการโอนชั่วคราวที่ยังไม่หมดเวลา: ทั้งผู้รับโอนชั่วคราวและเจ้าของเดิม (พยาบาล) ลบไม่ได้
  if public.pi_has_active_temp_transfer(r) then
    return false;
  end if;

  -- ลบได้เฉพาะเจ้าของถาวร
  v_perm := public.pi_permanent_owner(r);
  return v_perm is not null and v_perm = v_nid;
end
$fn$;

-- ── 4) F3: pi_transfer — temp/permanent เฉพาะเจ้าของถาวรหรือผู้บริหาร · return เพิ่มผู้รับโอนชั่วคราวคนปัจจุบัน ──
create or replace function public.pi_transfer(
  p_id     uuid,
  p_mode   text,
  p_to     text default null,
  p_until  timestamptz default null,
  p_reason text default null,
  p_why    text default null
)
returns public.pi_records
language plpgsql
security definer
set search_path = public
as $fn$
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

  v_is_exec := v_role in ('admin', 'head', 'deputy', 'superadmin');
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
    -- mode = 'return': อนุญาตผู้บริหาร, เจ้าของถาวร และผู้รับโอนชั่วคราวคนปัจจุบัน (คืนเคสก่อนกำหนด)
    if not (v_is_exec or v_is_perm or v_is_temp_rcpt) then
      raise exception 'forbidden_transfer';
    end if;
  end if;

  -- ชื่อจริงของผู้โอนจาก app_users (ไม่รับจากเว็บ)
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

    -- ตรวจว่า p_to เป็นพยาบาลในองค์กรเดียวกันจริง (จาก app_users หรือ nurse_schedule_data.nurses)
    select exists (
      select 1 from public.app_users u
       where u.org_owner_id::text = v_org
         and u.nurse_id = v_to
         and coalesce(u.active, true)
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
    -- mode = 'return': เรียกเคสคืนเจ้าของเดิมก่อนครบกำหนด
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
$fn$;

-- ── 5) คง pi_auto_return พร้อมรีเซ็ต app.pi_xfer = 'off' จาก .878 ──
create or replace function public.pi_auto_return()
returns integer
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org text;
  v_cnt integer := 0;
  v_rec record;
  v_hp  jsonb;
  v_tt  jsonb;
  v_xf  jsonb;
  v_frm text;
  v_ut  timestamptz;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then
    return 0;
  end if;

  perform set_config('app.pi_xfer', 'on', true);

  for v_rec in
    select id, nurse_id, hapi
      from public.pi_records
     where org_owner_id = v_org
       and jsonb_typeof(coalesce(hapi, '{}'::jsonb) -> 'tempTransfer') = 'object'
     for update skip locked
  loop
    v_hp  := coalesce(v_rec.hapi, '{}'::jsonb);
    v_tt  := v_hp -> 'tempTransfer';
    v_frm := nullif(btrim(v_tt ->> 'from'), '');
    if v_frm is null then
      continue;
    end if;
    begin
      v_ut := nullif(btrim(v_tt ->> 'untilAt'), '')::timestamptz;
    exception when others then
      v_ut := null;
    end;
    if v_ut is null or v_ut > now() then
      continue;
    end if;

    v_xf := case when jsonb_typeof(v_hp -> 'transfers') = 'array' then v_hp -> 'transfers' else '[]'::jsonb end;
    v_xf := v_xf || jsonb_build_array(
      jsonb_build_object(
        'at',   to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'mode', 'auto_return',
        'from', coalesce(v_rec.nurse_id, v_tt ->> 'to', ''),
        'to',   v_frm,
        'why',  'ครบกำหนดโอนชั่วคราว — คืนเจ้าของเคสเดิมอัตโนมัติ',
        'by',   'ระบบอัตโนมัติ'
      )
    );
    v_hp := jsonb_set(v_hp - 'tempTransfer', '{transfers}', v_xf, true);

    update public.pi_records
       set nurse_id = v_frm,
           hapi     = v_hp
     where id = v_rec.id;

    v_cnt := v_cnt + 1;
  end loop;

  perform set_config('app.pi_xfer', 'off', true);
  return v_cnt;
end
$fn$;

revoke all on function public.pi_permanent_owner(public.pi_records) from public, anon;
grant execute on function public.pi_permanent_owner(public.pi_records) to authenticated;

revoke all on function public.pi_has_active_temp_transfer(public.pi_records) from public, anon;
grant execute on function public.pi_has_active_temp_transfer(public.pi_records) to authenticated;

revoke all on function public.pi_can_delete(public.pi_records) from public, anon;
grant execute on function public.pi_can_delete(public.pi_records) to authenticated;

revoke all on function public.pi_transfer(uuid, text, text, timestamptz, text, text) from public, anon;
grant execute on function public.pi_transfer(uuid, text, text, timestamptz, text, text) to authenticated;

revoke all on function public.pi_auto_return() from public, anon;
grant execute on function public.pi_auto_return() to authenticated;

notify pgrst, 'reload schema';
