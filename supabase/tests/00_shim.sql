-- Minimal stand-in for Supabase's auth/storage, plus test helpers. Never run this on a real project.
do $$ declare r text; begin foreach r in array array['anon','authenticated','service_role'] loop
  if not exists(select 1 from pg_roles where rolname=r) then execute format('create role %I',r); end if; end loop; end $$;
grant usage on schema public to anon, authenticated, service_role;
create schema auth; grant usage on schema auth to anon, authenticated, service_role;
create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create schema storage; create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
create table storage.objects(id uuid default gen_random_uuid(),bucket_id text,name text); alter table storage.objects enable row level security;
create publication supabase_realtime;
