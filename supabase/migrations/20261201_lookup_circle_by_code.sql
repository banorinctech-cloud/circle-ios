-- 20261201_lookup_circle_by_code.sql — lookup_circle_by_code SECURITY DEFINER function.
-- Written 2026-12-01 for "Join with code": an invite code is a random string
-- that does NOT encode the circle id, and under strict RLS a non-member
-- cannot read a private circle row — so the client cannot resolve a typed
-- code to a circle id with a plain GET. This function does the lookup
-- server-side, where RLS does not apply.
--
-- Run in the Supabase SQL editor. Idempotent: safe to re-run.
-- Returns jsonb: {"status": "found"|"not_found",
--                  "circle_id": "<uuid>", "circle_name": "<name>"}.
--   found     — a circle currently uses this invite code.
--   not_found — no circle uses it (wrong code, or the owner rotated/removed it).
--
-- The client (SupabaseService.joinCircleByCode) calls this, then joins
-- through the existing join_circle RPC, which RE-CHECKS the code — the
-- N11 invite-code enforcement is untouched. This function only resolves the
-- id; it never joins anyone.
--
-- Security note: the lookup is an oracle for whether a code exists, but
-- join_circle already reveals the same (invalid_code vs joined/requested),
-- so this adds no new brute-force surface. Codes are 8 chars from a
-- 31-char alphabet (~8.5e11 combinations); a collision across circles is
-- negligible, and LIMIT 1 takes one if it ever happens. Only the id and
-- name are returned — never the code itself.
--
-- ROLLBACK:
--   drop function if exists public.lookup_circle_by_code(text);

create or replace function public.lookup_circle_by_code(
  p_code text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v_name text;
begin
  if p_code is null or btrim(p_code) = '' then
    return jsonb_build_object('status', 'not_found');
  end if;

  -- Codes are generated uppercase; accept any case from the client.
  select c.id, c.name into v_id, v_name
    from public.circles c
    where c.invite_code = upper(btrim(p_code))
    limit 1;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  return jsonb_build_object('status', 'found',
                            'circle_id', v_id,
                            'circle_name', v_name);
end $$;

-- Only signed-in app users may call it (the function itself only reads
-- public.circles; anon/service_role never go through PostgREST as anon here).
revoke all on function public.lookup_circle_by_code(text) from public, anon;
grant execute on function public.lookup_circle_by_code(text) to authenticated;
