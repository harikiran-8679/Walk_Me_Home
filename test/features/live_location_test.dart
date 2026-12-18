import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:walk_me_home/app.dart';
import 'package:walk_me_home/data/cloud/mock_cloud.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/features/journey/journey_map.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/core/utils/geo_math.dart';
import 'package:walk_me_home/data/location/geolocator_location_service.dart';
import 'package:walk_me_home/data/mock/mock_location_service.dart';
import 'package:walk_me_home/domain/models/geo_point.dart';
import 'package:walk_me_home/domain/services/location_service.dart';
import 'package:walk_me_home/features/journey/journey_controller.dart';

import '../guardian_fixture.dart';

const _start = GeoPoint(12.9716, 77.5946);

Position _fix(GeoPoint point, {double accuracy = 5, int age = 0}) => Position(
  longitude: point.lng,
  latitude: point.lat,
  timestamp: DateTime.now().subtract(Duration(seconds: age)),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

class _Gps extends GeolocatorPlatform {
  bool enabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission requested = LocationPermission.whileInUse;
  int requests = 0;
  Position first = _fix(_start);
  final updates = StreamController<Position>.broadcast();
  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return permission = requested;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    expect(locationSettings?.accuracy, LocationAccuracy.high);
    expect(locationSettings?.timeLimit, isNotNull);
    return first;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    final config =
        (locationSettings as AndroidSettings).foregroundNotificationConfig;
    expect(config?.enableWakeLock, isTrue);
    expect(config?.setOngoing, isTrue);
    expect(locationSettings.accuracy, LocationAccuracy.high);
    return updates.stream;
  }
}

