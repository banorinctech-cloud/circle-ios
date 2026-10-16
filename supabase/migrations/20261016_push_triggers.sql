-- Circle push triggers via pg_net (bypasses the Supabase dashboard
-- Database Webhooks UI, which fails on this project with
-- 'schema "supabase_functions" does not exist').
-- Run once in the Supabase SQL editor. Idempotent: safe to re-run.
--
-- BEFORE RUNNING: replace <YOUR_WEBHOOK_SECRET> with the WEBHOOK_SECRET
-- value you set in the Railway relay variables (5 occurrences).

create extension if not exists pg_net with schema extensions;

create or replace function public.relay_notify()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text := 'https://circle-ios-production.up.railway.app/webhook?secret=<YOUR_WEBHOOK_SECRET>';
begin
  perform extensions.net.http_post(
    url := v_url,
    headers := jsonb_build_object('Content-Type', 'application/json'),
    body := jsonb_build_object(
      'type', TG_OP,
      'table', TG_TABLE_NAME,
      'schema', TG_TABLE_SCHEMA,
      'record', row_to_json(NEW),
      'old_record', null
    )
  );
  return NEW;
end;
$$;

drop trigger if exists push_chat_messages on public.chat_messages;
create trigger push_chat_messages
after insert on public.chat_messages
for each row execute function public.relay_notify();

drop trigger if exists push_rsvps on public.rsvps;
create trigger push_rsvps
after insert or update on public.rsvps
for each row execute function public.relay_notify();

drop trigger if exists push_member_joins on public.circle_members;
create trigger push_member_joins
after insert on public.circle_members
for each row execute function public.relay_notify();

drop trigger if exists push_new_events on public.events;
create trigger push_new_events
after insert on public.events
for each row execute function public.relay_notify();

drop trigger if exists push_join_requests on public.circle_join_requests;
create trigger push_join_requests
after insert on public.circle_join_requests
for each row execute function public.relay_notify();
