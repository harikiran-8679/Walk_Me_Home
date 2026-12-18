import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import 'emergency_controller.dart';
import 'pin_dialog.dart';

/// Low-key demo card shown while a duress-PIN alert runs in the background.
///
/// A silent alert must not open the red emergency screen. This card lets the
/// demo team check the guardian view and stand the alert down with the normal
/// PIN.
class SilentAlertCard extends ConsumerWidget {
  const SilentAlertCard({super.key});

  Future<void> _standDown(BuildContext context, WidgetRef ref) async {
    final selected = ref.read(emergencyControllerProvider);
    final id = selected.incidentId;
    final pin = await showPinDialog(
      context,
      title: 'Enter PIN to stand down',
      message:
          'A silent alert is running in the background. Enter PIN 1234 to '
          'stop it.',
    );
    if (pin == null || !context.mounted) return;
    if (ref.read(emergencyControllerProvider).incidentId != id) return;
    final outcome = await ref
        .read(emergencyControllerProvider.notifier)
        .standDownWithPin(pin);
    if (!context.mounted) return;
    final message = switch (outcome) {
      PinOutcome.standDown =>
        selected.request == LiveRequest.failed && selected.live == null
            ? 'Dismissed locally. Server status unknown.'
            : 'Silent alert stopped with PIN.',
      PinOutcome.wrongPin => 'Incorrect PIN. The silent alert stays active.',
      _ => 'Stand-down not confirmed. Retry.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emergency = ref.watch(emergencyControllerProvider);
    if (!emergency.isSilentActive) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        color: AppColors.surfaceBlue,
        borderColor: AppColors.border,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: AppColors.tealDark,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    emergency.live != null
                        ? 'Silent alert active'
                        : emergency.request == LiveRequest.none
                        ? 'Silent alert active (demo)'
                        : 'Silent request',
                    style: textTheme.titleSmall?.copyWith(
                      color: AppColors.tealDark,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              emergency.live?.delivery ??
                  switch (emergency.request) {
                    LiveRequest.failed =>
                      'Request unconfirmed. Check connectivity.',
                    LiveRequest.sending => 'Waiting for the server.',
                    LiveRequest.none =>
                      'Simulated silent SOS. No sound or vibration.',
                  },
              style: textTheme.bodySmall?.copyWith(height: 1.35),
            ),
            if (emergency.live == null &&
                emergency.request == LiveRequest.failed)
              TextButton(
                onPressed: ref
                    .read(emergencyControllerProvider.notifier)
                    .retrySos,
                child: const Text('Retry'),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => context.go(AppRoutes.guardianView),
                    child: const Text('Guardian view'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _standDown(context, ref),
                    child: const Text('Stand down'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
