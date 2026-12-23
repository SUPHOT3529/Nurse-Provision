-- part1_kpi_p5_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p4_2569-12.sql · รันซ้ำได้ (idempotent)
-- แจ้งเตือนงาน KPI ถึงคนที่ถืองานอยู่ (.928): แอดมิน/หัวหน้าหอ = ทุกคนในหอ · ผู้รับผิดชอบเอกสาร = เฉพาะเจ้าของเคส ในเอกสารของตัวเอง
-- ผู้รับเห็นเฉพาะของตัวเอง ผู้รับผิดชอบเห็นเฉพาะเอกสารของตัวเอง · ส่ง/รับทราบผ่านฟังก์ชันเท่านั้น
-- ไม่แก้และไม่ลบข้อมูลเดิมใด ๆ · ย้อนกลับ: Reference/rollback_part1_kpi_p5.sql
begin;

create table if not exists public.kpi_nudges (
  id           bigint generated always as identity primary key,
  org_owner_id text not null,
  target_nurse text not null,
  perm_key     text not null,
  period_key   text not null check (period_key ~ '^\d{4}-\d{2}$'),
  case_id      text,
  note         text check (char_length(note) <= 200),
  created_by   uuid not null,
  by_nurse     text,
  created_at   timestamptz not null default now(),
  seen_at      timestamptz
);
create index if not exists kpi_nudges_org_i on public.kpi_nudges (org_owner_id, created_at desc);
alter table public.kpi_nudges enable row level security;
alter table public.kpi_nudges force row level security;
revoke all on public.kpi_nudges from public, anon, authenticated;
grant select on public.kpi_nudges to authenticated;
drop policy if exists kng_select on public.kpi_nudges;
create policy kng_select on public.kpi_nudges for select to authenticated using (exists (
  select 1 from public.dr_me() m where m.org_owner_id = kpi_nudges.org_owner_id and (m.nurse_id is not null and m.nurse_id = kpi_nudges.target_nurse))
  or public.kpi_can_read_doc(kpi_nudges.org_owner_id, kpi_nudges.perm_key));

create or replace function public.kpi_nudge_send(p_target text, p_perm_key text, p_period_key text, p_case_id text default null, p_note text default null)
returns bigint language plpgsql security definer set search_path = public as $fn$
declare v_org text; v_role text; v_me text; v_id bigint; v_t text := btrim(coalesce(p_target, '')); v_pk text := btrim(coalesce(p_perm_key, '')); v_c text := nullif(btrim(coalesce(p_case_id, '')), '');
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_me from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if v_role is distinct from 'admin' and v_role is distinct from 'head' and (v_c is null or v_me is null or not exists (select 1 from public.kpi_doc_owners o where o.org_owner_id = v_org and o.perm_key = v_pk and o.nurse_id = v_me)) then raise exception 'forbidden_out_of_scope'; end if;
  if v_t = '' or v_pk !~ '^[a-zA-Z0-9_]{1,40}$' or coalesce(p_period_key, '') !~ '^\d{4}-\d{2}$' or char_length(coalesce(p_note, '')) > 200 or v_t = v_me then raise exception 'invalid_params'; end if;
  if not exists (select 1 from public.app_users u where u.org_owner_id::text = v_org and u.nurse_id = v_t and u.active) then raise exception 'target_no_account'; end if;
  if v_c is not null and not exists (select 1 from public.pi_records r where r.id::text = v_c and r.org_owner_id = v_org and r.nurse_id = v_t) then raise exception 'case_not_of_target'; end if;
  perform pg_advisory_xact_lock(hashtext('kpi_nudge' || v_org));
  if exists (select 1 from public.kpi_nudges g where g.org_owner_id = v_org and g.target_nurse = v_t and g.perm_key = v_pk and g.period_key = p_period_key and g.created_at > now() - interval '30 minutes') then raise exception 'nudged_recently'; end if;
  if (select count(*) from public.kpi_nudges g where g.org_owner_id = v_org and g.created_at > now() - interval '1 day') >= 300 then raise exception 'too_many_requests'; end if;
  delete from public.kpi_nudges g where g.org_owner_id = v_org and g.created_at < now() - interval '180 days';
  insert into public.kpi_nudges (org_owner_id, target_nurse, perm_key, period_key, case_id, note, created_by, by_nurse)
  values (v_org, v_t, v_pk, p_period_key, v_c, nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), v_me) returning id into v_id;
  return v_id;
end $fn$;

create or replace function public.kpi_nudge_seen(p_id bigint)
returns boolean language plpgsql security definer set search_path = public as $fn$
declare v_org text; v_nid text;
begin
  select m.org_owner_id, m.nurse_id into v_org, v_nid from public.dr_me() m limit 1;
  if v_org is null or v_nid is null then raise exception 'unauthenticated'; end if;
  update public.kpi_nudges g set seen_at = coalesce(g.seen_at, now()) where g.id = p_id and g.org_owner_id = v_org and g.target_nurse = v_nid;
  return found;
end $fn$;

revoke all on function public.kpi_nudge_send(text, text, text, text, text) from public, anon;
revoke all on function public.kpi_nudge_seen(bigint) from public, anon;
grant execute on function public.kpi_nudge_send(text, text, text, text, text) to authenticated;
grant execute on function public.kpi_nudge_seen(bigint) to authenticated;

commit;
notify pgrst, 'reload schema';
