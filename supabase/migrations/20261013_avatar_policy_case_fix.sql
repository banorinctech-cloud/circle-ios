-- Fix avatar upload RLS: Swift's UUID.uuidString is UPPERCASE,
-- Postgres auth.uid()::text is lowercase. The old policy compared them
-- directly, so no upload ever matched. Use lower(name) instead.
-- Run in Supabase SQL editor. Safe to re-run.

drop policy if exists "Users manage own avatar" on storage.objects;
create policy "Users manage own avatar"
on storage.objects for all
using (bucket_id = 'avatars' and lower(name) = auth.uid()::text || '.jpg')
with check (bucket_id = 'avatars' and lower(name) = auth.uid()::text || '.jpg');
