import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/core/constants/safety_config.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/cloud/mock_cloud.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/domain/models/alert.dart';
import 'package:walk_me_home/domain/models/heartbeat.dart';
import 'package:walk_me_home/domain/services/motion_service.dart';
import 'package:walk_me_home/domain/models/wearable_event.dart';
import 'package:walk_me_home/features/demo_panel/demo_controller.dart';
import 'package:walk_me_home/features/demo_panel/demo_metrics.dart';
import 'package:walk_me_home/features/journey/journey_controller.dart';
import 'package:walk_me_home/features/emergency/emergency_controller.dart';
import 'package:walk_me_home/features/emergency/shake_detector.dart';
import 'package:walk_me_home/features/guardians/guardian_controller.dart';

const SafetyConfig _fastConfig = SafetyConfig(
  speed: DemoSpeed.fast5x,
  heartbeatInterval: Duration(milliseconds: 60),
  missedHeartbeatThreshold: 3,
  confirmWindow: Duration(milliseconds: 180),
  cancelWindow: Duration(milliseconds: 120),
  tier2Delay: Duration(milliseconds: 50),
  tier3Delay: Duration(milliseconds: 120),
  batteryLowPercent: 10,
  journeyCheckInInterval: Duration(seconds: 30),
);

class _TestMotionService implements MotionService {
  final StreamController<double> _controller =
      StreamController<double>.broadcast();

  void addG(double value) => _controller.add(value);

  @override
  Stream<double> get gForce => _controller.stream;

  @override
  Future<void> dispose() async {
    if (!_controller.isClosed) await _controller.close();
  }
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('shake detector needs 3 hits of 2.7 g inside 900 ms', () {
    var now = DateTime(2026, 1, 1, 12);
    final detector = ShakeDetector(clock: () => now);

    expect(detector.addSample(2.0), isFalse);
    expect(detector.addSample(2.8), isFalse);
    now = now.add(const Duration(milliseconds: 100));
    expect(detector.addSample(3.1), isFalse);
    now = now.add(const Duration(milliseconds: 100));
    expect(detector.addSample(2.7), isTrue);

    // Hits spread wider than the window do not trigger.
    detector.reset();
    expect(detector.addSample(2.8), isFalse);
    now = now.add(const Duration(milliseconds: 500));
    expect(detector.addSample(2.8), isFalse);
    now = now.add(const Duration(milliseconds: 500));
    expect(detector.addSample(2.8), isFalse);
  });

  test(
    'SOS runs all tiers, respects privacy, and stops with PIN 1234',
    () async {
      final motion = _TestMotionService();
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          safetyConfigProvider.overrideWithValue(_fastConfig),
          motionServiceProvider.overrideWithValue(motion),
        ],
      );
      addTearDown(container.dispose);

      // This test exercises the simulated responders around a known origin.
      container.read(appModeProvider.notifier).select(AppMode.demo);
      final controller = container.read(emergencyControllerProvider.notifier);
      await container
          .read(guardianListProvider.notifier)
          .setCanSeeLocation('guardian-friend', false);

      expect(controller.triggerInAppSos(), isTrue);
      final pending = container.read(emergencyControllerProvider);
      expect(pending.phase, EmergencyPhase.pendingCancel);
      expect(pending.secondsLeft, greaterThan(0));
      expect(pending.dispatches, isEmpty);

      await _waitFor(
        () =>
            container.read(emergencyControllerProvider).phase ==
            EmergencyPhase.active,
      );
      final active = container.read(emergencyControllerProvider);
      expect(active.kind, AlertKind.sos);
      expect(active.trigger, AlertTrigger.inAppSos);
      expect(active.shouldForceScreen, isTrue);

      await _waitFor(
        () =>
            container
                .read(emergencyControllerProvider)
                .tiersActivated
                .contains(EscalationTier.tier3) &&
            container.read(emergencyControllerProvider).dispatches.length >= 11,
      );
      final escalated = container.read(emergencyControllerProvider);
      expect(escalated.tiersActivated, [
        EscalationTier.tier1,
        EscalationTier.tier2,
        EscalationTier.tier3,
      ]);

