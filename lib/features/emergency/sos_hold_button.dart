import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import 'emergency_controller.dart';

/// In-app SOS. The walker must hold the button for 2 seconds.
///
/// A short press does nothing. Release early to cancel the hold. When the hold
/// completes, the normal cancel window and PIN prompt take over.
class SosHoldButton extends ConsumerStatefulWidget {
  const SosHoldButton({super.key});

  @override
  ConsumerState<SosHoldButton> createState() => _SosHoldButtonState();
}

class _SosHoldButtonState extends ConsumerState<SosHoldButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _holdController = AnimationController(
    vsync: this,
    duration: AppConstants.inAppSosHold,
  );
  bool _holding = false;

  @override
  void dispose() {
    _holdController.dispose();
    super.dispose();
  }

  Future<void> _startHold() async {
    if (_holding) return;
    setState(() => _holding = true);
    try {
      await _holdController.forward(from: 0).orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    ref.read(emergencyControllerProvider.notifier).triggerInAppSos();
    _holdController.reset();
    setState(() => _holding = false);
  }

  void _cancelHold() {
    if (!_holding) return;
    _holdController.stop();
    _holdController.reset();
    setState(() => _holding = false);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final config = ref.watch(safetyConfigProvider);
    final holdSeconds = AppConstants.inAppSosHold.inSeconds;
    final cancelSeconds = config.cancelWindow.inSeconds;

    return AppCard(
      color: AppColors.redSoft,
      borderColor: AppColors.alertRed.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          GestureDetector(
            onTapDown: (_) => _startHold(),
            onTapUp: (_) => _cancelHold(),
            onTapCancel: _cancelHold,
            behavior: HitTestBehavior.opaque,
            child: Semantics(
              button: true,
              label: 'Hold to send SOS',
              child: AnimatedBuilder(
                animation: _holdController,
                builder: (context, _) {
                  return SizedBox(
                    width: 92,
                    height: 92,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 92,
                          height: 92,
                          child: CircularProgressIndicator(
                            value: _holdController.value,
                            strokeWidth: 5,
                            backgroundColor: AppColors.alertRed.withValues(
                              alpha: 0.15,
                            ),
                            color: AppColors.alertRed,
                          ),
                        ),
                        Container(
                          width: 74,
                          height: 74,
                          decoration: const BoxDecoration(
                            color: AppColors.alertRed,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadow,
                                blurRadius: 10,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.sos_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hold to send SOS',
                  style: textTheme.titleMedium?.copyWith(
                    color: AppColors.redDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _holding
                      ? 'Keep holding for $holdSeconds seconds...'
                      : 'Press and hold for $holdSeconds seconds. You then get '
                            '$cancelSeconds seconds to cancel with your PIN.',
                  style: textTheme.bodySmall?.copyWith(height: 1.35),
                ),
                const SizedBox(height: 4),
                Text(
                  'Demo only: no real alert is sent.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.redDark,
                    fontWeight: FontWeight.w600,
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
