-- CI STUB ONLY. NEVER RUN ON SUPABASE.
create schema if not exists vault;

create table if not exists vault.secrets (
  id          uuid primary key default gen_random_uuid(),
  name        text unique,
  description text not null default '',
  secret      text not null,
  key_id      uuid,
  nonce       bytea,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create or replace view vault.decrypted_secrets as
select
  s.id,
  s.name,
  s.description,
  s.secret,
  s.key_id,
  s.nonce,
  s.created_at,
  s.updated_at,
  extensions.pgp_sym_decrypt(decode(s.secret, 'base64'), 'ci-stub-key-not-a-secret') as decrypted_secret
from vault.secrets s;

create or replace function vault.create_secret(
  new_secret      text,
  new_name        text default null,
  new_description text default '',
  new_key_id      uuid default null
)
returns uuid
language plpgsql
as $fn$
declare
  v_id uuid;
begin
  insert into vault.secrets (name, description, secret, key_id)
  values (
    new_name,
    coalesce(new_description, ''),
    encode(extensions.pgp_sym_encrypt(new_secret, 'ci-stub-key-not-a-secret'), 'base64'),
    new_key_id
  )
  returning id into v_id;
  return v_id;
end $fn$;

create or replace function vault.update_secret(
  secret_id       uuid,
  new_secret      text default null,
  new_name        text default null,
  new_description text default null,
  new_key_id      uuid default null
)
returns void
language plpgsql
as $fn$
begin
  update vault.secrets
     set secret      = case when new_secret is not null then encode(extensions.pgp_sym_encrypt(new_secret, 'ci-stub-key-not-a-secret'), 'base64') else secret end,
         name        = coalesce(new_name, name),
         description = coalesce(new_description, description),
         key_id      = coalesce(new_key_id, key_id),
         updated_at  = now()
   where id = secret_id;
end $fn$;

revoke all on schema vault from public, anon, authenticated;
revoke all on all tables in schema vault from public, anon, authenticated;
revoke all on all functions in schema vault from public, anon, authenticated;
