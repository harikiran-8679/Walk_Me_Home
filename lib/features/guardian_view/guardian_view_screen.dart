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
import '../../domain/models/event_log.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/guardian.dart';
import '../../domain/models/heartbeat.dart';
import '../emergency/emergency_controller.dart';
import '../emergency/emergency_widgets.dart';
import '../guardians/guardian_controller.dart';
import '../journey/journey_controller.dart';
import '../journey/journey_map.dart';

/// Preview of what a guardian sees when an alert runs: status, live map,
/// last heartbeat, audio placeholder, plain message, tiers, and deliveries.
class GuardianViewScreen extends ConsumerWidget {
  const GuardianViewScreen({super.key});

  void _demoSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final emergency = ref.watch(emergencyControllerProvider);
    final journey = ref.watch(journeyControllerProvider);
    final guardians = ref.watch(guardianListProvider);
    final cloud = ref.watch(cloudServiceProvider);
    final snapshot = cloud.latestHeartbeat;

    final live =
        emergency.phase == EmergencyPhase.active ||
        emergency.phase == EmergencyPhase.notice;
    final last = emergency.lastIncident;
    final kind = live ? emergency.kind : last?.kind;
    final trigger = live ? emergency.trigger : last?.trigger;
    final silent = live ? emergency.silent : (last?.silent ?? false);
    final startedAt = live ? emergency.startedAt : last?.startedAt;
    final endedAt = live ? emergency.endedAt : last?.endedAt;
    final location = live
        ? emergency.live != null
              ? emergency.live!.location
              : (journey.isActive ? journey.position : null) ??
                    emergency.location
        : last?.location;
    final tiers = live
        ? emergency.tiersActivated
        : (last?.tiersActivated ?? const <EscalationTier>[]);
    final dispatches = live
        ? emergency.dispatches
        : (last?.dispatches ?? const <AlertDispatch>[]);
    final log = live ? emergency.log : (last?.log ?? const <EventLogEntry>[]);
    final isStanding = emergency.phase == EmergencyPhase.active;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('Guardian view'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                children: [
                  Text('What guardians see', style: textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    emergency.live == null
                        ? 'Demo preview. Listed deliveries are simulated.'
                        : 'In-app preview · ${emergency.live!.delivery}. SMS and 112 are simulated.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  if (kind == null)
                    _NoAlertCard(guardians: guardians)
                  else ...[
                    _AlertSummaryCard(
                      kind: kind,
                      trigger: trigger,
                      silent: silent,
                      startedAt: startedAt,
                      endedAt: endedAt,
                    ),
                    const SizedBox(height: 12),
                    _LocationCard(
                      guardians: guardians,
                      location: location,
                      liveGps: journey.live,
                      fixAt: emergency.live?.fixAt,
                      simulated: emergency.live?.simulated ?? false,
                      route: journey.route,
                      live: emergency.phase == EmergencyPhase.active,
                    ),
                    const SizedBox(height: 12),
                    _PlainMessageCard(kind: kind),
                    const SizedBox(height: 12),
                    _HeartbeatCard(
                      snapshot: snapshot,
                      journeyHeartbeats: journey.heartbeatsSent,
                    ),
                    const SizedBox(height: 12),
                    const _AudioCard(),
                    const SizedBox(height: 12),
                    TierTimeline(
                      activated: tiers,
                      kind: kind,
                      server: emergency.live != null,
                    ),
                    const SizedBox(height: 12),
                    DispatchList(
                      dispatches: dispatches,
                      title: 'Alert deliveries (simulated)',
                    ),
                    if (isStanding) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _demoSnack(
                                context,
                                'Demo only: no call is made.',
                              ),
                              icon: const Icon(Icons.call_outlined),
                              label: const Text('Call 112 (demo)'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _demoSnack(
                                context,
                                'Demo only: guardian response is simulated.',
                              ),
                              icon: const Icon(Icons.directions_walk_rounded),
                              label: const Text('On my way'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    EventLogCard(
                      entries: log,
                      title: 'Alert timeline',
                      limit: 12,
                    ),
                  ],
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

class _NoAlertCard extends StatelessWidget {
  const _NoAlertCard({required this.guardians});

  final List<Guardian> guardians;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppColors.mint,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.visibility_outlined,
                  color: AppColors.tealDark,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('No alert is active', style: textTheme.titleLarge),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'When an alert starts, guardians see the alert status, a live map, '
            'the last heartbeat, an audio clip placeholder, and a plain-language '
            'message. Guardians with location hidden get the message without '
            'the map or link.',
            style: textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 14),
          Text('Your guardian circle', style: textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final guardian in guardians)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    guardian.canSeeLocation
                        ? Icons.location_on_outlined
                        : Icons.location_off_outlined,
                    size: 18,
                    color: guardian.canSeeLocation
                        ? AppColors.tealDark
                        : AppColors.navyFaint,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${guardian.name} · ${guardian.relation}',
                      style: textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    guardian.canSeeLocation
                        ? 'Can see location'
                        : 'Location hidden',
                    style: textTheme.bodySmall?.copyWith(
                      color: guardian.canSeeLocation
                          ? AppColors.tealDark
                          : AppColors.navyMuted,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'Open the SOS demo from Home to see this screen with a live alert.',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _AlertSummaryCard extends StatelessWidget {
  const _AlertSummaryCard({
    required this.kind,
    required this.trigger,
    required this.silent,
    required this.startedAt,
    required this.endedAt,
  });

  final AlertKind kind;
  final AlertTrigger? trigger;
  final bool silent;
  final DateTime? startedAt;
  final DateTime? endedAt;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isBattery = kind == AlertKind.batteryDied;
    final isActive = endedAt == null && !isBattery;
    final accent = isBattery
        ? AppColors.tealDark
        : isActive
        ? AppColors.redDark
        : AppColors.green;
    final cardColor = isBattery
        ? AppColors.surfaceBlue
        : isActive
        ? AppColors.redSoft
        : AppColors.greenSoft;
    final borderColor = isBattery
        ? AppColors.border
        : isActive
        ? AppColors.alertRed.withValues(alpha: 0.4)
        : AppColors.green.withValues(alpha: 0.35);
    final status = isBattery
        ? 'Battery notice (no alarm)'
        : endedAt == null
        ? 'ACTIVE${silent ? ' · silent' : ''}'
        : 'Ended at ${formatClock(endedAt!)}';

    return AppCard(
      color: cardColor,
      borderColor: borderColor,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isBattery
                    ? Icons.battery_alert_rounded
                    : isActive
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline_rounded,
                color: accent,
                size: 26,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  kind.label,
                  style: textTheme.titleLarge?.copyWith(color: accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            status,
            style: textTheme.labelLarge?.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Raised by ${trigger?.label ?? 'trigger'}'
            '${startedAt == null ? '' : ' at ${formatClock(startedAt!)}'}.',
            style: textTheme.bodySmall,
          ),
          if (silent && !isBattery) ...[
            const SizedBox(height: 4),
            Text(
              'Silent alert: no sound or vibration was used on the phone.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.redDark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (isBattery) ...[
            const SizedBox(height: 4),
            Text(
              'Guardians only. No 112 alert, no volunteers, and no fixed '
              'responders.',
              style: textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.guardians,
    required this.location,
    required this.liveGps,
    required this.fixAt,
    required this.simulated,
    required this.route,
    required this.live,
  });

  final List<Guardian> guardians;
  final GeoPoint? location;
  final bool liveGps, simulated;
  final DateTime? fixAt;
  final List<GeoPoint> route;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final visible = guardians
        .where((guardian) => guardian.canSeeLocation)
        .toList();
    final hidden = guardians
        .where((guardian) => !guardian.canSeeLocation)
        .toList();

    if (visible.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Location hidden', style: textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              'The walker turned off location sharing for every guardian. '
              'Guardians still receive the alert message.',
              style: textTheme.bodySmall?.copyWith(height: 1.4),
            ),
          ],
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            liveGps
                ? '${simulated ? "Simulator · " : ""}${fixLabel(fixAt, stale: !live)}'
                : live
                ? 'Live map and location'
                : 'Last known location',
            style: textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(
            'Shared with: ${visible.map((g) => g.name).join(', ')}',
            style: textTheme.bodySmall?.copyWith(
              color: AppColors.tealDark,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (hidden.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Location hidden from: ${hidden.map((g) => g.name).join(', ')}',
              style: textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 10),
          if (location == null)
            Text(
              'No location was attached to this alert.',
              style: textTheme.bodySmall,
            )
          else ...[
            if (route.isNotEmpty) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 190,
                  child: JourneyMap(
                    route: route,
                    position: location,
                    live: liveGps,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Text(
              '${location!.lat.toStringAsFixed(5)}, '
              '${location!.lng.toStringAsFixed(5)}',
              style: textTheme.titleSmall?.copyWith(color: AppColors.tealDark),
            ),
            const SizedBox(height: 4),
            Text(
              'Live location link (simulated) and audio clip (simulated) are '
              'attached for guardians who can see location.',
              style: textTheme.bodySmall?.copyWith(height: 1.35),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlainMessageCard extends StatelessWidget {
  const _PlainMessageCard({required this.kind});

  final AlertKind kind;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Plain message to guardians', style: textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(
            incidentPlainMessage(kind),
            style: textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _HeartbeatCard extends StatelessWidget {
  const _HeartbeatCard({
    required this.snapshot,
    required this.journeyHeartbeats,
  });

  final HeartbeatSnapshot? snapshot;
  final int journeyHeartbeats;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lastReceivedAt = snapshot?.lastReceivedAt;
    final value = snapshot == null
        ? 'No cloud heartbeat seen yet. Heartbeats start with a journey.'
        : lastReceivedAt != null
        ? '${formatClock(lastReceivedAt)} · battery '
              '${snapshot!.batteryPercent}% · missed '
              '${snapshot!.missedCount} of ${snapshot!.missedThreshold}'
        : 'No heartbeat received yet. Missed ${snapshot!.missedCount} of '
              '${snapshot!.missedThreshold}. Battery '
              '${snapshot!.batteryPercent}%.';

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.favorite_outline_rounded,
                size: 20,
                color: AppColors.tealDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Last heartbeat', style: textTheme.titleSmall),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(value, style: textTheme.bodySmall?.copyWith(height: 1.4)),
          const SizedBox(height: 4),
          Text(
            'Heartbeats sent on the phone for this journey: '
            '$journeyHeartbeats.',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _AudioCard extends StatelessWidget {
  const _AudioCard();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColors.mint,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.mic_none_rounded,
              color: AppColors.tealDark,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Audio clip (simulated)', style: textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  'A short audio clip placeholder is attached to the alert. No '
                  'real recording is made in this demo.',
                  style: textTheme.bodySmall?.copyWith(height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