void main() {
  late _Gps gps;
  late GeolocatorLocationService source;
  late ProviderContainer container;
  setUp(() {
    gps = _Gps();
    source = GeolocatorLocationService(platform: gps);
    container = ProviderContainer(
      overrides: [
        cloudServiceProvider.overrideWith((ref) {
          final cloud = MockCloud();
          ref.onDispose(cloud.dispose);
          return cloud;
        }),
        liveLocationProvider.overrideWithValue(source),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await source.dispose();
    await gps.updates.close();
  });

  test(
    'Live is default and never substitutes a demo origin or target',
    () async {
      expect(container.read(appModeProvider), AppMode.live);
      expect(container.read(locationServiceProvider), same(source));
      expect(source.currentPosition, isNull);
      final controller = container.read(journeyControllerProvider.notifier);
      expect(await controller.startJourney(destination: 'Home'), isFalse);
      expect(
        await controller.startJourney(
          destination: 'Invalid',
          target: const GeoPoint(91, 0),
        ),
        isFalse,
      );
      gps.enabled = false;
      await expectLater(
        controller.startJourney(destination: 'Home', target: _start),
        throwsA(LocationFailure.disabled),
      );
      expect(gps.requests, 0);
      expect(container.read(journeyControllerProvider).isActive, isFalse);
      expect(container.read(cloudServiceProvider).latestHeartbeat, isNull);
    },
  );

  test('permission prompt, denial, permanent denial and recovery', () async {
    gps.permission = gps.requested = LocationPermission.denied;
    await expectLater(source.startTracking(), throwsA(LocationFailure.denied));
    gps.requested = LocationPermission.deniedForever;
    await expectLater(source.startTracking(), throwsA(LocationFailure.blocked));
    await expectLater(source.startTracking(), throwsA(LocationFailure.blocked));
    expect(gps.requests, 2);
    expect(source.isTracking, isFalse);
    gps.permission = LocationPermission.whileInUse;
    await source.startTracking();
    expect(source.currentPosition, _start);
    expect(source.isTracking, isTrue);
    await source.stopTracking();
    expect(gps.updates.hasListener, isFalse);
  });

  test('stale and inaccurate first fixes cannot start tracking', () async {
    gps.first = _fix(_start, accuracy: 31);
    await expectLater(
      source.startTracking(),
      throwsA(LocationFailure.inaccurate),
    );
    gps.first = _fix(_start, age: 60);
    await expectLater(source.startTracking(), throwsA(LocationFailure.timeout));
    expect(source.currentPosition, isNull);
    expect(source.isTracking, isFalse);
  });

  test('live ETA follows fixes in either direction and arrival requires a fix within 30 m', () async {
    final controller = container.read(journeyControllerProvider.notifier);
    JourneyState read() => container.read(journeyControllerProvider);
    final target = offsetPoint(_start, 140, 0);
    expect(
      await controller.startJourney(destination: 'Library', target: target),
      isTrue,
    );
    expect(read().journey!.target, target);
    expect(read().metersLeft, closeTo(140, 0.01));
    expect(read().remaining!.inSeconds, closeTo(100, 1));
    expect(read().atDestination, isFalse);
    Future<void> move(double meters, {double accuracy = 5}) async {
      gps.updates.add(
        _fix(offsetPoint(target, meters, 180), accuracy: accuracy),
      );
      await Future<void>.delayed(Duration.zero);
    }

    await move(70);
    expect(read().remaining!.inSeconds, closeTo(50, 1));
    await move(280);
    expect(read().remaining!.inSeconds, closeTo(200, 1));
    await move(30.1);
    expect(read().atDestination, isFalse);
    final previous = read().position;
    await move(0, accuracy: 100);
    expect(read().position, previous);
    expect(read().locationError, LocationFailure.inaccurate);
    expect(read().atDestination, isFalse);
    await move(29.99);
    expect(read().atDestination, isTrue);
    expect(read().locationError, isNull);
    expect(read().monitoring, isTrue);
    expect(read().isActive, isTrue);
    await controller.checkIn();
    expect(
      container.read(cloudServiceProvider).latestHeartbeat!.lastLocation,
      read().position,
    );
    gps.updates.addError(TimeoutException('GPS'));
    await Future<void>.delayed(Duration.zero);
    expect(read().locationError, LocationFailure.timeout);
    expect(read().atDestination, isFalse);
    expect(read().monitoring, isTrue);
    await controller.retryLocation();
    expect(read().locationError, LocationFailure.timeout);
    gps.first = _fix(_start);
    await controller.retryLocation();
    await Future<void>.delayed(Duration.zero);
    expect(read().locationError, isNull);
    expect(read().position, _start);
    await controller.arriveSafely();
    expect(source.isTracking, isFalse);
    expect(read().monitoring, isFalse);
  });

  test('no live movement or automatic arrival when time alone advances', () {
    fakeAsync((clock) {
      final controller = container.read(journeyControllerProvider.notifier);
      controller.startJourney(
        destination: 'Park',
        target: offsetPoint(_start, 100, 90),
      );
      clock.flushMicrotasks();
      final initial = container.read(journeyControllerProvider);
      expect(initial.isActive, isTrue);
      clock.elapse(const Duration(minutes: 2));
      final after = container.read(journeyControllerProvider);
      expect(after.position, _start);
      expect(after.atDestination, isFalse);
      expect(after.remaining, initial.remaining);
      expect(after.heartbeatsSent, greaterThan(1));
      expect(after.locationError, LocationFailure.timeout);
      controller.endJourney();
      clock.flushMicrotasks();
    });
  });

  test(
    'local demo moves continuously at 1.4 m/s and resumes from the same point',
    () {
      fakeAsync((clock) {
        final demo = MockLocationService(origin: _start);
        expect(demo.route.first, _start);
        expect(demo.route, hasLength(12));
        final length = pathLength(demo.route);
        demo.startTracking();
        clock.elapse(const Duration(milliseconds: 250));
        expect(
          distanceMeters(_start, demo.currentPosition),
          closeTo(.35, .001),
        );
        clock.elapse(const Duration(milliseconds: 21750));
        expect(
          distanceMeters(_start, demo.currentPosition),
          closeTo(30.8, .01),
        );
        expect(demo.remainingRouteMeters, closeTo(length - 30.8, .01));
        final paused = demo.currentPosition;
        demo.stopTracking(reset: false);
        clock.elapse(const Duration(seconds: 20));
        expect(demo.currentPosition, paused);
        demo.startTracking();
        clock.elapse(const Duration(seconds: 10));
        expect(demo.remainingRouteMeters, closeTo(length - 44.8, .01));
        clock.elapse(const Duration(minutes: 6));
        expect(demo.currentPosition, demo.route.last);
        expect(demo.remainingRouteMeters, 0);
        expect(demo.isTracking, isFalse);
        demo.dispose();
      });
    },
  );

  Future<ProviderContainer> launch(WidgetTester tester) async {
    final store = InMemoryStore();
    await saveLiveGuardian(store);
    await store.setBool(OnboardingController.storageKey, true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          cloudServiceProvider.overrideWith((ref) {
            final cloud = MockCloud();
            ref.onDispose(cloud.dispose);
            return cloud;
          }),
          liveLocationProvider.overrideWithValue(source),
        ],
        child: const WalkMeHomeApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(WalkMeHomeApp)),
    );
  }

  testWidgets('Home switches to a nearby demo without starting GPS tracking', (
    tester,
  ) async {
    final scope = await launch(tester);
    expect(scope.read(appModeProvider), AppMode.live);
    await tester.tap(find.text('Demo (simulated)'));
    await tester.pumpAndSettle();
    expect(scope.read(appModeProvider), AppMode.demo);
    expect(scope.read(locationServiceProvider).route.first, _start);
    expect(source.isTracking, isFalse);
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    expect(scope.read(locationServiceProvider), same(source));
  });

  testWidgets(
    'Live setup handles denied access, drops a pin and starts a GPS journey',
    (tester) async {
      gps.permission = LocationPermission.deniedForever;
      final scope = await launch(tester);
      await tester.scrollUntilVisible(
        find.text('Start a journey'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Start a journey'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start a journey'));
      await tester.pumpAndSettle();
      expect(find.text(LocationFailure.blocked.message), findsOneWidget);
      expect(find.byType(JourneyMap), findsNothing);
      gps.permission = LocationPermission.whileInUse;
      await tester.tap(find.text('Retry location'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsNothing);
      final map = find.byType(JourneyMap);
      expect(map, findsOneWidget);
      await tester.tapAt(tester.getCenter(map) + const Offset(60, 35));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pin '), findsOneWidget);
      await tester.dragFrom(const Offset(15, 630), const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start journey'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start journey'));
      await tester.pumpAndSettle();
      final active = scope.read(journeyControllerProvider);
      expect(active.live, isTrue);
      expect(active.isActive, isTrue);
      expect(active.position, _start);
      expect(active.metersLeft, greaterThan(30));
      expect(active.remaining, walkingTime(active.metersLeft));
      expect(find.text('Live journey'), findsOneWidget);
      await tester.runAsync(() => source.stopTracking());
      expect(gps.updates.hasListener, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );
}
