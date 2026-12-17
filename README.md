# Walk Me Home

**A women's safety net that still raises an alarm when the phone goes silent.**

Team YUKTHI · SEVA First Innovation Challenge 2026

> **Current build status: Stage 2 (onboarding, home, guardians, journey).**
> The emergency flows, triggers, Demo Control Panel, and P1 features are not built yet.
> See [Current status](#current-status) and [Not yet implemented](#not-yet-implemented).

---

## Contents

1. [Current status](#current-status)
2. [Quick start](#quick-start)
3. [How the app is organized](#how-the-app-is-organized)
4. [Implemented features and how they work](#implemented-features-and-how-they-work)
5. [Safety timings](#safety-timings)
6. [Android setup](#android-setup)
7. [BLE hardware guide](#ble-hardware-guide)
8. [Tests and checks](#tests-and-checks)
9. [Project structure](#project-structure)
10. [Not yet implemented](#not-yet-implemented)
11. [Design choices and assumptions](#design-choices-and-assumptions)
12. [Third-party notes](#third-party-notes)

---

## Current status

| Stage | Scope | Status in this repository |
| --- | --- | --- |
| Stage 1 | Project setup, theme, domain models, service interfaces, mocks, BLE stub, MockCloud, HeartbeatMonitor | **Complete** |
| Stage 2 | Onboarding, home, guardians, journey, check-ins | **Complete** |
| Stage 3 | Triggers, dead-man's switch flow, escalation engine, emergency screen, guardian view | Not started; no Dart files yet |
| Stage 4 | Demo Control Panel, Scenario Runner, metrics | Not started; no Dart files yet |
| Stage 5 | P1 features, full run guide, final hardware guide | Not started; no Dart files yet |

**What works today in code:** the service layer, data layer, and the Stage 2 screens. Band events, server-side heartbeat monitoring, simulated alerts with SMS fallback, the simulated GPS route, and the volunteer directory work and have tests. Onboarding, Home, Guardians, and Journey mode are built and wired.

**What you see when you run the app:** three onboarding screens, then Home with band status, journey card, guardians, and the demo badge. From Home you can manage 2 to 3 guardians (saved on the phone) and start a journey. A journey shows an offline route map, ETA, heartbeats, check-in reminders, and an arrival button. Emergency triggers (SOS, shake, dead-man prompt) are not built yet.

This README documents only what is actually in the workspace. The [Not yet implemented](#not-yet-implemented) section lists the missing P0 and P1 features without softening the status.

---

## Quick start

### Requirements

- Flutter 3.47.0 stable or compatible Flutter 3.x
- Dart 3.13.0 (comes with the Flutter version above)
- Android SDK for Android builds (this project compiled against Android SDK 36)
- Java 17
- An Android device or emulator for `flutter run`

No API keys, accounts, paid services, or backend are needed. Everything runs locally.

### Run the app

```bash
flutter pub get
flutter devices
flutter run
```

### Run the checks

```bash
flutter analyze
flutter test
```

### Build a debug APK

```bash
flutter build apk --debug
```

The APK is written to:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

### Switch the band implementation

Demo mode is the default. The single build-time flag is `USE_MOCK_WEARABLE`:

```bash
# Default: simulated demo band
flutter run

# Real BLE stub: compiles, but real hardware is required and not tested
flutter run --dart-define=USE_MOCK_WEARABLE=false
```

The flag is read in `lib/core/config/app_config.dart`. See [BLE hardware guide](#ble-hardware-guide) before using the second command.

### Fonts and offline use

The Inter font family is bundled in `assets/fonts/` and declared in `pubspec.yaml`. The font works offline. The journey map draws the route as lines and markers without network map tiles, so it also works offline.

---

## How the app is organized

The code uses four layers.

| Layer | Folder | Role |
| --- | --- | --- |
| Core | `lib/core/` | Theme, palette, constants, safety timings, config flag, Riverpod providers, shared widgets, geo helpers |
| Domain | `lib/domain/` | Plain data models and service interfaces. No UI and no mock data. |
| Data | `lib/data/` | Implementations behind the interfaces: mocks, BLE stub, heartbeat monitor, MockCloud |
| Features | `lib/features/` | Screens and controllers. Stage 2 has onboarding, home, guardians, and journey files. Later stages add the rest. |

### Dependency flow

```text
main.dart
  ├─ SharedPreferencesStore.open()
  └─ ProviderScope (overrides keyValueStoreProvider)
       └─ WalkMeHomeApp → MaterialApp.router
            └─ routerProvider (go_router)
                 ├─ /onboarding  → OnboardingScreen (3 pages)
                 ├─ /home        → HomeScreen
                 ├─ /guardians   → GuardiansScreen
                 ├─ /journey/start → JourneySetupScreen
                 └─ /journey     → JourneyScreen

Providers (lib/core/providers/app_providers.dart)
  ├─ keyValueStoreProvider ─────> KeyValueStore
  │       ├─ SharedPreferencesStore       (app)
  │       └─ InMemoryStore                (tests)
  ├─ guardianRepositoryProvider ─> GuardianRepository
  ├─ onboardingCompletedProvider ─> OnboardingController (bool, persisted)
  ├─ demoSpeedProvider ─────────> DemoSpeedController (persisted)
  ├─ safetyConfigProvider ──────> SafetyConfig (real or demo 5x)
  ├─ wearableServiceProvider ───> WearableService
  │       ├─ MockWearableService          (default demo band)
  │       └─ BleWearableService           (when USE_MOCK_WEARABLE=false)
  ├─ bandStatusProvider ────────> Stream<WearableStatus>
  ├─ cloudServiceProvider ──────> CloudService
  │       └─ MockCloud
  │             └─ HeartbeatMonitor       (own Timer)
  ├─ alertGatewayProvider ──────> AlertGateway
  │       └─ MockAlertGateway
  ├─ locationServiceProvider ───> LocationService
  │       └─ MockLocationService
  └─ volunteerDirectoryProvider ─> VolunteerDirectory
          └─ MockVolunteerDirectory

Feature controllers
  ├─ guardianListProvider ──────> GuardianController (2 to 3 guardians, persisted)
  └─ journeyControllerProvider ─> JourneyController (journey, heartbeats, ETA, check-ins)
```

### Important rules built into the code

- Every band input goes through `WearableService`. No feature may import a mock class directly.
- Every backend action goes through `CloudService`. The server-side heartbeat monitor sits behind that interface.
- The band implementation is chosen in one place: `AppConfig.useMockWearable`.
- Features in later stages must use the providers in `lib/core/providers/app_providers.dart`, not the concrete mock classes.
- The Demo Control Panel and Scenario Runner are the only future code allowed to drive `MockWearableService` simulation methods.
- No code sends real SMS, calls, or alerts.

---

## Implemented features and how they work

### At a glance

| Capability | Main files | What is real now | What is not there yet |
| --- | --- | --- | --- |
| Band hardware abstraction | `lib/domain/services/wearable_service.dart`, `lib/domain/models/wearable_event.dart`, `wearable_status.dart` | Full interface, event types, status model, LED patterns | UI listeners |
| Simulated demo band | `lib/data/mock/mock_wearable_service.dart` | Working event and status streams, demo drivers | Demo Control Panel and Scenario Runner |
| BLE band stub | `lib/data/ble/ble_constants.dart`, `ble_wearable_service.dart` | Compiling scan, connect, notify, read, and write code | Real firmware UUIDs, permission prompts, hardware testing |
| Server-side heartbeat monitor | `lib/data/cloud/heartbeat_monitor.dart` | Own timer, missed count, dead-man signals, tests | "Are you OK?" prompt UI and escalation |
| Onboarding | `lib/features/onboarding/onboarding_screen.dart` | 3 pages (welcome, how it works, guardian circle), completion flag | Runtime permission requests |
| Home | `lib/features/home/home_screen.dart` | Band status card, journey card, guardian summary, explainer | SOS button |
| Journey mode | `lib/features/journey/` | Setup, offline map, ETA, phone heartbeat sender, check-in reminders, arrive/end | Dead-man confirm flow, live escalation |
| Persistence | `lib/data/local/key_value_store.dart`, `lib/data/repositories/guardian_repository.dart` | Guardians, onboarding flag, and speed saved with `shared_preferences` | Settings and full data deletion |
| Mock backend | `lib/data/cloud/mock_cloud.dart` | Session management and broadcast streams | Real backend and escalation engine |
| Simulated alert gateway | `lib/data/mock/mock_alert_gateway.dart` | Simulated delivery, SMS fallback, queued retry | Trigger wiring and UI |
| Simulated location | `lib/data/mock/mock_location_service.dart` | 12-point route with timed position updates, used by the offline journey map | Real GPS source and online map tiles |
| Volunteer directory | `lib/data/mock/mock_volunteer_directory.dart` | Radius search for volunteers and fixed responders | Volunteer card and accept/decline flow |
| Guardians | `lib/domain/models/guardian.dart`, `lib/data/repositories/guardian_repository.dart`, `lib/features/guardians/` | Model, 3 seeded guardians, list, add/edit/remove, 2-to-3 limit, visibility switch, persistence | Guardian view for alerts (Stage 3) |
| Safety timings | `lib/core/constants/safety_config.dart` | Real and Demo 5x timing sets, journey check-in interval, speed switch on journey setup | Emergency timers that use confirm, cancel, and tier delays (Stages 3 and 4) |
| Theme and shared widgets | `lib/core/theme/`, `lib/core/widgets/` | Palette, Material 3 theme, card, demo badge | Bottom navigation and SOS visuals |
| Android foundation | `android/`, `pubspec.yaml` | Manifest, Gradle setup, bundled fonts, debug APK build | Release signing and store setup |

### 1. Band hardware abstraction layer (HAL)

**Goal:** features must not care whether the band is simulated or real.

**How it is implemented:**

- `lib/domain/services/wearable_service.dart` defines `WearableService`:
  - `Stream<WearableEvent> get events`
  - `Stream<WearableStatus> get status`
  - `WearableStatus get currentStatus`
  - `Future<void> connect()`
  - `Future<void> disconnect()`
  - `Future<void> confirmHaptic()`
  - `Future<void> setLed(LedPattern p)`
  - `Future<void> dispose()`
- `lib/domain/models/wearable_event.dart` defines:
  - `WearableEventType`: `connected`, `disconnected`, `buttonDoublePress`, `buttonLongPress`, `batteryUpdate`, `batteryLow`, `heartbeat`.
  - `WearableEvent`: `type`, `at`, optional `batteryPercent`, optional `lat`, optional `lng`.
  - `LedPattern`: `off` (`0x00`), `idle` (`0x01`), `journey` (`0x02`), `warning` (`0x03`), `emergency` (`0x04`), `silent` (`0x05`).
- `lib/domain/models/wearable_status.dart` defines `BandConnection` (`disconnected`, `connecting`, `connected`) and `WearableStatus` (`connection`, optional `batteryPercent`, `updatedAt`, `isMock`).
- `lib/core/providers/app_providers.dart` chooses the implementation:
  - `mockWearableServiceProvider` creates `MockWearableService`.
  - `wearableServiceProvider` returns the mock when `AppConfig.useMockWearable` is `true`, otherwise it creates `BleWearableService`.
- `lib/core/config/app_config.dart` holds the only switch:
  - `AppConfig.useMockWearable` is a compile-time constant read from `USE_MOCK_WEARABLE`, default `true`.
  - `AppConfig.bandModeLabel` is `Band: demo mode (simulated)` in demo mode and `Band: real BLE` otherwise.
  - No UI uses this label yet. It is ready for the home and demo screens in later stages.

**MockWearableService behavior:**

- Starts in the connected state with battery at 82% and `isMock: true`.
- `events` and `status` are broadcast streams, so many listeners can subscribe.
- `connect()` moves a disconnected band back to connected and emits `connected`.
- `disconnect()` emits `disconnected` and updates status.
- `confirmHaptic()` increments an internal confirmation count.
- `setLed(LedPattern)` records the requested pattern.
- Demo driver methods:
  - `simulateDoublePress()` emits `buttonDoublePress`; returns `false` when disconnected.
  - `simulateLongPress()` emits `buttonLongPress`; returns `false` when disconnected.
  - `simulateBatteryUpdate(percent)` updates status, emits `batteryUpdate`, and also emits `batteryLow` when the value is at or below the threshold.
  - `simulateBatteryLow([percent = 5])` drops battery to the low value and emits the low-battery events.
  - `simulateDisconnect()` emits `disconnected`.
  - `simulateHeartbeat()` emits a band `heartbeat` event. This is separate from the cloud heartbeat ping.
- These `simulate*` methods have no screen yet. They are the hooks for the Demo Control Panel and Scenario Runner in Stage 4.

**BleWearableService behavior:**

- A compile-safe stub using `flutter_blue_plus` 2.x. It is not tested with a physical band.
- Checks that Bluetooth is supported and switched on.
- Scans for the placeholder band service UUID for up to 8 seconds.
- Connects to the first match with a 12-second timeout.
- Discovers services and looks for the placeholder button and command characteristics, plus the standard Battery Service.
- Subscribes to button notifications, reads battery level, and asks for battery notifications.
- Emits `connected` and `disconnected` events and parses the button and battery payloads.
- Writes LED and haptic commands to the command characteristic.
- Cleans up subscriptions and disconnects on errors or disposal. If no band or no matching characteristic is found, it stays disconnected and does not fake a connection.
- Uses `License.nonprofit` on connect, because `flutter_blue_plus` 2.x requires a licence value. Commercial use needs a paid commercial licence.

Full UUIDs and payloads are in [BLE hardware guide](#ble-hardware-guide).

**Not in this stage:** the home band card, the disabled "Use real band (coming soon)" toggle, band event listeners for SOS, and BLE runtime permission prompts.

### 2. Server-side heartbeat monitor and dead-man's switch core

**Goal:** the alarm must still rise when the phone goes silent. That decision belongs to the server side, not the phone.

**How it is implemented:**

- `lib/domain/services/cloud_service.dart` defines the backend boundary:
  - `heartbeatUpdates`: stream of monitor snapshots.
  - `deadManSignals`: stream of dead-man signals.
  - `latestHeartbeat`: latest snapshot.
  - `startMonitoring(MonitoringSession)`.
  - `recordHeartbeat(HeartbeatPing)`.
  - `stopMonitoring(sessionId: ..., reason: ...)`.
  - `dispose()`.
- `lib/domain/models/heartbeat.dart` defines:
  - `MonitoringSession`: session id, start time, starting battery, heartbeat interval, missed threshold, battery-low percent.
  - `HeartbeatPing`: session id, battery percent, `batteryLow` flag, optional location.
  - `HeartbeatSnapshot`: received count, current missed count, threshold, last battery, low flag, timestamps, last location.
  - `DeadManSignalKind`: `needsConfirmation` and `batteryDied`.
  - `DeadManSignal`: session id, kind, time, missed count, last heartbeat time, last battery, last location.
- `lib/data/cloud/heartbeat_monitor.dart` owns its own `Timer.periodic`. It does not use a timer from the phone. The tick period is one quarter of the heartbeat interval, kept between 50 ms and 2500 ms, so detection is prompt.
- `lib/data/cloud/mock_cloud.dart` owns one `HeartbeatMonitor`. It manages the active session, ignores heartbeats from other sessions, and turns monitor callbacks into broadcast streams.

**The monitor algorithm:**

1. `start(...)` stops any old session, sets `lastHeartbeatAt` to the current time, resets counters, starts the periodic check timer, and emits the first snapshot.
2. `recordHeartbeat(ping)` accepts only the active session. It updates the last heartbeat time, received count, battery percent, low-battery flag, and location. It resets missed count to zero and re-arms the signal for the next silence period.
3. On each tick, the monitor counts whole heartbeat intervals since the last heartbeat:
   `missed = floor((now - lastHeartbeatAt) / heartbeatInterval)`.
4. A snapshot is emitted when the missed count changes.
5. When `missed >= missedThreshold` and no signal has been raised yet for this silence, the monitor raises exactly one `DeadManSignal`:
   - `DeadManSignalKind.batteryDied` when the last heartbeat had a low-battery flag (set by the ping or by battery percent at or below the threshold).
   - `DeadManSignalKind.needsConfirmation` when no low-battery flag was seen.
6. A new heartbeat resets the missed count and allows a later silence to raise a new signal.
7. `stop()` cancels the timer and clears the active session. `MockCloud.stopMonitoring` calls it only when a journey ends. The code comments and interface notes state clearly that "phone off" must not call `stopMonitoring`.

**Why this is server-side in the design:**

- `MockCloud` is the backend stand-in. It keeps the timer and decides when to raise a signal.
- The phone only sends heartbeats through `recordHeartbeat`. If the phone stops sending, the monitor still ticks.
- The test suite proves this without a phone: it starts a monitor, sends one heartbeat, then simply stops sending. The monitor detects three missed beats on its own timer.
- In a real deployment, a real backend replaces `MockCloud` behind `CloudService`. The phone side and UI need no logic change.
- For local development, `MockCloud` and the phone code share one Dart process. That is a limitation of the mock, not a change in responsibility: the monitor has its own timer and lifecycle.

**Low-battery handling in the monitor:**

- A low-battery flag (10% or less by default) on the last heartbeat changes the dead-man signal from "ask if she is OK" to "battery died".
- The monitor raises `batteryDied` after the missed-beat threshold. It does not itself send a guardian message.
- Sending the "battery died" notice to guardians is a controller job in Stage 3, using `AlertGateway`.

**Not in this stage:** the phone-side heartbeat sender, the "Are you OK?" prompt with the 60 s / 12 s countdown, the escalation call after no answer, and the guardian battery-died message flow.

### 3. Simulated alert gateway with SMS fallback

**Goal:** one interface sends guardian, 112, and responder alerts. It must work when internet is off and never send a real message.

**How it is implemented:**

- `lib/domain/services/alert_gateway.dart` defines `AlertGateway`:
  - `Stream<AlertDispatch> get dispatches`
  - `int get queuedCount`
  - `Future<List<AlertDispatch>> send(AlertRequest request)`
  - `Future<List<AlertDispatch>> retryQueued()`
  - `Future<void> reset()`
  - `Future<void> dispose()`
- `lib/domain/models/alert.dart` defines:
  - `AlertKind`: `sos`, `silentSos`, `deadManSwitch`, `batteryDied`.
  - `AlertTrigger`: `bandDoublePress`, `bandLongPress`, `inAppSos`, `shake`, `duressPin`, `deadManSwitch`.
  - `EscalationTier`: `tier1`, `tier2`, `tier3`, with title and detail text.
  - `RecipientKind`: `guardian`, `police`, `volunteer`, `fixedResponder`.
  - `AlertRecipient`, `AlertRequest`, `AlertDispatch`, `DeliveryChannel`, and `AlertDispatchStatus`.
- `lib/data/mock/mock_alert_gateway.dart` implements the gateway:
  - `send(request)` loops over every recipient and creates one simulated dispatch per recipient.
  - When `request.internetAvailable` is `true`, the channel is `appAlert` and the status is `delivered`. The note includes the alert kind, recipient, location note when shared, and "Nothing was really sent."
  - When internet is off, the channel is `smsFallback`. The status is `delivered` as a simulated SMS, `queuedForRetry` is `true`, and the request and recipient are added to an internal retry queue.
  - `retryQueued()` clears the queue and emits simulated `appAlert` deliveries for each queued item, with notes saying the alert was delivered after internet returned.
  - `queuedCount` reports the size of the retry queue.
  - `reset()` clears the queue without sending anything.
  - Dispatch ids use `uuid`.
- `MockAlertGateway` never calls a telephony API. The app declares no SMS or call permissions. The demo badge text is a constant in `AppConfig`.

**Not in this stage:** calling the gateway from triggers or the escalation engine, the visual tier timeline, and the UI that shows "SMS fallback" or "Retry queued".

### 4. Simulated location service

**Goal:** journey mode needs live positions and a fixed 12-point demo route without leaking mock data into feature code.

**How it is implemented:**

- `lib/domain/services/location_service.dart` defines `LocationService`:
  - `positions`: broadcast stream of `GeoPoint`.
  - `currentPosition`, `route`, `isTracking`.
  - `startTracking()`, `refreshCurrentPosition()`, `stopTracking()`, `dispose()`.
- `lib/data/mock/mock_location_service.dart` implements it:
  - Owns a fixed 12-point route from Koti to Charminar in Hyderabad, about 3 km.
  - `route` returns an unmodifiable copy of the 12 points.
  - `startTracking()` emits the first point at once, then one new point every `stepInterval` (default 2 seconds) up to point 12. It stops the timer at the last point.
  - `stopTracking()` stops the timer and resets the position to the first point for a clean next journey.
  - Each position is a `GeoPoint(lat, lng)`. No map package is used in this layer.
- `lib/core/utils/geo_math.dart` supplies the Haversine distance function, the offset-by-distance-and-bearing helper, and a compass label helper. The volunteer directory uses this helper.

**Not in this stage:** a `geolocator`-backed implementation, permission requests, the live map, the route polyline on a map, elapsed time and ETA calculation, and offline map fallback.

### 5. Volunteer directory

**Goal:** find verified volunteers inside 300 m and 500 m, plus fixed responders, behind one interface.

**How it is implemented:**

- `lib/domain/services/volunteer_directory.dart` defines:
  - `findNearbyVolunteers(center, radiusMeters)`.
  - `findNearbyFixedResponders(center, radiusMeters)`.
- `lib/domain/models/responder.dart` defines `ResponderKind` (`verifiedVolunteer`, `shop`, `securityGuard`, `petrolPump`) and `Responder` with id, name, kind, location, distance in metres, optional phone, rating, and a verified flag.
- `lib/data/mock/mock_volunteer_directory.dart` holds seven mock seeds. Each responder is placed at a fixed distance and bearing from the search centre using `offsetPoint`, so the 300 m and 500 m tier radii always produce a useful demo.

| Mock responder | Kind | Distance from search centre | Returned at |
| --- | --- | --- | --- |
| Meera Nair | Verified volunteer | 140 m | 300 m, 500 m |
| Rahul Verma | Verified volunteer | 260 m | 300 m, 500 m |
| Divya Rao | Verified volunteer | 385 m | 500 m only |
| Imran Khan | Verified volunteer | 460 m | 500 m only |
| Sai Medical Shop | Shop | 170 m | Fixed responder query |
| Metro Security Desk | Security guard | 320 m | Fixed responder query |
| City Petrol Pump | Petrol pump | 450 m | Fixed responder query |

- Queries filter seeds by `distanceMeters <= radiusMeters`, sort by distance, and return an unmodifiable list.
- A 300 m volunteer query returns two verified volunteers. A 500 m query returns four. A 500 m fixed-responder query returns three.
- The distances and people are mock data. Real volunteer data would replace the mock behind the interface.

**Not in this stage:** the Tier 2 and Tier 3 escalation calls, the volunteer alert card with approximate distance, the safe guidance text, Accept and Decline actions, and revealing exact location after acceptance.

### 6. Guardian model and demo seed

**Goal:** give later guardian and emergency screens a stable data model and demo data.

**How it is implemented:**

- `lib/domain/models/guardian.dart` defines `Guardian`:
  - `id`, `name`, `phone`, `relation`.
  - `canSeeLocation` (default `true`) for the per-guardian privacy switch.
  - `copyWith`, `toJson`, and `fromJson`.
- `lib/data/mock/demo_seed.dart` seeds three guardians:
  - Amma, Mother, `+91 90000 00001`.
  - Arjun, Brother, `+91 90000 00002`.
  - Sneha, Friend, `+91 90000 00003`.
- All three seeds have `canSeeLocation: true`.
- `AppConstants.minGuardians` is 2 and `AppConstants.maxGuardians` is 3.
- `AppConstants.relationOptions` provides relation choices for the future edit form.

**Stage 2:** the guardians list, add and edit forms, the 2-to-3 limit, the visibility switches, and saving with `shared_preferences` are now built. See [Stage 2 screens and controllers](#12-stage-2-screens-and-controllers).

### 7. Safety timing configuration

**Goal:** put every safety timing and threshold in one place so real timings and Demo 5x timings cannot drift apart.

**How it is implemented:**

- `lib/core/constants/safety_config.dart` defines `DemoSpeed` (`real`, `fast5x`) and `SafetyConfig`.
- Two constant instances exist: `SafetyConfig.real` and `SafetyConfig.demo5x`.
- `SafetyConfig.forSpeed(...)` picks one. `copyWith(speed: ...)` returns the matching instance.
- `scaled(baseDuration)` divides a base duration by the speed factor (5 in demo mode, 1 in real mode).
- `tier2RadiusMeters` defaults to 300 and `tier3RadiusMeters` defaults to 500.
- The config is passed explicitly to services (for example, into `MonitoringSession`) instead of being read as a global inside services. That lets tests use short intervals.
- `journeyCheckInInterval` sets how often the journey screen asks the walker to check in (2 minutes real, 24 seconds in Demo 5x).
- `demoSpeedProvider` stores the selected speed (default Demo 5x, saved locally). `safetyConfigProvider` returns the matching `SafetyConfig`. The journey setup screen has a Real 1x / Demo 5x switch.

See the [Safety timings](#safety-timings) table.

**Not in this stage:** timers that use `tier2Delay`, `tier3Delay`, `confirmWindow`, or `cancelWindow`. The values exist and are tested indirectly where used; the emergency engine arrives in Stages 3 and 4.

### 8. Theme, palette, and shared widgets

**Goal:** one calm visual system based on the approved palette, Material 3, and bundled Inter.

**How it is implemented:**

- `lib/core/theme/app_colors.dart` holds the palette:

| Token | Hex | Use |
| --- | --- | --- |
| Navy | `#1B2A49` | Text and headers |
| Teal | `#0F8B8D` | Primary actions |
| Mint | `#E3F4F4` | Soft surfaces |
| Warm orange | `#E8772E` | Warnings and accents |
| Alert red | `#D64550` | Emergency only |
| Green | `#2E9E6B` | Safe state |
| Background | `#F7FAFC` | Page background |
| Card | `#FFFFFF` | Cards |
| Border | `#D9E1E8` | 1 px card and input borders |

- Supporting tones (muted navy, soft orange, soft red, soft green, shadow) live in the same file.
- `lib/core/theme/app_theme.dart` builds the light Material 3 theme:
  - Colour scheme seeded from teal with the palette tokens applied.
  - Inter as the app font, with text styles for display, headline, title, body, and label roles.
  - Button themes with rounded 16 px corners, 52 dp minimum height for primary and outlined buttons, and 48 dp minimum for text buttons.
  - Input decoration with 16 px corners, white fill, 1 px border, and a teal focus border.
  - Navigation bar styling with mint indicator and selected teal labels.
  - Chip, switch, divider, snackbar, dialog, bottom sheet, tooltip, progress, and text selection styles.
- `lib/core/widgets/app_card.dart` is a reusable card: white, 1 px border, 20 px corner radius, soft shadow, optional tap handler, and optional semantic label.
- `lib/core/widgets/demo_badge.dart` is a small pill that always shows `Demo: simulated alerts, nothing is really sent`. It uses a warm orange dot and border, safe orange text contrast, one line with ellipsis, and an explicit semantic label.
- `lib/app.dart` uses the theme and `routerProvider`. Every Stage 2 screen shows the demo badge.
- Only the light theme is implemented. Dark mode is optional in the original brief and is not built.

**Not built yet:** bottom navigation, the hold-to-SOS button, the status ring, and emergency screen layouts.

### 9. Riverpod wiring and app entry

**How it is implemented:**

- `lib/main.dart` opens `SharedPreferencesStore`, calls `WidgetsFlutterBinding.ensureInitialized()`, and runs `ProviderScope` with `keyValueStoreProvider` overridden by that store.
- `lib/core/providers/app_providers.dart` defines every core provider. Each service provider registers `ref.onDispose` so timers and stream controllers are closed when the provider container ends.

| Provider | Type returned | Implementation |
| --- | --- | --- |
| `keyValueStoreProvider` | `KeyValueStore` | Must be overridden; `SharedPreferencesStore` in the app, `InMemoryStore` in tests |
| `guardianRepositoryProvider` | `GuardianRepository` | Loads and saves guardian JSON |
| `onboardingCompletedProvider` | `OnboardingController` | Boolean flag saved locally |
| `demoSpeedProvider` | `DemoSpeedController` | Real or Demo 5x, saved locally |
| `safetyConfigProvider` | `SafetyConfig` | Derived from `demoSpeedProvider` |
| `mockWearableServiceProvider` | `MockWearableService` | Demo band, exposed only for demo tooling |
| `wearableServiceProvider` | `WearableService` | Mock or BLE stub, selected by `AppConfig.useMockWearable` |
| `cloudServiceProvider` | `CloudService` | `MockCloud` |
| `alertGatewayProvider` | `AlertGateway` | `MockAlertGateway` |
| `locationServiceProvider` | `LocationService` | `MockLocationService` |
| `volunteerDirectoryProvider` | `VolunteerDirectory` | `const MockVolunteerDirectory()` |

- `lib/app.dart` is small: `MaterialApp.router` with title, no debug banner, `AppTheme.light`, and `routerProvider`.
- `lib/app_router.dart` defines `AppRoutes` and a `GoRouter` with a redirect: a new user goes to `/onboarding`; a user who finished onboarding goes to `/home`.
- Feature controllers live with their features: `GuardianController` in `lib/features/guardians/guardian_controller.dart` and `JourneyController` in `lib/features/journey/journey_controller.dart`.
- Emergency state notifiers arrive in Stage 3.

### 10. Domain models prepared for later stages

Some models exist now so later screens do not need to reshape the core.

| Model | File | Current use |
| --- | --- | --- |
| `GeoPoint` | `lib/domain/models/geo_point.dart` | Location, route, responders, heartbeats |
| `WearableEvent`, `WearableEventType`, `LedPattern` | `lib/domain/models/wearable_event.dart` | Band interface, mocks, BLE stub |
| `BandConnection`, `WearableStatus` | `lib/domain/models/wearable_status.dart` | Band interface, mocks, BLE stub |
| `MonitoringSession`, `HeartbeatPing`, `HeartbeatSnapshot`, `DeadManSignal` | `lib/domain/models/heartbeat.dart` | Cloud service and monitor |
| `AlertKind`, `AlertTrigger`, `EscalationTier`, `AlertRecipient`, `AlertRequest`, `AlertDispatch` | `lib/domain/models/alert.dart` | Alert gateway; tier labels ready for the escalation UI |
| `Responder`, `ResponderKind` | `lib/domain/models/responder.dart` | Volunteer directory |
| `Guardian` | `lib/domain/models/guardian.dart` | Guardian screens and repository |
| `Journey`, `JourneyStatus` | `lib/domain/models/journey.dart` | Journey controller and journey screen |
| `EventLogEntry`, `EventLogType` | `lib/domain/models/event_log.dart` | Journey log on the journey screen; emergency and evidence logs come later |
| `Incident`, `FollowUpStage` | `lib/domain/models/incident.dart` | Defined for emergency records and follow-up tracking; no controller or storage yet |

`Incident` already carries fields for alert kind, trigger, start and end time, silent flag, destination, location, simulated audio and live-link labels, activated tiers, dispatches, log entries, follow-up stage, summary, and heartbeat metrics. Nothing populates it yet.

### 11. App constants for later features

`lib/core/constants/app_constants.dart` defines:

- App name, tagline, team name, and emergency number `112`.
- Demo PINs: normal PIN `1234`, duress PIN `1122`.
- Minimum and maximum guardians: 2 and 3.
- In-app SOS hold time: 2 seconds.
- Shake trigger: 2.7 g threshold, 3 hits inside 900 ms.
- Demo destination label `Charminar` and route point count 12.
- Relation options for guardian forms.
- Destination suggestions for journey setup.

The guardian limits, relation options, and destination suggestions are used by the Stage 2 screens. The PINs, hold time, and shake values are not connected to any trigger yet. The PINs are plain demo constants and are not stored securely.

### 12. Stage 2 screens and controllers

#### Onboarding (3 screens)

- `lib/features/onboarding/onboarding_screen.dart` uses a `PageView` with three pages:
  1. **Welcome:** app name, tagline, a short safety-net promise, and the team line.
  2. **How it works:** three numbered steps (start a journey, phone goes silent, help in stages) plus a demo notice.
  3. **Guardians:** the seeded guardian circle with a working location switch for each guardian.
- Dots show the current page. Skip jumps to the last page. Next moves forward.
- The last button calls `OnboardingController.complete()`, which saves `onboarding_completed_v1` in local storage. The router then moves to Home.
- On later launches, the saved flag is read in the provider and the router opens Home directly.

#### Home

- `lib/features/home/home_screen.dart` shows:
  - Header with app name and team line.
  - **Band card:** connected or not connected state, battery bar, band mode label, and a low-battery note.
  - **Journey card:** when a journey is active, it shows destination, time left, arrival time, and an Open journey button. Otherwise it shows Start a journey and the last journey result.
  - **Guardians card:** count out of 3, guardian initials and names, and a Manage button.
  - **How the safety net works:** short summary using the active heartbeat interval and missed threshold.
- The demo badge is pinned below the scrolling content so it is always visible.
- Band state comes from `bandStatusProvider`, which follows the `WearableService.status` stream. The initial value uses `currentStatus` before the first stream event.

#### Guardians

- `lib/data/local/key_value_store.dart` defines `KeyValueStore`, with `SharedPreferencesStore` for the app and `InMemoryStore` for tests.
- `lib/data/repositories/guardian_repository.dart` loads and saves guardians as JSON under `guardians_v1`. On first run, or if the data is damaged, it returns the three demo guardians.
- `GuardianController` (`guardianListProvider`) enforces the rules:
  - Add is blocked at 3 guardians.
  - Remove is blocked at 2 guardians.
  - Every add, edit, remove, and visibility change is saved at once.
- `lib/features/guardians/guardians_screen.dart` shows guardian cards with name, relation, phone, edit and remove buttons, and a location switch per guardian.
- `lib/features/guardians/guardian_form_sheet.dart` is a bottom-sheet form with validation (name required, phone 10 to 15 digits, relation picker). The phone is never dialled or messaged.

#### Journey mode and check-ins

- `JourneySetupScreen` takes a destination (free text or one of the suggestions), expected minutes (5 to 60 on a slider), and the timing speed (Real 1x or Demo 5x).
- `JourneyController` (`journeyControllerProvider`) owns the active journey:
  - Creates a `Journey` with a UUID.
  - Starts `LocationService.startTracking()` and listens to `positions`.
  - Calls `CloudService.startMonitoring(...)` with the active `SafetyConfig` values, so the server-side `HeartbeatMonitor` owns its own timer.
  - Sends `HeartbeatPing` messages at every heartbeat interval through `CloudService.recordHeartbeat(...)`, with band battery, low-battery flag, and current location.
  - Schedules a check-in reminder every `journeyCheckInInterval`. The journey screen shows an orange card with an "I'm safe — check in" button. A manual "Check in now" button is always available. Each check-in is stored in state and sends an immediate heartbeat.
  - Updates the position, nearest route point, and remaining time as location points arrive. ETA is the expected journey time multiplied by the fraction of route distance left. The arrival time is recalculated from that.
  - Watches the band status stream and shows a warning if the band link drops or the band battery is low. Heartbeats still run from the phone.
  - On "I've arrived safely" or "End journey without arriving", it cancels timers, stops location tracking, stops cloud monitoring for that session, and records the final `JourneyStatus` (`completed` or `endedByUser`).
- `JourneyMap` uses `flutter_map` with no tile layer. It draws the route polyline, start marker, destination flag, and current position marker on a soft background, so it needs no internet and makes no map requests.
- The journey screen shows the map, destination card, ETA and arrival time, heartbeat count, progress bar, check-in banner, band warnings, action buttons, a status card, and a timestamped journey log.
- If the user goes back to Home during a journey, the controller keeps running. Home shows an Open journey card so the walker can return to the live screen.
- Band input still goes through `WearableService` only. In Stage 2 the journey screen reads connection and battery status; band button triggers arrive in Stage 3.

---

## Safety timings

Values from `lib/core/constants/safety_config.dart`:

| Setting | Real timings | Demo 5x | Notes |
| --- | --- | --- | --- |
| Heartbeat interval | 10 s | 2 s | Phone heartbeat period; the monitor ticks four times per interval |
| Missed heartbeat threshold | 3 | 3 | Signals fire after 3 full intervals without a heartbeat |
| "Are you OK?" confirm window | 60 s | 12 s | Escalate if there is no answer; UI timer not built yet |
| Accidental-press cancel window | 5 s | 5 s | Kept at 5 s in both modes because the brief gave one value for it |
| Tier 2 delay | 10 s | 2 s | Verified volunteers within 300 m; engine not built yet |
| Tier 3 delay | 30 s | 6 s | Widen to 500 m and add fixed responders; engine not built yet |
| Journey check-in reminder | 2 min | 24 s | Journey screen shows the "Are you safe?" check-in card |
| Battery-low flag | 10% or less | 10% or less | Low flag before silence means `batteryDied`, not an emergency signal |
| Tier 2 radius | 300 m | 300 m | Used by the volunteer directory when called |
| Tier 3 radius | 500 m | 500 m | Used by the volunteer directory when called |
| Speed factor | 1x | 5x | `scaled(base)` divides by this factor |

`demoSpeedProvider` selects between `SafetyConfig.real` and `SafetyConfig.demo5x` (default Demo 5x, saved locally). The journey setup screen has the switch; the Demo Control Panel in Stage 4 will also control it.

---

## Android setup

### Manifest permissions

From `android/app/src/main/AndroidManifest.xml`:

| Permission | Why it is declared |
| --- | --- |
| `INTERNET` | Map tiles in a later stage and future backend sync |
| `ACCESS_FINE_LOCATION` | Journey location, guardian live map, volunteer proximity |
| `ACCESS_COARSE_LOCATION` | Approximate location |
| `RECORD_AUDIO` | Onboarding microphone permission; audio clips are simulated for now |
| `POST_NOTIFICATIONS` | Local notifications in later stages |
| `VIBRATE` | Haptic feedback |
| `BLUETOOTH_SCAN` | Future BLE band discovery on Android 12+ |
| `BLUETOOTH_CONNECT` | Future BLE band connection on Android 12+ |
| `BLUETOOTH` (max SDK 30) | Legacy BLE support on Android 11 and below |
| `BLUETOOTH_ADMIN` (max SDK 30) | Legacy BLE scanning on Android 11 and below |

Additional manifest details:

- `android.hardware.bluetooth_le` is declared with `android:required="false"`, so devices without BLE can still install the app.
- No `SEND_SMS` or `CALL_PHONE` permission is declared. The app never sends real SMS or places real calls.
- `android:allowBackup="false"` and `android:fullBackupContent="false"` keep local app data out of Android cloud backup.
- App label is `Walk Me Home`.
- These permissions are declared, but no runtime permission request UI exists yet. The Stage 2 onboarding does not request permissions.

### Gradle setup

From `android/app/build.gradle.kts`:

- `namespace` and `applicationId`: `com.yukthi.walk_me_home`.
- `compileSdk = flutter.compileSdkVersion` (Android SDK 36 with this Flutter version).
- `minSdk = maxOf(flutter.minSdkVersion, 23)`.
- Java 17 source and target compatibility.
- Core library desugaring enabled with `com.android.tools:desugar_jdk_libs:2.1.5`, required by `flutter_local_notifications`.
- `multiDexEnabled = true`.
- Release build currently uses the debug signing config so `flutter run --release` works for a demo. This is not a store-ready signing setup.

### Dependency notes

- `flutter_local_notifications` is pinned to `^22.3.3`. Version 23.x requires Android SDK 37, while this Flutter 3.47 project compiles against SDK 36.
- `flutter_blue_plus` is `^2.3.17`. Version 2.x needs a licence argument on connect. The stub passes `License.nonprofit`.
- `flutter_map` and `latlong2` draw the offline journey map. No network tile layer is used.
- `shared_preferences` stores guardians, the onboarding flag, and the chosen timing speed. `go_router` handles navigation. `intl` formats clock times.
- `sensors_plus`, `vibration`, `geolocator`, and `flutter_local_notifications` are installed for later stages and are not called yet.
- `fake_async` is a dev dependency used by the heartbeat tests.

---

## BLE hardware guide

The band hardware is not built. This section explains the placeholder contract so firmware and app work can meet later.

### Placeholder GATT profile

Defined in `lib/data/ble/ble_constants.dart`.

| Item | UUID | Properties | Payload |
| --- | --- | --- | --- |
| Custom band service | `0000a000-0000-1000-8000-00805f9b34fb` | Primary service; scan filter | None |
| Button characteristic | `0000a001-0000-1000-8000-00805f9b34fb` | Notify | 1 byte: `0x01` = double press, `0x02` = long press |
| Command characteristic | `0000a002-0000-1000-8000-00805f9b34fb` | Write | LED: `[0x01, patternCode]`; haptic: `[0x02]` |
| Battery Service (standard) | `0000180f-0000-1000-8000-00805f9b34fb` (`0x180F`) | Standard service | None |
| Battery Level characteristic (standard) | `00002a19-0000-1000-8000-00805f9b34fb` (`0x2A19`) | Read and Notify | First byte = battery percent, 0 to 100 |

LED pattern codes:

| Pattern | Code | Meaning |
| --- | --- | --- |
| `off` | `0x00` | LED off |
| `idle` | `0x01` | Calm teal |
| `journey` | `0x02` | Journey active |
| `warning` | `0x03` | Battery warning |
| `emergency` | `0x04` | Emergency |
| `silent` | `0x05` | Silent alert |

Unknown button bytes are ignored safely. Battery bytes are clamped to 0 to 100.

### How the BLE stub behaves

1. Checks Bluetooth support and adapter state.
2. Scans for `BandGatt.serviceUuid` for 8 seconds.
3. Picks the first scan result with a non-empty platform name or advertised name.
4. Connects with `License.nonprofit`, 12-second timeout.
5. Discovers services and finds the button, command, and battery characteristics.
6. If the button or command characteristic is missing, it disconnects and stays disconnected.
7. Subscribes to button notifications.
8. Marks the band connected and emits `connected`.
9. Reads battery level and subscribes to battery notifications. Battery failures are ignored so a read-only battery or missing notify support does not break the link.
10. On remote disconnect, cancels subscriptions, clears the link, and emits `disconnected`.
11. `setLed` and `confirmHaptic` write to the command characteristic only while connected.

### Steps to connect real hardware later

1. Get the real service and characteristic UUIDs from the firmware team.
2. Replace the placeholder constants in `lib/data/ble/ble_constants.dart` and keep the payload rules aligned with firmware.
3. Review `BleWearableService` for bonding, reconnect, and Android BLE permission requirements. The stub does not request runtime BLE permissions.
4. Run with:
   ```bash
   flutter run --dart-define=USE_MOCK_WEARABLE=false
   ```
5. Test scan, connect, double press, long press, battery read, battery notify, LED write, haptic write, disconnect, and reconnect on a real phone and band.
6. For commercial use of `flutter_blue_plus`, buy the commercial licence and change the licence argument. The nonprofit/educational licence is used here for the challenge prototype.

### What the stub does not include

- Verified firmware UUIDs or payloads
- Pairing or bonding flow
- Automatic reconnect
- Firmware version or device information service
- Band-side SIM, GPS, or location parsing
- Real battery calibration
- Hardware test results of any kind

All of those need real hardware and firmware work.

---

## Tests and checks

### Test files

| Test file | Tests | Coverage |
| --- | --- | --- |
| `test/data/heartbeat_monitor_test.dart` | 4 | Three missed heartbeats raise `needsConfirmation`; low battery before silence raises `batteryDied`; a new heartbeat resets missed count and re-arms; heartbeats for another session are ignored |
| `test/data/mock_wearable_service_test.dart` | 1 | Demo band emits button and low-battery events in order; disconnect changes status; presses are ignored when disconnected |
| `test/data/mock_volunteer_directory_test.dart` | 2 | 300 m returns the two closest verified volunteers; 500 m widens to four; fixed responders are returned separately with the three expected kinds |
| `test/features/guardian_controller_test.dart` | 1 | Seeds 3 guardians; blocks a 4th; saves the location switch; removes down to 2 then blocks; reloads saved data in a fresh container |
| `test/features/journey_controller_test.dart` | 1 | Starts a journey, sends heartbeats to the mock cloud, raises the check-in reminder, records a check-in, and stops the monitor on arrival |
| `test/widget_test.dart` | 2 | First launch shows onboarding with the demo badge; a finished onboarding opens Home with Start a journey and the demo badge |

Total: 11 tests.

### Heartbeat test method

The heartbeat tests use `fake_async` and an injected clock.

- Timers run in fake time.
- The monitor clock is advanced together with fake time.
- The phone "goes silent" by simply not calling `recordHeartbeat` again.
- The monitor timer keeps running and raises the expected signal.
- This proves the core dead-man behavior without a real 30-second wait and without a real backend.

### Last observed results

Checked after Stage 2 on this workspace:

| Command | Result |
| --- | --- |
| `flutter analyze` | No issues found |
| `flutter test` | 11 tests passed |
| `flutter build apk --debug` | Succeeded in Stage 1; not rebuilt in Stage 2 because no Android configuration changed |

The debug APK was built but not installed or driven on a device or emulator. The Stage 2 screens were checked by widget tests only. They were not viewed on a device, so layout and visual polish still need a check on a phone or emulator.

---

## Project structure

```text
walk_me_home/
├── README.md
├── pubspec.yaml
├── pubspec.lock
├── analysis_options.yaml
├── android/
│   ├── app/
│   │   ├── build.gradle.kts
│   │   └── src/main/
│   │       ├── AndroidManifest.xml
│   │       ├── kotlin/com/yukthi/walk_me_home/MainActivity.kt
│   │       └── res/
│   └── ...
├── assets/
│   └── fonts/
│       ├── Inter-Regular.ttf
│       ├── Inter-Medium.ttf
│       ├── Inter-SemiBold.ttf
│       ├── Inter-Bold.ttf
│       └── Inter-LICENSE.txt
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── app_router.dart
│   ├── core/
│   │   ├── config/app_config.dart
│   │   ├── constants/
│   │   │   ├── app_constants.dart
│   │   │   └── safety_config.dart
│   │   ├── providers/app_providers.dart
│   │   ├── theme/
│   │   │   ├── app_colors.dart
│   │   │   └── app_theme.dart
│   │   ├── utils/
│   │   │   ├── geo_math.dart
│   │   │   └── time_format.dart
│   │   └── widgets/
│   │       ├── app_card.dart
│   │       └── demo_badge.dart
│   ├── domain/
│   │   ├── models/
│   │   │   ├── alert.dart
│   │   │   ├── event_log.dart
│   │   │   ├── geo_point.dart
│   │   │   ├── guardian.dart
│   │   │   ├── heartbeat.dart
│   │   │   ├── incident.dart
│   │   │   ├── journey.dart
│   │   │   ├── responder.dart
│   │   │   ├── wearable_event.dart
│   │   │   └── wearable_status.dart
│   │   └── services/
│   │       ├── alert_gateway.dart
│   │       ├── cloud_service.dart
│   │       ├── location_service.dart
│   │       ├── volunteer_directory.dart
│   │       └── wearable_service.dart
│   ├── data/
│   │   ├── ble/
│   │   │   ├── ble_constants.dart
│   │   │   └── ble_wearable_service.dart
│   │   ├── cloud/
│   │   │   ├── heartbeat_monitor.dart
│   │   │   └── mock_cloud.dart
│   │   ├── local/
│   │   │   └── key_value_store.dart
│   │   ├── repositories/
│   │   │   └── guardian_repository.dart
│   │   └── mock/
│   │       ├── demo_seed.dart
│   │       ├── mock_alert_gateway.dart
│   │       ├── mock_location_service.dart
│   │       ├── mock_volunteer_directory.dart
│   │       └── mock_wearable_service.dart
│   └── features/
│       ├── onboarding/
│       │   └── onboarding_screen.dart
│       ├── home/
│       │   └── home_screen.dart
│       ├── guardians/
│       │   ├── guardian_controller.dart
│       │   ├── guardian_form_sheet.dart
│       │   └── guardians_screen.dart
│       ├── journey/
│       │   ├── journey_controller.dart
│       │   ├── journey_map.dart
│       │   ├── journey_screen.dart
│       │   └── journey_setup_screen.dart
│       └── emergency/, guardian_view/, volunteer_view/, evidence/,
│           settings/, demo_panel/   (planned for Stages 3 to 5; no Dart files yet)
└── test/
    ├── widget_test.dart
    ├── data/
    │   ├── heartbeat_monitor_test.dart
    │   ├── mock_volunteer_directory_test.dart
    │   └── mock_wearable_service_test.dart
    └── features/
        ├── guardian_controller_test.dart
        └── journey_controller_test.dart
```

---

## Not yet implemented

The following features from the original brief are **not** in this workspace. Models, interfaces, or constants listed in the "What exists" column are only groundwork. No screen or flow should be expected to work until the stage that builds it.

### P0 features

| # | Feature | What exists now | Still missing |
| --- | --- | --- | --- |
| 1 | Onboarding: 3 screens, privacy promise, permissions | **Done in Stage 2:** 3 onboarding screens, guardian visibility step, completion flag, persistent demo badge | Privacy text is short and general; runtime permission request flow is not built |
| 2 | Guardians: add and edit 2 to 3 guardians, visibility toggle, seeded demo guardians | **Done in Stage 2:** list, add/edit/remove forms, 2-to-3 limit, visibility switch, saved with `shared_preferences` | None for the guardian screens themselves |
| 3 | Journey mode: destination and expected minutes, live map, 12-point path, ETA, heartbeat, band battery, check-in button, periodic check-ins | **Done in Stage 2:** setup, offline route map, ETA, phone heartbeat sender, check-in reminders and manual check-in, band battery and link warnings, arrival and early end | Online map tiles, real GPS source |
| 4 | Dead-man's switch: missed heartbeats, "Are you OK?" with 60 s countdown, battery-low path | `HeartbeatMonitor`, `MockCloud`, `DeadManSignal`, safety timings, and the phone heartbeat sender from Stage 2 | "Are you OK?" prompt and countdown, no-answer escalation, battery-died notice to guardians, demo "phone off/on" wiring |
| 5 | Triggers: band double press, band long press, in-app hold-to-SOS, shake, duress PIN, 5 s cancel window with PIN | Event types, mock press drivers, PIN constants, hold and shake constants | Band event listeners, in-app hold button, shake detector, cancel window, PIN sheet with normal and duress paths, silent alert handling |
| 6 | Escalation engine: Tier 1, Tier 2, Tier 3 with visual timeline | `EscalationTier` labels, tier delays and radii in `SafetyConfig`, `MockAlertGateway`, `MockVolunteerDirectory` | Escalation timer engine, recipient assembly, live-link and audio clip simulation, SMS fallback UI, tier timeline |
| 7 | Emergency screen: red calm layout, status chip, countdown, three-tier timeline, responder map, event log | `Incident`, `EventLogEntry`, `EscalationTier` models, theme palette | Full emergency screen and its controller |
| 8 | Guardian view: status, live map, last heartbeat, audio placeholder, plain message | `Guardian` model only | Guardian view screen and a way to open it |
| 9 | Demo Control Panel: hidden drawer with 5 logo taps, band and phone simulations, internet toggle, speed switch | Demo driver methods on `MockWearableService`; `HeartbeatMonitor` signals; speed configs | Hidden drawer, panel UI, phone-off and internet-off state, speed switch, wiring to controllers |
| 10 | Scenario Runner A to F and Metrics panel | Building blocks only: mock band, monitor, alert gateway, location mock, volunteer mock | Any scenario action, narration banner, trigger-to-Tier-1 timing, heartbeat counters, escalation timing panel |

### P1 features

| # | Feature | Status |
| --- | --- | --- |
| 11 | Volunteer view: alert card, approximate distance, exact location after accept, safe guidance, Accept and Decline | Not implemented. Only the directory and `Responder` model exist. |
| 12 | Evidence and follow-up: timeline log, incident summary, status tracker (Reported, Police notified, FIR registered, Follow-up), share summary as text | Not implemented. `Incident`, `FollowUpStage`, and `EventLogEntry` models exist; no controller, screen, or sharing. |
| 13 | Safe arrival: end journey, confirmation, auto-delete trip data | Partly done in Stage 2: "I've arrived safely" and "End journey" stop the monitor and mark the journey completed or ended. No confirmation dialog on arrival, no auto-delete of stored trip data, because no trip history is stored yet. |
| 14 | Discreet mode: calculator-style lock screen, PIN unlock, duress PIN sends silent alert | Not implemented. Only the normal and duress PIN constants exist. |
| 15 | Settings and privacy: who sees what, delete all data, language (English, Telugu, Hindi), demo speed | Partly done: per-guardian location sharing works, and the demo speed switch exists on journey setup with saved state. No settings screen, delete-all-data action, or translations yet; `flutter_localizations` is installed but unused. |

### UI pieces not yet built

- Bottom navigation with Home, Journey, Guardians, and Settings
- Home status ring (Stage 2 Home has a band card but no ring)
- Hold-to-SOS button
- Online map tiles (the Stage 2 map is an offline route drawing)
- Animated pulse on the active journey ring
- Local notifications, vibration patterns, and shake handling
- Demo Control Panel, Scenario Runner, and Metrics (Stage 4)
- Guardian view, volunteer view, emergency screen, evidence, and settings (Stages 3 to 5)

---

## Design choices and assumptions

- **Stages 1 and 2 only:** this README describes the code that exists. It does not describe a finished product.
- **Mock cloud is local but server-shaped:** `MockCloud` runs in the same app process today. It still owns the heartbeat timer and signal decision, so replacing it with a real backend later stays behind `CloudService`.
- **Demo route is fixed:** the location mock uses 12 points from Koti to Charminar, Hyderabad. The destination typed in journey setup is a label; the map always follows this mock route unless a real location source is added.
- **Mock responders are relative to the search centre:** this guarantees useful Tier 2 and Tier 3 results in every demo. Distances are fixed seed values.
- **Cancel window stays at 5 seconds in both speed modes:** all other timed values scale by five, but the brief gave a single value for the cancel window.
- **Low battery means "battery died", not an emergency:** the heartbeat monitor emits `batteryDied` instead of `needsConfirmation`. It does not itself notify guardians; that step belongs to the future emergency controller.
- **Heartbeat signal fires once per silence:** the monitor does not spam repeated signals. A new heartbeat resets the missed count and re-arms the signal.
- **No real alerts:** every simulated dispatch note says the send is simulated. No SMS or call permission exists.
- **Demo badge is mandatory:** `AppConfig.demoBadgeText` is pinned on onboarding, Home, Guardians, journey setup, and the journey screen. It must stay visible on future screens.
- **No backend or paid API:** all data is local. Guardians, the onboarding flag, and the speed choice are saved with `shared_preferences`; everything else stays in memory.
- **ETA is route-based:** remaining time is the planned journey time times the fraction of route distance left. In the demo the 12-point route finishes in about 22 seconds, so the map reaches the destination quickly while the ETA shrinks with progress.
- **Check-in reminders are in-app:** the journey screen shows a check-in card at each `journeyCheckInInterval`. Missing a check-in does not escalate yet; escalation from a silent phone is the Stage 3 dead-man flow.
- **Band link loss during a journey does not stop heartbeats:** the phone keeps sending heartbeats and shows a warning. Actual escalation arrives in Stage 3.
- **Light theme only:** dark mode is optional and not built.
- **Notifications package is pinned:** `flutter_local_notifications` stays at `^22.3.3` until the project moves to Android SDK 37.
- **BLE licence:** `flutter_blue_plus` 2.x uses the nonprofit/educational licence for this prototype. Commercial use needs a paid licence.

---

## Third-party notes

- **Inter font:** licensed under the SIL Open Font License 1.1. The licence text is at `assets/fonts/Inter-LICENSE.txt`.
- **flutter_blue_plus 2.x:** free for personal, nonprofit, and educational use. Commercial use needs a paid commercial licence from the package owner. The BLE stub passes `License.nonprofit` for this prototype.
- **Other packages:** licenses follow their package definitions in `pubspec.lock`. The app uses only open packages and no paid APIs.

---

## Next stage

Stage 2 is complete. Stage 3 adds triggers (band double press and long press, in-app hold-to-SOS, shake, duress PIN), the dead-man's switch confirm flow, the escalation engine, the emergency screen, and the guardian view. Stage 4 adds the Demo Control Panel, Scenario Runner, and metrics. Stage 5 adds the P1 features and the final run guide.
