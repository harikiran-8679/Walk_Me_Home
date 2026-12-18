import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/alert.dart';
import '../../domain/models/heartbeat.dart';

/// Immutable measurements and the runner's observed outcome for one run.
typedef ScenarioResult = ({
  String code,
  bool passed,
  String reason,
  int heartbeatsSent,
  int missedHeartbeats,
  Duration? triggerToTier1,
  Duration? silenceToEscalation,
});

/// Demo session metrics shown in the Metrics panel.
class DemoMetrics {
  const DemoMetrics({
    this.totalHeartbeatsSent = 0,
    this.alertsStarted = 0,
    this.alertsResolved = 0,
    this.silentAlerts = 0,
    this.batteryNotices = 0,
    this.deadManPrompts = 0,
    this.lastRun,
    this.results = const {},
    this.lastSilenceToEscalation,
    this.lastKind,
    this.lastTrigger,
    this.lastTriggerToTier1,
    this.lastTier1ToTier2,
    this.lastTier1ToTier3,
    this.lastTierCount = 0,
  });

  /// Heartbeats sent by the phone to the cloud monitor in this app session.
  final int totalHeartbeatsSent;
  final int alertsStarted;
  final int alertsResolved;
  final int silentAlerts;
  final int batteryNotices;
  final int deadManPrompts;

  /// Latest completed run for each scenario in this app session.
  final Map<String, ScenarioResult> results;
  final ScenarioResult? lastRun;
  final Duration? lastSilenceToEscalation;

  /// Kind and trigger of the most recent alert or notice.
  final AlertKind? lastKind;
  final AlertTrigger? lastTrigger;

  /// Time from trigger start to the Tier 1 delivery of the last alert.
  final Duration? lastTriggerToTier1;

  /// Time from the Tier 1 delivery to the Tier 2 and Tier 3 deliveries.
  final Duration? lastTier1ToTier2;
  final Duration? lastTier1ToTier3;
  final int lastTierCount;

  DemoMetrics copyWith({
    ScenarioResult? lastRun,
    Duration? lastSilenceToEscalation,
    int? totalHeartbeatsSent,
    int? alertsStarted,
    int? alertsResolved,
    int? silentAlerts,
    int? batteryNotices,
    int? deadManPrompts,
    Duration? lastTriggerToTier1,
    Duration? lastTier1ToTier2,
    Duration? lastTier1ToTier3,
    int? lastTierCount,
  }) {
    return DemoMetrics(
      lastRun: lastRun ?? this.lastRun,
      results: lastRun == null
          ? results
          : Map.unmodifiable({...results, lastRun.code: lastRun}),
      lastSilenceToEscalation:
          lastSilenceToEscalation ?? this.lastSilenceToEscalation,
      totalHeartbeatsSent: totalHeartbeatsSent ?? this.totalHeartbeatsSent,
      alertsStarted: alertsStarted ?? this.alertsStarted,
      alertsResolved: alertsResolved ?? this.alertsResolved,
      silentAlerts: silentAlerts ?? this.silentAlerts,
      batteryNotices: batteryNotices ?? this.batteryNotices,
      deadManPrompts: deadManPrompts ?? this.deadManPrompts,
      lastKind: lastKind,
      lastTrigger: lastTrigger,
      lastTriggerToTier1: lastTriggerToTier1 ?? this.lastTriggerToTier1,
      lastTier1ToTier2: lastTier1ToTier2 ?? this.lastTier1ToTier2,
      lastTier1ToTier3: lastTier1ToTier3 ?? this.lastTier1ToTier3,
      lastTierCount: lastTierCount ?? this.lastTierCount,
    );
  }
}

/// Session metrics for the Metrics panel. Updated by the journey and emergency
/// controllers; no screen has to compute timings itself.
final demoMetricsProvider = NotifierProvider<MetricsCollector, DemoMetrics>(
  MetricsCollector.new,
);

