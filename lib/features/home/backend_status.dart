import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';

class BackendStatus extends ConsumerStatefulWidget {
  const BackendStatus({super.key});

  @override
  ConsumerState<BackendStatus> createState() => _BackendStatusState();
}

class _BackendStatusState extends ConsumerState<BackendStatus> {
  Timer? _timer;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(appModeProvider) == AppMode.live) {
      _probe();
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _probe());
    }
  }

  Future<void> _probe() async {
    final cloud = ref.read(cloudServiceProvider);
    final ok = await cloud.healthy();
    if (!mounted || cloud != ref.read(cloudServiceProvider)) return;
    final journey = ref.read(journeyControllerProvider);
    if (!journey.isActive) {
      ref.read(backendOfflineProvider.notifier).setOffline(!ok);
      if (!ok &&
          ModalRoute.of(context)?.isCurrent == true &&
          ref.read(emergencyControllerProvider).phase == EmergencyPhase.idle) {
        ref.read(appModeProvider.notifier).select(AppMode.demo);
      }
    }
    if (mounted) setState(() => _checked = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final demo = ref.watch(appModeProvider) == AppMode.demo;
    if (ref.watch(backendOfflineProvider)) {
      return Container(
        color: AppColors.orangeSoft,
        padding: const EdgeInsets.all(10),
        child: Text(
          demo
              ? 'Backend unreachable. Switched to Demo (simulated). Select Live to retry.'
              : 'Backend unreachable. Monitoring is unconfirmed. Retrying…',
        ),
      );
    }
    if (demo) return const SizedBox.shrink();
    return Text(_checked ? 'Backend online' : 'Checking backend…');
  }
}
