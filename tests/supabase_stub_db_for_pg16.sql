-- tests/supabase_stub_db_for_pg16.sql (A-11 · Reviewer fixture · DO NOT EDIT)
-- = tests/supabase_stub_for_pg16.sql lines 3-18 for a SECOND database in the same cluster
-- (roles anon/authenticated/service_role/authenticator are cluster-wide and already exist)
create schema auth; create schema extensions; create schema storage;
create extension if not exists pgcrypto with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create table auth.users(id uuid primary key, instance_id uuid, aud text, role text, email text, encrypted_password text, email_confirmed_at timestamptz, created_at timestamptz, updated_at timestamptz, raw_app_meta_data jsonb, raw_user_meta_data jsonb, is_super_admin boolean, confirmation_token text, recovery_token text, email_change text, email_change_token_new text, last_sign_in_at timestamptz, phone text, deleted_at timestamptz, is_anonymous boolean default false);
create function auth.uid() returns uuid language sql stable as $$ select nullif(coalesce(current_setting('request.jwt.claim.sub',true), current_setting('request.jwt.claims',true)::jsonb->>'sub'),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb $$;
create function auth.role() returns text language sql stable as $$ select coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','anon') $$;
create function auth.email() returns text language sql stable as $$ select auth.jwt()->>'email' $$;
grant usage on schema auth, extensions to anon, authenticated, service_role;
grant select on auth.users to authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
grant usage, create on schema public to anon, authenticated, service_role;
create publication supabase_realtime;
