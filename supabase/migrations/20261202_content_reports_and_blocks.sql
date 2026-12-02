-- 20261202_content_reports_and_blocks.sql — content reporting + user blocking
-- Apple App Store Guideline 1.2 (user-generated content) / 2.1.0 (App Completeness).
-- Circle 1.0 was rejected Dec 2, 2026 because the app has user-generated
-- content (event chat messages, shared-album photos) but no way to flag it
-- or block an abusive user. These two tables are the server side of that:
--   content_reports — a user flags a chat message or event photo (with a reason)
--   user_blocks     — a user hides another user's content from their own view
--
-- Run in the Supabase SQL editor. Reports are reviewed in the Supabase
-- dashboard (Table Editor > content_reports); there is no in-app admin view
-- in v1. Blocking is one-way: the blocker stops seeing the blocked user's
-- messages and photos. Nothing is deleted server-side by either action.
--
-- Rollback: drop table public.content_reports; drop table public.user_blocks;

begin;

create table if not exists public.content_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  content_type text not null check (content_type in ('chat_message', 'event_photo')),
  content_id uuid not null,
  reason text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists content_reports_reporter_idx
  on public.content_reports(reporter_id, created_at desc);
create index if not exists content_reports_content_idx
  on public.content_reports(content_type, content_id);

alter table public.content_reports enable row level security;
-- A user can file a report and read back only their own reports.
create policy content_reports_insert on public.content_reports
  for insert with check (reporter_id = auth.uid());
create policy content_reports_select on public.content_reports
  for select using (reporter_id = auth.uid());

create table if not exists public.user_blocks (
  id uuid primary key default gen_random_uuid(),
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index if not exists user_blocks_blocker_idx
  on public.user_blocks(blocker_id, created_at desc);

alter table public.user_blocks enable row level security;
-- A user can block, list, and unblock only their own blocks.
create policy user_blocks_insert on public.user_blocks
  for insert with check (blocker_id = auth.uid());
create policy user_blocks_select on public.user_blocks
  for select using (blocker_id = auth.uid());
create policy user_blocks_delete on public.user_blocks
  for delete using (blocker_id = auth.uid());

commit;
