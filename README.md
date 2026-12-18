# Walk Me Home

Team YUKTHI · SEVA First Innovation Challenge 2026

**Stage 5e · Android prototype** — a walker’s phone and an independently connected GSM/GNSS band can each signal trouble. A FastAPI service stores the latest fixes in PostgreSQL. A separate worker continues monitoring when the app goes offline.

**Safety limits** — SMS, 112, nearby volunteers, fixed responders and the in-app delivery list are simulated. Only subscribed Telegram guardians can receive external messages. Live links are private bearer links. No delivery or uptime guarantee is provided. Use consenting test participants and test data.

| Feature | Live | Demo (simulated) |
| --- | --- | --- |
| Location | Android GPS, map pin or place search | Interpolated local walk with sample fallback |
| ETA | Straight-line distance divided by 1.4 m/s, arrival within 30 m | Remaining route distance at walking speed |
| Guardians | One to three user-entered contacts, phone format checked | Separate seeded circle |
| Monitoring | PostgreSQL and independent worker | In-app MockCloud |
| Band | HTTP over the band’s own SIM or browser simulator | Scenario controls |
| Notifications | Optional Telegram, session-scoped guardian page | No external messages |

## Run the Android app

Install Flutter with Dart 3.13 or compatible, Android SDK, Java 17 and an Android device with USB debugging. Use Docker Desktop for Live. No backend or credentials are needed for the [Stage 4 scenarios](#stage-4-demo-guide).

```sh
flutter pub get
flutter devices
flutter run
```

Select **Demo (simulated)** at onboarding to try the app without sharing data. Live requires a guardian with a name and 10–15 digit phone number. This checks format only. Guardian data stays on the device. Adding a number does not subscribe someone to Telegram.

## Live setup

1. Follow [local Compose setup](backend/README.md#1-start-locally) to generate the root `.env` once. Keep it private. Never put bot credentials, device keys, or session tokens in Dart defines, screenshots, shell history or commits.
2. For an existing 5c database, finish any journeys first. Apply this additive migration from the repository root before starting the new API. A fresh volume initializes the same schema automatically.

```sh
docker compose up -d db --wait
docker compose exec -T db psql -1 -v ON_ERROR_STOP=1 -U walker -d walker < backend/schema.sql
```

3. In Telegram, open the official [@BotFather](https://t.me/BotFather), send `/newbot` and follow its prompts. Use a dedicated bot with no active webhook or second polling process. In the **untracked root .env** add `TELEGRAM_BOT_USERNAME` with the username without @, and `TELEGRAM_BOT_TOKEN` with the token BotFather issued. Use one `NAME=value` line per setting. Leave both absent to disable Telegram. The API uses the username and only the worker receives the bot token.
4. Set `DEMO_SPEED=1` for normal timing or `DEMO_SPEED=5` for accelerated Live demonstrations. Change it only between journeys. Preserve `POSTGRES_PASSWORD` and `BAND_KEYS`. Restart both services after changing settings.

```sh
docker compose up -d --build
docker compose ps
curl -fsS --retry 12 --retry-all-errors --retry-delay 2 http://127.0.0.1:8000/health
```

5. Follow [the free HTTPS tunnel steps](backend/README.md#2-connect-an-android-device-over-https). Keep the computer awake and the tunnel running. The backend serves the HTML pages on the same origin for free. No separate web hosting or cross-origin permissions are needed.
6. In Home tap the gear for **Backend URL**. Enter the trusted HTTPS origin, choose **Test connection**, then **Save and use Live**. A successful check means the API, database and worker are responding. It does not verify Telegram delivery. A public URL can also be supplied with `--dart-define=BACKEND_URL` at build time. The saved setting takes priority. If Home falls back to Demo, use the gear to reconnect.

## Live demo checklist

- [ ] Confirm **Backend online** and enable Android location and notification permissions. Choose a map pin more than 30 m away. Start a Live journey. Verify at least two acknowledged heartbeats and the ongoing notification.
- [ ] Choose **Share with** for each guardian and select the intended recipient in Android’s share sheet. Do not forward the link. The sharing switch controls whether that invite includes GPS. Existing invites keep their original permissions until the journey ends.
- [ ] On a separate device open the private guardian link. It refreshes every three seconds and shows battery, last contact, status, timeline and map links if allowed. Open the Telegram link in the invite, press **Start** in a private chat and wait for the bot acknowledgement. Refresh the page to verify **Telegram joined**. Each new journey needs a new invite.
- [ ] Follow the [screen-lock check](backend/README.md#android-lock-screen-regression-check) with normal speed first. For the silence demonstration, use a phone above 10%, keep the host online, and disable all phone networking. The page and Telegram should continue working on the guardian’s device. The disconnected phone cannot display a new server prompt until it reconnects.
- [ ] Observe confirmation, then the three tiers. To test recovery, reconnect during a second confirmation window and select **I am OK**. Routine pings cannot answer a safety prompt. The app keeps an active session during an outage and retries. If ending fails, retry after reconnecting.
- [ ] In a separate run, test the [band simulator](#how-the-hardware-plugs-in). Verify that a button works with the phone offline and that band silence still triggers a check with a healthy phone.
- [ ] End the journey. Verify the guardian link expires, the band is released and the foreground notification disappears. Stop the tunnel with Ctrl+C and stop unused local containers with `docker compose stop`.

| Server rule | Normal | 5× |
| --- | ---: | ---: |
| Each device sends a heartbeat | 10 s | 2 s |
| Three missed beats | 30 s | 6 s |
| Confirmation window | 60 s | 12 s |
| Tier 2 after Tier 1 | 10 s | 2 s |
| Tier 3 after Tier 1 | 30 s | 6 s |

The worker checks PostgreSQL time once per second. Polling and delivery add latency. A last battery reading of 10% or less or an explicit low flag produces a guardian-only battery notice instead of escalation. Tier 1 alerts guardians, Tier 2 describes a 300 m simulated response and Tier 3 widens that to 500 m. During a Live journey, an activated SOS or paired band button starts Tier 1 directly. The app’s mock gateway is separate from worker delivery. Use the guardian timeline to inspect actual server transitions. Demo PINs are `1234` for cancel/stand-down and `1122` for duress during cancellation. These PINs are prototype controls.

## How the hardware plugs in

A GSM + GNSS device uses its own SIM and HTTPS. It must not depend on the walker’s phone for transport. Provision a unique random key per device in `BAND_KEYS` as described in the [HTTP contract](backend/README.md#http-and-trust-boundaries). The firmware keeps its own key private. Use HTTP JSON only at this stage.

1. On a trusted computer open `http://127.0.0.1:8000/band-simulator` or the same path under the HTTPS origin. The static source is [band_simulator.html](backend/band_simulator.html). Enter the configured test ID and its matching API key from your private `.env`. The simulator uses memory only. Choose **Show pairing code**.
2. During a Live journey choose **Pair band**, enter the band ID and 16-character code, and confirm. This code is the first 16 hexadecimal characters of HMAC-SHA256 over UTF-8 `walk-me-home:pair` using the UTF-8 key string. Provide it privately with hardware. The phone never needs the device API key. Rotate that key if the code leaks.
3. Click **Start heartbeats**. Keep the simulator tab visible. Check last seen, battery, signal in dBm and GNSS position in the app. The band monitor arms on its first accepted packet. A unique database constraint prevents simultaneous active pairings. Pair again after the journey ends.
4. Use **Double press** or **Long press** for direct server escalation. Stop heartbeats to test silence. Repeat after **Flag low battery** for the battery-only case. A resolved band monitor waits for a fresh physical packet before rearming.

Firmware posts the following shape to `/band-events` with `Content-Type: application/json`, `X-API-Key` and a fresh UUID in `Idempotency-Key`. Reuse the UUID when retrying the same packet. Use UTC ISO 8601 for `ts`. The server records its own receipt time. Allowed types are `heartbeat`, `button_double`, `button_long` and `battery_low`.

```json
{"band_id":"band01","type":"heartbeat","lat":17.385,"lng":78.4867,"battery":82,"signal":-67,"ts":"2026-12-18T10:00:00Z"}
```

A future transport can carry the same JSON. A compact SMS representation could use `WMH1|band01|heartbeat|17.385|78.4867|82|-67|2026-12-18T10:00:00Z`. SMS ingestion and MQTT are outside this build.

## Architecture and checks

- [Providers](lib/core/providers/app_providers.dart) select Live or Demo implementations behind `LocationService`, `CloudService`, `BandLink` and `AlertGateway`. Geolocator’s Android foreground location service requests an ongoing notification and partial wake lock while tracking.
- [FastAPI](backend/api.py) validates session requests, stores only token hashes and serves [guardian.html](backend/guardian.html). The page uses a URL fragment for read-only access. Server-side session end revokes access, including Telegram subscriptions.
- [Worker](backend/worker.py) locks each device session before processing. [Telegram delivery](backend/telegram.py) polls for private joins separately from monitoring. The delivery ledger deduplicates successful sends and retries failures. External messages may duplicate if a process fails between Telegram accepting a message and the database recording success.
- [Backend operations and hosting](backend/README.md) covers migrations, device tests, limitations and free hosting. The local simulator and public API are for supervised demonstrations. Force-stopping the app loses the session controller. Location and event records persist in the database. Account authentication, abuse throttling, automatic deletion and guaranteed availability are not implemented.
- [Inter](assets/fonts/Inter-LICENSE.txt) uses the SIL Open Font License. Map data comes from OpenStreetMap contributors. Search uses Nominatim. Dependency versions are recorded in `pubspec.lock` and `backend/requirements.txt`.

```sh
flutter analyze
flutter test -r expanded
flutter build apk --debug
docker compose run --rm -e DEMO_SPEED=1 api python -m pytest -q -p no:cacheprovider
```

## Stage 4 demo guide

### Run a scenario

1. Run `flutter run` and select **Demo (simulated)** during onboarding or on Home. Leave the app running throughout the demonstration.
2. On Home, tap the shield logo or **Walk Me Home** title five times within three seconds. Select **Demo 5x** for a short presentation.
3. Choose **Open Scenario Runner**, then **Run scenario** on a card. Let the script operate the controls. Follow the banner across screens until it shows **PASS** or **FAIL** and the reason.
4. Dismiss the banner. For an active alert, stand down with PIN `1234` and dismiss the summary. For C, acknowledge the notice. For F, go back to Home and use the silent-alert card to stand down.
5. Return to Home and repeat the five taps. Choose **Open Metrics** to inspect the last run and the latest result for each scenario in this app session.

**Show B first.** With Demo 5x selected before the journey, the phone sends a healthy heartbeat and then switches off. After three missed two-second intervals, the cloud asks “Are you OK?” Leave the prompt unanswered. About 12 seconds later, guardians and 112 receive the simulated alert while the phone is still off. The monitor has its own timer inside the app. Physically powering off the device or killing the app would also stop this local cloud simulation.

| Run | What the runner must observe |
| --- | --- |
| A · Band pressed | A band double press opens the cancel window and Tier 1 reaches guardians and 112 within 15 seconds. |
| B · Phone switched off | The cloud detects missed heartbeats in the same session, the prompt expires unanswered and Tier 1 delivers while the phone remains silent. Manual help cannot pass this check. |
| C · Battery dies | A 5% battery heartbeat precedes silence. The cloud reports a dead battery and only guardians receive a notice, without a prompt or alarm. |
| D · No internet | SMS fallback queues app alerts. Restoring connectivity empties the queue and produces matching logged app deliveries. |
| E · Accidental press | PIN `1234` cancels the pending band press. No escalation or dispatch occurs through the cancel window. |
| F · Phone snatched | Duress PIN `1122` starts a silent Tier 1 alert without forcing the active emergency screen. |

A missing event at the deadline, a failed check or **Stop** records FAIL. Stop ends verification only. Use the normal controls to resolve any pending alert or restore connectivity. A successful Tier 1 check leaves the escalation engine running, so you can watch the 300 m and 500 m tiers or stand down.

B and C reuse an active journey or start one to Charminar. The simulated phone stays off for inspection. Use **Phone on** in the drawer to resume, or start another scenario after clearing the previous alert. The runner restores a silent phone and reconnects queued alerts before a new run. End an existing journey before changing speed if you want the new heartbeat interval.

### Read the measurements

The Metrics panel shows heartbeats sent and newly missed during the run. Trigger-to-Tier-1 starts at the original trigger or cloud prompt. Silence-to-Tier-1 begins at the last heartbeat seen by the cloud and includes both detection and confirmation. A dash means the event did not occur. Running a scenario again replaces its previous result. Restarting the app clears these measurements.
