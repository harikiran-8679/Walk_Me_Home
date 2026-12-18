import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/time_format.dart';
import '../../core/widgets/app_card.dart';
import '../../domain/models/alert.dart';
import '../../domain/models/event_log.dart';
import '../../domain/models/incident.dart';

/// Shows the three response tiers and which ones are active.
class TierTimeline extends StatelessWidget {
  const TierTimeline({
    super.key,
    required this.activated,
    required this.kind,
    this.server = false,
  });

  final bool server;
  final List<EscalationTier> activated;
  final AlertKind kind;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    if (kind == AlertKind.batteryDied) {
      return AppCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Battery-died path', style: textTheme.titleSmall),
            const SizedBox(height: 8),
            Text(
              'Guardians only. 112, verified volunteers, and fixed responders '
              'were not alerted. No alarm was raised.',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.navyMuted,
                height: 1.4,
              ),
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
            server ? 'Server escalation' : 'Response timeline',
            style: textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          for (final tier in EscalationTier.values)
            _TierRow(
              server: server,
              tier: tier,
              isActive: activated.contains(tier),
            ),
        ],
      ),
    );
  }
}

class _TierRow extends StatelessWidget {
  final bool server;
  const _TierRow({
    required this.server,
    required this.tier,
    required this.isActive,
  });

  final EscalationTier tier;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final index = EscalationTier.values.indexOf(tier) + 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isActive
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 20,
            color: isActive ? AppColors.teal : AppColors.navyFaint,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tier $index · ${tier.title}',
                  style: textTheme.titleSmall?.copyWith(
                    color: isActive ? AppColors.navy : AppColors.navyFaint,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  server
                      ? switch (tier) {
                          EscalationTier.tier1 => 'Telegram for subscribed guardians. SMS and 112 simulated.',
                          EscalationTier.tier2 =>
                            '300 m volunteer dispatch simulated.',
                          EscalationTier.tier3 =>
                            '500 m volunteer and fixed response simulated.',
                        }
                      : tier.detail,
                  style: textTheme.bodySmall?.copyWith(height: 1.35),
                ),
                if (isActive) ...[
                  const SizedBox(height: 2),
                  Text(
                    server ? 'Recorded by server' : 'Active',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.tealDark,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lists every simulated delivery with channel, status, and note.
class DispatchList extends StatelessWidget {
  const DispatchList({
    super.key,
    required this.dispatches,
    this.title = 'Simulated deliveries',
  });

  final List<AlertDispatch> dispatches;
  final String title;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.titleSmall),
          const SizedBox(height: 10),
          if (dispatches.isEmpty)
            Text('No simulated deliveries yet.', style: textTheme.bodySmall)
          else
            for (final dispatch in dispatches)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            dispatch.recipient.name,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          formatClock(dispatch.at),
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${dispatch.recipient.kind.label} · '
                      '${dispatch.channel.label} · '
                      '${dispatch.status.label}',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.tealDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dispatch.note,
                      style: textTheme.bodySmall?.copyWith(height: 1.35),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// Compact event log used by the emergency screen and guardian view.
class EventLogCard extends StatelessWidget {
  const EventLogCard({
    super.key,
    required this.entries,
    this.title = 'Event log',
    this.limit = 10,
  });

  final List<EventLogEntry> entries;
  final String title;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final recent = entries.reversed.take(limit).toList();
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.titleSmall),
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

/// Plain-language summary of an incident for the guardian view and records.
String incidentPlainMessage(AlertKind kind) {
  return switch (kind) {
    AlertKind.sos =>
      'A Walk Me Home user raised an SOS. Please open the live location link, '
          'try to reach the person, and call 112 if you cannot reach them.',
    AlertKind.silentSos =>
      'A silent SOS was raised. The user may not be able to speak or make '
          'noise. Please check the location at once and call 112 if needed.',
    AlertKind.deadManSwitch =>
      'The phone went silent and the user did not answer the check prompt. '
          'Please check the location and try to reach the person.',
    AlertKind.batteryDied =>
      'The phone battery was low and then the phone went silent. This is a '
          'battery notice, not an alarm. Check that the person is safe.',
  };
}

/// Human label for where an incident stands.
String incidentStatusLabel(Incident incident) {
  if (incident.isActive) return 'Active';
  return 'Ended at ${formatClock(incident.endedAt!)}';
}
