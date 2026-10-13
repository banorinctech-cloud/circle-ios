-- BACKEND REPAIR v2 — run each STEP separately in the Supabase SQL editor.
-- Run Step 1, check it succeeds, then Step 2, etc. If any step errors,
-- stop and report which step + the error message.
-- Date: 2026-10-13. Fully idempotent: safe to re-run any step.

-- ═══════════════════════════════════════════════════════════════════
-- STEP 1: avatars bucket
-- ═══════════════════════════════════════════════════════════════════
insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do nothing;

drop policy if exists "Public read avatars" on storage.objects;
create policy "Public read avatars"
on storage.objects for select
using (bucket_id = 'avatars');

drop policy if exists "Users manage own avatar" on storage.objects;
create policy "Users manage own avatar"
on storage.objects for all
using (bucket_id = 'avatars' and name = auth.uid()::text || '.jpg')
with check (bucket_id = 'avatars' and name = auth.uid()::text || '.jpg');

-- ═══════════════════════════════════════════════════════════════════
-- STEP 2: event_photos — add the columns the app expects
-- (safe on re-run: IF NOT EXISTS on every column)
-- ═══════════════════════════════════════════════════════════════════
alter table public.event_photos
    add column if not exists image_url text,
    add column if not exists added_by_name text not null default '',
    add column if not exists added_by_user_id uuid,
    add column if not exists created_at timestamptz not null default now();

-- ═══════════════════════════════════════════════════════════════════
-- STEP 3: backfill image_url, enforce NOT NULL, drop old columns
-- (safe on re-run: every statement guards its precondition)
-- ═══════════════════════════════════════════════════════════════════
-- Only backfill where the old storage_path column still exists.
do $$
begin
    if exists (
        select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'event_photos'
          and column_name = 'storage_path'
    ) then
        update public.event_photos
        set image_url = storage_path
        where image_url is null and storage_path is not null;
    end if;
end $$;

-- Only enforce NOT NULL when no nulls remain.
do $$
begin
    if not exists (
        select 1 from public.event_photos where image_url is null
    ) then
        alter table public.event_photos alter column image_url set not null;
    end if;
end $$;

-- Drop obsolete old-schema columns (IF EXISTS: safe on re-run).
alter table public.event_photos
    drop column if exists storage_path,
    drop column if exists caption,
    drop column if exists added_by,
    drop column if exists user_id;

-- RLS + policy (idempotent via DROP IF EXISTS).
alter table public.event_photos enable row level security;
drop policy if exists "Authenticated full access" on public.event_photos;
create policy "Authenticated full access"
on public.event_photos for all
to authenticated
using (true)
with check (true);

-- ═══════════════════════════════════════════════════════════════════
-- STEP 4: event-photos bucket + policies (incl. DELETE, which was missing)
-- ═══════════════════════════════════════════════════════════════════
insert into storage.buckets (id, name, public)
values ('event-photos', 'event-photos', true)
on conflict (id) do nothing;

drop policy if exists "Public read event-photos" on storage.objects;
create policy "Public read event-photos"
on storage.objects for select
using (bucket_id = 'event-photos');

drop policy if exists "Users upload event-photos" on storage.objects;
create policy "Users upload event-photos"
on storage.objects for insert
to authenticated
with check (bucket_id = 'event-photos');

drop policy if exists "Users delete event-photos" on storage.objects;
create policy "Users delete event-photos"
on storage.objects for delete
to authenticated
using (bucket_id = 'event-photos');

-- ═══════════════════════════════════════════════════════════════════
-- STEP 5: realtime publication — add the three missing tables
-- (each guarded: skips tables already in the publication)
-- ═══════════════════════════════════════════════════════════════════
do $$
begin
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and tablename = 'circle_members'
    ) then
        alter publication supabase_realtime add table public.circle_members;
    end if;
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and tablename = 'event_invites'
    ) then
        alter publication supabase_realtime add table public.event_invites;
    end if;
    if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and tablename = 'event_photos'
    ) then
        alter publication supabase_realtime add table public.event_photos;
    end if;
end $$;
