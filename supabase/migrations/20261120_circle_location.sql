-- Discover by distance: circles get an optional location, set when the
-- circle is created (or edited later in the circle form).
--
-- RUN THIS IN THE SUPABASE DASHBOARD SQL EDITOR. Do not run it from the app.
-- Safe to re-run: every statement is idempotent (IF NOT EXISTS / DROP IF EXISTS).
begin;

-- 1) Optional location columns on circles. NULL = no location; such circles
--    are excluded from distance-filtered Discover (the app falls back to the
--    unfiltered list when it can't filter).
alter table public.circles
  add column if not exists latitude double precision,
  add column if not exists longitude double precision,
  add column if not exists location_name text;

-- 2) create_circle accepts the location. All three new parameters have
--    defaults, so older callers (and the pre-location app builds) keep working.
--    NOTE: CREATE OR REPLACE only replaces a function with the SAME argument
--    list, so the old 11-argument overload must be dropped first; otherwise
--    Postgres would keep both overloads side by side.
drop function if exists public.create_circle(uuid,text,text,text,text,text,boolean,uuid,text,text,text);

create function public.create_circle(
  p_id uuid, p_name text, p_detail text, p_color_hex text,
  p_invite_policy text, p_visibility text, p_require_approval boolean,
  p_member_id uuid, p_member_name text, p_member_handle text,
  p_invite_code text default null,
  p_latitude double precision default null,
  p_longitude double precision default null,
  p_location_name text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  existing_owner uuid;
begin
  if uid is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  select c.created_by into existing_owner from public.circles c where c.id = p_id;
  if found and existing_owner is distinct from uid then
    raise exception 'circle exists and belongs to someone else' using errcode = '42501';
  end if;

  insert into public.circles
    (id, name, detail, color_hex, created_by, invite_policy, visibility, require_approval, invite_code,
     latitude, longitude, location_name)
  values
    (p_id, p_name, coalesce(p_detail, ''), p_color_hex, uid, p_invite_policy, p_visibility,
     p_require_approval, p_invite_code, p_latitude, p_longitude, p_location_name)
  on conflict (id) do nothing;

  if not exists (select 1 from public.circle_members m
                 where m.circle_id = p_id and m.user_id = uid) then
    insert into public.circle_members (id, circle_id, user_id, name, handle, role)
    values (p_member_id, p_id, uid,
            coalesce(nullif(p_member_name, ''), 'Owner'), coalesce(p_member_handle, ''), 'owner')
    on conflict (id) do nothing;
  end if;

  return jsonb_build_object('status', 'created');
end $$;

revoke all on function public.create_circle(uuid,text,text,text,text,text,boolean,uuid,text,text,text,double precision,double precision,text)
  from public, anon;
grant execute on function public.create_circle(uuid,text,text,text,text,text,boolean,uuid,text,text,text,double precision,double precision,text)
  to authenticated;

commit;

-- 3) RLS: NO policy change is needed. circles_select (20261108_membership_rls.sql)
--    is a ROW-level predicate — owner, member, or visibility = 'public' — and
--    RLS does not restrict columns, so the new latitude/longitude/location_name
--    columns are readable on exactly the same rows Discover already fetches
--    (visibility = 'public'). circles_update still requires is_circle_manager,
--    which is the same gate that already covers circle edits (location included).
