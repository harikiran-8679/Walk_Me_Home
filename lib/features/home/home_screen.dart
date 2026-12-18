import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/config/app_config.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_format.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import '../../domain/models/guardian.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/services/location_service.dart';
import '../emergency/emergency_controller.dart';
import '../demo_panel/scenario_runner.dart';
import '../../domain/models/journey.dart';
import '../../domain/models/wearable_status.dart';
import '../demo_panel/demo_control_panel.dart';
import '../emergency/silent_alert_card.dart';
import '../emergency/sos_hold_button.dart';
import '../guardians/guardian_controller.dart';
import '../journey/journey_controller.dart';

/// Home: band state, active journey, guardian circle, and a short explainer.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final journeyState = ref.watch(journeyControllerProvider);
    final guardians = ref.watch(guardianListProvider);
    final config = ref.watch(safetyConfigProvider);
    final bandAsync = ref.watch(bandStatusProvider);
    final bandStatus = bandAsync is AsyncData<WearableStatus>
        ? bandAsync.value
        : ref.watch(wearableServiceProvider).currentStatus;

    final demo = ref.watch(appModeProvider) == AppMode.demo;
    return Scaffold(
      drawerEnableOpenDragGesture: false,
      drawer: !demo
          ? null
          : const Drawer(
              width: 380,
              child: ScaffoldMessenger(child: DemoControlPanel()),
            ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                children: [
                  const _DemoHeader(),
                  const SizedBox(height: 10),
                  const _ModeSwitch(),
                  const SizedBox(height: 18),
                  Text(
                    'Stay safe on every walk.',
                    style: textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    demo ? 'Tap the logo five times for demo controls.' : 'Live GPS only. The band, monitoring and alerts are simulated.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.navyMuted,
                    ),
                  ),
                  const SizedBox(height: 18),
                  _BandCard(status: bandStatus, config: config),
                  const SizedBox(height: 12),
                  const SosHoldButton(),
                  const SizedBox(height: 12),
                  const SilentAlertCard(),
                  const SizedBox(height: 12),
                  _JourneyCard(state: journeyState),
                  const SizedBox(height: 12),
                  _GuardiansCard(guardians: guardians),
                  const SizedBox(height: 12),
                  _HowItWorksCard(config: config),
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

class _BandCard extends StatelessWidget {
  const _BandCard({required this.status, required this.config});

  final WearableStatus status;
  final SafetyConfig config;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final connected = status.isConnected;
    final battery = status.batteryPercent;
    final low = battery != null && battery <= config.batteryLowPercent;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: connected ? AppColors.greenSoft : AppColors.redSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  connected
                      ? Icons.bluetooth_connected_rounded
                      : Icons.bluetooth_disabled_rounded,
                  color: connected ? AppColors.green : AppColors.alertRed,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Safety band', style: textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(AppConfig.bandModeLabel, style: textTheme.bodySmall),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: connected ? AppColors.greenSoft : AppColors.redSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  connected ? 'Connected' : 'Not connected',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: connected ? AppColors.green : AppColors.redDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                low ? Icons.battery_alert_rounded : Icons.battery_full_rounded,
                size: 20,
                color: low ? AppColors.orange : AppColors.navyMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (battery ?? 0) / 100,
                    minHeight: 8,
                    color: low ? AppColors.orange : AppColors.teal,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                battery == null ? '--' : '$battery%',
                style: textTheme.titleSmall,
              ),
            ],
          ),
          if (low) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Band battery is low. Charge the band soon.',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.orangeText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _JourneyCard extends ConsumerWidget {
  const _JourneyCard({required this.state});

  final JourneyState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final journey = state.journey;

    if (state.isActive && journey != null) {
      final arriveBy = formatClock(
        DateTime.now().add(state.remaining ?? Duration.zero),
      );
      return AppCard(
        color: AppColors.mint,
        borderColor: AppColors.mintStrong,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.directions_walk_rounded,
                  size: 18,
                  color: AppColors.tealDark,
                ),
                const SizedBox(width: 6),
                Text(
                  'JOURNEY IN PROGRESS',
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.tealDark,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(journey.destination, style: textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              state.locationError != null
                  ? 'GPS unavailable · last position shown'
                  : '${formatRemaining(state.remaining)} left · arrive by $arriveBy',
              style: textTheme.bodyMedium?.copyWith(color: AppColors.navyMuted),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.cloud_done_outlined,
                  size: 16,
                  color: AppColors.tealDark,
                ),
                const SizedBox(width: 6),
                Text(
                  state.monitoring
                      ? 'Cloud monitor running'
                      : 'Cloud monitor starting',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.tealDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => context.go(AppRoutes.journey),
                icon: const Icon(Icons.navigation_rounded),
                label: const Text('Open journey'),
              ),
            ),
          ],
        ),
      );
    }

    final lastJourney = journey;
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Going somewhere?', style: textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Pick a destination and track your walking distance and ETA.',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.navyMuted),
          ),
          if (lastJourney != null) ...[
            const SizedBox(height: 10),
            Text(
              lastJourney.status == JourneyStatus.completed
                  ? 'Last journey: arrived safely at ${lastJourney.destination}.'
                  : 'Last journey: ended early at ${lastJourney.destination}.',
              style: textTheme.bodySmall?.copyWith(color: AppColors.tealDark),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.go(AppRoutes.journeyStart),
              icon: const Icon(Icons.directions_walk_rounded),
              label: const Text('Start a journey'),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuardiansCard extends StatelessWidget {
  const _GuardiansCard({required this.guardians});

  final List<Guardian> guardians;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.group_outlined,
                size: 22,
                color: AppColors.tealDark,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text('Guardians', style: textTheme.titleMedium)),
              TextButton(
                onPressed: () => context.go(AppRoutes.guardians),
                child: const Text('Manage'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text(
              '${guardians.length} of ${AppConstants.maxGuardians} guardians '
              'ready. Each one can choose to see your live location.',
              style: textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Wrap(
              spacing: 18,
              runSpacing: 10,
              children: [
                for (final guardian in guardians)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: AppColors.mint,
                        child: Text(
                          guardian.name.isEmpty
                              ? '?'
                              : guardian.name.characters.first.toUpperCase(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.tealDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(guardian.name, style: textTheme.bodySmall),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => context.go(AppRoutes.guardianView),
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('Open guardian view (demo)'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HowItWorksCard extends StatelessWidget {
  const _HowItWorksCard({required this.config});

  final SafetyConfig config;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      color: AppColors.surfaceBlue,
      borderColor: AppColors.surfaceBlue,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How the safety net works', style: textTheme.titleSmall),
          const SizedBox(height: 10),
          _Bullet(
            icon: Icons.favorite_outline_rounded,
            text:
                'Band heartbeat every ${config.heartbeatInterval.inSeconds} s, '
                'sent to the cloud monitor.',
          ),
          _Bullet(
            icon: Icons.cloud_outlined,
            text:
                '${config.missedHeartbeatThreshold} missed heartbeats start '
                'the cloud no-response check.',
          ),
          const _Bullet(
            icon: Icons.groups_outlined,
            text:
                'Help grows in stages: guardians and 112 first, then nearby '
                'volunteers, then a wider circle.',
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.tealDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.navy, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _DemoHeader extends StatefulWidget {
  const _DemoHeader();

  @override
  State<_DemoHeader> createState() => _DemoHeaderState();
}

class _DemoHeaderState extends State<_DemoHeader> {
  int _taps = 0;
  Timer? _reset;

  void _tap() {
    if (_taps == 0) {
      _reset = Timer(const Duration(seconds: 3), () => _taps = 0);
    }
    if (++_taps == 5) {
      _reset?.cancel();
      _taps = 0;
      if (Scaffold.of(context).hasDrawer) Scaffold.of(context).openDrawer();
    }
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColors.mint,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.health_and_safety_rounded,
              color: AppColors.teal,
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppConstants.appName, style: textTheme.titleLarge),
                Text(
                  '${AppConstants.teamName} · safety net demo',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSwitch extends ConsumerStatefulWidget {
  const _ModeSwitch();
  @override
  ConsumerState<_ModeSwitch> createState() => _ModeSwitchState();
}

class _ModeSwitchState extends ConsumerState<_ModeSwitch> {
  bool _busy = false;
  Future<void> _select(AppMode mode) async {
    if (mode == ref.read(appModeProvider)) return;
    GeoPoint? origin;
    if (mode == AppMode.demo) {
      setState(() => _busy = true);
      try {
        origin = await ref.read(liveLocationProvider).refreshCurrentPosition();
      } on LocationFailure {
        // The demo still works offline with a sample origin.
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }
    if (ref.read(journeyControllerProvider).isActive ||
        ref.read(emergencyControllerProvider).phase != EmergencyPhase.idle) {
      return;
    }
    ref.read(appModeProvider.notifier).select(mode, origin: origin);
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(appModeProvider);
    final locked =
        ref.watch(journeyControllerProvider.select((s) => s.isActive)) ||
        ref.watch(
          emergencyControllerProvider.select(
            (s) => s.phase != EmergencyPhase.idle,
          ),
        ) ||
        ref.watch(scenarioRunnerProvider.select((s) => s.running));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<AppMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: AppMode.live, label: Text('Live')),
            ButtonSegment(value: AppMode.demo, label: Text('Demo (simulated)')),
          ],
          selected: {mode},
          onSelectionChanged: locked || _busy
              ? null
              : (value) => _select(value.single),
        ),
        if (_busy)
          const Text('Finding a nearby start for the simulated route…'),
        if (mode == AppMode.demo &&
            ref.read(appModeProvider.notifier).origin == null)
          const Text('Location unavailable. Using a sample route.'),
      ],
    );
  }
}
