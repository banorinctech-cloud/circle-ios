-- Circle push backend + photo bucket repair.
-- Run once in the Supabase SQL editor (Dashboard → SQL → New query → paste → Run).
-- Everything is idempotent: safe to re-run.

-- 1. event-photos bucket (the app uploads shared album photos here;
--    the table exists but the bucket was never created)
insert into storage.buckets (id, name, public)
values ('event-photos', 'event-photos', true)
on conflict (id) do nothing;

-- 2. Storage policies for the bucket
drop policy if exists "Public read event-photos" on storage.objects;
create policy "Public read event-photos"
on storage.objects for select
using (bucket_id = 'event-photos');

drop policy if exists "Users upload event-photos" on storage.objects;
create policy "Users upload event-photos"
on storage.objects for insert
to authenticated
with check (bucket_id = 'event-photos');

-- 3. device_tokens: where the push relay sends APNs notifications.
--    The app replaces its row on every launch (reinstall-safe).
create table if not exists public.device_tokens (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null,
    device_token text not null,
    platform text not null default 'ios',
    created_at timestamptz not null default now(),
    unique(user_id, device_token)
);

alter table public.device_tokens enable row level security;
drop policy if exists "Authenticated full access" on public.device_tokens;
create policy "Authenticated full access"
on public.device_tokens for all
to authenticated
using (true)
with check (true);
