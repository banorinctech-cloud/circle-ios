"""
Circle push relay — Supabase webhooks in, APNs pushes out.

Receives Supabase Database Webhooks on /webhook, resolves who should be
notified via the Supabase REST API (service_role), and sends exactly one
APNs push per genuine event through Apple's HTTP/2 API using token auth.

Deploy: Railway (Procfile included), or any always-on Python host.

Required env:
  SUPABASE_URL            e.g. https://xyz.supabase.co
  SUPABASE_SERVICE_KEY    service_role key (server-side only, never in the app)
  APNS_KEY_ID             from Apple Developer (Keys)
  APNS_TEAM_ID            Apple Developer Team ID
  APNS_KEY_PATH           path to the .p8 file (default: AuthKey.p8)

Optional env:
  APNS_SANDBOX=false      true only for dev builds; TestFlight/App Store use production
  BUNDLE_ID               default: com.banorinc.circle
  WEBHOOK_SECRET          if set, Supabase webhooks must send it as ?secret=
  PORT                    default: 8080
"""
import base64
import json
import os
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

import httpx
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

SUPABASE_URL = os.environ["SUPABASE_URL"].rstrip("/")
SERVICE_KEY = os.environ["SUPABASE_SERVICE_KEY"]
APNS_KEY_ID = os.environ["APNS_KEY_ID"]
APNS_TEAM_ID = os.environ["APNS_TEAM_ID"]
APNS_KEY_PATH = os.environ.get("APNS_KEY_PATH", "AuthKey.p8")
APNS_SANDBOX = os.environ.get("APNS_SANDBOX", "false").lower() == "true"
BUNDLE_ID = os.environ.get("BUNDLE_ID", "com.banorinc.circle")
WEBHOOK_SECRET = os.environ.get("WEBHOOK_SECRET", "")
PORT = int(os.environ.get("PORT", "8080"))

APNS_HOST = "api.sandbox.push.apple.com" if APNS_SANDBOX else "api.push.apple.com"

# ---------------------------------------------------------------- dedup
# Supabase retries webhooks; never send twice for the same record event.
_seen: dict[str, float] = {}
_SEEN_TTL = 3600


def already_sent(key: str) -> bool:
    now = time.time()
    # prune occasionally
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


def delete_account(user_jwt: str) -> str:
    """Delete the caller's Supabase auth user plus their identity rows.

    The user id is taken ONLY from the verified JWT (GET /auth/v1/user),
    never from request input — a caller can only ever delete themselves.
    Removes: auth user, device_tokens, profiles row, circle_members rows.
    Shared circle content (messages, photos, events) is retained as circle
    history.
    """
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
    return [r["device_token"] for r in rows if r.get("device_token")]


def circle_member_user_ids(circle_id: str, exclude: str | None = None) -> list[str]:
    rows = sb_get("circle_members", {"select": "user_id", "circle_id": f"eq.{circle_id}"})
    ids = [r["user_id"] for r in rows if r.get("user_id")]
    if exclude:
        ids = [i for i in ids if i != exclude]
    return ids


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
    info = dict(rows[0]) if rows else {}
    if info:
        # events reach their circle through event_invites
        inv = sb_get(
            "event_invites",
            {"select": "circle_id", "event_id": f"eq.{event_id}", "limit": "1"},
        )
        if inv and inv[0].get("circle_id"):
            info["circle_id"] = inv[0]["circle_id"]
    return info


# ---------------------------------------------------------------- APNs
_jwt_cache: dict[str, object] = {}


def _load_apns_key():
    # Prefer APNS_KEY_B64 (base64 of the .p8, for hosts like Railway where
    # a secret file is awkward); fall back to APNS_KEY_PATH on disk.
    b64key = os.environ.get("APNS_KEY_B64", "").strip()
    if b64key:
        return serialization.load_pem_private_key(
            base64.b64decode(b64key), password=None)
    with open(APNS_KEY_PATH, "rb") as f:
        return serialization.load_pem_private_key(f.read(), password=None)


def _apns_jwt() -> str:
    # Token auth JWT, refreshed every 50 minutes (Apple allows 60).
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


def send_push(device_token: str, title: str, body: str, badge: int = 1) -> bool:
    payload = {
        "aps": {
            "alert": {"title": title, "body": body[:180]},
            "sound": "default",
            "badge": badge,
        }
    }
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
            return True
        # 410 = token dead; 400/403 = config issue — log, don't retry.
        print(f"APNs {r.status_code} for {device_token[:8]}…: {r.text[:200]}")
        return False
    except Exception as e:  # noqa: BLE001 — network flakiness shouldn't kill the webhook
        print(f"APNs error: {e}")
        return False


