-- 20261108_membership_rls.sql — membership-scoped RLS (STRICT / Option A)
-- Source: Claude review 2026-11-08 (chat "Circle app review and fixes"),
-- applied as prepared-only. DO NOT run blindly: run in the Supabase SQL
-- editor after the 20261108_join_circle migration exists, and confirm the
-- preflight passes against the live schema first.
--
-- STRICT (Option A): non-members cannot read private circles. Private-circle
-- invite links will fail on builds without the join_circle RPC ("Couldn't
-- find that circle") until the client uses join_circle. That is the accepted
-- tradeoff (Kanayo, 2026-11-08): strict now, joins restored by the RPC.
-- Rollback: re-running the v1 block from schema.sql restores full access.
--
-- Known limits (from the review):
-- * invite_code is only checked client-side / in join_circle; the server
--   enforces approval, not the code, for direct table writes.
-- * A plain member's syncCircle roster repair is silently dropped (their
--   writes to the circles row / roster are rejected — fails closed).
-- * deleteEvent deletes event_invites before events: a non-creator owner of
--   an invited circle will fail on the last step.
-- * ExpenseDTO sends no user_id, so only event managers can delete expenses.
-- * Storage policies are NOT covered here (event-photos bucket policy is
--   open to any signed-in user; avatars policies are separate).
-- * device_tokens writes by the relay are assumed to use the service role.

begin;

-- 0) Preflight: abort with a clear message if the live schema differs.
do $pre$
declare missing text;
begin
  select string_agg(v.t || '.' || v.c, ', ') into missing
  from (values
    ('profiles','id'),
    ('circles','created_by'),('circles','visibility'),
    ('circles','invite_policy'),('circles','require_approval'),
    ('circle_members','circle_id'),('circle_members','user_id'),
    ('circle_members','role'),('circle_members','added_by_user_id'),
    ('events','created_by'),
    ('event_invites','event_id'),('event_invites','circle_id'),
    ('rsvps','event_id'),('rsvps','user_id'),
    ('chat_messages','event_id'),('chat_messages','user_id'),
    ('expenses','event_id'),
    ('event_photos','event_id'),('event_photos','added_by_user_id')
  ) v(t, c)
  where not exists (
    select 1 from information_schema.columns k
    where k.table_schema = 'public' and k.table_name = v.t and k.column_name = v.c);
  if missing is not null then
    raise exception 'Preflight failed. Missing columns: %', missing;
  end if;
end $pre$;

-- 1) Helper functions (SECURITY DEFINER avoids RLS recursion between tables).
create or replace function public.my_circle_role(cid uuid) returns text
language sql stable security definer set search_path = public as $$
  select m.role from public.circle_members m
  where m.circle_id = cid and m.user_id = auth.uid()
  order by case m.role when 'owner' then 0 when 'admin' then 1 else 2 end
  limit 1 $$;

create or replace function public.is_circle_owner(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.circles c
    where c.id = cid
      and (c.created_by = auth.uid()
           or (c.created_by is null and public.my_circle_role(cid) = 'owner'))) $$;

create or replace function public.is_circle_manager(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_circle_owner(cid)
      or coalesce(public.my_circle_role(cid), '') in ('owner', 'admin') $$;

create or replace function public.is_circle_member(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.circles c
                 where c.id = cid and c.created_by = auth.uid())
      or exists (select 1 from public.circle_members m
                 where m.circle_id = cid and m.user_id = auth.uid()) $$;

create or replace function public.self_join_allowed(cid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.circles c
                 where c.id = cid
                   and (c.visibility = 'public' or not coalesce(c.require_approval, false))) $$;

create or replace function public.circle_invite_policy(cid uuid) returns text
language sql stable security definer set search_path = public as $$
  select c.invite_policy from public.circles c where c.id = cid $$;

create or replace function public.can_see_event(eid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.events e
    where e.id = eid
      and (e.created_by = auth.uid()
           or exists (select 1 from public.event_invites i
                      where i.event_id = e.id and public.is_circle_member(i.circle_id)))) $$;

create or replace function public.can_manage_event(eid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.events e
    where e.id = eid
      and (e.created_by = auth.uid()
           or exists (select 1 from public.event_invites i
                      where i.event_id = e.id and public.is_circle_owner(i.circle_id)))) $$;

create or replace function public.shares_circle(other uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1
    from public.circle_members a
    join public.circle_members b on b.circle_id = a.circle_id
    where a.user_id = auth.uid() and b.user_id = other) $$;

revoke all on function
  public.my_circle_role(uuid), public.is_circle_owner(uuid), public.is_circle_manager(uuid),
  public.is_circle_member(uuid), public.self_join_allowed(uuid), public.circle_invite_policy(uuid),
  public.can_see_event(uuid), public.can_manage_event(uuid), public.shares_circle(uuid)
  from public, anon;
grant execute on function
  public.my_circle_role(uuid), public.is_circle_owner(uuid), public.is_circle_manager(uuid),
  public.is_circle_member(uuid), public.self_join_allowed(uuid), public.circle_invite_policy(uuid),
  public.can_see_event(uuid), public.can_manage_event(uuid), public.shares_circle(uuid)
  to authenticated;

-- 2) Guard triggers (SQL editor / service role have auth.uid() = null and bypass).
create or replace function public.circle_members_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  -- 'owner' must mirror circles.created_by: nobody can self-grant it.
  if new.role = 'owner' and not exists (
      select 1 from public.circles c
      where c.id = new.circle_id and new.user_id is not null
        and c.created_by is not distinct from new.user_id) then
    raise exception 'owner role must match circles.created_by' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and new.role is distinct from old.role then
    -- Only the circle owner (or the owner stepping down themselves) may touch an owner row.
    if old.role = 'owner'
       and not (public.is_circle_owner(old.circle_id) or old.user_id = auth.uid()) then
      raise exception 'only the owner can change the owner row' using errcode = '42501';
    end if;
    if not (public.is_circle_manager(new.circle_id)
            or (old.user_id = auth.uid() and old.role = 'owner')) then
      raise exception 'only owners/admins can change roles' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists circle_members_guard on public.circle_members;
