# Live backend operations

Read the [Stage 5 setup](../README.md#live-setup) for upgrades and Telegram configuration. The API and worker can send real Telegram alerts. SMS, 112 and nearby dispatch stay simulated. Use consenting test participants.

## 1. Start locally

On macOS, install Docker Desktop, Flutter and the Android SDK. Open Docker Desktop and wait for its engine to start. In a terminal at the repository root, run the following. The credentials command preserves an existing root `.env`. Do not overwrite existing credentials.

```sh
git branch --show-current
docker compose version
git check-ignore .env
if [ ! -e .env ]; then
  (umask 077
   printf 'POSTGRES_PASSWORD=%s\nBAND_KEYS=band01=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > .env)
fi
docker compose config -q
docker compose up -d --build
docker compose ps
curl -fsS --retry 12 --retry-all-errors --retry-delay 2 http://127.0.0.1:8000/health
```

Expect `{"status":"ok"}`. Only the API binds to the host, on loopback. The API checks PostgreSQL and requires a worker tick within six seconds. If unhealthy, run `docker compose logs --tail 60 db api worker`. Initial schema installation runs on an empty PostgreSQL volume. Keep the generated password when reusing the volume. Do not publish the output of `docker compose config` without `-q`, which can include credentials.

Run validation from the same directory. The backend tests use temporary schemas and synthetic timestamps.

```sh
docker compose exec -T api python -m pytest -q -p no:cacheprovider
flutter pub get
flutter analyze
flutter test -r expanded
```

## 2. Connect an Android device over HTTPS

Use a temporary [Cloudflare Quick Tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/trycloudflare/) during the demonstration. It creates a public address. Keep the host awake, connected and running Docker throughout the walk. Run in a separate terminal with Homebrew installed.

```sh
brew install cloudflared
cloudflared tunnel --url http://127.0.0.1:8000
```

Copy only the printed HTTPS origin ending in `.trycloudflare.com` to the macOS clipboard. In a terminal at the repository root, connect one Android device with USB debugging enabled, approve debugging on the phone and run the following.

```sh
BACKEND_URL="$(pbpaste | tr -d '\r\n')"
curl -fsS "$BACKEND_URL/health"
flutter devices
flutter run --dart-define="BACKEND_URL=$BACKEND_URL"
```

Select the Android device if prompted. The URL is public configuration. Never put a password or band key in the Flutter build. Restarting a Quick Tunnel generally changes the URL, so copy the new origin and rerun the app. Quick Tunnels have a 200 concurrent request limit and no uptime guarantee. The phone polls every three seconds. No WebSockets or MQTT are required.

## 3. Demonstrate loss of the phone

1. Finish Live onboarding with a test guardian. Check **Backend online** on Home. If the URL is missing or the health check fails while idle, Home shows an orange banner and selects **Demo (simulated)**. After restoring connectivity select **Live** again. Demo uses MockCloud and the local scenario runner.
2. Start a Live journey, grant location access and select a destination. Keep the app open. Wait for at least one acknowledged heartbeat. For the escalation test use a phone above 10% charge.
3. On the host, watch server events in a separate terminal. The query shows the newest phone session without printing its token or coordinates.

```sh
docker compose exec -T db psql -U walker -d walker <<'SQL'
SELECT s.status, s.received, s.battery, s.last_heartbeat, s.deadline,
       t.kind, t.at, t.audience
FROM (SELECT * FROM sessions WHERE parent_id IS NULL ORDER BY created_at DESC LIMIT 1) s
LEFT JOIN timeline t ON t.session_id=s.id
ORDER BY t.at;
\watch 2
SQL
```

4. Turn on airplane mode and disable Wi-Fi, or switch off the phone. Leave the host online. The app cannot display a prompt while disconnected. Watch the server output. At normal speed, three missed 10-second beats start a 60-second confirmation period. Without confirmation, Tier 1 records guardians and simulated 112, Tier 2 adds volunteers within 300 m after 10 more seconds, and Tier 3 widens to 500 m and adds fixed responders 30 seconds after Tier 1. The worker scans once a second. If the last flag was low or battery was at most 10%, only a battery notice is recorded.
5. For an interactive confirmation test, restore connectivity during the prompt while the app is still open. A routine ping cannot dismiss the prompt. Select **I am OK** before the server deadline. An active Live outage keeps the session and retries instead of silently replacing it with a simulation. If a stop fails, reconnect and retry ending the journey.
6. Press Ctrl+C to stop watching. End the journey before stopping the tunnel with Ctrl+C. Run `docker compose stop` when finished. Use `docker compose up -d` to restart. The database volume persists, including test locations and the event history.

## HTTP and trust boundaries

- `GET /health` checks service readiness. `POST /sessions/{uuid}` takes a fresh random 32-byte URL-safe Base64 bearer in the Authorization header on start. The app reuses it only for that session. PostgreSQL stores its SHA-256 digest. Keep the bearer private. It grants control of the session and is unsuitable for a guardian link.
- Send JSON fields `event_id` (UUID) and `type` (start, heartbeat, confirm, help, sos, resolve or end). A heartbeat can include `lat`, `lng`, `battery` and `battery_low`. Reuse the event UUID only for retries of that event. A start is pending until the first ping. The owner can POST to the session’s /invite endpoint with a share_location boolean query parameter, or /pair with band_id and code in JSON. Guardian status accepts only the read-only token at GET /guardian/status. `GET /sessions/{uuid}` with the same bearer reads the current snapshot. End blocks reads and new events. A repeated end is acknowledged so a lost reply is safe to retry.
- `POST /band-events` requires `X-API-Key` and a stable UUID `Idempotency-Key` per event. Configure distinct random 32-byte hex keys in the root `.env` as comma-separated ID=key pairs under `BAND_KEYS`. Restart the API with `docker compose up -d api` after key changes. Provision only the matching key to each band. This endpoint validates and stores events. Paired packets drive the independent band monitor and button alerts. See [band setup](../README.md#how-the-hardware-plugs-in). The four accepted types are heartbeat, button_double, button_long and battery_low. A valid JSON body follows.

```json
{"band_id":"band01","type":"heartbeat","lat":17.385,"lng":78.4867,"battery":77,"signal":-65,"ts":"2026-12-18T02:00:00Z"}
```

- PostgreSQL supplies the clock. Device timestamps are metadata only. Row locks and unique event keys serialize monitor transitions with API updates. Session and band requests use HTTP JSON over the HTTPS tunnel.
- Active credentials live in app memory. Force-quitting or rebooting loses local control of that session. The worker can still finish escalation. Android background suspension can cause missed beats. Use airplane mode with the app open to demonstrate reconnection. A switched-off phone cannot receive a poll response.
- Session creation is public. This prototype lacks account authentication, abuse throttling, automated data retention and guaranteed availability. Limit tunnel exposure to supervised demos. Do not use real personal data. The Android battery channel may report unknown, in which case the server assumes no low-battery flag.

## Hosting

An [Oracle Cloud Always Free A1 VM](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm) can host all three containers continuously within 1,500 OCPU-hours and 9,000 GB-hours per month, equivalent to 2 OCPUs and 12 GB RAM. Capacity varies, and Oracle can reclaim idle instances after a seven-day evaluation. This is not guaranteed uptime. [Render free web services](https://render.com/docs/free) sleep after 15 minutes without inbound traffic, making them unsuitable for this independent monitor. A laptop sleeping also stops local processing. The tunnel cannot keep the host awake.

## Android lock-screen regression check

Use normal speed. Start Live from a visible activity with accurate GPS and notification permission enabled. Confirm the ongoing Live journey notification appears. Run the SQL watch above and wait for two beats. Press Home for two minutes, then lock the display for at least three minutes without disconnecting the network. Check that received continues to increase about every ten seconds and status stays watching. Unlock and return via the notification. End the journey and check the notification disappears and received stops increasing. Repeat with airplane mode to verify confirmation after three misses. If a failure occurs record the server timestamps, network transitions and Android battery restrictions. A foreground service and partial wake lock reduce suspension risk but cannot guarantee connectivity or survive force-stop.
