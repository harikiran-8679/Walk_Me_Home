import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_format.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import '../../domain/models/alert.dart';
import '../../domain/models/heartbeat.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';
import 'demo_metrics.dart';

/// Metrics panel: heartbeat counters, trigger-to-tier timing, and alert counts.
class MetricsScreen extends ConsumerWidget {
  const MetricsScreen({super.key});

  String _duration(Duration? value) {
    if (value == null) return '—';
    final ms = value.inMilliseconds;
    if (ms < 1000) return '$ms ms';
    return '${(ms / 1000).toStringAsFixed(1)} s';
  }

  Widget _runCard(String label, ScenarioResult result) => _MetricCard(
    title: '$label ${result.code} · ${result.passed ? "PASS" : "FAIL"}',
    note: result.reason,
    rows: [
      _MetricRowData('Heartbeats sent', '${result.heartbeatsSent}'),
      _MetricRowData('Missed heartbeats', '${result.missedHeartbeats}'),
      _MetricRowData('Trigger to Tier 1', _duration(result.triggerToTier1)),
      _MetricRowData(
        'Silence to Tier 1',
        _duration(result.silenceToEscalation),
      ),
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final metrics = ref.watch(demoMetricsProvider);
    final config = ref.watch(safetyConfigProvider);
    final emergency = ref.watch(emergencyControllerProvider);
    final journey = ref.watch(journeyControllerProvider);
    final cloud = ref.watch(cloudServiceProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back to home',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('Metrics'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<HeartbeatSnapshot>(
                stream: cloud.heartbeatUpdates,
                initialData: cloud.latestHeartbeat,
                builder: (context, snapshotAsync) {
                  final snapshot = snapshotAsync.data;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    children: [
                      Text('Demo metrics', style: textTheme.headlineSmall),
                      const SizedBox(height: 4),
                      Text(
                        'Counters are for this demo session. Open the Demo '
                        'Control Panel and run a scenario to fill them.',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      if (metrics.lastRun case final last?) ...[
                        _runCard('Last run · Scenario', last),
                        const SizedBox(height: 12),
                        for (final code
                            in metrics.results.keys.toList()..sort()) ...[
                          if (code != last.code)
                            _runCard('Scenario', metrics.results[code]!),
                          const SizedBox(height: 12),
                        ],
                      ],
                      _MetricCard(
                        title: 'Last alert',
                        rows: [
                          _MetricRowData(
                            'Kind',
                            metrics.lastKind?.label ?? 'No alert yet',
                          ),
                          _MetricRowData(
                            'Trigger',
                            metrics.lastTrigger?.label ?? '—',
                          ),
                          _MetricRowData(
                            'Tiers reached',
                            '${metrics.lastTierCount} of 3',
                          ),
                          _MetricRowData(
                            'Alerts started / resolved',
                            '${metrics.alertsStarted} / ${metrics.alertsResolved}',
                          ),
                          _MetricRowData(
                            'Silent alerts / battery notices',
                            '${metrics.silentAlerts} / ${metrics.batteryNotices}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _MetricCard(
                        title: 'Trigger to Tier 1 timing',
                        note:
                            'Measured from trigger start to the Tier 1 delivery '
                            'of the last alert. Manual triggers include the 5 s '
                            'cancel window; dead-man alerts include the confirm '
                            'window.',
                        rows: [
                          _MetricRowData(
                            'Trigger to Tier 1',
                            _duration(metrics.lastTriggerToTier1),
                          ),
                          _MetricRowData(
                            'Silence to Tier 1',
                            _duration(metrics.lastSilenceToEscalation),
                          ),
                          _MetricRowData(
                            'Tier 1 to Tier 2',
                            _duration(metrics.lastTier1ToTier2),
                          ),
                          _MetricRowData(
                            'Tier 1 to Tier 3',
                            _duration(metrics.lastTier1ToTier3),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _MetricCard(
                        title: 'Heartbeat counters',
                        rows: [
                          _MetricRowData(
                            'Journey heartbeats sent',
                            '${journey.heartbeatsSent}',
                          ),
                          _MetricRowData(
                            'Cloud monitor received',
                            '${snapshot?.receivedCount ?? 0}',
                          ),
                          _MetricRowData(
                            'Cloud missed',
                            '${snapshot?.missedCount ?? 0} of '
                                '${snapshot?.missedThreshold ?? config.missedHeartbeatThreshold}',
                          ),
                          _MetricRowData(
                            'Cloud monitor',
                            journey.monitoring ? 'Running' : 'Stopped',
                          ),
                          _MetricRowData(
                            'Demo phone',
                            journey.isActive
                                ? (journey.phoneSilent
                                      ? 'Off (heartbeats stopped)'
                                      : 'On')
                                : 'No active journey',
                          ),
                          _MetricRowData(
                            'Dead-man prompts',
                            '${metrics.deadManPrompts}',
                          ),
                          _MetricRowData(
                            'Session heartbeats sent',
                            '${metrics.totalHeartbeatsSent}',
                          ),
                          _MetricRowData(
                            'Band battery seen by cloud',
                            snapshot == null
                                ? '—'
                                : '${snapshot.batteryPercent}%',
                          ),
                          _MetricRowData(
                            'Last heartbeat received',
                            snapshot?.lastReceivedAt == null
                                ? '—'
                                : formatClock(snapshot!.lastReceivedAt!),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _MetricCard(
                        title: 'Escalation timing panel',
                        rows: [
                          _MetricRowData('Timing speed', config.speedLabel),
                          _MetricRowData(
                            'Cancel window',
                            '${config.cancelWindow.inSeconds} s',
                          ),
                          _MetricRowData(
                            'Confirm window',
                            '${config.confirmWindow.inSeconds} s',
                          ),
                          _MetricRowData(
                            'Tier 2 delay / radius',
                            '${config.tier2Delay.inSeconds} s / '
                                '${config.tier2RadiusMeters.round()} m',
                          ),
                          _MetricRowData(
                            'Tier 3 delay / radius',
                            '${config.tier3Delay.inSeconds} s / '
                                '${config.tier3RadiusMeters.round()} m',
                          ),
                          _MetricRowData(
                            'Heartbeat interval / misses',
                            '${config.heartbeatInterval.inSeconds} s / '
                                '${config.missedHeartbeatThreshold}',
                          ),
                          _MetricRowData(
                            'Last deliveries',
                            '${emergency.dispatches.length} simulated',
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: DemoBadge(),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricRowData {
  const _MetricRowData(this.label, this.value);

  final String label;
  final String value;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.title, required this.rows, this.note});

  final String title;
  final String? note;
  final List<_MetricRowData> rows;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.titleSmall),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(
              note!,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.navyMuted,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 10),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(row.label, style: textTheme.bodyMedium)),
                  const SizedBox(width: 12),
                  Text(
                    row.value,
                    textAlign: TextAlign.right,
                    style: textTheme.titleSmall?.copyWith(
                      color: AppColors.navy,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
