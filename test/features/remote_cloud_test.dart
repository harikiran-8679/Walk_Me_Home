import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:walk_me_home/app.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/cloud/mock_cloud.dart';
import 'package:walk_me_home/data/cloud/remote_cloud_service.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/domain/models/geo_point.dart';
import 'package:walk_me_home/domain/models/heartbeat.dart';
import 'package:walk_me_home/domain/services/cloud_service.dart';

import '../guardian_fixture.dart';

void main() {
  final session = MonitoringSession(
    id: 'journey',
    startedAt: DateTime.now(),
    batteryPercent: 99,
    heartbeatInterval: const Duration(seconds: 10),
    missedHeartbeatThreshold: 3,
    batteryLowPercent: 10,
  );
  const ping = HeartbeatPing(
    sessionId: 'journey',
    batteryPercent: 99,
    location: GeoPoint(17, 78),
  );
  const host = 'https://monitor.example';
  http.Response snapshot(String status) => http.Response(
    jsonEncode({
      'status': status,
      'received': 1,
      'incident': 1,
      'battery': 8,
      'battery_low': true,
      'lat': 17,
      'lng': 78,
      'last_heartbeat': '2026-12-01T00:00:00Z',
      'server_time': '2026-12-01T00:00:36Z',
      'deadline': '2026-12-01T00:01:30Z',
    }),
    200,
  );

  test('HTTP session uses one bearer, phone battery and GPS, ignores old sessions and stops', () async {
    final requests = <http.Request>[];
    final cloud = RemoteCloudService(
      host,
      MockClient((r) async {
        requests.add(r);
        if (r.url.path == '/health') {
          return http.Response('{"status":"ok"}', 200);
        }
        final type = jsonDecode(r.body)['type'];
        return snapshot(
          type == 'start'
              ? 'pending'
              : type == 'end'
              ? 'ended'
              : 'watching',
        );
      }),
      battery: () async => 8,
    );
    addTearDown(cloud.dispose);
    expect(await cloud.healthy(), isTrue);
    await cloud.startMonitoring(session);
    await cloud.recordHeartbeat(
      const HeartbeatPing(sessionId: 'old', batteryPercent: 30),
    );
    await cloud.recordHeartbeat(ping);
    expect(cloud.latestHeartbeat!.lastLocation, ping.location);
    await cloud.stopMonitoring(sessionId: session.id);
    await cloud.recordHeartbeat(ping);
    expect(requests, hasLength(4));
    expect(requests.first.headers.containsKey('Authorization'), isFalse);
    final auth = requests
        .skip(1)
        .map((r) => r.headers['Authorization'])
        .toSet();
    expect(auth.single, startsWith('Bearer '));
    expect(auth.single!.length, greaterThan(49));
    final events = requests.skip(1).map((r) => jsonDecode(r.body)).toList();
    expect(events.map((e) => e['type']), ['start', 'heartbeat', 'end']);
    expect(events.map((e) => e['event_id']).toSet(), hasLength(3));
    expect(events[1]['battery'], 8);
    expect(events[1]['battery_low'], isTrue);
    expect(events[1]['lat'], 17);
    expect(cloud.latestHeartbeat, isNull);
  });

  testWidgets(
    'polling uses server deadline, deduplicates incidents and stops on dispose',
    (tester) async {
      var polls = 0;
      final cloud = RemoteCloudService(
        host,
        MockClient((r) async {
          if (r.method == 'GET') polls++;
          return snapshot(r.method == 'POST' ? 'pending' : 'confirming');
        }),
      );
      final signals = <DeadManSignal>[];
      cloud.deadManSignals.listen(signals.add);
      await cloud.startMonitoring(session);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(polls, 2);
      expect(signals.single.confirmRemaining, const Duration(seconds: 54));
      expect(signals.single.missedHeartbeats, 3);
      await cloud.dispose();
      await tester.pump(const Duration(seconds: 3));
      expect(polls, 2);
    },
  );

  test('unavailable worker fails start, HTTP cannot receive tokens', () async {
    for (final url in [host, 'http://monitor.example']) {
      var calls = 0;
      final cloud = RemoteCloudService(
        url,
        MockClient((r) async {
          calls++;
          return http.Response('', 503);
        }),
      );
      expect(await cloud.healthy(), isFalse);
      await expectLater(
        cloud.startMonitoring(session),
        throwsA(isA<CloudFailure>()),
      );
      expect(calls, url == host ? 2 : 0);
      await cloud.dispose();
    }
  });

  testWidgets('offline Home falls back with a visible Demo warning', (
    tester,
  ) async {
    final store = InMemoryStore();
    await saveLiveGuardian(store);
    await store.setBool(OnboardingController.storageKey, true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          cloudServiceProvider.overrideWith((ref) {
            final CloudService service =
                ref.watch(appModeProvider) == AppMode.live
                ? RemoteCloudService(
                    host,
                    MockClient((_) async => http.Response('', 503)),
                  )
                : MockCloud();
            ref.onDispose(service.dispose);
            return service;
          }),
        ],
        child: const WalkMeHomeApp(),
      ),
    );
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(WalkMeHomeApp)),
    );
    expect(scope.read(appModeProvider), AppMode.demo);
    expect(scope.read(cloudServiceProvider), isA<MockCloud>());
    expect(find.textContaining('Backend unreachable'), findsOneWidget);
  });

  testWidgets(
    'lost connectivity preserves an active session until end is acknowledged',
    (tester) async {
      var offline = false;
      final cloud = RemoteCloudService(
        host,
        MockClient((r) async {
          if (offline) return http.Response('', 503);
          if (r.method == 'GET') return snapshot('battery_died');
          final action = jsonDecode(r.body)['type'];
          return snapshot(
            action == 'start'
                ? 'pending'
                : action == 'end'
                ? 'ended'
                : 'watching',
          );
        }),
        battery: () async => 8,
      );
      final connectivity = <bool>[];
      final signals = <DeadManSignal>[];
      cloud.connectivity.listen(connectivity.add);
      cloud.deadManSignals.listen(signals.add);
      await cloud.startMonitoring(session);
      await cloud.recordHeartbeat(ping);
      offline = true;
      await tester.pump(const Duration(seconds: 3));
      expect(connectivity.last, isFalse);
      await expectLater(
        cloud.stopMonitoring(sessionId: session.id),
        throwsA(isA<CloudFailure>()),
      );
      expect(cloud.latestHeartbeat, isNotNull);
      offline = false;
      await tester.pump(const Duration(seconds: 3));
      expect(connectivity.last, isTrue);
      expect(signals.single.kind, DeadManSignalKind.batteryDied);
      await cloud.stopMonitoring(sessionId: session.id);
      expect(cloud.latestHeartbeat, isNull);
      await cloud.dispose();
    },
  );

  test(
    'server speed and read-only guardian invite never expose the phone bearer',
    () async {
      final cloud = RemoteCloudService(
        host,
        MockClient((r) async {
          if (r.url.path.endsWith('/invite')) {
            expect(r.url.queryParameters['share_location'], 'false');
            return http.Response(
              jsonEncode({'token': 'guardian-only', 'bot': 'test_bot'}),
              200,
            );
          }
          return http.Response('{"status":"pending","speed":5}', 200);
        }),
      );
      addTearDown(cloud.dispose);
      await cloud.startMonitoring(
        MonitoringSession(
          id: 'journey-100',
          startedAt: DateTime.now(),
          batteryPercent: 99,
          heartbeatInterval: session.heartbeatInterval,
          missedHeartbeatThreshold: 3,
          batteryLowPercent: 10,
        ),
      );
      expect(cloud.speed, 5);
      final message = await cloud.guardianInvite(false);
      expect(message, contains('/guardian#guardian-only'));
      expect(message, contains('https://t.me/test_bot?start=guardian-only'));
      expect(message, isNot(contains('Bearer')));
    },
  );

  test(
    'server band status, GNSS, press and acknowledgement use the paired device',
    () async {
      var paired = false;
      final cloud = RemoteCloudService(
        host,
        MockClient((r) async {
          final body = r.method == 'POST' ? jsonDecode(r.body) : {};
          if (body['type'] == 'start') return snapshot('pending');
          if (r.url.path.endsWith('/pair')) {
            expect(body['band_id'], 'unit');
            paired = true;
            return http.Response('{"paired":true}', 200);
          }
          expect(paired, isTrue);
          final resolved = body['type'] == 'resolve';
          if (resolved) expect(body['source'], 'band');
          final data = jsonDecode(snapshot('watching').body);
          data['band'] = {
            'band_id': 'unit',
            'status': resolved ? 'pending' : 'tier1',
            'signal': -66,
            'battery': 75,
            'lat': 17.2,
            'lng': 78.2,
            'button': 'button_double',
            'incident': 1,
            'last_heartbeat': data['server_time'],
          };
          return http.Response(jsonEncode(data), 200);
        }),
        battery: () async => 80,
      );
      addTearDown(cloud.dispose);
      await cloud.startMonitoring(session);
      final signal = cloud.deadManSignals.first;
      await cloud.pairBand('unit', 'test');
      expect((await signal).bandButton, 'button_double');
      expect(cloud.currentStatus.signal, -66);
      expect(cloud.currentStatus.isConnected, isTrue);
      expect(cloud.currentStatus.lng, 78.2);
      await cloud.recordHeartbeat(
        const HeartbeatPing(
          sessionId: 'journey',
          batteryPercent: 90,
          action: PhoneAction.resolve,
        ),
      );
      expect(cloud.currentStatus.monitorStatus, 'pending');
    },
  );
}
