-- Run once in the Supabase SQL editor (Dashboard → SQL).
-- Creates the public "avatars" bucket for profile photo thumbnails and the
-- storage policies the app needs. App uploads to avatars/<user-uuid>.jpg
-- (256px JPEG thumbnail, upserted on change).

insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do nothing;

-- Anyone can read avatars (thumbnails are shown to all circle members).
drop policy if exists "Public read avatars" on storage.objects;
create policy "Public read avatars"
on storage.objects for select
using (bucket_id = 'avatars');

-- Each authenticated user can manage only their own avatar file.
drop policy if exists "Users manage own avatar" on storage.objects;
create policy "Users manage own avatar"
on storage.objects for all
using (bucket_id = 'avatars' and name = auth.uid()::text || '.jpg')
with check (bucket_id = 'avatars' and name = auth.uid()::text || '.jpg');