      final names = escalated.dispatches
          .map((dispatch) => dispatch.recipient.name)
          .toList();
      expect(
        names,
        containsAll(['Amma', 'Arjun', 'Sneha', '112 control room']),
      );
      expect(names, containsAll(['Meera Nair', 'Rahul Verma']));
      expect(
        names,
        containsAll([
          'Divya Rao',
          'Imran Khan',
          'Sai Medical Shop',
          'Metro Security Desk',
          'City Petrol Pump',
        ]),
      );
      expect(names.where((name) => name == 'Meera Nair'), hasLength(1));
      expect(names.where((name) => name == 'Divya Rao'), hasLength(1));

      final amma = escalated.dispatches.firstWhere(
        (dispatch) => dispatch.recipient.name == 'Amma',
      );
      final sneha = escalated.dispatches.firstWhere(
        (dispatch) => dispatch.recipient.name == 'Sneha',
      );
      expect(amma.note, contains('Location and live link included'));
      expect(sneha.note, isNot(contains('Location and live link included')));
      expect(amma.note, contains('Nothing was really sent'));
      expect(
        escalated.dispatches.every(
          (d) => d.status == AlertDispatchStatus.delivered,
        ),
        isTrue,
      );

      expect(controller.standDownWithPin('1122'), PinOutcome.wrongPin);
      expect(
        container.read(emergencyControllerProvider).phase,
        EmergencyPhase.active,
      );

      expect(controller.standDownWithPin('1234'), PinOutcome.standDown);
      final resolved = container.read(emergencyControllerProvider);
      expect(resolved.phase, EmergencyPhase.resolved);
      expect(resolved.endedAt, isNotNull);
      expect(resolved.lastIncident, isNotNull);
      expect(
        resolved.lastIncident!.dispatches,
        hasLength(escalated.dispatches.length),
      );

