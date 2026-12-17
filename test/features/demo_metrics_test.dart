import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/domain/models/alert.dart';
import 'package:walk_me_home/features/demo_panel/demo_metrics.dart';

void main() {
  test(
    'MetricsCollector isolates runs and retains the latest result per scenario',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final collector = container.read(demoMetricsProvider.notifier);
      DemoMetrics metrics() => container.read(demoMetricsProvider);
      final lastBeat = DateTime.utc(2026, 1, 1);
      collector.recordHeartbeatSent();
      collector.beginScenario('B');
      collector.recordHeartbeatSent();
      collector.recordHeartbeatSent();
      collector.recordAlertStarted(
        kind: AlertKind.deadManSwitch,
        trigger: AlertTrigger.deadManSwitch,
        silent: false,
        lastHeartbeatAt: lastBeat,
      );
      expect(metrics().lastSilenceToEscalation, isNull);
      collector.recordTier(
        tier: EscalationTier.tier1,
        triggerToTier: const Duration(seconds: 12),
        deliveredAt: lastBeat.add(const Duration(seconds: 18)),
      );
      collector.finishScenario(passed: true, reason: 'Delivered');
      final first = metrics().lastRun!;
      expect(first.heartbeatsSent, 2);
      expect(first.silenceToEscalation, const Duration(seconds: 18));
      expect(first.triggerToTier1, const Duration(seconds: 12));
      expect(metrics().totalHeartbeatsSent, 3);
      collector.beginScenario('E');
      collector.finishScenario(passed: false, reason: 'Timed out');
      final second = metrics().lastRun!;
      expect(second.code, 'E');
      expect(second.passed, isFalse);
      expect(second.reason, 'Timed out');
      expect(second.heartbeatsSent, 0);
      expect(second.missedHeartbeats, 0);
      expect(second.silenceToEscalation, isNull);
      expect(second.triggerToTier1, isNull);
      expect(metrics().results['B'], first);
      final history = metrics().results;
      collector.beginScenario('B');
      collector.recordAlertStarted(
        kind: AlertKind.sos,
        trigger: AlertTrigger.inAppSos,
        silent: false,
      );
      expect(metrics().lastSilenceToEscalation, isNull);
      collector.finishScenario(passed: false, reason: 'Unexpected trigger');
      expect(metrics().results['B']!.passed, isFalse);
      expect(metrics().results['E'], second);
      expect(history['B'], first);
      expect(() => history.clear(), throwsUnsupportedError);
    },
  );
}
