-- 20261108_join_circle.sql — join_circle SECURITY DEFINER function.
-- Written 2026-11-08 to close the gap Claude's RLS review left open:
-- under strict (Option A) RLS, a non-member cannot read a private circle
-- row, so the client's joinCircle GET fails ("Couldn't find that circle")
-- before it can join. This function does the join server-side, where RLS
-- does not apply, and enforces the invite code + approval rules itself.
--
-- Run in the Supabase SQL editor BEFORE (or together with)
-- 20261108_membership_rls.sql. Idempotent: safe to re-run.
-- Returns jsonb: {"status": "joined"|"requested"|"not_found"|"invalid_code",
--                  "circle_name": "<name>"}.
--   joined    — caller is now a member (or already was).
--   requested — private circle with approval on: a pending join request
--               was filed (or already existed); the owner must approve it.
--   not_found / invalid_code — bad link id or wrong/expired invite code.
--
-- The client (SupabaseService.joinCircle) calls this via
-- SupabaseClient.rpc("join_circle", ...), then reads the circle row
-- normally once it is a member.

create or replace function public.join_circle(
  p_circle_id uuid,
  p_code text default null,
  p_name text default ''
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_code text;
  v_visibility text;
  v_approval boolean;
  v_name text;
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;

  select c.invite_code, c.visibility, coalesce(c.require_approval, false), c.name
    into v_code, v_visibility, v_approval, v_name
    from public.circles c where c.id = p_circle_id;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  -- Invite-code gate: when the circle has a code, the link must carry it.
  if v_code is not null and v_code <> '' and (p_code is null or p_code <> v_code) then
    return jsonb_build_object('status', 'invalid_code');
  end if;

  -- Already a member: nothing to do.
  if exists (select 1 from public.circle_members m
             where m.circle_id = p_circle_id and m.user_id = v_uid) then
    return jsonb_build_object('status', 'joined', 'circle_name', v_name);
  end if;

  -- Private + approval on: file a join request instead of joining.
  if v_visibility = 'private' and v_approval then
    if not exists (select 1 from public.circle_join_requests r
                   where r.circle_id = p_circle_id and r.user_id = v_uid
                     and r.status = 'pending') then
      insert into public.circle_join_requests
        (id, circle_id, user_id, name, status, requested_at)
      values (gen_random_uuid(), p_circle_id, v_uid, p_name, 'pending', now());
    end if;
    return jsonb_build_object('status', 'requested', 'circle_name', v_name);
  end if;

  -- Direct join. The name is a placeholder: the client upserts the member
  -- row with the real display name right after (ensureMyMembership).
  insert into public.circle_members
    (id, circle_id, user_id, name, handle, role, added_by_user_id, joined_at)
  values (gen_random_uuid(), p_circle_id, v_uid, p_name, '', 'member', v_uid, now());

  return jsonb_build_object('status', 'joined', 'circle_name', v_name);
end $$;

-- Only signed-in app users may call it (the function itself checks
-- auth.uid(); anon/service_role never go through PostgREST as anon here).
revoke all on function public.join_circle(uuid, text, text) from public, anon;
grant execute on function public.join_circle(uuid, text, text) to authenticated;
