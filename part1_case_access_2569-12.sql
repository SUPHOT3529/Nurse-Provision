-- ═══════════════════════════════════════════════════════════════════════════
-- Part 1 Patient Case Access Control & RLS Migration (Task 4 — 2569-12)
-- ไฟล์: Nurse-Provision/part1_case_access_2569-12.sql
-- เป้าหมาย: Supabase ของ Part 1 (SUPHOT3529/Hospital)
-- คุณสมบัติ: Idempotent (รันซ้ำได้ปลอดภัย) · ไม่แก้ setup.sql · ไม่ลบข้อมูลเดิม
-- ลำดับ Deploy: รันไฟล์ SQL นี้ให้สำเร็จก่อน แล้วจึงอัปโหลด Hospital/index.html (.875)
-- ═══════════════════════════════════════════════════════════════════════════

-- ── 3.1 ตารางผู้รับผิดชอบเอกสาร (kpi_doc_owners) และตารางจับคู่ภาวะ (kpi_perm_disease_map) ──
create table if not exists public.kpi_doc_owners (
  org_owner_id text not null,
  perm_key     text not null,
  nurse_id     text not null,
  updated_by   uuid default auth.uid(),
  updated_at   timestamptz not null default now(),
  primary key (org_owner_id, perm_key, nurse_id)
);

create index if not exists kpi_doc_owners_org_nurse
  on public.kpi_doc_owners (org_owner_id, nurse_id);

alter table public.kpi_doc_owners enable row level security;
alter table public.kpi_doc_owners force row level security;

revoke all on table public.kpi_doc_owners from public, anon, authenticated;
grant select, insert, delete on table public.kpi_doc_owners to authenticated;

drop policy if exists kdo_select on public.kpi_doc_owners;
create policy kdo_select on public.kpi_doc_owners
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_owners.org_owner_id
    )
  );

drop policy if exists kdo_insert on public.kpi_doc_owners;
create policy kdo_insert on public.kpi_doc_owners
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_owners.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

drop policy if exists kdo_delete on public.kpi_doc_owners;
create policy kdo_delete on public.kpi_doc_owners
  for delete to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = kpi_doc_owners.org_owner_id
        and m.role in ('admin', 'head', 'deputy', 'superadmin')
    )
  );

-- ตารางจับคู่ perm_key ↔ ค่าใน pi_records.diseases ทั้ง 7 ภาวะ (อ้างอิง KPI_COND_CATALOG & KPI_BUILTIN_DZ)
-- หมายเหตุ: 'pi' หมายถึงเคสแผลกดทับ (bi is not null หรือ braden is not null หรือ old_src <> 'ไม่มี' หรือ new_status = 'เกิด' หรือ diseases ? 'pi')
create table if not exists public.kpi_perm_disease_map (
  perm_key   text primary key,
  disease_id text not null,
  label      text not null
);

alter table public.kpi_perm_disease_map enable row level security;
alter table public.kpi_perm_disease_map force row level security;

revoke all on table public.kpi_perm_disease_map from public, anon, authenticated;
grant select on table public.kpi_perm_disease_map to authenticated;

drop policy if exists kpdm_select on public.kpi_perm_disease_map;
create policy kpdm_select on public.kpi_perm_disease_map
  for select to authenticated
  using (true);

insert into public.kpi_perm_disease_map (perm_key, disease_id, label) values
  ('pi',        'pi',         'แผลกดทับ (HAPI — bi/braden/old_src<>ไม่มี/new_status=เกิด)'),
  ('_stroke',   '_stroke',    'โรคหลอดเลือดสมอง (Stroke HA)'),
  ('_stemi',    '_stemi',     'กล้ามเนื้อหัวใจขาดเลือด (STEMI / ACS)'),
  ('pc',        '_pc',        'การดูแลแบบประคับประคอง (Palliative Care)'),
  ('sepsis',    '_sepsis',    'ภาวะติดเชื้อในกระแสเลือด (Sepsis)'),
  ('dm',        '_dm',        'โรคเบาหวาน (DM · Hypo/Hyperglycemia)'),
  ('phlebitis', '_phlebitis', 'หลอดเลือดดำอักเสบ (Phlebitis ระดับ 3–5)')
on conflict (perm_key) do update
  set disease_id = excluded.disease_id,
      label      = excluded.label;

-- ── 3.2 ฟังก์ชันตัดสินสิทธิ์ (security definer, stable, search_path = public) ──
create or replace function public.pi_effective_owner(r public.pi_records)
returns text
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
  if v_tt is not null and jsonb_typeof(v_tt) = 'object' then
    v_from := nullif(btrim(v_tt ->> 'from'), '');
    v_utxt := nullif(btrim(v_tt ->> 'untilAt'), '');
    if v_from is not null and v_utxt is not null then
      begin
        v_until := v_utxt::timestamptz;
      exception when others then
        v_until := null;
      end;
      -- หากโอนชั่วคราวหมดอายุแล้ว แม้ยังไม่ถูกคืนอัตโนมัติ ให้ถือว่าเจ้าของที่แท้จริงคือ tempTransfer.from
      if v_until is null or v_until <= now() then
        return v_from;
      end if;
    end if;
  end if;
  return r.nurse_id;
end
$fn$;

