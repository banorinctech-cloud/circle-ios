-- BACKEND REPAIR — run once in the Supabase SQL editor (Dashboard → SQL).
-- Date: 2026-10-13. Fixes issues found by the 2026-10-12 deep-dive audit:
--
-- 1. The `avatars` bucket was never created (20261006_avatars_bucket.sql never ran).
-- 2. The `event_photos` table still has the OLD schema from schema.sql
--    (id, event_id, storage_path, caption, added_by, user_id). The
--    20261007 migration's CREATE TABLE IF NOT EXISTS was a no-op because the
--    table already existed — the app expects (id, event_id, image_url,
--    added_by_name, added_by_user_id, created_at). Table has 0 rows: safe to alter.
-- 3. The `event-photos` bucket was never created.
-- 4. No storage DELETE policy exists for event-photos (photo/event deletion
--    would 403 even after the bucket exists).
-- 5. Realtime publication is missing circle_members, event_invites,
--    event_photos — the app subscribes to all three but receives nothing.

-- ── 1. avatars bucket (from 20261006_avatars_bucket.sql) ──────────────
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

-- ── 2. event_photos: migrate old schema to the app's expected schema ──
-- Old columns: id, event_id, storage_path, caption, added_by, user_id
-- New columns needed: image_url, added_by_name, added_by_user_id, created_at
alter table public.event_photos
    add column if not exists image_url text,
    add column if not exists added_by_name text not null default '',
    add column if not exists added_by_user_id uuid,
    add column if not exists created_at timestamptz not null default now();

-- Backfill image_url from storage_path for any existing rows (0 rows expected,
-- but harmless if run twice). storage_path held "<event>/<photo>.jpg".
update public.event_photos
set image_url = storage_path
where image_url is null and storage_path is not null;

-- Now enforce NOT NULL on image_url (the app requires it).
alter table public.event_photos
    alter column image_url set not null;

-- Drop the obsolete old-schema columns (optional but clean).
alter table public.event_photos
    drop column if exists storage_path,
    drop column if exists caption,
    drop column if exists added_by,
    drop column if exists user_id;

-- Ensure RLS + policy from the 20261007 migration.
alter table public.event_photos enable row level security;
drop policy if exists "Authenticated full access" on public.event_photos;
create policy "Authenticated full access"
on public.event_photos for all
to authenticated
using (true)
with check (true);

-- ── 3. event-photos bucket (from 20261007_event_photos.sql) ───────────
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

-- ── 4. storage DELETE policy (missing — photo/event deletion 403s) ───
drop policy if exists "Users delete event-photos" on storage.objects;
create policy "Users delete event-photos"
on storage.objects for delete
to authenticated
using (bucket_id = 'event-photos');

-- ── 5. realtime publication: add the three missing tables ────────────
-- The app subscribes to postgres_changes on circle_members, event_invites,
-- and event_photos, but only chat_messages and rsvps are in the publication.
alter publication supabase_realtime add table
    public.circle_members,
    public.event_invites,
    public.event_photos;