def notify(user_ids: list[str], title: str, body: str) -> int:
    sent = 0
    for token in device_tokens_for(user_ids):
        if send_push(token, title, body):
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
    circle_id = info.get("circle_id")
    if not circle_id:
        return 0
    targets = circle_member_user_ids(circle_id, exclude=sender_id)
    title = info.get("title") or circle_name(circle_id)
    return notify(targets, title, f"{sender_name}: {body}")


def handle_rsvp(record: dict) -> int:
    event_id = record.get("event_id")
    status = (record.get("status") or "").lower()
    name = record.get("guest_name") or "Someone"
    if not event_id:
        return 0
    info = event_info(event_id)
    creator = info.get("created_by")
    if not creator or creator == record.get("user_id"):
        return 0
    verb = {"yes": "is in", "no": "can't make it", "maybe": "is a maybe"}.get(status, "RSVP'd")
    return notify([creator], info.get("title") or "Event", f"{name} {verb}")


def handle_member_join(record: dict) -> int:
    circle_id = record.get("circle_id")
    name = record.get("name") or "Someone"
    if not circle_id:
        return 0
    admins = circle_admin_ids(circle_id)
    admins = [a for a in admins if a != record.get("user_id")]
    return notify(admins, circle_name(circle_id), f"{name} joined the circle")


def handle_new_event(record: dict) -> int:
    circle_id = record.get("circle_id")
    title = record.get("title") or "New event"
    creator = record.get("created_by")
    if not circle_id:
        return 0
    targets = circle_member_user_ids(circle_id, exclude=creator)
    return notify(targets, circle_name(circle_id), f"New event: {title}")


def handle_join_request(record: dict) -> int:
    circle_id = record.get("circle_id")
    name = record.get("name") or record.get("guest_name") or "Someone"
    if not circle_id:
        return 0
    admins = circle_admin_ids(circle_id)
    return notify(admins, circle_name(circle_id), f"{name} asked to join")


ROUTES = {
    ("INSERT", "chat_messages"): handle_chat_message,
    ("INSERT", "rsvps"): handle_rsvp,
    ("UPDATE", "rsvps"): handle_rsvp,
    ("INSERT", "circle_members"): handle_member_join,
    ("INSERT", "events"): handle_new_event,
    ("INSERT", "circle_join_requests"): handle_join_request,
}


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
            return self._json(200, {"ok": True, "service": "circle-push-relay"})
        return self._json(404, {"ok": False})

    def _handle_delete_account(self):
        # Identity comes from the caller's own JWT only — no user_id in the
        # body, so a caller can only ever delete themselves.
        auth = self.headers.get("Authorization", "")
        if not auth.lower().startswith("bearer "):
            return self._json(401, {"ok": False, "error": "missing token"})
        try:
            user_id = delete_account(auth[7:].strip())
        except ValueError:
            return self._json(401, {"ok": False, "error": "invalid token"})
        except Exception as e:  # noqa: BLE001
            print(f"delete-account failed: {e}")
            return self._json(500, {"ok": False, "error": "delete failed"})
        return self._json(200, {"ok": True, "user_id": user_id})

    def do_POST(self):
        parsed = urlparse(self.path)
        if parsed.path == "/delete-account":
            return self._handle_delete_account()
        if parsed.path != "/webhook":
            return self._json(404, {"ok": False})
        if WEBHOOK_SECRET:
            q = parse_qs(parsed.query)
            if q.get("secret", [""])[0] != WEBHOOK_SECRET:
                return self._json(403, {"ok": False, "error": "bad secret"})

        length = int(self.headers.get("Content-Length", 0))
        try:
            payload = json.loads(self.rfile.read(length) or b"{}")
        except Exception:
            return self._json(400, {"ok": False, "error": "bad json"})

        wtype = payload.get("type")
        table = payload.get("table")
        record = payload.get("record") or {}
        key = f"{wtype}:{table}:{record.get('id')}"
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
    if not os.path.exists(APNS_KEY_PATH) and not os.environ.get("APNS_KEY_B64", "").strip():
        raise SystemExit("APNs key not found: set APNS_KEY_B64 or place the .p8 at APNS_KEY_PATH")
    srv = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    print(f"circle-push-relay on :{PORT} (APNs {'sandbox' if APNS_SANDBOX else 'production'})")
    srv.serve_forever()
