import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/core/constants/safety_config.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/data/mock/mock_alert_gateway.dart';
import 'package:walk_me_home/domain/models/alert.dart';
import 'package:walk_me_home/domain/services/motion_service.dart';
import 'package:walk_me_home/features/demo_panel/demo_controller.dart';
import 'package:walk_me_home/features/demo_panel/demo_metrics.dart';
import 'package:walk_me_home/features/demo_panel/scenario_runner.dart';
import 'package:walk_me_home/features/emergency/emergency_controller.dart';
import 'package:walk_me_home/features/journey/journey_controller.dart';

class _QuietMotion implements MotionService {
  @override
  Stream<double> get gForce => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

class _LostPress extends DemoActions {
  _LostPress(super.ref);
  @override
  bool doublePressBand() => true;
}

class _MissingRetries extends MockAlertGateway {
  @override
  Future<List<AlertDispatch>> retryQueued() async {
    await reset();
    return [];
  }
}

ProviderContainer _container({
  bool lostPress = false,
  bool missingRetries = false,
}) {
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(InMemoryStore()),
      motionServiceProvider.overrideWithValue(_QuietMotion()),
      safetyConfigProvider.overrideWithValue(
        const SafetyConfig(
          speed: DemoSpeed.fast5x,
          heartbeatInterval: Duration(milliseconds: 60),
          missedHeartbeatThreshold: 3,
          confirmWindow: Duration(milliseconds: 150),
          cancelWindow: Duration(milliseconds: 120),
          tier2Delay: Duration(seconds: 2),
          tier3Delay: Duration(seconds: 6),
          batteryLowPercent: 10,
        ),
      ),
      if (lostPress) demoActionsProvider.overrideWith(_LostPress.new),
      if (missingRetries)
        alertGatewayProvider.overrideWith((ref) {
          final gateway = _MissingRetries();
          ref.onDispose(gateway.dispose);
          return gateway;
        }),
    ],
  );
  container.read(appModeProvider.notifier).select(AppMode.demo);
  return container;
}

void main() {
  for (final scenario in demoScenarios) {
    test('Scenario ${scenario.code} verifies ${scenario.title}', () async {
      final container = _container();
      addTearDown(container.dispose);
      final runner = container.read(scenarioRunnerProvider.notifier);
      await runner.start(scenario.id);
      final state = container.read(scenarioRunnerProvider);
      final metrics = container.read(demoMetricsProvider);
      final result = metrics.results[scenario.code]!;
      final emergency = container.read(emergencyControllerProvider);
      expect(state.running, isFalse);
      expect(state.passed, isTrue, reason: state.narration);
      expect(result, metrics.lastRun);
      expect(result.passed, isTrue);
      switch (scenario.code) {
        case 'A':
          expect(emergency.trigger, AlertTrigger.bandDoublePress);
          expect(
            result.triggerToTier1,
            lessThanOrEqualTo(const Duration(seconds: 15)),
          );
        case 'B':
          expect(container.read(journeyControllerProvider).phoneSilent, isTrue);
          expect(emergency.kind, AlertKind.deadManSwitch);
          expect(result.missedHeartbeats, greaterThanOrEqualTo(3));
          expect(
            result.silenceToEscalation,
            greaterThan(result.triggerToTier1!),
          );
        case 'C':
          expect(emergency.kind, AlertKind.batteryDied);
          expect(emergency.tiersActivated, isEmpty);
          expect(
            emergency.dispatches.every(
              (d) => d.recipient.kind == RecipientKind.guardian,
            ),
            isTrue,
          );
          expect(result.silenceToEscalation, isNull);
        case 'D':
          expect(container.read(internetAvailableProvider), isTrue);
          expect(container.read(alertGatewayProvider).queuedCount, 0);
          expect(
            emergency.dispatches.map((d) => d.channel),
            containsAll(DeliveryChannel.values),
          );
          expect(
            emergency.log.any(
              (e) => e.message.contains('after internet returned'),
            ),
            isTrue,
          );
        case 'E':
          expect(emergency.phase, EmergencyPhase.idle);
          expect(emergency.dispatches, isEmpty);
          expect(result.triggerToTier1, isNull);
        case 'F':
          expect(emergency.isSilentActive, isTrue);
          expect(emergency.shouldForceScreen, isFalse);
          expect(emergency.trigger, AlertTrigger.duressPin);
          expect(emergency.tiersActivated, contains(EscalationTier.tier1));
      }
    });
  }

  test('an accepted band command without a matching event times out and records FAIL', () {
    fakeAsync((clock) {
      final container = _container(lostPress: true);
      try {
        container
            .read(scenarioRunnerProvider.notifier)
            .start(DemoScenarioId.aBandSos);
        clock.elapse(const Duration(seconds: 14));
        expect(container.read(scenarioRunnerProvider).running, isTrue);
        clock.elapse(const Duration(seconds: 1));
        final result = container.read(demoMetricsProvider).lastRun!;
        expect(result.passed, isFalse);
        expect(result.reason, contains('Timed out'));
        expect(result.triggerToTier1, isNull);
      } finally {
        container.dispose();
      }
    });
  });

  test('an empty queue without actual retry deliveries fails D', () async {
    final container = _container(missingRetries: true);
    addTearDown(container.dispose);
    await container
        .read(scenarioRunnerProvider.notifier)
        .start(DemoScenarioId.dInternetOff);
    expect(container.read(demoMetricsProvider).lastRun!.passed, isFalse);
    expect(
      container.read(scenarioRunnerProvider).narration,
      contains('not delivered'),
    );
  });

  test('manual help during B cannot pass as an unanswered prompt', () async {
    final container = _container();
    addTearDown(container.dispose);
    container.listen(emergencyControllerProvider, (_, next) {
      if (next.isConfirming) {
        Future<void>.delayed(const Duration(milliseconds: 25), () {
          container.read(emergencyControllerProvider.notifier).sendHelpNow();
        });
      }
    });
    await container
        .read(scenarioRunnerProvider.notifier)
        .start(DemoScenarioId.bSilentPhone);
    expect(
      container.read(emergencyControllerProvider).tiersActivated,
      contains(EscalationTier.tier1),
    );
    expect(container.read(demoMetricsProvider).lastRun!.passed, isFalse);
    expect(
      container.read(scenarioRunnerProvider).narration,
      contains('before the safety check expired'),
    );
  });
}
