-- ============================================================================
-- Migration: part1_rl_ip_2569-12.sql (Phase 2 · A-08 Rate-limit real client IP + anon global cap + sysdomain lock)
-- ใช้ cf-connecting-ip เป็น IP จริง (กันปลอม x-forwarded-for) + เพดานรวม anon 600 + ล็อกโดเมนอีเมลสารบบ
-- Idempotent: รันซ้ำได้ปลอดภัย · ไม่สร้างฟังก์ชัน/ตาราง/วิวใหม่
-- ============================================================================
begin;

-- D4: index บน public.rl_hits (at) สำหรับนับเพดานรวม anon และล้างแถวเก่า
create index if not exists rl_hits_at on public.rl_hits (at);

-- D1–D3 + D5: public.rl_hit(p_fn text, p_max integer, p_secs integer)
create or replace function public.rl_hit(p_fn text, p_max integer, p_secs integer)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_hdr json;
  v_who text;
  v_g   int;
  v_n   int;
begin
  v_hdr := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json;
  v_who := coalesce(
    auth.uid()::text,
    nullif(btrim(coalesce(v_hdr ->> 'cf-connecting-ip', '')), ''),
    nullif(btrim(split_part(coalesce(v_hdr ->> 'x-forwarded-for', ''), ',', 1)), ''),
    'anon-noip'
  );
  if random() < 0.02 then
    delete from public.rl_hits where at < now() - interval '1 day';
  end if;
  -- D2: เพดานรวม anon (ตรวจก่อนตัวนับต่อคีย์ · ห้ามใช้ LIKE)
  if auth.uid() is null then
    select count(*) into v_g
      from public.rl_hits
     where left(k, length(p_fn) + 1) = p_fn || '|'
       and at > now() - make_interval(secs => p_secs);
    if v_g >= 600 then
      raise exception 'rate_limited';
    end if;
  end if;
  -- D3: ตัวนับต่อคีย์เหมือนเดิมทุกตัวอักษร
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

-- D6: ล็อกโดเมนอีเมลใน public.username_directory แบบ validated
do $chk$
begin
  if not exists (
    select 1
      from pg_constraint
     where conname = 'username_directory_email_sysdomain'
       and conrelid = 'public.username_directory'::regclass
  ) then
    alter table public.username_directory
      add constraint username_directory_email_sysdomain
      check (lower(email) like '%@smnc-nurse-schedule-mpuvzkn.app');
  end if;
end $chk$;

-- D5: revoke/grant เหมือน part1_hardening_2569-12.sql บรรทัด 90–91 ทุกตัวอักษร
revoke all on function public.rl_hit(p_fn text, p_max integer, p_secs integer) from public, anon, authenticated;
grant execute on function public.rl_hit(p_fn text, p_max integer, p_secs integer) to service_role;

commit;
