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
import '../journey/journey_controller.dart';
import 'emergency_controller.dart';
import 'emergency_widgets.dart';
import 'pin_dialog.dart';

/// Full-screen flow for the 5 s cancel window, the dead-man "Are you OK?"
/// prompt, the active alert, the battery notice, and the ended summary.
class EmergencyScreen extends ConsumerWidget {
  const EmergencyScreen({super.key});

  String _returnRoute(WidgetRef ref) {
    return ref.read(journeyControllerProvider).isActive
        ? AppRoutes.journey
        : AppRoutes.home;
  }

  Future<void> _cancelPrompt(BuildContext context, WidgetRef ref) async {
    final pin = await showPinDialog(
      context,
      title: 'Enter PIN to cancel',
      message:
          'Demo PIN 1234 cancels. Demo PIN 1122 looks like a cancel, but sends '
          'a silent alert.',
    );
    if (pin == null || !context.mounted) return;
    final outcome = ref
        .read(emergencyControllerProvider.notifier)
        .cancelWithPin(pin);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (outcome) {
      case PinOutcome.cancelled:
        messenger.showSnackBar(
          const SnackBar(content: Text('SOS cancelled. No alert was sent.')),
        );
        context.go(_returnRoute(ref));
      case PinOutcome.duress:
        // Looks like a normal cancel. The silent alert runs in the background.
        messenger.showSnackBar(const SnackBar(content: Text('SOS cancelled.')));
        context.go(_returnRoute(ref));
      case PinOutcome.wrongPin:
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Incorrect PIN. The SOS countdown continues.'),
          ),
        );
      case PinOutcome.standDown:
      case PinOutcome.ignored:
        break;
    }
  }

  Future<void> _standDown(BuildContext context, WidgetRef ref) async {
    final selected = ref.read(emergencyControllerProvider);
    final pin = await showPinDialog(
      context,
      title: 'Enter PIN to stand down',
      message:
          'This applies to ${selected.live?.label ?? "this alert"} only. Use demo PIN 1234.',
    );
    if (pin == null || !context.mounted) return;
    if (ref.read(emergencyControllerProvider).incidentId !=
        selected.incidentId) {
      return;
    }
    final outcome = await ref
        .read(emergencyControllerProvider.notifier)
        .standDownWithPin(pin);
    if (!context.mounted) return;
    if (outcome == PinOutcome.ignored) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Stand-down not confirmed by the server. Retry.'),
        ),
      );
    }
    if (outcome == PinOutcome.wrongPin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Incorrect PIN. The alert stays active.')),
      );
    }
  }

  Future<void> _confirmSafe(BuildContext context, WidgetRef ref) async {
    final id = ref.read(emergencyControllerProvider).incidentId;
    await ref.read(emergencyControllerProvider.notifier).confirmSafe();
    if (context.mounted &&
        ref.read(emergencyControllerProvider).live != null &&
        ref.read(emergencyControllerProvider).incidentId != id) {
      return;
    }
    if (!context.mounted) return;
    if (ref.read(emergencyControllerProvider).phase != EmergencyPhase.idle) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Safety confirmation not accepted. Check your connection and retry.',
          ),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'You confirmed you are safe. The cloud monitor keeps watching.',
        ),
      ),
    );
    context.go(_returnRoute(ref));
  }

  void _sendHelpNow(WidgetRef ref) {
    ref.read(emergencyControllerProvider.notifier).sendHelpNow();
  }

  void _dismiss(BuildContext context, WidgetRef ref) {
    ref.read(emergencyControllerProvider.notifier).acknowledge();
    context.go(_returnRoute(ref));
  }

  String _titleFor(EmergencyState state) {
    if (state.request != LiveRequest.none && state.live == null) {
      return 'SOS request';
    }
    return switch (state.phase) {
      EmergencyPhase.idle => 'Emergency',
      EmergencyPhase.pendingCancel => 'SOS ready',
      EmergencyPhase.confirming => 'Are you OK?',
      EmergencyPhase.active =>
        state.silent ? 'Silent alert' : 'Emergency active',
      EmergencyPhase.notice => 'Battery notice',
      EmergencyPhase.resolved => 'Alert ended',
    };
  }

  Color _backgroundFor(EmergencyState state) {
    if (state.phase == EmergencyPhase.active && !state.silent) {
      return AppColors.redSoft;
    }
    return AppColors.background;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(emergencyControllerProvider);

    return Scaffold(
      backgroundColor: _backgroundFor(state),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: state.phase == EmergencyPhase.idle
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'Back',
                onPressed: () => context.go(_returnRoute(ref)),
              )
            : null,
        title: Text(_titleFor(state)),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                children: [
                  if (state.live != null &&
                      state.phase != EmergencyPhase.resolved) ...[
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${state.live!.label} · ${state.live!.stage} · ${ref.read(cloudServiceProvider).speed}×',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (!state.isConfirming) Text(state.live!.delivery),
                          if (state.request == LiveRequest.failed)
                            const Text(
                              'Action not confirmed. Check the current incident before retrying.',
                            ),
                          if (state.live?.escalatedAt case final at?)
                            Text(
                              'Tier 1 started at ${at.toLocal().toString().substring(11, 19)}',
                            ),
                          if (ref.watch(backendOfflineProvider))
                            const Text(
                              'Connection interrupted. Last confirmed state shown.',
                            ),
                          for (final other in state.concurrent)
                            Text('Also open · ${other.label} · ${other.stage}'),
                          if (state.concurrent.isNotEmpty)
                            const Text('Each incident needs its own response.'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  ..._content(context, ref, state),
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

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    EmergencyState state,
  ) {
    return switch (state.phase) {
      EmergencyPhase.idle => _idleContent(context, ref),
      EmergencyPhase.pendingCancel => _pendingContent(context, ref, state),
      EmergencyPhase.confirming => _confirmContent(context, ref, state),
      EmergencyPhase.active => _activeContent(context, ref, state),
      EmergencyPhase.notice => _noticeContent(context, ref, state),
      EmergencyPhase.resolved => _resolvedContent(context, ref, state),
    };
  }

  List<Widget> _idleContent(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return [
      AppCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: AppColors.mint,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.health_and_safety_outlined,
                color: AppColors.tealDark,
                size: 30,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'No active alert',
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'This screen opens by itself when a trigger fires: band double '
              'press, band long press, hold-to-SOS, shake, duress PIN, or a '
              'silent phone.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: AppColors.navyMuted),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => context.go(_returnRoute(ref)),
                child: const Text('Back'),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _pendingContent(
    BuildContext context,
    WidgetRef ref,
    EmergencyState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final trigger = state.trigger?.label ?? 'Trigger';
    final kindLabel = state.kind?.label ?? 'SOS alert';
    return [
      AppCard(
        color: AppColors.redSoft,
        borderColor: AppColors.alertRed.withValues(alpha: 0.4),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SOS will be sent in',
              style: textTheme.titleSmall?.copyWith(color: AppColors.redDark),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${state.secondsLeft}',
                  style: textTheme.displayLarge?.copyWith(
                    color: AppColors.redDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'seconds',
                    style: textTheme.titleMedium?.copyWith(
                      color: AppColors.redDark,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('$kindLabel · $trigger', style: textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(
              'No alert has been sent yet. Send it now, or cancel with your '
              'PIN.',
              style: textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () =>
                    ref.read(emergencyControllerProvider.notifier).sendNow(),
                icon: const Icon(Icons.sos_rounded),
                label: const Text('Send SOS now'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _cancelPrompt(context, ref),
                icon: const Icon(Icons.lock_outline_rounded),
                label: const Text('Cancel — I am safe'),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Demo PINs: 1234 cancels. 1122 looks like a cancel and sends a '
              'silent alert with no sound.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.navyMuted,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _confirmContent(
    BuildContext context,
    WidgetRef ref,
    EmergencyState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final phoneOff = ref.watch(
      journeyControllerProvider.select((journey) => journey.phoneSilent),
    );
    return [
      AppCard(
        color: AppColors.orangeSoft,
        borderColor: AppColors.orange.withValues(alpha: 0.4),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.notifications_active_outlined,
                  color: AppColors.orange,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Are you OK?', style: textTheme.headlineSmall),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${state.secondsLeft}',
                  style: textTheme.displayLarge?.copyWith(
                    color: AppColors.orangeText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      state.live != null && state.secondsLeft == 0
                          ? 'Waiting for server update'
                          : 'seconds to answer',
                      style: textTheme.titleSmall?.copyWith(
                        color: AppColors.orangeText,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'The monitor missed ${state.live?.label.toLowerCase() ?? "phone"} heartbeats. If you do not answer, escalation starts.',
              style: textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: phoneOff ? null : () => _confirmSafe(context, ref),
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text("Yes, I'm OK"),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _sendHelpNow(ref),
                icon: const Icon(Icons.sos_rounded),
                label: const Text('Send help now'),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              phoneOff
                  ? 'The demo phone is off and cannot answer. The cloud monitor will escalate when the countdown ends.'
                  : 'Confirming tells the monitor you are safe. SMS and 112 are simulated.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.navyMuted,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _activeContent(
    BuildContext context,
    WidgetRef ref,
    EmergencyState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final kind = state.kind ?? AlertKind.sos;
    if (state.live == null && state.request != LiveRequest.none) {
      final failed = state.request == LiveRequest.failed;
      return [
        AppCard(
          color: AppColors.orangeSoft,
          child: Text(
            failed
                ? 'SOS not confirmed. Check your connection and retry. No delivery is confirmed.'
                : 'Sending SOS to server… Waiting for confirmation.',
          ),
        ),
        if (failed) ...[
          FilledButton(
            onPressed: ref.read(emergencyControllerProvider.notifier).retrySos,
            child: const Text('Retry SOS'),
          ),
          TextButton(
            onPressed: () => _standDown(context, ref),
            child: const Text(
              'Dismiss locally with PIN · server state unknown',
            ),
          ),
        ],
      ];
    }
    final trigger = state.trigger?.label ?? 'Trigger';
    final bannerColor = state.silent ? AppColors.navy : AppColors.alertRed;
    final location = state.location;

    return [
      AppCard(
        color: bannerColor,
        borderColor: bannerColor,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  state.silent
                      ? Icons.shield_outlined
                      : Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    state.silent ? 'SILENT ALERT ACTIVE' : 'ALERT ACTIVE',
                    style: textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              kind.label,
              style: textTheme.headlineSmall?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(
              'Trigger: $trigger'
              '${state.startedAt == null ? '' : ' · started ${formatClock(state.startedAt!)}'}',
              style: textTheme.bodySmall?.copyWith(color: AppColors.white70),
            ),
            const SizedBox(height: 8),
            Text(
              ref.watch(appModeProvider) != AppMode.live ||
                      !ref.watch(journeyControllerProvider).isActive
                  ? 'Simulation only. Telegram requires an active Live journey.'
                  : ref.watch(backendOfflineProvider)
                  ? 'Server unreachable. Alert delivery is unconfirmed. SMS and 112 are simulated.'
                  : 'Only subscribed Telegram guardians can receive server alerts. SMS, 112 and nearby response are simulated.',
              style: textTheme.bodySmall?.copyWith(
                color: Colors.white,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      TierTimeline(
        activated: state.tiersActivated,
        kind: kind,
        server: state.live != null,
      ),
      const SizedBox(height: 12),
      if (location != null)
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                state.live == null
                    ? 'Shared location'
                    : fixLabel(state.live!.fixAt),
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Text(
                '${location.lat.toStringAsFixed(5)}, '
                '${location.lng.toStringAsFixed(5)}',
                style: textTheme.titleSmall?.copyWith(
                  color: AppColors.tealDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                state.live == null
                    ? 'Simulated location link and audio clip.'
                    : state.live!.simulated
                    ? 'Simulator-generated band coordinates.'
                    : 'Visible only to guardians with location access.',
                style: textTheme.bodySmall?.copyWith(height: 1.35),
              ),
            ],
          ),
        ),
      if (location != null) const SizedBox(height: 12),
      if (state.live == null) DispatchList(dispatches: state.dispatches),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: () => context.go(AppRoutes.guardianView),
        icon: const Icon(Icons.visibility_outlined),
        label: const Text('Guardian preview (simulated)'),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: () => _standDown(context, ref),
        icon: const Icon(Icons.lock_open_rounded),
        label: const Text("I'm safe — stand down (PIN)"),
      ),
      const SizedBox(height: 12),
      EventLogCard(entries: state.log, limit: 12),
    ];
  }

  List<Widget> _noticeContent(
    BuildContext context,
    WidgetRef ref,
    EmergencyState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return [
      AppCard(
        color: AppColors.surfaceBlue,
        borderColor: AppColors.border,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.battery_alert_rounded,
                  color: AppColors.orange,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Battery died notice',
                    style: textTheme.headlineSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Low battery was flagged before the ${state.live?.label.toLowerCase() ?? "phone"} went silent. No alarm was raised.',
              style: textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 6),
            Text(
              state.live?.delivery ?? 'Demo only: nothing was really sent.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.orangeText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (state.live == null)
        DispatchList(
          dispatches: state.dispatches,
          title: 'Battery notice deliveries (simulated)',
        ),
      const SizedBox(height: 12),
      EventLogCard(entries: state.log),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => _dismiss(context, ref),
        child: const Text('OK'),
      ),
    ];
  }

  List<Widget> _resolvedContent(
    BuildContext context,
    WidgetRef ref,
    EmergencyState state,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final kind = state.kind ?? AlertKind.sos;
    return [
      AppCard(
        color: AppColors.greenSoft,
        borderColor: AppColors.green.withValues(alpha: 0.35),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  color: AppColors.green,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Alert ended', style: textTheme.headlineSmall),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              state.summary.isEmpty
                  ? '${kind.label} was stood down with PIN and escalation '
                        'stopped.'
                  : state.summary,
              style: textTheme.bodyMedium?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 8),
            Text(
              '${kind.label} · ${state.trigger?.label ?? 'Trigger'}'
              '${state.endedAt == null ? '' : ' · ended ${formatClock(state.endedAt!)}'}',
              style: textTheme.bodySmall?.copyWith(color: AppColors.navyMuted),
            ),
            const SizedBox(height: 6),
            Text(
              state.live == null ? 'The delivery list is simulated.' : 'Server escalation stopped. SMS, 112 and volunteer dispatch are simulated.',
              style: textTheme.bodySmall?.copyWith(color: AppColors.navyMuted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      TierTimeline(
        activated: state.tiersActivated,
        kind: kind,
        server: state.live != null,
      ),
      const SizedBox(height: 12),
      if (state.live == null) DispatchList(dispatches: state.dispatches),
      const SizedBox(height: 12),
      EventLogCard(entries: state.log, limit: 12),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => _dismiss(context, ref),
        child: const Text('Done'),
      ),
    ];
  }
}
