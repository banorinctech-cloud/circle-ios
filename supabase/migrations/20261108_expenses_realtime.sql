-- Circle 2026-11-08: add `expenses` to the supabase_realtime publication.
--
-- Why: CostSplitView subscribes to INSERT/UPDATE/DELETE on `expenses`
-- (SupabaseService.subscribeExpenses), but the table was never added to
-- the publication, so the subscription silently receives nothing and the
-- view only learns about other members' expenses on its pull-on-enter.
-- Run this in the Supabase SQL editor (Dashboard -> SQL Editor -> New
-- query -> paste -> Run). It is idempotent: re-running it is a no-op.
--
-- Verify afterwards with:
--   select tablename from pg_publication_tables
--   where pubname = 'supabase_realtime' order by tablename;
-- `expenses` must appear in the list. (Also expected: chat_messages,
-- rsvps, circle_members, event_invites, event_photos.)

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and tablename = 'expenses'
  ) then
    alter publication supabase_realtime add table public.expenses;
  end if;
end $$;
