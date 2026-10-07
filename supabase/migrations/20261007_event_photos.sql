-- Run once in the Supabase SQL editor (Dashboard → SQL).
-- Shared event photo album: public "event-photos" bucket plus the
-- event_photos metadata table. App uploads to
-- event-photos/<event-uuid>/<photo-uuid>.jpg (resized JPEG).

insert into storage.buckets (id, name, public)
values ('event-photos', 'event-photos', true)
on conflict (id) do nothing;

-- Anyone can read event photos (shared with all event members).
drop policy if exists "Public read event-photos" on storage.objects;
create policy "Public read event-photos"
on storage.objects for select
using (bucket_id = 'event-photos');

-- Authenticated users can upload event photos.
drop policy if exists "Users upload event-photos" on storage.objects;
create policy "Users upload event-photos"
on storage.objects for insert
to authenticated
with check (bucket_id = 'event-photos');

create table if not exists public.event_photos (
    id uuid primary key,
    event_id uuid not null references public.events(id) on delete cascade,
    image_url text not null,
    added_by_name text not null default '',
    added_by_user_id uuid,
    created_at timestamptz not null default now()
);

alter table public.event_photos enable row level security;
drop policy if exists "Authenticated full access" on public.event_photos;
create policy "Authenticated full access"
on public.event_photos for all
to authenticated
using (true)
with check (true);
