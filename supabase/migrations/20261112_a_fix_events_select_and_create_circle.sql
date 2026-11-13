begin;

-- 1) The proven bug: INSERT ... RETURNING on events must pass SELECT without
--    relying on a STABLE function seeing the row being inserted.
drop policy if exists events_select on public.events;
create policy events_select on public.events for select to authenticated
  using (created_by = (select auth.uid()) or public.can_see_event(id));

-- 2) Atomic create: the circle and its owner membership in ONE transaction.
create or replace function public.create_circle(
  p_id uuid, p_name text, p_detail text, p_color_hex text,
  p_invite_policy text, p_visibility text, p_require_approval boolean,
  p_member_id uuid, p_member_name text, p_member_handle text,
  p_invite_code text default null)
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
    (id, name, detail, color_hex, created_by, invite_policy, visibility, require_approval, invite_code)
  values

    (p_id, p_name, coalesce(p_detail, ''), p_color_hex, uid, p_invite_policy, p_visibility,
     p_require_approval, p_invite_code)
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

revoke all on function public.create_circle(uuid,text,text,text,text,text,boolean,uuid,text,text,text)
  from public, anon;
grant execute on function public.create_circle(uuid,text,text,text,text,text,boolean,uuid,text,text,text)
  to authenticated;

commit;
