import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/core/constants/safety_config.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/cloud/mock_cloud.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/domain/models/journey.dart';
import 'package:walk_me_home/features/journey/journey_controller.dart';

const SafetyConfig _fastConfig = SafetyConfig(
  speed: DemoSpeed.fast5x,
  heartbeatInterval: Duration(milliseconds: 30),
  missedHeartbeatThreshold: 3,
  confirmWindow: Duration(milliseconds: 120),
  cancelWindow: Duration(milliseconds: 50),
  tier2Delay: Duration(milliseconds: 20),
  tier3Delay: Duration(milliseconds: 60),
  batteryLowPercent: 10,
  journeyCheckInInterval: Duration(milliseconds: 70),
);

void main() {
  test(
    'journey sends heartbeats, prompts a check-in, and stops on arrival',
    () async {
      final container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          safetyConfigProvider.overrideWithValue(_fastConfig),
        ],
      );
      addTearDown(container.dispose);

      container.read(appModeProvider.notifier).select(AppMode.demo);
      final controller = container.read(journeyControllerProvider.notifier);
      final cloud = container.read(cloudServiceProvider) as MockCloud;

      final started = await controller.startJourney(destination: 'Charminar');
      expect(started, isTrue);
      expect(container.read(journeyControllerProvider).isActive, isTrue);
      expect(container.read(journeyControllerProvider).monitoring, isTrue);
      expect(cloud.monitor.isRunning, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 90));

      final afterTicks = container.read(journeyControllerProvider);
      expect(afterTicks.heartbeatsSent, greaterThanOrEqualTo(2));
      expect(cloud.latestHeartbeat, isNotNull);
      expect(cloud.latestHeartbeat!.receivedCount, greaterThanOrEqualTo(2));
      expect(afterTicks.checkInDue, isTrue);

      await controller.checkIn();
      final afterCheckIn = container.read(journeyControllerProvider);
      expect(afterCheckIn.checkInDue, isFalse);
      expect(afterCheckIn.checkIns, hasLength(1));
      expect(afterCheckIn.heartbeatsSent, greaterThanOrEqualTo(3));

      await controller.arriveSafely();
      final ended = container.read(journeyControllerProvider);
      expect(ended.isActive, isFalse);
      expect(ended.journey!.status, JourneyStatus.completed);
      expect(ended.monitoring, isFalse);
      expect(cloud.monitor.isRunning, isFalse);
    },
  );
}
