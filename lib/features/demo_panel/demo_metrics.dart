import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/alert.dart';

/// Demo session metrics shown in the Metrics panel.
class DemoMetrics {
  const DemoMetrics({
    this.totalHeartbeatsSent = 0,
    this.alertsStarted = 0,
    this.alertsResolved = 0,
    this.silentAlerts = 0,
    this.batteryNotices = 0,
    this.deadManPrompts = 0,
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
final demoMetricsProvider =
    NotifierProvider<DemoMetricsController, DemoMetrics>(
      DemoMetricsController.new,
    );

class DemoMetricsController extends Notifier<DemoMetrics> {
  @override
  DemoMetrics build() => const DemoMetrics();

  void recordHeartbeatSent() {
    state = state.copyWith(
      totalHeartbeatsSent: state.totalHeartbeatsSent + 1,
    );
  }

  void recordDeadManPrompt() {
    state = state.copyWith(deadManPrompts: state.deadManPrompts + 1);
  }

  void recordAlertStarted({
    required AlertKind kind,
    required AlertTrigger trigger,
    required bool silent,
    bool notice = false,
  }) {
    state = DemoMetrics(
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
  }) {
    switch (tier) {
      case EscalationTier.tier1:
        state = state.copyWith(
          lastTriggerToTier1: triggerToTier,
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
