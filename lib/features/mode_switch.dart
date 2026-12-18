import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers/app_providers.dart';
import '../domain/models/geo_point.dart';
import '../domain/services/location_service.dart';
import 'demo_panel/scenario_runner.dart';
import 'emergency/emergency_controller.dart';
import 'journey/journey_controller.dart';

class ModeSwitch extends ConsumerStatefulWidget {
  const ModeSwitch({super.key});
  @override
  ConsumerState<ModeSwitch> createState() => _ModeSwitchState();
}

class _ModeSwitchState extends ConsumerState<ModeSwitch> {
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
