begin;

-- 1) "New event" fires when a circle is INVITED to an event (events has no
--    circle_id, so the old events trigger could never notify anyone).
drop trigger if exists push_new_events on public.events;
drop trigger if exists push_event_invites on public.event_invites;
create trigger push_event_invites
after insert on public.event_invites
for each row execute function public.relay_notify();

-- 2) RSVPs: notify on a NEW RSVP or a CHANGED answer only. The old
--    "after insert or update" trigger fired on every unchanged re-upsert.
drop trigger if exists push_rsvps on public.rsvps;
drop trigger if exists push_rsvps_insert on public.rsvps;
drop trigger if exists push_rsvps_status on public.rsvps;
create trigger push_rsvps_insert
after insert on public.rsvps
for each row when (new.status is distinct from 'none')
execute function public.relay_notify();
create trigger push_rsvps_status
after update of status on public.rsvps
for each row
when (old.status is distinct from new.status and new.status is distinct from 'none')
execute function public.relay_notify();

-- 3) Idempotency for event reminders (relay uses the service role).
create table if not exists public.event_reminders_sent (
  event_id uuid not null references public.events(id) on delete cascade,
  kind text not null,
  sent_at timestamptz not null default now(),
  primary key (event_id, kind)
);
alter table public.event_reminders_sent enable row level security;  -- no policies: service role only

commit;
