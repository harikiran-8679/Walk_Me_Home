import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/demo_badge.dart';
import '../../domain/models/wearable_status.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';
import 'demo_controller.dart';

/// Hidden demo drawer, opened by tapping the Home logo five times.
class DemoControlPanel extends ConsumerWidget {
  const DemoControlPanel({super.key});

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final speed = ref.watch(demoSpeedProvider);
    final config = ref.watch(safetyConfigProvider);
    final journey = ref.watch(journeyControllerProvider);
    final internetAvailable = ref.watch(internetAvailableProvider);
    final bandAsync = ref.watch(bandStatusProvider);
    final bandStatus = bandAsync is AsyncData<WearableStatus>
        ? bandAsync.value
        : ref.read(wearableServiceProvider).currentStatus;
    final actions = ref.read(demoActionsProvider);
    ref.watch(emergencyControllerProvider.select((state) => state.dispatches));
    final queued = actions.queuedAlerts;

    return Scaffold(
      bottomNavigationBar: const SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [DemoBadge()],
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.science_outlined,
                    color: AppColors.tealDark,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Demo Control Panel',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Close demo panel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                children: [
                  Text(
                    'Demo only. No real alerts, SMS, calls, or hardware commands '
                    'are sent.',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.orangeText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('Timed safety steps', style: textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    journey.isActive
                        ? 'The current journey keeps its heartbeat and check-in intervals. New journeys use the selected speed.'
                        : 'Demo 5x speeds up the safety timers. The cancel window stays at 5 seconds.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<DemoSpeed>(
                    segments: const [
                      ButtonSegment(
                        value: DemoSpeed.real,
                        label: Text('Real 1x'),
                      ),
                      ButtonSegment(
                        value: DemoSpeed.fast5x,
                        label: Text('Demo 5x'),
                      ),
                    ],
                    selected: {speed},
                    onSelectionChanged: (selection) => ref
                        .read(demoSpeedProvider.notifier)
                        .setSpeed(selection.first),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Heartbeat ${config.heartbeatInterval.inSeconds} s · '
                    'Confirm ${config.confirmWindow.inSeconds} s · '
                    'Cancel ${config.cancelWindow.inSeconds} s · '
                    'Tier 2 ${config.tier2Delay.inSeconds} s · '
                    'Tier 3 ${config.tier3Delay.inSeconds} s',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 18),
                  Text('Band simulation', style: textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    actions.isDemoBand
                        ? 'Status: ${bandStatus.connectionLabel} · battery '
                              '${bandStatus.batteryPercent ?? '--'}%'
                        : 'Band simulation needs the demo band '
                              '(USE_MOCK_WEARABLE=true).',
                    style: textTheme.bodySmall,
                  ),
                  if (actions.isDemoBand) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _DemoButton(
                          label: 'Double press',
                          onPressed: () {
                            if (!actions.doublePressBand()) {
                              _snack(
                                context,
                                'Demo band is disconnected. Reconnect first.',
                              );
                              return;
                            }
                            _snack(context, 'Band double press sent.');
                          },
                        ),
                        _DemoButton(
                          label: 'Long press',
                          onPressed: () {
                            if (!actions.longPressBand()) {
                              _snack(
                                context,
                                'Demo band is disconnected. Reconnect first.',
                              );
                              return;
                            }
                            _snack(context, 'Band long press sent.');
                          },
                        ),
                        _DemoButton(
                          label: 'Battery low (5%)',
                          onPressed: () {
                            actions.setBandBatteryLow(5);
                            _snack(context, 'Band battery set to 5%.');
                          },
                        ),
                        _DemoButton(
                          label: 'Battery 82%',
                          onPressed: () {
                            actions.setBandBattery(82);
                            _snack(context, 'Band battery set to 82%.');
                          },
                        ),
                        _DemoButton(
                          label: 'Disconnect band',
                          onPressed: () {
                            actions.disconnectBand();
                            _snack(context, 'Demo band disconnected.');
                          },
                        ),
                        _DemoButton(
                          label: 'Reconnect band',
                          onPressed: () async {
                            await actions.reconnectBand();
                            if (!context.mounted) return;
                            _snack(context, 'Demo band reconnected.');
                          },
                        ),
                        _DemoButton(
                          label: 'Band heartbeat',
                          onPressed: () {
                            if (!bandStatus.isConnected) {
                              _snack(context, 'Reconnect the demo band first.');
                              return;
                            }
                            actions.bandHeartbeat();
                            _snack(context, 'Band heartbeat event sent.');
                          },
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 18),
                  Text('Shake simulation', style: textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Sends three peaks above 2.7 g inside 900 ms to the motion '
                    'service.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        actions.simulateShake();
                        _snack(context, 'Shake gesture simulated.');
                      },
                      icon: const Icon(Icons.phone_android_rounded, size: 18),
                      label: const Text('Simulate shake (2.7 g × 3)'),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Phone simulation', style: textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    journey.isActive
                        ? journey.phoneSilent
                              ? 'Phone: OFF (demo). Heartbeats are stopped. The '
                                    'cloud monitor is still running.'
                              : 'Phone: ON. Heartbeats are sent to the cloud '
                                    'monitor.'
                        : 'No active journey. Start a journey first; phone off '
                              'stops heartbeats while the cloud monitor keeps '
                              'running.',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: journey.isActive && !journey.phoneSilent
                              ? () async {
                                  final ok = await actions.setPhoneOff(true);
                                  if (!context.mounted) return;
                                  _snack(
                                    context,
                                    ok
                                        ? 'Phone off. Heartbeats stopped. The cloud monitor keeps running.'
                                        : 'Phone off needs an active journey.',
                                  );
                                }
                              : null,
                          icon: const Icon(Icons.power_settings_new_rounded),
                          label: const Text('Phone off'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: journey.isActive && journey.phoneSilent
                              ? () async {
                                  final ok = await actions.setPhoneOff(false);
                                  if (!context.mounted) return;
                                  _snack(
                                    context,
                                    ok
                                        ? 'Phone on. Heartbeats resumed.'
                                        : 'Phone on needs an active journey.',
                                  );
                                }
                              : null,
                          icon: const Icon(Icons.restart_alt_rounded),
                          label: const Text('Phone on'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text('Internet simulation', style: textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Internet off makes simulated alerts use SMS fallback and '
                    'queue app alerts for retry.',
                    style: textTheme.bodySmall,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Internet off (simulated)'),
                    value: !internetAvailable,
                    onChanged: (off) async {
                      final retried = await actions.setInternetAvailable(!off);
                      if (!context.mounted) return;
                      if (off) {
                        _snack(
                          context,
                          'Internet off. Alerts use simulated SMS fallback and queue retries.',
                        );
                      } else if (retried > 0) {
                        _snack(
                          context,
                          'Internet restored. $retried queued alerts delivered (simulated).',
                        );
                      } else {
                        _snack(context, 'Internet restored.');
                      }
                    },
                  ),
                  if (queued > 0)
                    Text(
                      'Queued app alerts waiting: $queued',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.orangeText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const SizedBox(height: 18),
                  Text('Demo tools', style: textTheme.titleSmall),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        context.go(AppRoutes.demoScenarios);
                      },
                      icon: const Icon(Icons.playlist_play_rounded),
                      label: const Text('Open Scenario Runner'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        context.go(AppRoutes.demoMetrics);
                      },
                      icon: const Icon(Icons.bar_chart_rounded),
                      label: const Text('Open Metrics'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        context.go(AppRoutes.guardianView);
                      },
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Open Guardian view'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DemoButton extends StatelessWidget {
  const _DemoButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
  }
}
