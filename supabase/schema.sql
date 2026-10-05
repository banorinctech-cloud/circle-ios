-- Circle backend schema (Supabase / Postgres)
-- Run in the Supabase SQL editor. Idempotent where practical.
--
-- Design notes:
-- * Every table uses uuid PKs. The iOS app generates the UUID locally
--   (@Attribute(.unique) var id: UUID) and reuses it server-side, so the
--   sync layer never needs an id-mapping table.
-- * `created_by` / `user_id` reference auth.users(id) (Supabase Auth UUID).
-- * Photos store bytes in the `event-photos` storage bucket; the table only
--   keeps the storage path.
-- * RLS is ON everywhere. v1 policy: any authenticated user has full access.
--   Tighten to circle-membership-scoped policies before public launch.

-- ---------- profiles ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  avatar_url text,
  created_at timestamptz not null default now()
);

-- ---------- circles ----------
create table if not exists public.circles (
  id uuid primary key,
  name text not null,
  detail text not null default '',
  color_hex text not null default '#2B6BA3',
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.circle_members (
  id uuid primary key,
  circle_id uuid not null references public.circles(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  name text not null,
  handle text not null default '',
  role text not null default 'member', -- owner | member
  joined_at timestamptz not null default now()
);
create index if not exists circle_members_circle_idx on public.circle_members(circle_id);
create index if not exists circle_members_user_idx on public.circle_members(user_id);

-- ---------- events ----------
create table if not exists public.events (
  id uuid primary key,
  title text not null,
  details text not null default '',
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  location_name text not null default '',
  latitude double precision not null default 0,
  longitude double precision not null default 0,
  geofence_radius double precision not null default 100,
  plus_ones_allowed boolean not null default true,
  admission_code text not null default '',
  recurrence text not null default 'none',
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
create index if not exists events_starts_idx on public.events(starts_at);

create table if not exists public.event_invites (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete cascade,
  circle_id uuid not null references public.circles(id) on delete cascade,
  invited_by uuid references public.profiles(id),
  invited_at timestamptz not null default now(),
  unique(event_id, circle_id)
);
create index if not exists event_invites_event_idx on public.event_invites(event_id);

-- ---------- rsvps ----------
create table if not exists public.rsvps (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  guest_name text not null,
  status text not null default 'none', -- none | going | maybe | declined
  plus_one_count int not null default 0,
  plus_one_names text not null default '',
  vouched boolean not null default false,
  responded_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists rsvps_event_idx on public.rsvps(event_id);

-- ---------- attendance ----------
create table if not exists public.attendees (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  guest_name text not null,
  checked_in_at timestamptz not null default now(),
  method text not null default 'manual' -- qr | geofence | manual
);
create index if not exists attendees_event_idx on public.attendees(event_id);

-- ---------- chat ----------
create table if not exists public.chat_messages (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  sender_name text not null,
  body text not null,
  sent_at timestamptz not null default now()
);
create index if not exists chat_messages_event_idx on public.chat_messages(event_id, sent_at);

-- ---------- photos ----------
create table if not exists public.event_photos (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  storage_path text not null, -- path inside the event-photos bucket
  caption text not null default '',
  added_by text not null default '',
  added_at timestamptz not null default now()
);
create index if not exists event_photos_event_idx on public.event_photos(event_id);

-- ---------- expenses ----------
create table if not exists public.expenses (
  id uuid primary key,
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null,
  title text not null,
  amount numeric not null default 0,
  paid_by text not null default '',
  note text not null default '',
  paid_at timestamptz not null default now()
);
create index if not exists expenses_event_idx on public.expenses(event_id);

-- ---------- RLS (v1: authenticated full access) ----------
alter table public.profiles        enable row level security;
alter table public.circles         enable row level security;
alter table public.circle_members  enable row level security;
alter table public.events          enable row level security;
alter table public.event_invites   enable row level security;
alter table public.rsvps           enable row level security;
alter table public.attendees       enable row level security;
alter table public.chat_messages   enable row level security;
alter table public.event_photos    enable row level security;
alter table public.expenses        enable row level security;

do $$
declare t text;
begin
  foreach t in array array[
    'profiles','circles','circle_members','events','event_invites',
    'rsvps','attendees','chat_messages','event_photos','expenses'
  ] loop
    execute format(
      'drop policy if exists "v1 authenticated all" on public.%I; '
      'create policy "v1 authenticated all" on public.%I '
      'for all to authenticated using (true) with check (true);', t, t);
  end loop;
end $$;

-- ---------- realtime ----------
-- Broadcast row changes so clients update live (chat first).
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'chat_messages'
  ) then
    alter publication supabase_realtime add table public.chat_messages;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'rsvps'
  ) then
    alter publication supabase_realtime add table public.rsvps;
  end if;
end $$;

-- ---------- storage ----------
insert into storage.buckets (id, name, public)
values ('event-photos', 'event-photos', false)
on conflict (id) do nothing;

drop policy if exists "v1 authenticated storage all" on storage.objects;
create policy "v1 authenticated storage all" on storage.objects
  for all to authenticated using (bucket_id = 'event-photos')
  with check (bucket_id = 'event-photos');
