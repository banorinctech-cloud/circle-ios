"""
Circle push relay — Supabase triggers in, APNs pushes out.

Receives webhooks from Postgres triggers (pg_net) on /webhook, resolves who
should be notified via the Supabase REST API (service_role), and sends one
APNs push per genuine event through Apple's HTTP/2 API using token auth.
Also runs a background loop that sends event reminders.

Required env:
  SUPABASE_URL, SUPABASE_SERVICE_KEY, APNS_KEY_ID, APNS_TEAM_ID,
  APNS_KEY_B64 (base64 of the .p8) or APNS_KEY_PATH
Optional env:
  APNS_SANDBOX=false   true only for dev builds; TestFlight/App Store = production
  BUNDLE_ID            default com.banorinc.circle
  WEBHOOK_SECRET       strongly recommended: webhooks must send it as ?secret=
  REMINDER_MINUTES     default 60; 0 disables event reminders
  REMINDER_POLL_SECONDS default 60
  PORT                 default 8080
"""
import base64
import hashlib
import json
import os
import threading
import time
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

import httpx
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

SUPABASE_URL = os.environ["SUPABASE_URL"].rstrip("/")
SERVICE_KEY = os.environ["SUPABASE_SERVICE_KEY"]
# A pasted trailing space/newline in Railway is invisible and makes Apple
# reject the token (403 InvalidProviderToken). Strip the IDs and report
# whether the raw values had whitespace, so /health can prove it.
_APNS_KEY_ID_RAW = os.environ["APNS_KEY_ID"]
_APNS_TEAM_ID_RAW = os.environ["APNS_TEAM_ID"]
APNS_KEY_ID = _APNS_KEY_ID_RAW.strip()
APNS_TEAM_ID = _APNS_TEAM_ID_RAW.strip()
IDS_HAD_WHITESPACE = (
    _APNS_KEY_ID_RAW != APNS_KEY_ID or _APNS_TEAM_ID_RAW != APNS_TEAM_ID
)
APNS_KEY_PATH = os.environ.get("APNS_KEY_PATH", "AuthKey.p8")
APNS_SANDBOX = os.environ.get("APNS_SANDBOX", "false").lower() == "true"
BUNDLE_ID = os.environ.get("BUNDLE_ID", "com.banorinc.circle")
WEBHOOK_SECRET = os.environ.get("WEBHOOK_SECRET", "")
PORT = int(os.environ.get("PORT", "8080"))
REMINDER_MINUTES = int(os.environ.get("REMINDER_MINUTES", "60"))
REMINDER_POLL_SECONDS = int(os.environ.get("REMINDER_POLL_SECONDS", "60"))

# Process start time and Railway deployment id, reported on /health so a
# phone can prove which deployment is actually running.
STARTED_AT = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
DEPLOYMENT_ID = os.environ.get("RAILWAY_DEPLOYMENT_ID", "")

APNS_HOST = "api.sandbox.push.apple.com" if APNS_SANDBOX else "api.push.apple.com"

# ---------------------------------------------------------------- dedup
# pg_net/Supabase may deliver twice; never send twice for the same event.
_seen: dict[str, float] = {}
_SEEN_TTL = 3600


def already_sent(key: str) -> bool:
    now = time.time()
    if len(_seen) > 5000:
        for k, ts in list(_seen.items()):
            if now - ts > _SEEN_TTL:
                del _seen[k]
    if key in _seen and now - _seen[key] < _SEEN_TTL:
        return True
    _seen[key] = now
    return False


# trust_env=False: proxy env vars must never break APNs delivery
_sb = httpx.Client(
    base_url=SUPABASE_URL + "/rest/v1",
    headers={
        "apikey": SERVICE_KEY,
        "Authorization": f"Bearer {SERVICE_KEY}",
        "Content-Type": "application/json",
    },
    timeout=15,
    trust_env=False,
)


def sb_get(table: str, params: dict) -> list:
    r = _sb.get(f"/{table}", params=params)
    r.raise_for_status()
    return r.json()


def sb_delete(table: str, params: dict) -> None:
    r = _sb.delete(f"/{table}", params=params)
    r.raise_for_status()


def sb_claim(table: str, row: dict) -> bool:
    """Insert a row, ignoring duplicates. True only if THIS call inserted it."""
    r = _sb.post(
        f"/{table}",
        json=row,
        headers={"Prefer": "resolution=ignore-duplicates,return=representation"},
    )
    r.raise_for_status()
    return bool(r.json())


