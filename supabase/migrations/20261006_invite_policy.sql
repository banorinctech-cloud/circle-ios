-- Invite permissions: "private" (only the owner invites) or "public"
-- (any member can invite). Defaults to private; existing rows keep working
-- and old clients that don't send the column get the default.
alter table public.circles
  add column if not exists invite_policy text not null default 'private';