create or replace function public.pi_can_edit(r public.pi_records)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $fn$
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

  -- D1: ผู้บริหารเห็นและแก้ได้ทุกเคสในองค์กรเดียวกัน
  if v_role in ('admin', 'head', 'deputy', 'superadmin') then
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

  -- เจ้าของเดิมระหว่างโอนชั่วคราว (หรือเมื่อโอนชั่วคราวหมดอายุแล้ว) ยังเห็นและแก้ได้เสมอ
  if v_from is not null and v_from = v_nid then
    return true;
  end if;

  -- เจ้าของปัจจุบัน หรือผู้รับโอนชั่วคราวที่ยังไม่หมดอายุ (untilAt > now())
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
$fn$;

create or replace function public.pi_can_view(r public.pi_records)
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
  v_dz   jsonb;
  v_is_pi boolean;
begin
  if public.pi_can_edit(r) then
    return true;
  end if;

  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null or v_org <> r.org_owner_id or v_nid is null or v_nid = '' then
    return false;
  end if;

  v_dz := coalesce(r.diseases, '[]'::jsonb);
  v_is_pi := (
    r.bi is not null
    or r.braden is not null
    or coalesce(r.old_src, 'ไม่มี') <> 'ไม่มี'
    or r.new_status = 'เกิด'
    or (jsonb_typeof(v_dz) = 'array' and v_dz ? 'pi')
  );

  -- D6: พยาบาลผู้รับผิดชอบเอกสารเห็นทุกเคสของภาวะที่ตนรับผิดชอบ (อ่านอย่างเดียว)
  return exists (
    select 1
      from public.kpi_doc_owners o
     where o.org_owner_id = r.org_owner_id
       and o.nurse_id = v_nid
       and (
         (o.perm_key = 'pi' and v_is_pi)
         or exists (
           select 1
             from public.kpi_perm_disease_map pm
            where pm.perm_key = o.perm_key
              and pm.perm_key <> 'pi'
              and jsonb_typeof(v_dz) = 'array'
              and v_dz ? pm.disease_id
         )
       )
  );
end
$fn$;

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
  v_eff  text;
begin
  select m.org_owner_id, m.role, m.nurse_id
    into v_org, v_role, v_nid
    from public.dr_me() m
   limit 1;

  if v_org is null or v_org <> r.org_owner_id then
    return false;
  end if;

  if v_role in ('admin', 'head', 'deputy', 'superadmin') then
    return true;
  end if;

  if v_nid is null or v_nid = '' then
    return false;
  end if;

  v_eff := public.pi_effective_owner(r);
  return v_eff is not null and v_eff = v_nid;
end
$fn$;

revoke all on function public.pi_effective_owner(public.pi_records) from public, anon;
grant execute on function public.pi_effective_owner(public.pi_records) to authenticated;

revoke all on function public.pi_can_edit(public.pi_records) from public, anon;
grant execute on function public.pi_can_edit(public.pi_records) to authenticated;

revoke all on function public.pi_can_view(public.pi_records) from public, anon;
grant execute on function public.pi_can_view(public.pi_records) to authenticated;

revoke all on function public.pi_can_delete(public.pi_records) from public, anon;
grant execute on function public.pi_can_delete(public.pi_records) to authenticated;

-- ── 3.3 RLS ใหม่บน pi_records และ pi_daily ──
alter table public.pi_records enable row level security;
alter table public.pi_records force row level security;

drop policy if exists pi_select on public.pi_records;
create policy pi_select on public.pi_records
  for select to authenticated
  using (public.pi_can_view(pi_records));

drop policy if exists pi_insert on public.pi_records;
create policy pi_insert on public.pi_records
  for insert to authenticated
  with check (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = pi_records.org_owner_id
    )
  );

drop policy if exists pi_update on public.pi_records;
create policy pi_update on public.pi_records
  for update to authenticated
  using (public.pi_can_edit(pi_records))
  with check (public.pi_can_edit(pi_records));

drop policy if exists pi_delete on public.pi_records;
create policy pi_delete on public.pi_records
  for delete to authenticated
  using (public.pi_can_delete(pi_records));

alter table public.pi_daily enable row level security;
alter table public.pi_daily force row level security;

drop policy if exists pd_select on public.pi_daily;
create policy pd_select on public.pi_daily
  for select to authenticated
  using (
    exists (
      select 1 from public.pi_records r
      where r.id = pi_daily.record_id
        and r.org_owner_id = pi_daily.org_owner_id
        and public.pi_can_view(r)
    )
  );

drop policy if exists pd_insert on public.pi_daily;
create policy pd_insert on public.pi_daily
  for insert to authenticated
  with check (
    exists (
      select 1 from public.pi_records r
      where r.id = pi_daily.record_id
        and r.org_owner_id = pi_daily.org_owner_id
        and public.pi_can_edit(r)
    )
  );

drop policy if exists pd_update on public.pi_daily;
create policy pd_update on public.pi_daily
  for update to authenticated
  using (
    exists (
      select 1 from public.pi_records r
      where r.id = pi_daily.record_id
        and r.org_owner_id = pi_daily.org_owner_id
        and public.pi_can_edit(r)
    )
  )
  with check (
    exists (
      select 1 from public.pi_records r
      where r.id = pi_daily.record_id
        and r.org_owner_id = pi_daily.org_owner_id
        and public.pi_can_edit(r)
    )
  );