def user_id_from_jwt(user_jwt: str) -> str:
    """The caller's user id, taken ONLY from the verified JWT."""
    r = httpx.get(
        f"{SUPABASE_URL}/auth/v1/user",
        headers={"Authorization": f"Bearer {user_jwt}", "apikey": SERVICE_KEY},
        timeout=15,
        trust_env=False,
    )
    if r.status_code != 200:
        raise ValueError("invalid token")
    user_id = r.json().get("id")
    if not user_id:
        raise ValueError("invalid token")
    return user_id


def delete_account(user_jwt: str) -> str:
    """Delete the caller's Supabase auth user plus their identity rows.

    The user id is taken ONLY from the verified JWT, never from request
    input — a caller can only ever delete themselves.
    Removes: auth user, device_tokens, profiles row, circle_members rows.
    Shared circle content (messages, photos, events) is retained as circle
    history.
    """
    user_id = user_id_from_jwt(user_jwt)
    admin = httpx.Client(
        base_url=SUPABASE_URL + "/auth/v1/admin",
        headers={
            "apikey": SERVICE_KEY,
            "Authorization": f"Bearer {SERVICE_KEY}",
            "Content-Type": "application/json",
        },
        timeout=15,
        trust_env=False,
    )
    r = admin.delete(f"/users/{user_id}")
    r.raise_for_status()

    sb_delete("device_tokens", {"user_id": f"eq.{user_id}"})
    sb_delete("profiles", {"id": f"eq.{user_id}"})
    sb_delete("circle_members", {"user_id": f"eq.{user_id}"})
    return user_id


def device_tokens_for(user_ids: list[str]) -> list[str]:
    if not user_ids:
        return []
    ids = ",".join(sorted(set(user_ids)))
    rows = sb_get("device_tokens", {"select": "device_token", "user_id": f"in.({ids})"})
    return sorted({r["device_token"] for r in rows if r.get("device_token")})


def circle_member_user_ids(circle_id: str, exclude: set | None = None) -> list[str]:
    rows = sb_get("circle_members", {"select": "user_id", "circle_id": f"eq.{circle_id}"})
    ids = {r["user_id"] for r in rows if r.get("user_id")}
    return sorted(ids - (exclude or set()))


def circle_admin_ids(circle_id: str) -> list[str]:
    rows = sb_get(
        "circle_members",
        {"select": "user_id,role", "circle_id": f"eq.{circle_id}", "role": "in.(owner,admin)"},
    )
    return [r["user_id"] for r in rows if r.get("user_id")]


def circle_name(circle_id: str) -> str:
    rows = sb_get("circles", {"select": "name", "id": f"eq.{circle_id}", "limit": "1"})
    return rows[0]["name"] if rows else "your circle"


def event_info(event_id: str) -> dict:
    rows = sb_get(
        "events",
        {"select": "id,title,created_by", "id": f"eq.{event_id}", "limit": "1"},
    )
    return dict(rows[0]) if rows else {}


def event_circle_ids(event_id: str) -> list[str]:
    """Every circle an event is invited to (events reach circles via event_invites)."""
    rows = sb_get("event_invites", {"select": "circle_id", "event_id": f"eq.{event_id}"})
    return sorted({r["circle_id"] for r in rows if r.get("circle_id")})


# ---------------------------------------------------------------- APNs
_jwt_cache: dict[str, object] = {}


def _load_apns_key():
    b64key = os.environ.get("APNS_KEY_B64", "").strip()
    if b64key:
        return serialization.load_pem_private_key(base64.b64decode(b64key), password=None)
    with open(APNS_KEY_PATH, "rb") as f:
        return serialization.load_pem_private_key(f.read(), password=None)


def _key_fingerprint_sha256() -> str:
    """SHA-256 of the loaded key's public key (SubjectPublicKeyInfo DER).

    Matches `openssl pkey -in AuthKey_<KEY_ID>.p8 -pubout -outform DER |
    openssl dgst -sha256` run against the .p8 file, so the fingerprint on
    /health can be compared with the fingerprint of the file on disk.
    Only a hash is ever exposed — never key material. Returns "" if the
    key cannot be loaded.
    """
    try:
        key = _load_apns_key()
        der = key.public_key().public_bytes(
            serialization.Encoding.DER,
            serialization.PublicFormat.SubjectPublicKeyInfo,
        )
        return hashlib.sha256(der).hexdigest()
    except Exception:  # noqa: BLE001
        return ""


