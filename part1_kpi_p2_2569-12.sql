-- part1_kpi_p2_2569-12.sql · ส่วนที่ 1 · รันต่อจาก part1_kpi_p1_fix_2569-12.sql · รันซ้ำได้ (idempotent)
-- 1) เอกสาร KPI (กรอกเอง) ย้ายจากก้อนตารางเวร/เครื่องผู้ใช้ มาเก็บที่ฐาน แยกสิทธิ์รายเอกสาร (PDPA)
--    ผู้รับผิดชอบเอกสาร + หัวหน้า/รอง/แอดมิน = เห็นเต็ม · คนอื่นในหอ = เฉพาะตัวเลขที่ไม่มีตัวระบุผู้ป่วย
-- 2) nsd_get: พยาบาลไม่ได้รับเอกสาร KPI ในก้อนตารางเวรอีก
-- 3) AN ซ้ำในหน่วยงานเดียวกันบันทึกไม่ได้
begin;

-- ── 1.1 ตาราง (เข้าถึงผ่านฟังก์ชันเท่านั้น) ──
create table if not exists public.kpi_doc_data (
  org_owner_id text not null,
  perm_key     text not null,
  data         jsonb not null default '{}'::jsonb,
  updated_by   uuid default auth.uid(),
  updated_at   timestamptz not null default now(),
  primary key (org_owner_id, perm_key),
  constraint kpi_doc_data_perm_chk check (perm_key ~ '^[A-Za-z0-9_-]{1,64}$'),
  constraint kpi_doc_data_obj_chk  check (jsonb_typeof(data) = 'object')
);
alter table public.kpi_doc_data enable row level security;
alter table public.kpi_doc_data force row level security;
revoke all on table public.kpi_doc_data from public, anon, authenticated;
grant all on table public.kpi_doc_data to service_role;

-- ── 1.2 คัดเฉพาะตัวเลข: ตัดข้อความทุกชนิด (p_txt = true ยอมรับข้อความที่เป็นตัวเลขล้วน) ──
create or replace function public.kpi_json_nums(p jsonb, p_txt boolean default false)
returns jsonb language plpgsql immutable set search_path = public as $fn$
declare
  v_out jsonb := '{}'::jsonb;
  v_k   text;
  v_v   jsonb;
  v_c   jsonb;