drop policy if exists pd_delete on public.pi_daily;
create policy pd_delete on public.pi_daily
  for delete to authenticated
  using (
    exists (
      select 1 from public.pi_records r
      where r.id = pi_daily.record_id
        and r.org_owner_id = pi_daily.org_owner_id
        and public.pi_can_edit(r)
    )
  );

-- ── 3.4 Trigger ป้องกันการปลอมสิทธิ์ (nurse_id / tempTransfer / transfers) ──
create or replace function public.pi_guard_ownership()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_org  text;
  v_role text;
  v_nid  text;
begin
  -- อนุญาตเมื่อรันผ่าน RPC โอนเคส หรือรันโดยผู้ดูแลระบบฐานข้อมูลโดยตรง (auth.uid() is null)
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
    -- D2: พยาบาลทั่วไปที่เพิ่มเคสคนแรก = เจ้าของเคสเสมอ ห้ามปลอม nurse_id หรือ tempTransfer
    if v_role not in ('admin', 'head', 'deputy', 'superadmin') then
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
$fn$;

drop trigger if exists pi_records_guard_ownership on public.pi_records;
create trigger pi_records_guard_ownership
  before insert or update on public.pi_records
  for each row execute function public.pi_guard_ownership();

-- ── 3.5 RPCs: pi_transfer, pi_auto_return, pi_ward_summary, kpi_doc_owners_set ──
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
  v_org      text;
  v_role     text;
  v_nid      text;
  v_actor    text;
  v_rec      public.pi_records;
  v_hp       jsonb;
  v_tt       jsonb;
  v_xfers    jsonb;
  v_orig     text;
  v_mode     text;
  v_to       text;
  v_why      text;
  v_reason   text;
  v_to_ok    boolean;
  v_to_name  text;
  v_orig_nm  text;
  v_out      public.pi_records;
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

  if not public.pi_can_edit(v_rec) then
    raise exception 'forbidden_transfer';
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

  return v_out;
end
$fn$;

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

  return v_cnt;
end
$fn$;