def _apns_jwt() -> str:
    now = int(time.time())
    if _jwt_cache.get("exp", 0) > now + 60:
        return _jwt_cache["token"]
    key = _load_apns_key()

    def b64(b: bytes) -> str:
        return base64.urlsafe_b64encode(b).rstrip(b"=").decode()

    header = b64(json.dumps({"alg": "ES256", "kid": APNS_KEY_ID}).encode())
    payload = b64(json.dumps({"iss": APNS_TEAM_ID, "iat": now}).encode())
    signing_input = f"{header}.{payload}".encode()
    der = key.sign(signing_input, ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    sig = b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
    token = f"{header}.{payload}.{sig}"
    _jwt_cache["token"] = token
    _jwt_cache["exp"] = now + 3000
    return token


_apns = httpx.Client(http2=True, timeout=15, trust_env=False)


def _prune_token(device_token: str) -> None:
    try:
        sb_delete("device_tokens", {"device_token": f"eq.{device_token}"})
        print(f"pruned dead token {device_token[:8]}…")
    except Exception as e:  # noqa: BLE001
        print(f"prune failed: {e}")


def send_push(device_token: str, title: str, body: str,
              data: dict | None = None, badge: int = 1) -> tuple[bool, int, str]:
    """Returns (ok, http_status, apns_reason). Never raises."""
    payload = {
        "aps": {
            "alert": {"title": title, "body": body[:180]},
            "sound": "default",
            "badge": badge,
        }
    }
    # Custom keys (event_id / circle_id / kind) let the app route a tap.
    for k, v in (data or {}).items():
        if v:
            payload[k] = v
    try:
        r = _apns.post(
            f"https://{APNS_HOST}/3/device/{device_token}",
            content=json.dumps(payload).encode(),
            headers={
                "authorization": f"bearer {_apns_jwt()}",
                "apns-topic": BUNDLE_ID,
                "apns-push-type": "alert",
                "apns-priority": "10",
            },
        )
        if r.status_code == 200:
            return True, 200, ""
        try:
            reason = r.json().get("reason", "")
        except Exception:  # noqa: BLE001
            reason = r.text[:100]
        print(f"APNs {r.status_code} {reason} for {device_token[:8]}… "
              f"(kid={APNS_KEY_ID} team={APNS_TEAM_ID} "
              f"fp={_key_fingerprint_sha256()[:12]}…)")
        # A rejected token must never be reused: drop the cached JWT so the
        # next send signs a fresh one instead of repeating the bad token.
        _jwt_cache.clear()
        if r.status_code == 410 or reason in ("BadDeviceToken", "Unregistered"):
            _prune_token(device_token)
        return False, r.status_code, reason
    except Exception as e:  # noqa: BLE001
        print(f"APNs error: {e}")
        return False, 0, str(e)[:100]


def notify(user_ids: list[str], title: str, body: str, data: dict | None = None) -> int:
    sent = 0
    for token in device_tokens_for(user_ids):
        ok, _, _ = send_push(token, title, body, data)
        if ok:
            sent += 1
    return sent


# ---------------------------------------------------------------- routing
def handle_chat_message(record: dict) -> int:
    event_id = record.get("event_id")
    sender_id = record.get("user_id")
    sender_name = record.get("sender_name") or "Someone"
    body = record.get("body") or ""
    if not event_id:
        return 0
    info = event_info(event_id)
    circle_ids = event_circle_ids(event_id)
    targets: set[str] = set()
    for cid in circle_ids:
        targets.update(circle_member_user_ids(cid))
    if info.get("created_by"):
        targets.add(info["created_by"])
    targets.discard(sender_id)
    title = info.get("title") or "Event chat"
    data = {"kind": "chat", "event_id": event_id,
            "circle_id": circle_ids[0] if circle_ids else None}
    return notify(sorted(targets), title, f"{sender_name}: {body}", data)


def handle_rsvp(record: dict) -> int:
    event_id = record.get("event_id")
    status = (record.get("status") or "").lower()
    name = record.get("guest_name") or "Someone"
    if not event_id or status in ("", "none"):
        return 0
    info = event_info(event_id)
    creator = info.get("created_by")
    if not creator or creator == record.get("user_id"):
        return 0
    verb = {"going": "is going", "maybe": "might come", "declined": "can't make it"}.get(status, "RSVP'd")
    circle_ids = event_circle_ids(event_id)
    data = {"kind": "rsvp", "event_id": event_id,
            "circle_id": circle_ids[0] if circle_ids else None}
    return notify([creator], info.get("title") or "Event", f"{name} {verb}", data)


def handle_member_join(record: dict) -> int:
    circle_id = record.get("circle_id")
    name = record.get("name") or "Someone"
    # Placeholder names added by the owner (no app account) are not "joins".
    if not circle_id or not record.get("user_id"):
        return 0
    admins = [a for a in circle_admin_ids(circle_id) if a != record.get("user_id")]
    return notify(admins, circle_name(circle_id), f"{name} joined the circle",
                  {"kind": "join", "circle_id": circle_id})


def handle_new_invite(record: dict) -> int:
    """A circle was invited to an event: tell that circle's members."""
    event_id = record.get("event_id")
    circle_id = record.get("circle_id")
    if not event_id or not circle_id:
        return 0
    info = event_info(event_id)
    title = info.get("title") or "New event"
    skip = {info.get("created_by"), record.get("invited_by")} - {None}
    targets = circle_member_user_ids(circle_id, exclude=skip)
    return notify(targets, circle_name(circle_id), f"New event: {title}",
                  {"kind": "event", "event_id": event_id, "circle_id": circle_id})


def handle_join_request(record: dict) -> int:
    circle_id = record.get("circle_id")
    name = record.get("name") or record.get("guest_name") or "Someone"
    if not circle_id:
        return 0
    admins = circle_admin_ids(circle_id)
    return notify(admins, circle_name(circle_id), f"{name} asked to join",
                  {"kind": "join_request", "circle_id": circle_id})


ROUTES = {
    ("INSERT", "chat_messages"): handle_chat_message,
    ("INSERT", "rsvps"): handle_rsvp,
    ("UPDATE", "rsvps"): handle_rsvp,
    ("INSERT", "circle_members"): handle_member_join,
    ("INSERT", "event_invites"): handle_new_invite,
    ("INSERT", "circle_join_requests"): handle_join_request,
}


# ---------------------------------------------------------------- reminders
def _iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _parse(ts: str) -> datetime:
    return datetime.fromisoformat(ts.replace("Z", "+00:00"))


def send_due_reminders() -> int:
    """Notify members shortly before an event starts. Needs a scheduled loop,
    not a trigger: nothing "happens" in the database at T-60 minutes.
    Idempotent across restarts/instances via event_reminders_sent."""
    if REMINDER_MINUTES <= 0:
        return 0
    now = datetime.now(timezone.utc)
    horizon = now + timedelta(minutes=REMINDER_MINUTES)
    events = sb_get("events", {
        "select": "id,title,starts_at,created_by,created_at",
        "and": f"(starts_at.gt.{_iso(now)},starts_at.lte.{_iso(horizon)})",
    })
    total = 0
    for ev in events:
        try:
            created_at = _parse(ev["created_at"]) if ev.get("created_at") else None
            # Just-created events already got their "New event" push.
            if created_at and now - created_at < timedelta(minutes=10):
                continue
            kind = f"T{REMINDER_MINUTES}:{ev['starts_at']}"   # reschedule => new reminder
            if not sb_claim("event_reminders_sent", {"event_id": ev["id"], "kind": kind}):
                continue
            targets: set[str] = set()
            circle_ids = event_circle_ids(ev["id"])
            for cid in circle_ids:
                targets.update(circle_member_user_ids(cid))
            if ev.get("created_by"):
                targets.add(ev["created_by"])
            declined = sb_get("rsvps", {"select": "user_id", "event_id": f"eq.{ev['id']}",
                                        "status": "eq.declined"})
            targets -= {r["user_id"] for r in declined if r.get("user_id")}
            mins = max(1, int((_parse(ev["starts_at"]) - now).total_seconds() // 60))
            when = "in about an hour" if mins >= 55 else f"in {mins} min"
            total += notify(sorted(targets), ev.get("title") or "Event",
                            f"Starts {when}",
                            {"kind": "reminder", "event_id": ev["id"],
                             "circle_id": circle_ids[0] if circle_ids else None})
        except Exception as e:  # noqa: BLE001 — one bad event must not stop the rest
            print(f"reminder error for {ev.get('id')}: {e}")
    return total


def reminders_loop() -> None:
    print(f"reminders: {REMINDER_MINUTES} min before start, polling every {REMINDER_POLL_SECONDS}s")
    while True:
        try:
            send_due_reminders()
        except Exception as e:  # noqa: BLE001
            print(f"reminder loop error: {e}")
        time.sleep(REMINDER_POLL_SECONDS)


# ---------------------------------------------------------------- HTTP
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):  # quieter logs
        pass

    def _json(self, code: int, obj: dict):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if urlparse(self.path).path == "/health":
            try:
                _load_apns_key()
                key_ok = True
            except Exception:  # noqa: BLE001
                key_ok = False
            # Booleans, ids and a public-key hash only — never secrets.
            return self._json(200, {
                "ok": True, "service": "circle-push-relay",
                "apns": "sandbox" if APNS_SANDBOX else "production",
                "apns_key_loaded": key_ok,
                "apns_key_id": APNS_KEY_ID,
                "apns_team_id": APNS_TEAM_ID,
                "key_fingerprint_sha256": _key_fingerprint_sha256(),
                "ids_had_whitespace": IDS_HAD_WHITESPACE,
                "started_at": STARTED_AT,
                "deployment_id": DEPLOYMENT_ID,
                "bundle_id": BUNDLE_ID,
                "webhook_secret_set": bool(WEBHOOK_SECRET),
                "reminder_minutes": REMINDER_MINUTES,
            })
        return self._json(404, {"ok": False})

    def _bearer(self):
        auth = self.headers.get("Authorization", "")
        if not auth.lower().startswith("bearer "):
            return None
        return auth[7:].strip()

    def _handle_delete_account(self):
        token = self._bearer()
        if not token:
            return self._json(401, {"ok": False, "error": "missing token"})
        try:
            user_id = delete_account(token)
        except ValueError:
            return self._json(401, {"ok": False, "error": "invalid token"})
        except Exception as e:  # noqa: BLE001
            print(f"delete-account failed: {e}")
            return self._json(500, {"ok": False, "error": "delete failed"})
        return self._json(200, {"ok": True, "user_id": user_id})

    def _handle_test_push(self):
        """Sends a test push to the CALLER's own registered devices and reports
        what Apple said, so a phone can prove the whole APNs path."""
        token = self._bearer()
        if not token:
            return self._json(401, {"ok": False, "error": "missing token"})
        try:
            user_id = user_id_from_jwt(token)
        except ValueError:
            return self._json(401, {"ok": False, "error": "invalid token"})
        tokens = device_tokens_for([user_id])
        results, sent = [], 0
        for t in tokens:
            ok, status, reason = send_push(t, "Circle test", "If you can read this, push works.",
                                           {"kind": "test"})
            sent += 1 if ok else 0
            results.append(f"{status} {reason or 'OK'}".strip())
        return self._json(200, {"ok": True, "tokens": len(tokens), "sent": sent,
                                "results": results,
                                "apns": "sandbox" if APNS_SANDBOX else "production"})

    def do_POST(self):
        parsed = urlparse(self.path)
        if parsed.path == "/delete-account":
            return self._handle_delete_account()
        if parsed.path == "/test-push":
            return self._handle_test_push()
        if parsed.path != "/webhook":
            return self._json(404, {"ok": False})
        if WEBHOOK_SECRET:
            q = parse_qs(parsed.query)
            if q.get("secret", [""])[0] != WEBHOOK_SECRET:
                return self._json(403, {"ok": False, "error": "bad secret"})

        length = int(self.headers.get("Content-Length", 0))
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except Exception:  # noqa: BLE001
            return self._json(400, {"ok": False, "error": "bad json"})

        wtype = payload.get("type")
        table = payload.get("table")
        record = payload.get("record") or {}
        key = f"{wtype}:{table}:{record.get('id')}"
        if table == "rsvps":
            key += f":{record.get('status')}"   # a changed answer is a new notification
        if already_sent(key):
            return self._json(200, {"ok": True, "deduped": True})

        handler = ROUTES.get((wtype, table))
        if not handler:
            return self._json(200, {"ok": True, "ignored": True})
        try:
            sent = handler(record)
        except Exception as e:  # noqa: BLE001 — one bad event must not wedge the relay
            print(f"handler error {wtype}/{table}: {e}")
            return self._json(500, {"ok": False, "error": "handler failed"})
        return self._json(200, {"ok": True, "sent": sent})


if __name__ == "__main__":
    for var in ("SUPABASE_URL", "SUPABASE_SERVICE_KEY", "APNS_KEY_ID", "APNS_TEAM_ID"):
        if not os.environ.get(var):
            raise SystemExit(f"missing env: {var}")
    if not WEBHOOK_SECRET:
        print("WARNING: WEBHOOK_SECRET is not set — /webhook accepts anyone. Set it.")
    if REMINDER_MINUTES > 0:
        threading.Thread(target=reminders_loop, daemon=True).start()
    srv = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    print(f"circle-push-relay on :{PORT} (APNs {'sandbox' if APNS_SANDBOX else 'production'})")
    srv.serve_forever()