create trigger circle_members_guard before insert or update on public.circle_members
  for each row execute function public.circle_members_guard();

create or replace function public.circles_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;
  if new.created_by is distinct from old.created_by then
    -- Ownership transfer: current owner only, to an existing member.
    if old.created_by is distinct from auth.uid()
       or not exists (select 1 from public.circle_members m
                      where m.circle_id = old.id and m.user_id = new.created_by) then
      raise exception 'only the owner can transfer ownership to a member' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists circles_guard on public.circles;
create trigger circles_guard before update on public.circles
  for each row execute function public.circles_guard();

create or replace function public.events_freeze_created_by() returns trigger
language plpgsql as $$
begin
  if old.created_by is not null then new.created_by := old.created_by; end if;
  return new;
end $$;
drop trigger if exists events_freeze_created_by on public.events;
create trigger events_freeze_created_by before update on public.events
  for each row execute function public.events_freeze_created_by();

-- 3) Drop EVERY existing policy on the app tables (policies are OR-ed, so any
--    leftover permissive policy would defeat the new ones).

do $drop$
declare r record;
begin
  for r in select schemaname, tablename, policyname from pg_policies
           where schemaname = 'public' and tablename in (
             'profiles','circles','circle_members','circle_join_requests','events',
             'event_invites','rsvps','attendees','chat_messages','event_photos',
             'expenses','device_tokens')
  loop
    execute format('drop policy %I on %I.%I', r.policyname, r.schemaname, r.tablename);
  end loop;
end $drop$;

alter table public.profiles       enable row level security;
alter table public.circles        enable row level security;
alter table public.circle_members enable row level security;
alter table public.events         enable row level security;
alter table public.event_invites  enable row level security;
alter table public.rsvps          enable row level security;
alter table public.chat_messages  enable row level security;
alter table public.event_photos   enable row level security;
alter table public.expenses       enable row level security;

-- 4) profiles
create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or public.shares_circle(id));
create policy profiles_insert on public.profiles for insert to authenticated
  with check (id = (select auth.uid()));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- 5) circles  (Option A: strict. Non-members cannot read private circles.)
create policy circles_select on public.circles for select to authenticated
  using (created_by = (select auth.uid())
         or public.is_circle_member(id)
         or visibility = 'public');
create policy circles_insert on public.circles for insert to authenticated
  with check (created_by = (select auth.uid()));
create policy circles_update on public.circles for update to authenticated
  using (public.is_circle_manager(id)) with check (public.is_circle_manager(id));
create policy circles_delete on public.circles for delete to authenticated
  using (public.is_circle_owner(id));

-- 6) circle_members
create policy circle_members_select on public.circle_members for select to authenticated
  using (user_id = (select auth.uid()) or public.is_circle_member(circle_id));
create policy circle_members_insert on public.circle_members for insert to authenticated
  with check (
    public.is_circle_manager(circle_id)
    or (user_id = (select auth.uid())
        and (public.is_circle_member(circle_id) or public.self_join_allowed(circle_id))
        and (role = 'member' or role = public.my_circle_role(circle_id)))
    or (added_by_user_id = (select auth.uid())
        and role = 'member'
        and public.is_circle_member(circle_id)
        and public.circle_invite_policy(circle_id) = 'public'));
create policy circle_members_update on public.circle_members for update to authenticated
  using (user_id = (select auth.uid()) or public.is_circle_manager(circle_id))
  with check (user_id = (select auth.uid()) or public.is_circle_manager(circle_id));