begin
  if jsonb_typeof(p) = 'number' then return p; end if;
  if jsonb_typeof(p) = 'string' then
    return case when p_txt and (p #>> '{}') ~ '^\d{1,6}(\.\d{1,4})?$' then p else null end;
  end if;
  if jsonb_typeof(p) is distinct from 'object' then return null; end if;
  for v_k, v_v in select e.key, e.value from jsonb_each(p) e loop
    v_c := public.kpi_json_nums(v_v, p_txt);
    if v_c is not null then v_out := v_out || jsonb_build_object(v_k, v_c); end if;
  end loop;
  return v_out;
end
$fn$;

-- เลือกเฉพาะช่องที่ระบุจากแต่ละรายการในอาเรย์ (ไม่มีชื่อ/HN/AN/วันที่)
create or replace function public.kpi_json_pick(p jsonb, p_keys text[])
returns jsonb language sql immutable set search_path = public as $fn$
  select coalesce(jsonb_agg((
           select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
             from jsonb_each(case when jsonb_typeof(x.v) = 'object' then x.v else '{}'::jsonb end) e
            where e.key = any (p_keys)
              and (jsonb_typeof(e.value) in ('boolean', 'number')
                   or (jsonb_typeof(e.value) = 'string' and (e.value #>> '{}') in ('sepsis', 'shock', 'dead', 'refer', 'dc', '')))
         )), '[]'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]'::jsonb end) x(v)
$fn$;

-- ฉบับยอดรวมของแต่ละเอกสาร: ระบุช่องที่ให้ผ่านเท่านั้น (allowlist) · เอกสารที่ไม่อยู่ในรายการ = ไม่ส่งอะไร
create or replace function public.kpi_doc_public(p_pk text, p_data jsonb)
returns jsonb language plpgsql immutable set search_path = public as $fn$
declare
  v jsonb := coalesce(p_data, '{}'::jsonb);
begin
  if p_pk = 'sepsis' then
    return jsonb_build_object('sepsis', (select coalesce(jsonb_object_agg(e.key, public.kpi_json_pick(e.value,
             array['dxType','newInWard','dcStatus','lactateOk','hcOk','atbOk','nssNoContraOk','nssContraOk'])), '{}'::jsonb)
        from jsonb_each(case when jsonb_typeof(v -> 'sepsis') = 'object' then v -> 'sepsis' else '{}'::jsonb end) e where e.key ~ '^\d{4}-\d{2}$'));
  elsif p_pk = 'phlebitis' then
    return jsonb_build_object('phlebitis', (select coalesce(jsonb_object_agg(e.key, public.kpi_json_pick(e.value, array['grade','ivfDays'])), '{}'::jsonb)
        from jsonb_each(case when jsonb_typeof(v -> 'phlebitis') = 'object' then v -> 'phlebitis' else '{}'::jsonb end) e where e.key ~ '^\d{4}$'));
  elsif p_pk in ('dm', 'pc', 'stat') then
    return jsonb_build_object(p_pk, coalesce(public.kpi_json_nums(v -> p_pk), '{}'::jsonb));
  elsif p_pk = 'ic' then
    return jsonb_build_object('ic', coalesce(public.kpi_json_nums(v -> 'ic'), '{}'::jsonb), 'icByDept', coalesce(public.kpi_json_nums(v -> 'icByDept'), '{}'::jsonb));
  elsif p_pk = 'no' then
    return jsonb_build_object('no', (select coalesce(jsonb_object_agg(f.key, (
             select coalesce(jsonb_object_agg(m.key, (
                      select coalesce(jsonb_object_agg(c.key, c.value), '{}'::jsonb)
                        from jsonb_each(coalesce(public.kpi_json_nums(m.value, true), '{}'::jsonb)) c
                       where c.key in ('med','fall','readm','readmPct','prevDc','days','fallDays','sat'))), '{}'::jsonb)
               from jsonb_each(case when jsonb_typeof(f.value) = 'object' then f.value else '{}'::jsonb end) m where m.key ~ '^\d{1,2}$' and jsonb_typeof(m.value) = 'object')), '{}'::jsonb)
        from jsonb_each(case when jsonb_typeof(v -> 'no') = 'object' then v -> 'no' else '{}'::jsonb end) f where f.key ~ '^\d{4}$'));
  elsif p_pk = 'risk' then
    return jsonb_build_object('risk', (select coalesce(jsonb_object_agg(f.key, jsonb_build_object('matrix', coalesce(public.kpi_json_nums(f.value -> 'matrix', true), '{}'::jsonb))), '{}'::jsonb)
        from jsonb_each(case when jsonb_typeof(v -> 'risk') = 'object' then v -> 'risk' else '{}'::jsonb end) f where f.key ~ '^\d{4}$'));
  elsif p_pk = 'mr' then
    return jsonb_build_object('mr', (select coalesce(jsonb_object_agg(q.key, jsonb_build_object('rows', (
             select coalesce(jsonb_agg(jsonb_build_object(
                      'na', case when r.v ->> 'na' = 'NA' then 'NA' else '' end,
                      'c', (select coalesce(jsonb_agg(case when upper(btrim(s.t)) ~ '^(NA|\d(\.\d{1,2})?)$' then s.t else '' end order by s.o), '[]'::jsonb)
                              from jsonb_array_elements_text(case when jsonb_typeof(r.v -> 'c') = 'array' then r.v -> 'c' else '[]'::jsonb end) with ordinality s(t, o))) order by r.o), '[]'::jsonb)
               from jsonb_array_elements(case when jsonb_typeof(q.value -> 'rows') = 'array' then q.value -> 'rows' else '[]'::jsonb end) with ordinality r(v, o)))), '{}'::jsonb)
        from jsonb_each(case when jsonb_typeof(v -> 'mr') = 'object' then v -> 'mr' else '{}'::jsonb end) q where q.key ~ '^\d{4}-Q[1-4]$'));
  end if;
  return '{}'::jsonb;
end
$fn$;

-- ── 1.3 อ่าน: ส่งเฉพาะเอกสารที่เปลี่ยนจากที่เครื่องมีอยู่ (p_known = { perm: ver }) ──
create or replace function public.kpi_doc_data_get(p_known jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_org text;
  v_out jsonb;
begin
  select m.org_owner_id into v_org from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  select coalesce(jsonb_object_agg(t.perm_key, jsonb_build_object('v', t.ver, 'full', t.ok,
           'data', case when t.ok then t.data else public.kpi_doc_public(t.perm_key, t.data) end)), '{}'::jsonb)
    into v_out
    from (select d.perm_key, d.data, a.ok, (extract(epoch from d.updated_at) * 1000000)::bigint::text || case when a.ok then 'f' else 'r' end as ver
            from public.kpi_doc_data d
            cross join lateral (select public.kpi_can_read_doc(d.org_owner_id, d.perm_key) as ok) a
           where d.org_owner_id = v_org) t
   where t.ver is distinct from (coalesce(p_known, '{}'::jsonb) ->> t.perm_key);
  return v_out;
end
$fn$;

-- ส่วนของเอกสารที่เป็นของงวดเดือนนั้น (p_per = 'ปีพ.ศ.-เดือน') — ใช้ดูว่าเอกสารที่อนุมัติแล้วถูกแก้หรือไม่
create or replace function public.kpi_doc_period_part(p_pk text, p_data jsonb, p_per text)
returns jsonb language plpgsql immutable set search_path = public as $fn$
declare
  y  int  := split_part(p_per, '-', 1)::int;
  mi int  := split_part(p_per, '-', 2)::int;
  m  text := mi::text;
  fy text := (y + case when mi >= 10 then 1 else 0 end)::text;
begin
  return case p_pk
    when 'sepsis' then nullif(p_data #> array['sepsis', p_per], '[]'::jsonb)
    when 'dm'     then p_data #> array['dm', fy, m]
    when 'no'     then p_data #> array['no', fy, m]
    when 'pc'     then p_data #> array['pc', fy, 'months', m]
    when 'stat'   then p_data #> array['stat', fy, 'months', m]
    when 'risk'   then p_data #> array['risk', fy, 'matrix', m]
    when 'mr'     then (p_data #> array['mr', fy || '-Q' || (case when mi >= 10 then 1 when mi <= 3 then 2 when mi <= 6 then 3 else 4 end)::text]) - 'submittedToHead' - 'savedAt'
    when 'ic'     then (select jsonb_agg(e.value #> array[fy, m] order by e.key)
                          from jsonb_each(case when jsonb_typeof(p_data -> 'icByDept') = 'object' then p_data -> 'icByDept' else '{}'::jsonb end) e where e.value #> array[fy, m] is not null)
    when '_stemi' then p_data #> array['stemiDoc', fy]
    when 'phlebitis' then (select jsonb_agg(x.v order by x.v::text)
                          from jsonb_array_elements(case when jsonb_typeof(p_data #> array['phlebitis', fy]) = 'array' then p_data #> array['phlebitis', fy] else '[]'::jsonb end) x(v)
                         where x.v ->> 'foundDate' like (y - 543)::text || '-' || lpad(m, 2, '0') || '-%')
  end;
end
$fn$;

-- ── 1.4 บันทึก: เฉพาะผู้รับผิดชอบเอกสาร/หัวหน้า · มีคนอื่นบันทึกก่อน = คืนฉบับล่าสุดให้เครื่องรวมแล้วส่งใหม่ ──
create or replace function public.kpi_doc_data_save(p_perm_key text, p_data jsonb, p_base text default null)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare
  v_org  text;
  v_role text;
  v_nid  text;
  v_pk   text := btrim(coalesce(p_perm_key, ''));
  v_cur  public.kpi_doc_data;
  v_ver  text;
  v_ts   timestamptz := clock_timestamp();
  v_r    record;
begin
  select m.org_owner_id, m.role, m.nurse_id into v_org, v_role, v_nid from public.dr_me() m limit 1;
  if v_org is null then raise exception 'unauthenticated'; end if;
  if v_pk !~ '^[A-Za-z0-9_-]{1,64}$' then raise exception 'invalid_perm_key'; end if;
  if not public.kpi_is_doc_owner_or_exec(v_org, v_pk, coalesce(v_nid, ''), coalesce(v_role, '')) then raise exception 'forbidden_doc_owner_only'; end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'invalid_data'; end if;
  if octet_length(p_data::text) > 2000000 then raise exception 'data_too_large'; end if;

  perform pg_advisory_xact_lock(hashtextextended('kpi_doc_data|' || v_org || '|' || v_pk, 0));
  select * into v_cur from public.kpi_doc_data d where d.org_owner_id = v_org and d.perm_key = v_pk for update;
  if found then
    v_ver := (extract(epoch from v_cur.updated_at) * 1000000)::bigint::text || 'f';
    if v_ver is distinct from p_base then
      return jsonb_build_object('ok', false, 'conflict', true, 'v', v_ver, 'data', v_cur.data);
    end if;
    update public.kpi_doc_data d set data = p_data, updated_by = auth.uid(), updated_at = v_ts
     where d.org_owner_id = v_org and d.perm_key = v_pk;
  else
    insert into public.kpi_doc_data (org_owner_id, perm_key, data, updated_by, updated_at) values (v_org, v_pk, p_data, auth.uid(), v_ts);
  end if;
  -- เอกสารงวดที่อนุมัติ/ส่งแล้ว ถ้าเนื้อหาของงวดนั้นเปลี่ยน → ขึ้นป้าย "ข้อมูลเปลี่ยน" (ต้องส่งใหม่)
  for v_r in
    update public.kpi_doc_submissions s set data_changed_after_approve = true, updated_at = now()
     where s.org_owner_id = v_org and s.perm_key = v_pk and s.status in ('approved', 'sent') and not s.data_changed_after_approve
       and public.kpi_doc_period_part(v_pk, coalesce(v_cur.data, '{}'::jsonb), s.period_key) is distinct from public.kpi_doc_period_part(v_pk, p_data, s.period_key)
    returning s.period_key
  loop
    insert into public.kpi_doc_events (org_owner_id, perm_key, period_key, event_type, actor_uid, actor_nurse, detail_json)
    values (v_org, v_pk, v_r.period_key, 'data_changed', auth.uid(), v_nid, '{}'::jsonb);
  end loop;
  return jsonb_build_object('ok', true, 'v', (extract(epoch from v_ts) * 1000000)::bigint::text || 'f');
end
$fn$;

revoke all on function public.kpi_json_nums(jsonb, boolean), public.kpi_json_pick(jsonb, text[]), public.kpi_doc_public(text, jsonb), public.kpi_doc_period_part(text, jsonb, text),
  public.kpi_doc_data_get(jsonb), public.kpi_doc_data_save(text, jsonb, text) from public, anon, authenticated;
grant execute on function public.kpi_json_nums(jsonb, boolean), public.kpi_json_pick(jsonb, text[]), public.kpi_doc_public(text, jsonb), public.kpi_doc_period_part(text, jsonb, text) to service_role;
grant execute on function public.kpi_doc_data_get(jsonb), public.kpi_doc_data_save(text, jsonb, text) to authenticated, service_role;

-- ── 1.5 ย้ายเอกสารเดิมจาก orgInfo.kpiDocs (ครั้งเดียว · มีแถวแล้วไม่ทับ · ต้นฉบับในก้อนตารางเวรยังไม่ลบ) ──
insert into public.kpi_doc_data (org_owner_id, perm_key, data, updated_by)
select d.user_id::text, m.pk, x.j, null
  from public.nurse_schedule_data d
  cross join (values
    ('mr', array['mr','defaultHcode']), ('ic', array['ic','icByDept','icDept','icCustomDepts','icDeptLock','icUrl']), ('no', array['no','noUrl']),
    ('stat', array['stat']), ('risk', array['risk']), ('sepsis', array['sepsis']), ('dm', array['dm']), ('pc', array['pc']), ('phlebitis', array['phlebitis']),
    ('_stemi', array['stemiDoc']), ('_stroke', array['strokeUrl']), ('pi', array['piSheetUrl'])) m(pk, ks)
  cross join lateral (select jsonb_object_agg(e.key, e.value) j
                        from jsonb_each(case when jsonb_typeof(d.data #> '{orgInfo,kpiDocs}') = 'object' then d.data #> '{orgInfo,kpiDocs}' else '{}'::jsonb end) e
                       where e.key = any (m.ks) and e.value not in ('{}'::jsonb, '[]'::jsonb, '""'::jsonb, 'null'::jsonb, 'false'::jsonb)) x
 where x.j is not null
on conflict (org_owner_id, perm_key) do nothing;

-- ── 2) nsd_get: เพิ่มขั้นตัดเอกสาร KPI ออกจากฉบับของพยาบาล (ส่วนอื่นคงเดิมทุกบรรทัด) ──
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

  if jsonb_typeof(d #> '{orgInfo,kpiDocs}') = 'object' then
    d := jsonb_set(d, '{orgInfo,kpiDocs}', (d #> '{orgInfo,kpiDocs}')
      - array['mr','defaultHcode','ic','icByDept','icDept','icCustomDepts','icDeptLock','icUrl','no','noUrl','stat','risk','sepsis','dm','pc','phlebitis','stemiDoc','strokeUrl','piSheetUrl','dzSub','gdocs']);
  end if;

  d := d || '{"__filtered": true}'::jsonb;
  return jsonb_build_object('data', d, 'updated_at', v_ts);
end;
$function$;

-- ── 3) AN ซ้ำ (ไม่สนช่องว่าง/ตัวพิมพ์) ──
do $do$
declare v_n int;
begin
  select count(*) into v_n from (select 1 from public.pi_records
    where regexp_replace(coalesce(an, ''), '\s', '', 'g') not in ('', '-') group by org_owner_id, upper(regexp_replace(an, '\s', '', 'g')) having count(*) > 1) q;
  if v_n > 0 then raise exception 'พบ AN ซ้ำอยู่แล้ว % ชุด — ต้องรวม/แก้ก่อนจึงติดตั้งได้', v_n; end if;
end
$do$;
create unique index if not exists pi_records_org_an_uq on public.pi_records (org_owner_id, upper(regexp_replace(an, '\s', '', 'g')))
  where regexp_replace(coalesce(an, ''), '\s', '', 'g') not in ('', '-');

commit;
notify pgrst, 'reload schema';