      controller.acknowledge();
      final idle = container.read(emergencyControllerProvider);
      expect(idle.phase, EmergencyPhase.idle);
      expect(idle.lastIncident, isNotNull);
    },
  );

  test(
    'Live SOS without GPS never uses a simulated responder origin',
    () async {
      final motion = _TestMotionService();
      addTearDown(motion.dispose);
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          safetyConfigProvider.overrideWithValue(_fastConfig),
          motionServiceProvider.overrideWithValue(motion),
        ],
      );
      addTearDown(container.dispose);
      final emergency = container.read(emergencyControllerProvider.notifier);
      await container
          .read(guardianListProvider.notifier)
          .add(
            name: 'Test contact',
            phone: '+1 202 555 0123',
            relation: 'Friend',
          );
      expect(container.read(appModeProvider), AppMode.live);
      expect(emergency.triggerInAppSos(), isTrue);
      emergency.sendNow();
      await _waitFor(
        () => container
            .read(emergencyControllerProvider)
            .tiersActivated
            .contains(EscalationTier.tier3),
      );
      final active = container.read(emergencyControllerProvider);
      expect(active.location, isNull);
      expect(active.dispatches.map((d) => d.recipient.kind).toSet(), {
        RecipientKind.guardian,
        RecipientKind.police,
      });
      expect(
        active.log.where(
          (entry) => entry.message.contains('no location available'),
        ),
        hasLength(2),
      );
    },
  );

  test('PIN 1234 cancels; duress PIN 1122 sends a silent alert', () async {
    final motion = _TestMotionService();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(InMemoryStore()),
        safetyConfigProvider.overrideWithValue(_fastConfig),
        motionServiceProvider.overrideWithValue(motion),
      ],
    );
    addTearDown(container.dispose);

    container.read(appModeProvider.notifier).select(AppMode.demo);
    final controller = container.read(emergencyControllerProvider.notifier);
    controller.triggerInAppSos();
    expect(controller.cancelWithPin('9999'), PinOutcome.wrongPin);
    expect(controller.cancelWithPin('1234'), PinOutcome.cancelled);
    expect(
      container.read(emergencyControllerProvider).phase,
      EmergencyPhase.idle,
    );

    await Future<void>.delayed(const Duration(milliseconds: 180));
    final afterCancel = container.read(emergencyControllerProvider);
    expect(afterCancel.phase, EmergencyPhase.idle);
    expect(afterCancel.dispatches, isEmpty);

    controller.triggerInAppSos();
    expect(controller.cancelWithPin('1122'), PinOutcome.duress);
    final silent = container.read(emergencyControllerProvider);
    expect(silent.phase, EmergencyPhase.active);
    expect(silent.kind, AlertKind.silentSos);
    expect(silent.trigger, AlertTrigger.duressPin);
    expect(silent.silent, isTrue);
    expect(silent.isSilentActive, isTrue);
    expect(silent.shouldForceScreen, isFalse);
    expect(container.read(bandLinkProvider).currentStatus.isConnected, isTrue);
    expect(
      container.read(mockWearableServiceProvider).lastLedPattern,
      LedPattern.silent,
    );

    await _waitFor(
      () => container.read(emergencyControllerProvider).dispatches.isNotEmpty,
    );
    expect(
      container
          .read(emergencyControllerProvider)
          .log
          .any((entry) => entry.message.contains('Silent SOS active')),
      isTrue,
    );

    expect(controller.standDownWithPin('1234'), PinOutcome.standDown);
    final stopped = container.read(emergencyControllerProvider);
    expect(stopped.phase, EmergencyPhase.idle);
    expect(stopped.lastIncident?.silent, isTrue);
  });

  test('band presses and shake start the cancel window', () async {
    final motion = _TestMotionService();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(InMemoryStore()),
        safetyConfigProvider.overrideWithValue(_fastConfig),
        motionServiceProvider.overrideWithValue(motion),
      ],
    );
    addTearDown(container.dispose);

    container.read(appModeProvider.notifier).select(AppMode.demo);
    final controller = container.read(emergencyControllerProvider.notifier);
    final mockBand = container.read(mockWearableServiceProvider);

    expect(mockBand.simulateDoublePress(), isTrue);
    await _waitFor(
      () =>
          container.read(emergencyControllerProvider).phase ==
          EmergencyPhase.pendingCancel,
    );
    expect(
      container.read(emergencyControllerProvider).trigger,
      AlertTrigger.bandDoublePress,
    );
    controller.cancelWithPin('1234');

    expect(mockBand.simulateLongPress(), isTrue);
    await _waitFor(
      () =>
          container.read(emergencyControllerProvider).phase ==
          EmergencyPhase.pendingCancel,
    );
    expect(
      container.read(emergencyControllerProvider).trigger,
      AlertTrigger.bandLongPress,
    );
    controller.cancelWithPin('1234');

    motion.addG(1.2);
    motion.addG(2.8);
    motion.addG(2.9);
    motion.addG(3.0);
    await _waitFor(
      () =>
          container.read(emergencyControllerProvider).phase ==
          EmergencyPhase.pendingCancel,
    );
    final shaken = container.read(emergencyControllerProvider);
    expect(shaken.trigger, AlertTrigger.shake);
    expect(shaken.kind, AlertKind.sos);
  });

  test('dead-man signal asks Are you OK, and no answer escalates', () async {
    final motion = _TestMotionService();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(InMemoryStore()),
        safetyConfigProvider.overrideWithValue(_fastConfig),
        motionServiceProvider.overrideWithValue(motion),
      ],
    );
    addTearDown(container.dispose);
    container.read(appModeProvider.notifier).select(AppMode.demo);

    container.read(emergencyControllerProvider);
    final cloud = container.read(cloudServiceProvider) as MockCloud;

    await cloud.startMonitoring(
      MonitoringSession(
        id: 'session-no-answer',
        startedAt: DateTime.now(),
        batteryPercent: 80,
        heartbeatInterval: _fastConfig.heartbeatInterval,
        missedHeartbeatThreshold: _fastConfig.missedHeartbeatThreshold,
        batteryLowPercent: _fastConfig.batteryLowPercent,
      ),
    );

    await _waitFor(
      () =>
          container.read(emergencyControllerProvider).phase ==
          EmergencyPhase.confirming,
    );
    final confirming = container.read(emergencyControllerProvider);
    expect(confirming.kind, AlertKind.deadManSwitch);
    expect(confirming.secondsLeft, greaterThan(0));

    await _waitFor(
      () =>
          container.read(emergencyControllerProvider).phase ==
          EmergencyPhase.active,
    );
    final active = container.read(emergencyControllerProvider);
    expect(active.kind, AlertKind.deadManSwitch);
    expect(active.trigger, AlertTrigger.deadManSwitch);
    expect(active.silent, isFalse);

    await _waitFor(
      () => container
          .read(emergencyControllerProvider)
          .tiersActivated
          .contains(EscalationTier.tier1),
    );
    final dispatches = container.read(emergencyControllerProvider).dispatches;
    expect(
      dispatches.any((d) => d.recipient.kind == RecipientKind.police),
      isTrue,
    );
  });

  test(
    'dead-man prompt: I am OK sends a heartbeat and clears the prompt',
    () async {
      final motion = _TestMotionService();
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          safetyConfigProvider.overrideWithValue(_fastConfig),
          motionServiceProvider.overrideWithValue(motion),
        ],
      );
      addTearDown(container.dispose);
      container.read(appModeProvider.notifier).select(AppMode.demo);

      final controller = container.read(emergencyControllerProvider.notifier);
      final cloud = container.read(cloudServiceProvider) as MockCloud;

      await cloud.startMonitoring(
        MonitoringSession(
          id: 'session-ok',
          startedAt: DateTime.now(),
          batteryPercent: 70,
          heartbeatInterval: _fastConfig.heartbeatInterval,
          missedHeartbeatThreshold: _fastConfig.missedHeartbeatThreshold,
          batteryLowPercent: _fastConfig.batteryLowPercent,
        ),
      );

      await _waitFor(
        () =>
            container.read(emergencyControllerProvider).phase ==
            EmergencyPhase.confirming,
      );
      await controller.confirmSafe();

      expect(
        container.read(emergencyControllerProvider).phase,
        EmergencyPhase.idle,
      );
      expect(cloud.latestHeartbeat?.receivedCount, 1);
      expect(cloud.latestHeartbeat?.missedCount, 0);
      expect(cloud.monitor.isRunning, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(
        container.read(emergencyControllerProvider).phase,
        EmergencyPhase.idle,
      );
    },
  );

  test(
    'battery-died path notifies guardians only and does not alarm',
    () async {
      final motion = _TestMotionService();
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          safetyConfigProvider.overrideWithValue(_fastConfig),
          motionServiceProvider.overrideWithValue(motion),
        ],
      );
      addTearDown(container.dispose);

      container.read(appModeProvider.notifier).select(AppMode.demo);
      container.read(emergencyControllerProvider);
      final cloud = container.read(cloudServiceProvider) as MockCloud;

      await cloud.startMonitoring(
        MonitoringSession(
          id: 'session-battery-died',
          startedAt: DateTime.now(),
          batteryPercent: 5,
          heartbeatInterval: _fastConfig.heartbeatInterval,
          missedHeartbeatThreshold: _fastConfig.missedHeartbeatThreshold,
          batteryLowPercent: _fastConfig.batteryLowPercent,
        ),
      );

      await _waitFor(
        () =>
            container.read(emergencyControllerProvider).phase ==
            EmergencyPhase.notice,
      );
      await _waitFor(
        () => container.read(emergencyControllerProvider).dispatches.isNotEmpty,
      );
      final notice = container.read(emergencyControllerProvider);
      expect(notice.kind, AlertKind.batteryDied);
      expect(notice.silent, isTrue);
      expect(notice.shouldForceScreen, isTrue);
      expect(notice.tiersActivated, isEmpty);
      expect(
        notice.dispatches.every(
          (dispatch) => dispatch.recipient.kind == RecipientKind.guardian,
        ),
        isTrue,
      );
      expect(
        notice.dispatches.map((dispatch) => dispatch.recipient.name),
        containsAll(['Amma', 'Arjun', 'Sneha']),
      );
      expect(
        notice.dispatches.any(
          (dispatch) => dispatch.recipient.kind == RecipientKind.police,
        ),
        isFalse,
      );

      container.read(emergencyControllerProvider.notifier).acknowledge();
      final idle = container.read(emergencyControllerProvider);
      expect(idle.phase, EmergencyPhase.idle);
      expect(idle.lastIncident?.kind, AlertKind.batteryDied);
    },
  );
  group('Demo controls', () {
    late ProviderContainer container;
    late EmergencyController controller;
    late MockCloud cloud;
    EmergencyState current() => container.read(emergencyControllerProvider);

    setUp(() {
      final motion = _TestMotionService();
      addTearDown(motion.dispose);
      container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          safetyConfigProvider.overrideWithValue(_fastConfig),
          motionServiceProvider.overrideWithValue(motion),
        ],
      );
      addTearDown(container.dispose);
      container.read(appModeProvider.notifier).select(AppMode.demo);
      controller = container.read(emergencyControllerProvider.notifier);
      cloud = container.read(cloudServiceProvider) as MockCloud;
    });

    test(
      'phone off blocks check-in and confirmation while the cloud escalates',
      () async {
        final journey = container.read(journeyControllerProvider.notifier);
        final collector = container.read(demoMetricsProvider.notifier);
        collector.beginScenario('B');
        expect(await journey.startJourney(destination: 'Home'), isTrue);
        final before = cloud.latestHeartbeat!;
        final off = journey.setPhoneSilent(true);
        await journey.checkIn();
        expect(await off, isTrue);
        expect(cloud.monitor.isRunning, isTrue);
        await _waitFor(() => current().isConfirming);
        await controller.confirmSafe();
        expect(current().isConfirming, isTrue);
        await _waitFor(
          () => current().tiersActivated.contains(EscalationTier.tier1),
        );
        expect(current().kind, AlertKind.deadManSwitch);
        expect(cloud.latestHeartbeat!.receivedCount, before.receivedCount);
        expect(cloud.latestHeartbeat!.lastReceivedAt, before.lastReceivedAt);
        expect(cloud.monitor.isRunning, isTrue);
        collector.finishScenario(passed: true, reason: 'Tier 1 delivered');
        final result = container.read(demoMetricsProvider).lastRun!;
        expect(result.heartbeatsSent, before.receivedCount);
        expect(result.missedHeartbeats, cloud.latestHeartbeat!.missedCount);
        expect(result.missedHeartbeats, greaterThanOrEqualTo(3));
        final tier1 = current().dispatches.last.at;
        expect(
          result.silenceToEscalation,
          tier1.difference(before.lastReceivedAt!),
        );
        expect(result.triggerToTier1, tier1.difference(current().startedAt!));
        expect(await journey.setPhoneSilent(false), isTrue);
        expect(
          cloud.latestHeartbeat!.receivedCount,
          greaterThan(before.receivedCount),
        );
        expect(cloud.latestHeartbeat!.missedCount, 0);
        expect(container.read(demoMetricsProvider).results['B'], result);
      },
    );

    for (final phase in EmergencyPhase.values) {
      test(
        'SMS fallback retries and logs on reconnect during ${phase.name}',
        () async {
          final actions = container.read(demoActionsProvider);
          await actions.setInternetAvailable(false);
          Future<void> startMonitor(int battery) => cloud.startMonitoring(
            MonitoringSession(
              id: 'retry',
              startedAt: DateTime.now(),
              batteryPercent: battery,
              heartbeatInterval: _fastConfig.heartbeatInterval,
              missedHeartbeatThreshold: _fastConfig.missedHeartbeatThreshold,
              batteryLowPercent: _fastConfig.batteryLowPercent,
            ),
          );
          if (phase == EmergencyPhase.notice) {
            await startMonitor(5);
          } else {
            expect(controller.triggerInAppSos(), isTrue);
            controller.sendNow();
          }
          await _waitFor(() => current().dispatches.isNotEmpty);
          final originalId = current().incidentId;
          expect(
            current().dispatches.every(
              (d) =>
                  d.channel == DeliveryChannel.smsFallback && d.queuedForRetry,
            ),
            isTrue,
          );
          if (phase != EmergencyPhase.active &&
              phase != EmergencyPhase.notice) {
            expect(controller.standDownWithPin('1234'), PinOutcome.standDown);
            if (phase != EmergencyPhase.resolved) controller.acknowledge();
            if (phase == EmergencyPhase.pendingCancel) {
              controller.triggerInAppSos();
            }
            if (phase == EmergencyPhase.confirming) {
              await startMonitor(90);
              await _waitFor(() => current().isConfirming);
            }
          }
          expect(current().phase, phase);
          final queued = actions.queuedAlerts;
          expect(queued, greaterThan(0));
          expect(await actions.setInternetAvailable(true), queued);
          expect(actions.queuedAlerts, 0);
          expect(current().phase, phase);
          expect(
            current().log.where(
              (e) => e.message.contains('after internet returned'),
            ),
            hasLength(queued),
          );
          final same = current().incidentId == originalId;
          final deliveries = same
              ? current().dispatches
              : current().lastIncident!.dispatches;
          expect(
            deliveries.where(
              (d) =>
                  d.alertId == originalId &&
                  d.channel == DeliveryChannel.appAlert,
            ),
            hasLength(queued),
          );
          if (!same) {
            expect(current().dispatches, isEmpty);
            expect(
              current().lastIncident!.log.where(
                (e) => e.message.contains('after internet returned'),
              ),
              hasLength(queued),
            );
          }
          expect(await actions.setInternetAvailable(true), 0);
        },
      );
    }
  });
}
