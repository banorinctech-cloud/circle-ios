-- One membership row per linked person per circle.
-- Does NOT cover rows with user_id NULL (placeholders / vouched guests).
-- Run AFTER build 67 is installed.
--
-- If the preflight aborts, inspect with:
--   select circle_id, user_id, count(*), array_agg(id order by joined_at) as ids
--   from public.circle_members where user_id is not null
--   group by circle_id, user_id having count(*) > 1;
-- and, once you've looked at the rows, remove extras (keeps owner > admin >
-- member, then the oldest row). OPTIONAL, run only after review:
--   delete from public.circle_members m using (
--     select id, row_number() over (
--       partition by circle_id, user_id
--       order by case role when 'owner' then 0 when 'admin' then 1 else 2 end,
--                joined_at, id) as rn
--     from public.circle_members where user_id is not null) d
--   where m.id = d.id and d.rn > 1;

begin;

do $pre$
declare n int; sample text;
begin
  select count(*), string_agg(circle_id::text || '/' || user_id::text, ', ')
    into n, sample
  from (select circle_id, user_id from public.circle_members
        where user_id is not null
        group by circle_id, user_id having count(*) > 1) d;
  if n > 0 then
    raise exception 'Cannot build unique index: % duplicate (circle_id,user_id) pair(s): %',
      n, sample;
  end if;
end $pre$;

create unique index if not exists circle_members_circle_user_uniq
  on public.circle_members (circle_id, user_id)
  where user_id is not null;

commit;