-- D5: ยอดรวมทั้งหอสำหรับกราฟภาพรวม KPI และสรุปตัวชี้วัด — คืนเฉพาะตัวเลขรวม ห้ามมี pt_name, hn, an, id, nurse_id
create or replace function public.pi_ward_summary(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v_org     text;
  v_lo      date := coalesce(p_from, date_trunc('month', current_date)::date);
  v_hi      date := coalesce(p_to, (date_trunc('month', current_date) + interval '1 month - 1 day')::date);
  v_today   date := (now() at time zone 'Asia/Bangkok')::date;
  v_cap     date;
  v_cfg     jsonb := '{}'::jsonb;
  v_brk     numeric := 16;
  v_onset_h numeric := 4.5;
  v_bento   jsonb;
  v_pi      jsonb;
  v_hapi    jsonb;
  v_hapi_at jsonb;
  v_stroke  jsonb;
  v_stemi   jsonb;
  v_counts  jsonb;
  v_by_dz   jsonb;
  v_daily   jsonb;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then
    raise exception 'unauthorized';
  end if;

  if v_lo > v_hi then
    v_cap := v_lo;
    v_lo  := v_hi;
    v_hi  := v_cap;
  end if;
  v_cap := least(v_today, v_hi);

  -- อ่านเกณฑ์ตั้งต้นของหอ (Braden risk threshold, Stroke onset hours)
  select coalesce(d.data -> 'kpiCfg', '{}'::jsonb)
    into v_cfg
    from public.nurse_schedule_data d
   where d.user_id::text = v_org
   limit 1;

  if v_cfg is not null then
    if coalesce(v_cfg ->> 'brk', '') ~ '^\d+(\.\d+)?$' then
      v_brk := (v_cfg ->> 'brk')::numeric;
    end if;
    if coalesce(v_cfg -> 'stroke' ->> 'onsetH', '') ~ '^\d+(\.\d+)?$' then
      v_onset_h := (v_cfg -> 'stroke' ->> 'onsetH')::numeric;
    end if;
  end if;

  -- 0) สรุปแถบบน (Bento) + ความครบถ้วนการประเมินรายวันระดับผู้ป่วย (ตรงกับ kpiTopBentoHTML & kpiMonStat)
  with act as (
    select
      id,
      admit_date,
      discharge_date
    from public.pi_records
    where org_owner_id = v_org
      and admit_date <= v_hi
      and (discharge_date is null or discharge_date >= v_lo)
  ),
  mon as (
    select
      a.id,
      a.admit_date,
      a.discharge_date,
      count(d.id)::int as log_cnt
    from act a
    left join public.pi_daily d
      on d.record_id = a.id
     and d.org_owner_id = v_org
     and d.d between v_lo and v_hi
    group by a.id, a.admit_date, a.discharge_date
  )
  select
    jsonb_build_object(
      'active', count(*)::int,
      'adm',    count(*) filter (where admit_date between v_lo and v_hi)::int,
      'dc',     count(*) filter (where discharge_date is not null and discharge_date between v_lo and v_hi)::int,
      'logs',   coalesce(sum(log_cnt), 0)::int,
      'noMon',  count(*) filter (where discharge_date is null and log_cnt = 0)::int
    ),
    jsonb_build_object(
      'done', count(*) filter (where log_cnt > 0)::int,
      'need', count(*)::int,
      'pct',  case when count(*) > 0 then round((count(*) filter (where log_cnt > 0)::numeric / count(*)::numeric) * 100, 1) else null end
    )
  into v_bento, v_daily
  from mon;

  -- 1) ตัวชี้วัดแผลกดทับ (PI / HAPI) — ตรงกับ kpiCalc(ym) และ kpiHapiFY()
  with base as (
    select
      admit_date,
      discharge_date,
      bi,
      braden,
      old_src,
      watched,
      prevent,
      new_status,
      new_date,
      case when new_stage = 'DTI' then 'DTPI' else new_stage end as norm_stage,
      coalesce(hapi, '{}'::jsonb) as hapi,
      (admit_date <= v_hi and (discharge_date is null or discharge_date >= v_lo)) as is_active,
      (admit_date between v_lo and v_hi) as is_adm,
      (braden is not null and braden <= v_brk) as is_risk,
      (old_src = 'บ้าน' or coalesce(nullif(btrim(coalesce(hapi ->> 'ex', '')), ''), '0') not in ('0', 'false')) as is_excl,
      case
        when new_status = 'เกิด' then new_date
        when new_status = 'ไม่เกิด' then discharge_date
        else null
      end as end_d
    from public.pi_records
    where org_owner_id = v_org
      and (
        admit_date <= v_hi
        and (discharge_date is null or discharge_date >= v_lo or (new_date between v_lo and v_hi))
      )
  ),
  pdays_calc as (
    select
      coalesce(sum(
        case
          when is_active and greatest(admit_date, v_lo) <= least(coalesce(discharge_date, v_cap), v_cap) then
            case
              when discharge_date is not null and discharge_date <= v_cap then
                greatest(1, (discharge_date - greatest(admit_date, v_lo)))
              else
                (v_cap - greatest(admit_date, v_lo)) + 1
            end
          else 0
        end
      ), 0)::int as pdays,
      coalesce(sum(
        case
          when is_active and not is_excl and is_risk and greatest(admit_date, v_lo) <= least(coalesce(discharge_date, v_cap), v_cap) then
            greatest(0, (least(coalesce(discharge_date, v_cap), v_cap) - greatest(admit_date, v_lo))
              + case when discharge_date is not null and discharge_date <= v_cap then 0 else 1 end)
          else 0
        end
      ), 0)::int as hapi_rd
    from base
  ),
  agg as (
    select
      count(*) filter (where is_adm)::int as n_adm,
      count(*) filter (where is_adm and is_risk)::int as n_risk,
      count(*) filter (where is_active)::int as n_active,
      count(*) filter (where is_active and new_status = 'ติดตามอยู่')::int as n_follow,
      count(*) filter (where is_adm and old_src = 'บ้าน')::int as n_home,
      count(*) filter (where is_adm and old_src = 'รพ.อื่น')::int as n_other,
      count(*) filter (where is_adm and old_src = 'หน่วยงานอื่นใน รพ.')::int as n_unit,
      count(*) filter (where new_status = 'เกิด' and new_date between v_lo and v_hi)::int as n_new,
      count(*) filter (where is_adm and is_risk and watched is distinct from false)::int as n_watched,
      count(*) filter (where is_adm and is_risk and prevent = 'ครบ')::int as n_prevent,
      count(*) filter (where is_risk and new_status <> 'ติดตามอยู่' and end_d between v_lo and v_hi)::int as n_ended,
      count(*) filter (where is_risk and new_status = 'เกิด' and end_d between v_lo and v_hi)::int as n_ended_new,
      count(*) filter (where is_risk and new_status = 'ไม่เกิด' and end_d between v_lo and v_hi)::int as n_ended_ok,
      count(*) filter (where new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage in ('2','3','4','Unstageable','DTPI'))::int as n_severe,
      -- HAPI FY monthly row
      count(*) filter (where is_active and not is_excl)::int as h_el,
      count(*) filter (where is_active and not is_excl and is_risk)::int as h_rk,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '1')::int as st_1,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '2')::int as st_2,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '3')::int as st_3,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = '4')::int as st_4,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = 'Unstageable')::int as st_u,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = 'DTPI')::int as st_dtpi,
      count(*) filter (where is_active and not is_excl and new_status = 'เกิด' and new_date between v_lo and v_hi and norm_stage = 'MMPI')::int as st_mmpi
    from base
  )
  select
    jsonb_build_object(
      'N',        a.n_adm,
      'risk',     a.n_risk,
      'active',   a.n_active,
      'follow',   a.n_follow,
      'home',     a.n_home,
      'other',    a.n_other,
      'unit',     a.n_unit,
      'newIn',    a.n_new,
      'watched',  a.n_watched,
      'prevent',  a.n_prevent,
      'endedN',   a.n_ended,
      'endedNew', a.n_ended_new,
      'endedOk',  a.n_ended_ok,
      'severe',   a.n_severe,
      'pdays',    p.pdays,
      'rate',     case when p.pdays > 0 then round((a.n_new::numeric / p.pdays::numeric) * 1000, 2) else null end
    ),
    jsonb_build_object(
      'el',  a.h_el,
      'rk',  a.h_rk,
      'rd',  p.hapi_rd,
      'st',  jsonb_build_object(
               '1', a.st_1, '2', a.st_2, '3', a.st_3, '4', a.st_4,
               'Unstageable', a.st_u, 'DTPI', a.st_dtpi, 'MMPI', a.st_mmpi
             ),
      's24', (a.st_2 + a.st_3 + a.st_4),
      'pct', case when a.h_el > 0 then round(((a.st_2 + a.st_3 + a.st_4)::numeric / a.h_el::numeric) * 100, 2) else null end
    )
  into v_pi, v_hapi
  from agg a cross join pdays_calc p;

  -- HAPI ณ วันสำรวจ (สำหรับ kpiHapiAt(d) เมื่อ p_from = p_to)
  select jsonb_build_object(
    'n',   count(*) filter (
             where new_status = 'เกิด'
               and new_date is not null and new_date <= v_lo
               and new_stage in ('2','3','4','Unstageable','DTPI','DTI')
           )::int,
    'den', count(*)::int,
    'pct', case
             when count(*) > 0 then round((
               count(*) filter (
                 where new_status = 'เกิด'
                   and new_date is not null and new_date <= v_lo
                   and new_stage in ('2','3','4','Unstageable','DTPI','DTI')
               )::numeric / count(*)::numeric
             ) * 100, 2)
             else null
           end
  ) into v_hapi_at
  from public.pi_records
  where org_owner_id = v_org
    and admit_date <= v_lo
    and (discharge_date is null or discharge_date > v_lo)
    and coalesce(old_src, '') <> 'บ้าน'
    and coalesce(nullif(btrim(coalesce(coalesce(hapi, '{}'::jsonb) ->> 'ex', '')), ''), '0') in ('0', 'false');

  -- 2) ตัวชี้วัด Stroke HA (34 ข้อ · ตรงกับ kpiStrokeCalcRange(R) ทุกฟิลด์ · กรอง admit_date between v_lo and v_hi)
  with st_act as (
    select count(*)::int as cur_active
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stroke'
      and discharge_date is null
  ),
  st as (
    select
      admit_date,
      discharge_date,
      coalesce(hapi -> 'stroke', '{}'::jsonb) as s,
      coalesce(hapi -> 'dc' ->> 'reason', '') as dc_reason,
      (
        coalesce(hapi -> 'stroke' ->> 'pi2', '') = 'Y'
        or (new_status = 'เกิด' and new_stage in ('2','3','4','Unstageable','DTPI','DTI'))
      ) as eff_pi2,
      case
        when coalesce(hapi -> 'stroke' ->> 'los', '') ~ '^\d+(\.\d+)?$' then (hapi -> 'stroke' ->> 'los')::numeric
        when discharge_date is not null then greatest(1, (discharge_date - admit_date) + 1)::numeric
        else null
      end as eff_los
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stroke'
      and admit_date between v_lo and v_hi
  ),
  st_agg as (
    select
      count(*)::int as n,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)')::int as isch,
      count(*) filter (where s ->> 'type' = 'Hemorrhagic Stroke (I60-I62)')::int as hem,
      count(*) filter (where s ->> 'src' = 'Step-down care (รพ.ชลบุรี)')::int as step,
      count(*) filter (where s ->> 'hist' = 'Recurrent Stroke (เป็นซ้ำ)')::int as rec,
      coalesce(sum(eff_los), 0) as bed_days,
      avg(eff_los) as alos,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and coalesce(s ->> 'onset', '') ~ '^\d+(\.\d+)?$' and (s ->> 'onset')::numeric <= v_onset_h)::int as on45,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA')::int as rtpa,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0)::int as dtn_cnt,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0 and (s ->> 'dtn')::numeric <= 60)::int as dtn60,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0 and (s ->> 'dtn')::numeric <= 45)::int as dtn45,
      avg(case when s ->> 'rtpa' = 'ได้รับยา rt-PA' and coalesce(s ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtn')::numeric > 0 then (s ->> 'dtn')::numeric end) as dtn_avg,
      avg(case when coalesce(s ->> 'dtl', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtl')::numeric > 0 then (s ->> 'dtl')::numeric end) as lab_avg,
      count(*) filter (where s ->> 'rtpa' = 'ได้รับยา rt-PA' and s ->> 'bleed' = 'Y')::int as bleed,
      count(*) filter (where s ->> 'mt' = 'ทำ Mechanical Thrombectomy')::int as mt,
      avg(case when coalesce(s ->> 'dtr', '') ~ '^\d+(\.\d+)?$' and (s ->> 'dtr')::numeric > 0 then (s ->> 'dtr')::numeric end) as ref_avg,
      count(*) filter (where s ->> 'ht' = 'Y')::int as ht,
      count(*) filter (where s ->> 'dm' = 'Y')::int as dm,
      count(*) filter (where s ->> 'ht' = 'Y' and s ->> 'dm' = 'Y')::int as htdm,
      count(*) filter (where s ->> 'hd' = 'Y')::int as hd,
      count(*) filter (where s ->> 'bmi' = 'Y')::int as bmi,
      count(*) filter (where s ->> 'smoke' = 'Y')::int as smoke,
      count(*) filter (where s ->> 'smoke' = 'Y' and s ->> 'quit' = 'Y')::int as quit,
      count(*) filter (where nullif(coalesce(s ->> 'swal', ''), '') is not null and s ->> 'swal' <> 'ไม่ได้คัดกรอง')::int as swal_done,
      count(*) filter (where nullif(coalesce(s ->> 'pt', ''), '') is not null and s ->> 'pt' <> 'มีข้อห้ามทางการแพทย์')::int as pt_elig,
      count(*) filter (where s ->> 'pt' = 'ได้รับกายภาพบำบัด ภายใน 72 ชม.หลังรับไว้')::int as pt_done,
      count(*) filter (where s ->> 'edu' = 'Y')::int as edu,
      count(*) filter (where s ->> 'pneu' = 'Y')::int as pneu,
      count(*) filter (where s ->> 'cauti' = 'Y')::int as cauti,
      count(*) filter (where eff_pi2)::int as pi2,
      count(*) filter (where s ->> 'fall' = 'Y')::int as fall,
      count(*) filter (where s ->> 'type' = 'Ischemic Stroke (I63)' and dc_reason ~* '(เสียชีวิต|Dead)')::int as dead_isch,
      count(*) filter (where s ->> 'palli' = 'Y')::int as palli,
      count(*) filter (where s ->> 'readm' = 'Y')::int as readm,
      count(*) filter (where coalesce(s ->> 'bi0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'bi1', '') ~ '^-?\d+(\.\d+)?$')::int as bi_pair,
      count(*) filter (where coalesce(s ->> 'bi0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'bi1', '') ~ '^-?\d+(\.\d+)?$' and (s ->> 'bi1')::numeric >= (s ->> 'bi0')::numeric)::int as bi_ok,
      count(*) filter (where coalesce(s ->> 'nih0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'nih1', '') ~ '^-?\d+(\.\d+)?$')::int as nih_pair,
      count(*) filter (where coalesce(s ->> 'nih0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'nih1', '') ~ '^-?\d+(\.\d+)?$' and (s ->> 'nih1')::numeric <= (s ->> 'nih0')::numeric)::int as nih_ok,
      count(*) filter (where coalesce(s ->> 'mrs0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'mrs1', '') ~ '^-?\d+(\.\d+)?$')::int as mrs_pair,
      count(*) filter (where coalesce(s ->> 'mrs0', '') ~ '^-?\d+(\.\d+)?$' and coalesce(s ->> 'mrs1', '') ~ '^-?\d+(\.\d+)?$' and (s ->> 'mrs1')::numeric <= (s ->> 'mrs0')::numeric)::int as mrs_ok,
      count(*) filter (where s ->> 'imc' = 'Y' or s ->> 'coc' = 'ส่งเข้า IMC')::int as imc,
      count(*) filter (where discharge_date is not null and not (dc_reason ~* '(เสียชีวิต|Dead)'))::int as dc_alive,
      count(*) filter (where s ->> 'coc' = 'ส่งต่อเยี่ยมบ้าน (COC)')::int as coc_sent,
      count(*) filter (where s ->> 'coc' = 'ส่งต่อเยี่ยมบ้าน (COC)' and s ->> 'cocRep' = 'Y')::int as coc_rep
    from st
  )
  select jsonb_build_object(
    'n',          a.n,
    'active',     sa.cur_active,
    'isch',       a.isch,
    'hem',        a.hem,
    'step',       a.step,
    'rec',        a.rec,
    'bedDays',    round(a.bed_days::numeric, 1),
    'alos',       case when a.alos is not null then round(a.alos::numeric, 2) else null end,
    'on45Pct',    case when a.isch > 0 then round((a.on45::numeric / a.isch::numeric) * 100, 1) else null end,
    'rtpa',       a.rtpa,
    'rtpaPct',    case when a.isch > 0 then round((a.rtpa::numeric / a.isch::numeric) * 100, 1) else null end,
    'dtn60Pct',   case when a.dtn_cnt > 0 then round((a.dtn60::numeric / a.dtn_cnt::numeric) * 100, 1) else null end,
    'dtn45Pct',   case when a.dtn_cnt > 0 then round((a.dtn45::numeric / a.dtn_cnt::numeric) * 100, 1) else null end,
    'dtnAvg',     case when a.dtn_avg is not null then round(a.dtn_avg::numeric, 1) else null end,
    'labAvg',     case when a.lab_avg is not null then round(a.lab_avg::numeric, 1) else null end,
    'bleedPct',   case when a.rtpa > 0 then round((a.bleed::numeric / a.rtpa::numeric) * 100, 1) else null end,
    'mt',         a.mt,
    'refAvg',     case when a.ref_avg is not null then round(a.ref_avg::numeric, 1) else null end,
    'ht',         a.ht,
    'dm',         a.dm,
    'htdm',       a.htdm,
    'hd',         a.hd,
    'bmi',        a.bmi,
    'smoke',      a.smoke,
    'quit',       a.quit,
    'quitPct',    case when a.smoke > 0 then round((a.quit::numeric / a.smoke::numeric) * 100, 1) else null end,
    'swalPct',    case when a.n > 0 then round((a.swal_done::numeric / a.n::numeric) * 100, 1) else null end,
    'ptPct',      case when coalesce(nullif(a.pt_elig, 0), a.n) > 0 then round((a.pt_done::numeric / coalesce(nullif(a.pt_elig, 0), a.n)::numeric) * 100, 1) else null end,
    'eduPct',     case when a.n > 0 then round((a.edu::numeric / a.n::numeric) * 100, 1) else null end,
    'pneu',       a.pneu,
    'cauti',      a.cauti,
    'pi2',        a.pi2,
    'fall',       a.fall,
    'deadIschPct',case when a.isch > 0 then round((a.dead_isch::numeric / a.isch::numeric) * 100, 1) else null end,
    'palli',      a.palli,
    'readm',      a.readm,
    'biPct',      case when a.bi_pair > 0 then round((a.bi_ok::numeric / a.bi_pair::numeric) * 100, 1) else null end,
    'nihPct',     case when a.nih_pair > 0 then round((a.nih_ok::numeric / a.nih_pair::numeric) * 100, 1) else null end,
    'mrsPct',     case when a.mrs_pair > 0 then round((a.mrs_ok::numeric / a.mrs_pair::numeric) * 100, 1) else null end,
    'imc',        a.imc,
    'cocSent',    a.coc_sent,
    'cocPct',     case when coalesce(nullif(a.dc_alive, 0), a.n) > 0 then round((a.coc_sent::numeric / coalesce(nullif(a.dc_alive, 0), a.n)::numeric) * 100, 1) else null end,
    'cocRepPct',  case when a.coc_sent > 0 then round((a.coc_rep::numeric / a.coc_sent::numeric) * 100, 1) else null end
  ) into v_stroke
  from st_agg a cross join st_act sa;

  -- 3) ตัวชี้วัด STEMI / ACS (17 ข้อ · ตรงกับ kpiStemiCalcRange(R) ทุกฟิลด์ · ไม่มี cases/PII)
  with sm_act as (
    select count(*)::int as cur_active
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stemi'
      and discharge_date is null
  ),
  sm as (
    select
      coalesce(hapi -> 'stemi', '{}'::jsonb) as m,
      coalesce(hapi -> 'dc' ->> 'reason', '') as dc_reason
    from public.pi_records
    where org_owner_id = v_org
      and jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array'
      and diseases ? '_stemi'
      and admit_date between v_lo and v_hi
  ),
  sm_agg as (
    select
      count(*)::int as n,
      count(*) filter (where m ->> 'grp' = 'STEMI')::int as stemi,
      count(*) filter (where m ->> 'grp' = 'NSTEMI')::int as nstemi,
      count(*) filter (where m ->> 'grp' = 'Unstable angina')::int as ua,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'gold' = 'Y')::int as gold,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'ekg10' = 'Y')::int as ekg10,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'dx20' = 'Y')::int as dx20,
      count(*) filter (where m ->> 'grp' = 'STEMI' and (m ->> 'dead' = 'Y' or dc_reason ~* '(เสียชีวิต|Dead)'))::int as dead,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'sk' = 'Y')::int as sk,
      avg(case when m ->> 'grp' = 'STEMI' and m ->> 'sk' = 'Y' and coalesce(m ->> 'dtn', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtn')::numeric > 0 then (m ->> 'dtn')::numeric end) as dtn_avg,
      count(*) filter (where m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' <> 'ไม่ได้ทำ')::int as pci,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.ชลบุรี')::int as pci_cb,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.พญาไท')::int as pci_pt,
      count(*) filter (where m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' not in ('ไม่ได้ทำ', 'รพ.ชลบุรี', 'รพ.พญาไท'))::int as pci_oth,
      avg(case when m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' <> 'ไม่ได้ทำ' and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_avg,
      avg(case when m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.ชลบุรี' and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_cb,
      avg(case when m ->> 'grp' = 'STEMI' and m ->> 'pci' = 'รพ.พญาไท' and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_pt,
      avg(case when m ->> 'grp' = 'STEMI' and nullif(coalesce(m ->> 'pci', ''), '') is not null and m ->> 'pci' not in ('ไม่ได้ทำ', 'รพ.ชลบุรี', 'รพ.พญาไท') and coalesce(m ->> 'dtb', '') ~ '^\d+(\.\d+)?$' and (m ->> 'dtb')::numeric > 0 then (m ->> 'dtb')::numeric end) as dtb_oth,
      count(*) filter (where m ->> 'grp' = 'STEMI' and m ->> 'reg' = 'Y')::int as reg_stemi,
      count(*) filter (where m ->> 'grp' = 'Unstable angina' and m ->> 'reg' = 'Y')::int as reg_ua,
      count(*) filter (where m ->> 'grp' = 'NSTEMI' and m ->> 'reg' = 'Y')::int as reg_nstemi,
      count(*) filter (where m ->> 'grp' in ('STEMI', 'NSTEMI') and m ->> 'coc' = 'Y')::int as coc_sn,
      count(*) filter (where m ->> 'grp' in ('STEMI', 'NSTEMI') and m ->> 'vis' = 'Y')::int as vis_sn,
      count(*) filter (where m ->> 'grp' = 'Unstable angina' and m ->> 'coc' = 'Y')::int as coc_ua,
      count(*) filter (where m ->> 'grp' = 'Unstable angina' and m ->> 'vis' = 'Y')::int as vis_ua
    from sm
  )
  select jsonb_build_object(
    'n',         a.n,
    'active',    sa.cur_active,
    'stemi',     a.stemi,
    'nstemi',    a.nstemi,
    'ua',        a.ua,
    'gold',      a.gold,
    'ekg10',     a.ekg10,
    'dx20',      a.dx20,
    'dead',      a.dead,
    'deadPct',   case when a.stemi > 0 then round((a.dead::numeric / a.stemi::numeric) * 100, 1) else null end,
    'sk',        a.sk,
    'dtnAvg',    case when a.dtn_avg is not null then round(a.dtn_avg::numeric, 1) else null end,
    'pci',       a.pci,
    'pciCb',     a.pci_cb,
    'pciPt',     a.pci_pt,
    'pciOth',    a.pci_oth,
    'dtbAvg',    case when a.dtb_avg is not null then round(a.dtb_avg::numeric, 1) else null end,
    'dtbCb',     case when a.dtb_cb  is not null then round(a.dtb_cb::numeric, 1) else null end,
    'dtbPt',     case when a.dtb_pt  is not null then round(a.dtb_pt::numeric, 1) else null end,
    'dtbOth',    case when a.dtb_oth is not null then round(a.dtb_oth::numeric, 1) else null end,
    'regStemi',  a.reg_stemi,
    'regUa',     a.reg_ua,
    'regNstemi', a.reg_nstemi,
    'cocSn',     a.coc_sn,
    'visSn',     a.vis_sn,
    'cocUa',     a.coc_ua,
    'visUa',     a.vis_ua
  ) into v_stemi
  from sm_agg a cross join sm_act sa;

  -- 4) ยอดกลุ่มภาวะทั้งหมดในช่วงเวลา (ตรงกับ kpiGvCnt(R) และ dzn ใน kpiDashAllHTML)
  with dz_exp as (
    select d_id, count(*)::int as cnt
    from public.pi_records r
    cross join lateral jsonb_array_elements_text(
      case when jsonb_typeof(coalesce(r.diseases, '[]'::jsonb)) = 'array' then r.diseases else '[]'::jsonb end
    ) as d_id
    where r.org_owner_id = v_org
      and r.admit_date <= v_hi
      and (r.discharge_date is null or r.discharge_date >= v_lo)
    group by d_id
  )
  select coalesce(jsonb_object_agg(d_id, cnt), '{}'::jsonb) into v_by_dz from dz_exp;

  select jsonb_build_object(
    'pi',        count(*)::int,
    'stroke',    count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_stroke')::int,
    'stemi',     count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_stemi')::int,
    'pc',        count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_pc')::int,
    'sepsis',    count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_sepsis')::int,
    'dm',        count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_dm')::int,
    'phlebitis', count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and diseases ? '_phlebitis')::int,
    'dzActive',  count(*) filter (where jsonb_typeof(coalesce(diseases, '[]'::jsonb)) = 'array' and jsonb_array_length(coalesce(diseases, '[]'::jsonb)) > 0)::int,
    'byDz',      v_by_dz
  ) into v_counts
  from public.pi_records
  where org_owner_id = v_org
    and admit_date <= v_hi
    and (discharge_date is null or discharge_date >= v_lo);

  return jsonb_build_object(
    'from',   v_lo,
    'to',     v_hi,
    'bento',  v_bento,
    'pi',     v_pi,
    'hapi',   v_hapi,
    'hapiAt', v_hapi_at,
    'stroke', v_stroke,
    'stemi',  v_stemi,
    'counts', v_counts,
    'daily',  v_daily
  );
end
$fn$;

create or replace function public.kpi_doc_owners_set(p_perm_key text, p_nurse_ids text[])
returns integer
language plpgsql
security definer
set search_path = public
as $fn$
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

  if v_org is null or v_role not in ('admin', 'head', 'deputy', 'superadmin') then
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
$fn$;

revoke all on function public.pi_transfer(uuid, text, text, timestamptz, text, text) from public, anon;
grant execute on function public.pi_transfer(uuid, text, text, timestamptz, text, text) to authenticated;

revoke all on function public.pi_auto_return() from public, anon;
grant execute on function public.pi_auto_return() to authenticated;

revoke all on function public.pi_ward_summary(date, date) from public, anon;
grant execute on function public.pi_ward_summary(date, date) to authenticated;

revoke all on function public.kpi_doc_owners_set(text, text[]) from public, anon;
grant execute on function public.kpi_doc_owners_set(text, text[]) to authenticated;

-- ── 3.6 ย้ายข้อมูลเดิม (Idempotent) + รายงานเคสที่ nurse_id is null ──
insert into public.kpi_doc_owners (org_owner_id, perm_key, nurse_id)
select distinct
  d.user_id::text as org_owner_id,
  kv.key          as perm_key,
  btrim(nid.val)  as nurse_id
from public.nurse_schedule_data d
cross join lateral jsonb_each(coalesce(d.data -> 'orgInfo' -> 'kpiDocs' -> 'docOwners', '{}'::jsonb)) kv
cross join lateral jsonb_array_elements_text(
  case when jsonb_typeof(kv.value) = 'array' then kv.value else '[]'::jsonb end
) nid(val)
where nullif(btrim(kv.key), '') is not null
  and nullif(btrim(nid.val), '') is not null
on conflict (org_owner_id, perm_key, nurse_id) do nothing;

do $mig$
declare
  v_null_cnt integer;
begin
  select count(*) into v_null_cnt from public.pi_records where nurse_id is null or btrim(nurse_id) = '';
  raise notice '[part1_case_access] migration complete — pi_records with null/empty nurse_id: % (visible to admin/head/deputy/superadmin only until assigned)', v_null_cnt;
end
$mig$;
