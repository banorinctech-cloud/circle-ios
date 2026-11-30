# Circle Push Relay

Supabase Database Webhooks in → Apple Push Notifications out.
One push per genuine event; webhook retries are deduped.

## What notifies whom

| Event | Who gets the push |
|---|---|
| New chat message | Event members (not the sender) |
| RSVP create/update | Event creator |
| Member joins circle | Owner + admins |
| New event created | Circle members (not the creator) |
| Join request | Owner + admins |

## Setup

### 1. Apple: APNs auth key (one-time)

1. Go to [Apple Developer → Certificates, Identifiers & Profiles → Keys](https://developer.apple.com/account/resources/authkeys/list).
2. Create a key, enable **Apple Push Notifications service (APNs)**, download the `.p8` (one download only — keep it safe).
3. Note the **Key ID** (on the key) and **Team ID** (Membership page).
4. Save the `.p8` as `AuthKey.p8` next to `app.py` (Railway: add as a volume/secret file, or base64 it into an env var).

### 2. Supabase: run the migration

In the Supabase SQL editor, run `supabase/migrations/20261016_push_backend.sql` (in this repo).
It creates the `event-photos` bucket (if missing) and the `device_tokens` table.

### 3. Deploy (Railway)

1. New project → deploy from this repo's `relay/` folder (or drag the folder in).
2. Set env vars from `.env.example`:
   - `SUPABASE_URL`, `SUPABASE_SERVICE_KEY` (service_role — server only)
   - `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_SANDBOX=false`
   - `WEBHOOK_SECRET` (any long random string)
   - `PORT` is set by Railway automatically.
3. Note the public URL, e.g. `https://circle-push.up.railway.app`.
4. Check `GET /health` returns `{"ok": true}`.

### 4. Supabase: Database Webhooks

Dashboard → Database → Webhooks → Create webhook, one per table
(or a single webhook per table with the right events):

| Table | Events | URL |
|---|---|---|
| `chat_messages` | INSERT | `https://<relay>/webhook?secret=<WEBHOOK_SECRET>` |
| `rsvps` | INSERT, UPDATE | same |
| `circle_members` | INSERT | same |
| `events` | INSERT | same |
| `circle_join_requests` | INSERT | same |

### 5. Test

1. Install the TestFlight build, open the app (it registers the device token on launch).
2. From a second device/account: send a chat message in a shared event.
3. Exactly one push should arrive on the first device.

## Notes

- TestFlight builds use APNs **production** (`APNS_SANDBOX=false`), matching the app's `aps-environment` entitlement.
- The relay never sees message bodies beyond the push preview (first 180 chars).
- `device_tokens` rows are replaced on each app launch, so reinstalls don't leave dead tokens.
- `GET /health` also reports `apns_key_id`, `apns_team_id`, `key_fingerprint_sha256`
  (SHA-256 of the loaded key's public key — compare with
  `openssl pkey -in AuthKey_<KEY_ID>.p8 -pubout -outform DER | openssl dgst -sha256`),
  `ids_had_whitespace` (true if the Key/Team ID env vars had a pasted space or
  newline — the code strips them), `started_at`, and `deployment_id`, so a
  phone can prove which key and deployment the running relay is using.