create policy circle_members_delete on public.circle_members for delete to authenticated
  using (user_id = (select auth.uid())
         or public.is_circle_owner(circle_id)
         or (public.is_circle_manager(circle_id) and role = 'member'));

-- 7) events and invites
create policy events_select on public.events for select to authenticated
  using (created_by = (select auth.uid()) or public.can_see_event(id));
create policy events_insert on public.events for insert to authenticated
  with check (created_by = (select auth.uid()));
create policy events_update on public.events for update to authenticated
  using (public.can_manage_event(id)) with check (public.can_manage_event(id));
create policy events_delete on public.events for delete to authenticated
  using (public.can_manage_event(id));

create policy event_invites_select on public.event_invites for select to authenticated
  using (public.can_see_event(event_id));
create policy event_invites_write on public.event_invites for all to authenticated
  using (public.can_manage_event(event_id)) with check (public.can_manage_event(event_id));

-- 8) per-event data
create policy rsvps_select on public.rsvps for select to authenticated
  using (public.can_see_event(event_id));
create policy rsvps_insert on public.rsvps for insert to authenticated
  with check (public.can_see_event(event_id));
create policy rsvps_update on public.rsvps for update to authenticated
  using (public.can_see_event(event_id)) with check (public.can_see_event(event_id));
create policy rsvps_delete on public.rsvps for delete to authenticated
  using (public.can_see_event(event_id)
         and (user_id is null or user_id = (select auth.uid())
              or public.can_manage_event(event_id)));

create policy chat_select on public.chat_messages for select to authenticated
  using (public.can_see_event(event_id));
create policy chat_insert on public.chat_messages for insert to authenticated
  with check (public.can_see_event(event_id)
              and (user_id is null or user_id = (select auth.uid())));

create policy chat_delete on public.chat_messages for delete to authenticated
  using (user_id = (select auth.uid()) or public.can_manage_event(event_id));

create policy expenses_select on public.expenses for select to authenticated
  using (public.can_see_event(event_id));
create policy expenses_insert on public.expenses for insert to authenticated
  with check (public.can_see_event(event_id));
create policy expenses_update on public.expenses for update to authenticated
  using (public.can_see_event(event_id)) with check (public.can_see_event(event_id));
create policy expenses_delete on public.expenses for delete to authenticated
  using (public.can_manage_event(event_id));

create policy photos_select on public.event_photos for select to authenticated
  using (public.can_see_event(event_id));
create policy photos_insert on public.event_photos for insert to authenticated
  with check (public.can_see_event(event_id)
              and (added_by_user_id is null or added_by_user_id = (select auth.uid())));
create policy photos_update on public.event_photos for update to authenticated
  using (added_by_user_id = (select auth.uid()) or public.can_manage_event(event_id))
  with check (added_by_user_id = (select auth.uid()) or public.can_manage_event(event_id));
create policy photos_delete on public.event_photos for delete to authenticated
  using (added_by_user_id = (select auth.uid()) or public.can_manage_event(event_id));

-- 9) tables that may or may not exist in the live DB
do $opt$
begin
  if to_regclass('public.circle_join_requests') is not null then
    execute 'alter table public.circle_join_requests enable row level security';
    execute $p$create policy jr_select on public.circle_join_requests for select to authenticated
      using (user_id = (select auth.uid()) or public.is_circle_manager(circle_id))$p$;
    execute $p$create policy jr_insert on public.circle_join_requests for insert to authenticated
      with check (user_id = (select auth.uid()))$p$;
    execute $p$create policy jr_update on public.circle_join_requests for update to authenticated
      using (user_id = (select auth.uid()) or public.is_circle_manager(circle_id))
      with check (user_id = (select auth.uid()) or public.is_circle_manager(circle_id))$p$;
    execute $p$create policy jr_delete on public.circle_join_requests for delete to authenticated
      using (user_id = (select auth.uid()) or public.is_circle_manager(circle_id))$p$;
  end if;

  if to_regclass('public.device_tokens') is not null then
    execute 'alter table public.device_tokens enable row level security';
    execute $p$create policy dt_own on public.device_tokens for all to authenticated
      using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))$p$;
  end if;

  if to_regclass('public.attendees') is not null then
    execute 'alter table public.attendees enable row level security';
    execute $p$create policy att_select on public.attendees for select to authenticated
      using (public.can_see_event(event_id))$p$;
    execute $p$create policy att_insert on public.attendees for insert to authenticated
      with check (public.can_see_event(event_id))$p$;
    execute $p$create policy att_delete on public.attendees for delete to authenticated
      using (user_id = (select auth.uid()) or public.can_manage_event(event_id))$p$;
  end if;
end $opt$;

commit;
