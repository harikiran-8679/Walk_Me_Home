import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../guardians/guardian_controller.dart';
import '../band/band_card.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/geo_math.dart';
import '../../core/utils/time_format.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import '../../domain/models/event_log.dart';
import '../../domain/models/journey.dart';
import '../emergency/silent_alert_card.dart';
import '../emergency/sos_hold_button.dart';
import 'journey_controller.dart';
import 'journey_map.dart';

/// Live journey view: map, ETA, heartbeats, check-ins, and journey controls.
class JourneyScreen extends ConsumerWidget {
  const JourneyScreen({super.key});

  Future<void> _checkIn(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final before = ref.read(journeyControllerProvider).heartbeatsSent;
    await ref.read(journeyControllerProvider.notifier).checkIn();
    if (!context.mounted ||
        before == ref.read(journeyControllerProvider).heartbeatsSent) {
      return;
    }
    if (!context.mounted) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Check-in recorded. Heartbeat sent to the cloud monitor.',
        ),
      ),
    );
  }

  Future<void> _arrive(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(journeyControllerProvider.notifier).arriveSafely();
    if (!context.mounted || ref.read(journeyControllerProvider).isActive) {
      if (context.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm stop. The server may still escalate. Retry ending the journey.',
            ),
          ),
        );
      }
      return;
    }
    if (!context.mounted) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Arrived safely. Journey ended and the monitor stopped.'),
      ),
    );
    context.go(AppRoutes.home);
  }

  Future<void> _endEarly(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End journey?'),
        content: const Text(
          'The cloud monitor will stop and no alert will be raised.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('End journey'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    await ref.read(journeyControllerProvider.notifier).endJourney();
    if (!context.mounted || ref.read(journeyControllerProvider).isActive) {
      if (context.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm stop. The server may still escalate. Retry ending the journey.',
            ),
          ),
        );
      }
      return;
    }
    if (!context.mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Journey ended. The monitor stopped.')),
    );
    context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(journeyControllerProvider);
    final config = ref.watch(safetyConfigProvider);
    final journey = state.journey;

    if (journey == null) {
      return _NoJourneyView();
    }
    if (!journey.isActive) {
      return _EndedJourneyView(journey: journey);
    }

    final textTheme = Theme.of(context).textTheme;
    final progress = state.initialMeters == 0
        ? 1.0
        : (1 - state.metersLeft / state.initialMeters).clamp(0.0, 1.0);
    final stale = state.locationError != null;
    final arriveBy = formatClock(
      DateTime.now().add(state.remaining ?? Duration.zero),
    );
    final bandBatteryLow =
        !state.live && state.batteryPercent <= config.batteryLowPercent;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back to home',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: Text(state.live ? 'Live journey' : 'Demo (simulated)'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                children: [
                  const SilentAlertCard(),
                  if (state.live) ...[
                    Text(
                      'Server ${ref.watch(cloudServiceProvider).speed}× · SMS and 112 simulated',
                    ),
                    for (final guardian in ref.watch(guardianListProvider))
                      OutlinedButton.icon(
                        icon: const Icon(Icons.share_outlined),
                        label: Text(
                          'Share with ${guardian.name} · ${guardian.canSeeLocation ? "GPS" : "alerts only"}',
                        ),
                        onPressed: () async {
                          try {
                            final text = await ref
                                .read(cloudServiceProvider)
                                .guardianInvite(guardian.canSeeLocation);
                            if (!context.mounted) return;
                            await const MethodChannel('walk_me_home/share')
                                .invokeMethod<void>('send', text);
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Could not share the private link. Retry.',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                      ),
                  ],
                  if (state.live && ref.watch(backendOfflineProvider))
                    const AppCard(
                      color: AppColors.orangeSoft,
                      child: Text(
                        'Backend unreachable. Monitoring is unconfirmed. The server may still escalate. Retrying…',
                      ),
                    ),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: SizedBox(
                      height: 220,
                      child: JourneyMap(
                        live: state.live,
                        route: state.route,
                        position: state.position,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (state.live)
                    Text(
                      fixLabel(
                        ref.read(locationServiceProvider).fixAt,
                        stale: stale,
                      ),
                    ),
                  if (state.locationError case final error?) ...[
                    _NoticeCard(
                      icon: Icons.location_off_outlined,
                      color: AppColors.orangeSoft,
                      iconColor: AppColors.orange,
                      textColor: AppColors.orangeText,
                      title: 'Last known location',
                      detail: error.message,
                      action: OutlinedButton(
                        onPressed: () => ref
                            .read(journeyControllerProvider.notifier)
                            .retryLocation(),
                        child: const Text('Retry GPS'),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (state.live) const BandCard(active: true),
                  if (!state.live && state.bandLinkLost) ...[
                    const _NoticeCard(
                      icon: Icons.signal_cellular_off_rounded,
                      color: AppColors.orangeSoft,
                      iconColor: AppColors.orange,
                      textColor: AppColors.orangeText,
                      title: 'Band link lost',
                      detail:
                          'The phone still sends heartbeats and location. '
                          'Keep the app open.',
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (bandBatteryLow && !state.bandLinkLost) ...[
                    _NoticeCard(
                      icon: Icons.battery_alert_rounded,
                      color: AppColors.orangeSoft,
                      iconColor: AppColors.orange,
                      textColor: AppColors.orangeText,
                      title: 'Band battery low (${state.batteryPercent}%)',
                      detail:
                          'Charge the band soon. If it goes silent with low '
                          'battery, guardians get a battery notice.',
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (state.checkInDue) ...[
                    _NoticeCard(
                      icon: Icons.notifications_active_rounded,
                      color: AppColors.orangeSoft,
                      iconColor: AppColors.orange,
                      textColor: AppColors.orangeText,
                      title: 'Check-in time. Are you safe?',
                      detail: 'Tap the button to tell the app you are okay.',
                      action: FilledButton.icon(
                        onPressed: () => _checkIn(context, ref),
                        icon: const Icon(Icons.verified_user_outlined),
                        label: const Text("I'm safe — check in"),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  AppCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.flag_rounded,
                              color: AppColors.orange,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                journey.destination,
                                style: textTheme.titleLarge,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatDistance(state.metersLeft)} ${state.live ? "direct" : "on route"} · 1.4 m/s'
                          '${state.accuracy == null ? "" : " · GPS ±${state.accuracy!.round()} m"}',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _Metric(
                                label: 'ETA',
                                value: stale
                                    ? '—'
                                    : formatRemaining(state.remaining),
                              ),
                            ),
                            Expanded(
                              child: _Metric(
                                label: 'Arrive by',
                                value: stale ? '—' : arriveBy,
                              ),
                            ),
                            Expanded(
                              child: _Metric(
                                label: 'Heartbeats',
                                value: '${state.heartbeatsSent}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                          ),
                        ),
                        if (state.atDestination) ...[
                          const SizedBox(height: 12),
                          Text(
                            'Within 30 m of your destination. Tap '
                            '"I\'ve arrived safely" when you are home.',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.tealDark,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const SosHoldButton(),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _arrive(context, ref),
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: const Text("I've arrived safely"),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _checkIn(context, ref),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: const Text('Check in now'),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: TextButton(
                      onPressed: () => _endEarly(context, ref),
                      child: const Text('End journey without arriving'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _StatusCard(state: state, config: config),
                  const SizedBox(height: 12),
                  _LogCard(entries: state.log),
                ],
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

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(value, style: textTheme.titleMedium),
      ],
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.icon,
    required this.color,
    required this.iconColor,
    required this.textColor,
    required this.title,
    required this.detail,
    this.action,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;
  final Color textColor;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      color: color,
      borderColor: color,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: iconColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleSmall?.copyWith(color: textColor),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: textTheme.bodySmall?.copyWith(height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (action != null) ...[
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: action),
          ],
        ],
      ),
    );
  }
}

class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.state, required this.config});

  final JourneyState state;
  final SafetyConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = state.live && ref.watch(backendOfflineProvider);
    final textTheme = Theme.of(context).textTheme;
    final lastCheckIn = state.checkIns.isEmpty
        ? 'None yet'
        : '${state.checkIns.length} · last at ${formatClock(state.checkIns.last)}';

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Safety net status', style: textTheme.titleSmall),
          const SizedBox(height: 12),
          _StatusRow(
            icon: Icons.cloud_done_outlined,
            label: state.live ? 'Server monitor' : 'Monitor (simulated)',
            value: offline
                ? 'Unconfirmed'
                : state.monitoring
                ? 'Running'
                : 'Stopped',
            valueColor: state.monitoring && !offline
                ? AppColors.green
                : AppColors.navyMuted,
          ),
          _StatusRow(
            icon: Icons.favorite_outline_rounded,
            label: 'Heartbeats sent',
            value: '${state.heartbeatsSent}',
          ),
          _StatusRow(
            icon: Icons.verified_user_outlined,
            label: 'Check-ins',
            value: lastCheckIn,
          ),
          _StatusRow(
            icon: Icons.cell_tower_rounded,
            label: 'Band',
            value: state.bandConnected ? 'Connected' : 'Not connected',
            valueColor: state.bandConnected
                ? AppColors.green
                : AppColors.alertRed,
          ),
          if (!state.live)
            _StatusRow(
              icon: Icons.battery_full_rounded,
              label: 'Band battery',
              value: '${state.batteryPercent}%',
            ),
          _StatusRow(
            icon: Icons.timer_outlined,
            label: 'Timings',
            value: state.live
                ? "Server ${ref.watch(cloudServiceProvider).speed}×"
                : config.speedLabel,
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.navyMuted),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: textTheme.bodyMedium)),
          Text(
            value,
            style: textTheme.titleSmall?.copyWith(
              color: valueColor ?? AppColors.navy,
            ),
          ),
        ],
      ),
    );
  }
}

class _LogCard extends StatelessWidget {
  const _LogCard({required this.entries});

  final List<EventLogEntry> entries;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final recent = entries.reversed.take(8).toList();
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Journey log', style: textTheme.titleSmall),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            Text('No events yet.', style: textTheme.bodySmall)
          else
            for (final entry in recent)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 66,
                      child: Text(
                        formatClock(entry.at),
                        style: textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        entry.message,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.navy,
                        ),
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

class _EndedJourneyView extends StatelessWidget {
  const _EndedJourneyView({required this.journey});

  final Journey journey;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final completed = journey.status == JourneyStatus.completed;
    final endedAt = journey.endedAt;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back to home',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('Journey'),
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Spacer(),
              AppCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: completed
                            ? AppColors.greenSoft
                            : AppColors.orangeSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        completed ? Icons.check_rounded : Icons.flag_outlined,
                        color: completed ? AppColors.green : AppColors.orange,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      completed ? 'You arrived safely' : 'Journey ended',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Journey to ${journey.destination}'
                      '${endedAt == null ? '' : ' ended at ${formatClock(endedAt)}'}. '
                      'The cloud monitor is stopped.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.navyMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => context.go(AppRoutes.journeyStart),
                        child: const Text('Start a new journey'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => context.go(AppRoutes.home),
                        child: const Text('Back to home'),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const DemoBadge(),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoJourneyView extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back to home',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('Journey'),
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Spacer(),
              AppCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.directions_walk_rounded,
                      size: 36,
                      color: AppColors.teal,
                    ),
                    const SizedBox(height: 12),
                    Text('No active journey', style: textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'Start a journey to switch on cloud heartbeats and '
                      'check-ins.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.navyMuted,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => context.go(AppRoutes.journeyStart),
                        child: const Text('Start a journey'),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const DemoBadge(),
            ],
          ),
        ),
      ),
    );
  }
}
