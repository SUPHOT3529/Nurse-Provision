-- Seed legacy plaintext bk_pw row for Org L BEFORE running part1_bk_vault_2569-12.sql
-- Commits real data (no rollback) · Idempotent (on conflict do nothing)
insert into auth.users (id, email, encrypted_password, last_sign_in_at)
values ('00000000-0000-0000-0000-0000000a0601', 'legacy_a06@ward.local', 'hash_legacy_0', now())
on conflict (id) do nothing;

insert into public.app_users (id, org_owner_id, username, role, active)
values ('00000000-0000-0000-0000-0000000a0601', '00000000-0000-0000-0000-0000000a0601', 'legacy_a06', 'admin', true)
on conflict (id) do nothing;

insert into public.org_secrets (org_owner_id, bk_pw, set_at)
values ('00000000-0000-0000-0000-0000000a0601', 'Legacy#123', now())
on conflict (org_owner_id) do nothing;
