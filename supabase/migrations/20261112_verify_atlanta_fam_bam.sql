-- Verification queries (read-only) — run AFTER script A and script B.
-- Expected: exactly one 'Atlanta Fam Bam', one owner membership row on the keeper,
-- and an events_select policy whose qual contains created_by.

select id, name, created_by from public.circles where name = 'Atlanta Fam Bam';
select circle_id, user_id, role, name from public.circle_members
 where circle_id = '39ceb71b-0e52-46e2-8aa0-32f77ba7a56f';
select policyname, qual from pg_policies
 where schemaname = 'public' and tablename = 'events' and policyname = 'events_select';

-- Optional RLS proof test — run BEFORE and AFTER script A.
-- Claude expects an RLS error before the fix and a returned id after it
-- (a prediction, not a guarantee). It assumes events has no other NOT NULL
-- columns without defaults. The rollback means nothing is saved either way.

begin;
select set_config('request.jwt.claims',
  '{"sub":"fa1c267b-6ca7-400b-9dd5-41d0528e359e","role":"authenticated"}', true);
set local role authenticated;
insert into public.events (id, title, starts_at, ends_at, created_by)
values (gen_random_uuid(), 'rls-test (rolled back)', now(), now() + interval '1 hour',
        'fa1c267b-6ca7-400b-9dd5-41d0528e359e')
returning id;
rollback;

-- After the fix, confirm the Soirée persists once re-created in the app:
-- select id, title, created_by from public.events order by created_at desc limit 3;
