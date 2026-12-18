import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/cloud/remote_cloud_service.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/data/mock/mock_location_service.dart';
import 'package:walk_me_home/domain/models/alert.dart';
import 'package:walk_me_home/domain/services/motion_service.dart';
import 'package:walk_me_home/features/emergency/emergency_controller.dart';
import 'package:walk_me_home/features/journey/journey_controller.dart';

class _Still implements MotionService {
  @override
  Stream<double> get gForce => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

void main() {
  late ProviderContainer scope;
  late JourneyController journey;
  late EmergencyController controller;
  late RemoteCloudService cloud;
  late MockLocationService gps;
  EmergencyState current() => scope.read(emergencyControllerProvider);
  late String phone, band;
  late int number, speed;
  late bool fail;
  late List<Map<String, dynamic>> posts;
  late DateTime now;

  Future<void> start(int factor) async {
    speed = factor;
    now = DateTime.utc(2026, 12, 18);
    posts = [];
    fail = false;
    phone = 'watching';
    band = 'watching';
    number = 1;
    gps = MockLocationService();
    cloud = RemoteCloudService(
      'https://example.org',
      MockClient((request) async {
        if (request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          posts.add(body);
          final action = body['type'];
          if (action == 'start') {
            return http.Response(
              jsonEncode({'status': 'pending', 'speed': speed}),
              200,
            );
          }
          if (fail) return http.Response('', 503);
          if (action == 'end') return http.Response('{"status":"ended"}', 200);
          if (action == 'sos') phone = 'tier1';
          if (action == 'resolve' || action == 'confirm') {
            if (body['source'] == 'band') {
              band = 'pending';
            } else {
              phone = 'watching';
            }
          }
        }
        now = now.add(const Duration(milliseconds: 100));
        return http.Response(
          jsonEncode({
            'status': phone,
            'received': 2,
            'incident': number,
            'speed': speed,
            'last_heartbeat': now
                .subtract(const Duration(seconds: 31))
                .toIso8601String(),
            'server_time': now.toIso8601String(),
            'battery': 80,
            'battery_low': false,
            'deadline': now
                .add(Duration(seconds: 60 ~/ speed))
                .toIso8601String(),
            'band': {
              'band_id': 'test',
              'status': band,
              'incident': 7,
              'trigger': 'button_double',
              'simulated': true,
              'lat': 17,
              'lng': 78,
              'battery': 77,
              'last_heartbeat': now.toIso8601String(),
              'subscribers': 1,
              'sent': 1,
            },
          }),
          200,
        );
      }),
      battery: () async => 80,
    );
    scope = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(InMemoryStore()),
        liveLocationProvider.overrideWithValue(gps),
        cloudServiceProvider.overrideWithValue(cloud),
        motionServiceProvider.overrideWithValue(_Still()),
      ],
    );
    addTearDown(() async {
      scope.dispose();
      await cloud.dispose();
      await gps.dispose();
    });
    controller = scope.read(emergencyControllerProvider.notifier);
    journey = scope.read(journeyControllerProvider.notifier);
    expect(
      await journey.startJourney(destination: 'Park', target: gps.route.last),
      isTrue,
    );
  }

  Future<void> finish() async {
    await journey.endJourney();
    expect(current().phase, EmergencyPhase.idle);
  }

  for (final factor in [1, 5]) {
    test(
      'Live ${factor}x uses server deadlines and keeps simultaneous incidents separate',
      () async {
        await start(factor);
        phone = 'confirming';
        await journey.checkIn();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(current().secondsLeft, 60 ~/ factor);
        band = 'tier1';
        await journey.checkIn();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(current().live!.band, isTrue);
        expect(current().concurrent.single.status, 'confirming');
        expect(current().live!.delivery, contains('1 of 1'));
        expect(current().trigger, AlertTrigger.bandDoublePress);
        expect(current().dispatches, isEmpty);
        phone = 'tier2';
        band = 'tier3';
        await journey.checkIn();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(current().tiersActivated, EscalationTier.values);
        expect(await controller.standDownWithPin('1234'), PinOutcome.standDown);
        expect(posts.last['incident'], 7);
        expect(posts.last['source'], 'band');
        expect(current().live!.source, 'phone');
        expect(current().tiersActivated, hasLength(2));
        expect(await controller.standDownWithPin('1234'), PinOutcome.standDown);
        expect(posts.last['source'], 'phone');
        expect(posts.last['incident'], 1);
        expect(current().phase, EmergencyPhase.resolved);
        await finish();
      },
    );
  }

  test('failed Live SOS never reports a tier or mock delivery and retries the same event', () async {
    await start(1);
    fail = true;
    controller.triggerInAppSos();
    controller.sendNow();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final event = posts.last['event_id'];
    expect(current().request, LiveRequest.failed);
    expect(current().tiersActivated, isEmpty);
    expect(current().dispatches, isEmpty);
    fail = false;
    controller.retrySos();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(posts.last['event_id'], event);
    expect(current().tiersActivated, [EscalationTier.tier1]);
    expect(current().live!.delivery, contains('No subscribed'));
    fail = true;
    expect(await controller.standDownWithPin('1234'), PinOutcome.ignored);
    expect(current().isActive, isTrue);
    fail = false;
    await finish();
  });
}
