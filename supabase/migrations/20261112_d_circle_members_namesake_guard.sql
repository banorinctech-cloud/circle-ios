-- OPTIONAL name-based backstop for the self-vouch shape: rejects a new
-- nil-user member row whose normalized name matches a linked member already
-- in that circle. Only run if this trade-off is accepted: a genuinely
-- different person who shares a name with a linked member cannot be added
-- as a placeholder in that circle.
-- Run only AFTER build 67 is installed (same timing as the unique index).

begin;

create or replace function public.circle_members_namesake_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;              -- SQL editor / service role
  if new.user_id is not null then return new; end if;         -- linked rows: unique index
  if exists (select 1 from public.circle_members where id = new.id) then
    return new;                                               -- re-upsert of an existing row
  end if;
  if exists (
    select 1 from public.circle_members m
    where m.circle_id = new.circle_id
      and m.user_id is not null
      and lower(btrim(regexp_replace(m.name, '\s+', ' ', 'g')))
        = lower(btrim(regexp_replace(new.name, '\s+', ' ', 'g')))) then
    raise exception 'a linked member named "%" already exists in this circle', new.name
      using errcode = '23505';
  end if;
  return new;
end $$;

drop trigger if exists circle_members_namesake_guard on public.circle_members;
create trigger circle_members_namesake_guard before insert on public.circle_members
  for each row execute function public.circle_members_namesake_guard();

commit;
