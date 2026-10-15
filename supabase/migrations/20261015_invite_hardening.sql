-- Invite hardening: approval queue, rotating codes, added-by attribution (2026-10-15).
-- Run once in the Supabase SQL editor. Idempotent: safe to re-run.

-- 1) Join approval + rotating invite code on circles.
alter table circles
  add column if not exists require_approval boolean not null default false;
alter table circles
  add column if not exists invite_code text;

-- 2) "Added by" attribution on members.
alter table circle_members
  add column if not exists added_by_user_id uuid;
alter table circle_members
  add column if not exists added_by_name text not null default '';

-- 3) Join requests for private circles with approval turned on.
create table if not exists circle_join_requests (
  id uuid primary key,
  circle_id uuid not null references circles(id) on delete cascade,
  user_id uuid,
  name text not null default '',
  status text not null default 'pending',
  requested_at timestamptz not null default now()
);
create index if not exists circle_join_requests_circle_idx
  on circle_join_requests (circle_id, status);
