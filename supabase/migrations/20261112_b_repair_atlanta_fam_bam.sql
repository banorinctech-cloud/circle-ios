begin;

do $repair$
declare
  v_user uuid := 'fa1c267b-6ca7-400b-9dd5-41d0528e359e';
  v_keep uuid := '39ceb71b-0e52-46e2-8aa0-32f77ba7a56f';
  v_dups uuid[] := array[
    '5bc96fbb-e236-4350-931d-22b000438480',
    'fd8e1ac2-c8d7-48e4-beb3-4052bb4dc087']::uuid[];
  n int;
begin
  -- Preconditions: abort loudly if reality differs from what you read.
  if not exists (select 1 from public.circles
                 where id = v_keep and created_by = v_user and name = 'Atlanta Fam Bam') then
    raise exception 'keeper circle not found or not owned by the Apple user';
  end if;

  select count(*) into n from public.circles
   where id = any(v_dups) and created_by = v_user and name = 'Atlanta Fam Bam';
  if n <> 2 then
    raise exception 'expected 2 duplicate circles, found %', n;
  end if;

  select count(*) into n from public.event_invites where circle_id = any(v_dups);
  if n > 0 then
    raise exception '% event invite(s) point at the duplicates; review before deleting', n;
  end if;

  -- 1) The owner membership on the keeper (profiles FK safety first).
  insert into public.profiles (id) values (v_user) on conflict (id) do nothing;

  insert into public.circle_members (id, circle_id, user_id, name, handle, role)

  select gen_random_uuid(), v_keep, v_user,
         coalesce(nullif(p.display_name, ''), 'Owner'), '', 'owner'
  from (select 1) s
  left join public.profiles p on p.id = v_user
  where not exists (select 1 from public.circle_members
                    where circle_id = v_keep and user_id = v_user);

  -- 2) Remove the two duplicates and anything hanging off them.
  if to_regclass('public.circle_join_requests') is not null then
    execute 'delete from public.circle_join_requests where circle_id = any($1)' using v_dups;
  end if;
  delete from public.circle_members where circle_id = any(v_dups);
  delete from public.circles where id = any(v_dups) and created_by = v_user;

  -- Postconditions.
  if (select count(*) from public.circles
      where created_by = v_user and name = 'Atlanta Fam Bam') <> 1 then
    raise exception 'postcondition failed: expected exactly one Atlanta Fam Bam';
  end if;
  if not exists (select 1 from public.circle_members
                 where circle_id = v_keep and user_id = v_user and role = 'owner') then
    raise exception 'postcondition failed: owner membership missing';
  end if;
end $repair$;

commit;
