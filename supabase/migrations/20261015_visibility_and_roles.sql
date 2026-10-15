-- Circle visibility switch + honest member roles (2026-10-15).
-- Run once in the Supabase SQL editor. Idempotent: safe to re-run.

-- 1) Visibility on circles: "private" (invite-only) or "public"
--    (anyone with the link/QR can join). Defaults to private.
alter table circles
  add column if not exists visibility text not null default 'private';

-- 2) Backfill owner roles from circles.created_by. The app has always
--    written role='member' for every row; this corrects owners one time.
--    (Admins are assigned in the app afterwards.)
update circle_members cm
set role = 'owner'
from circles c
where cm.circle_id = c.id
  and c.created_by is not null
  and cm.user_id = c.created_by
  and cm.role <> 'owner';

-- 3) Keep new member rows defaulting to 'member' (admins/owners are set
--    explicitly by the app).
alter table circle_members
  alter column role set default 'member';