class MetricsCollector extends Notifier<DemoMetrics> {
  DateTime? _lastHeartbeatAt;
  String? _code;
  int _sentAtStart = 0;
  int _missed = 0;
  bool _hasRunAlert = false;

  @override
  DemoMetrics build() {
    // A mode switch replaces the service. Keep previous scenario results.
    StreamSubscription<HeartbeatSnapshot>? subscription;
    ref.listen(cloudServiceProvider, (_, cloud) {
      unawaited(subscription?.cancel());
      var previous = cloud.latestHeartbeat;
      subscription = cloud.heartbeatUpdates.listen((snapshot) {
        // Misses are consecutive counts. Count only new misses, even after rearming.
        final baseline = previous?.sessionId == snapshot.sessionId
            ? previous!.missedCount
            : 0;
        previous = snapshot;
        if (_code != null && snapshot.missedCount > baseline) {
          _missed += snapshot.missedCount - baseline;
        }
      });
    }, fireImmediately: true);
    ref.onDispose(() => unawaited(subscription?.cancel()));
    return const DemoMetrics();
  }

  void beginScenario(String code) {
    if (_code != null) throw StateError('A scenario is already running');
    _code = code;
    _sentAtStart = state.totalHeartbeatsSent;
    _missed = 0;
    _hasRunAlert = false;
  }

  void finishScenario({required bool passed, required String reason}) {
    final code = _code;
    if (code == null) throw StateError('No scenario is running');
    _code = null;
    state = state.copyWith(
      lastRun: (
        code: code,
        passed: passed,
        reason: reason,
        heartbeatsSent: state.totalHeartbeatsSent - _sentAtStart,
        missedHeartbeats: _missed,
        triggerToTier1: _hasRunAlert ? state.lastTriggerToTier1 : null,
        silenceToEscalation: _hasRunAlert
            ? state.lastSilenceToEscalation
            : null,
      ),
    );
  }

  void recordHeartbeatSent() {
    state = state.copyWith(totalHeartbeatsSent: state.totalHeartbeatsSent + 1);
  }

  void recordDeadManPrompt() {
    state = state.copyWith(deadManPrompts: state.deadManPrompts + 1);
  }

  void recordAlertStarted({
    required AlertKind kind,
    required AlertTrigger trigger,
    required bool silent,
    bool notice = false,
    DateTime? lastHeartbeatAt,
  }) {
    _lastHeartbeatAt = kind == AlertKind.deadManSwitch ? lastHeartbeatAt : null;
    _hasRunAlert = _code != null;
    state = DemoMetrics(
      lastRun: state.lastRun,
      results: state.results,
      totalHeartbeatsSent: state.totalHeartbeatsSent,
      alertsStarted: state.alertsStarted + (notice ? 0 : 1),
      alertsResolved: state.alertsResolved,
      silentAlerts: state.silentAlerts + (silent && !notice ? 1 : 0),
      batteryNotices: state.batteryNotices + (notice ? 1 : 0),
      deadManPrompts: state.deadManPrompts,
      lastKind: kind,
      lastTrigger: trigger,
      lastTierCount: 0,
    );
  }

  void recordTier({
    required EscalationTier tier,
    required Duration triggerToTier,
    Duration? tier1ToTier,
    DateTime? deliveredAt,
  }) {
    switch (tier) {
      case EscalationTier.tier1:
        state = state.copyWith(
          lastTriggerToTier1: triggerToTier,
          lastSilenceToEscalation: _lastHeartbeatAt == null
              ? null
              : deliveredAt?.difference(_lastHeartbeatAt!),
          lastTierCount: 1,
        );
      case EscalationTier.tier2:
        state = state.copyWith(
          lastTier1ToTier2: tier1ToTier ?? triggerToTier,
          lastTierCount: 2,
        );
      case EscalationTier.tier3:
        state = state.copyWith(
          lastTier1ToTier3: tier1ToTier ?? triggerToTier,
          lastTierCount: 3,
        );
    }
  }

  void recordAlertResolved() {
    state = state.copyWith(alertsResolved: state.alertsResolved + 1);
  }
}
