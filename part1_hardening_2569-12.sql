-- ═══════════════════════════════════════════════════════════════════════════
-- Part 1 Security Hardening Migration (Phase 1 — 2569-12)
-- ไฟล์: Nurse-Provision/part1_hardening_2569-12.sql
-- เป้าหมาย: Supabase ของ Part 1 (SUPHOT3529/Hospital)
-- คุณสมบัติ: รันซ้ำได้ปลอดภัย (Idempotent) · ไม่ลบหรือไม่กระทบข้อมูลที่หอใช้งานอยู่
-- หมายเหตุ:
--   - งาน 3 (smnc_exec) และ งาน 4 (pi_records / pi_daily select) พักไว้รอคำตัดสินใจเจ้าของโปรเจกต์
--   - login_email (anon) ยังไม่แก้ไขในไฟล์นี้ รอผู้ตรวจทานอนุมัติแนวทาง RPC ล็อกอินฝั่งเซิร์ฟเวอร์
-- ═══════════════════════════════════════════════════════════════════════════

-- 1) ตาราง doc_audit_log (Append-Only Audit Log ตรงตามคอลัมน์ที่ Hospital/index.html ใช้งานจริง)
create table if not exists public.doc_audit_log (
  id bigserial primary key,
  org_owner_id text not null,
  actor_uid uuid not null default auth.uid(),
  actor_name text,
  action text not null,
  category text,
  filename text,
  ok boolean not null default true,
  detail text,
  created_at timestamptz not null default now()
);
create index if not exists doc_audit_log_org_at
  on public.doc_audit_log (org_owner_id, created_at desc);

alter table public.doc_audit_log enable row level security;
alter table public.doc_audit_log force row level security;

revoke all on table public.doc_audit_log from public, anon, authenticated;
grant select, insert on table public.doc_audit_log to authenticated;
grant usage, select on sequence public.doc_audit_log_id_seq to authenticated;

drop policy if exists dal_insert on public.doc_audit_log;
create policy dal_insert on public.doc_audit_log
  for insert to authenticated
  with check (
    actor_uid = auth.uid()
    and exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = doc_audit_log.org_owner_id
    )
  );

drop policy if exists dal_select on public.doc_audit_log;
create policy dal_select on public.doc_audit_log
  for select to authenticated
  using (
    exists (
      select 1 from public.dr_me() m
      where m.org_owner_id = doc_audit_log.org_owner_id
        and m.role in ('admin', 'head', 'superadmin')
    )
  );
-- จงใจไม่สร้าง policy UPDATE / DELETE เพื่อให้ Audit Log แก้ไขหรือลบไม่ได้จากฝั่ง Client

-- 2) ถอนสิทธิ์อันตราย (TRUNCATE / TRIGGER / REFERENCES) จาก authenticated และ anon บนทุกตารางใน schema public
revoke truncate, trigger, references on all tables in schema public from authenticated, anon;

-- 3) ปิดช่องโหว่ rl_hit: เมื่อไม่มีทั้ง auth.uid() และ x-forwarded-for ให้ใช้คีย์ 'anon-noip' ร่วมกัน (ห้ามปล่อยผ่านไม่จำกัด)
create or replace function public.rl_hit(p_fn text, p_max integer, p_secs integer)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_who text;
  v_n int;
begin
  v_who := coalesce(
    auth.uid()::text,
    nullif(btrim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1)), ''),
    'anon-noip'
  );
  if random() < 0.02 then
    delete from public.rl_hits where at < now() - interval '1 day';
  end if;
  select count(*) into v_n
    from public.rl_hits
   where k = p_fn || '|' || v_who
     and at > now() - make_interval(secs => p_secs);
  if v_n >= p_max then
    raise exception 'rate_limited';
  end if;
  insert into public.rl_hits (k) values (p_fn || '|' || v_who);
end
$function$;

revoke all on function public.rl_hit(p_fn text, p_max integer, p_secs integer) from public, anon, authenticated;
grant execute on function public.rl_hit(p_fn text, p_max integer, p_secs integer) to service_role;
