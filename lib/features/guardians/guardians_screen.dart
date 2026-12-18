import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import '../../domain/models/guardian.dart';
import 'guardian_controller.dart';
import 'guardian_form_sheet.dart';

/// Manage guardians and their location-sharing switches.
class GuardiansScreen extends ConsumerWidget {
  const GuardiansScreen({super.key});

  Future<void> _openForm(
    BuildContext context,
    WidgetRef ref, {
    Guardian? existing,
  }) async {
    final draft = await showGuardianFormSheet(context, existing: existing);
    if (draft == null || !context.mounted) return;
    final controller = ref.read(guardianListProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);

    if (existing == null) {
      final added = await controller.add(
        name: draft.name,
        phone: draft.phone,
        relation: draft.relation,
        canSeeLocation: draft.canSeeLocation,
      );
      if (!added && context.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'You can keep at most ${AppConstants.maxGuardians} guardians.',
            ),
          ),
        );
      }
      return;
    }

    await controller.update(draft);
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    Guardian guardian,
  ) async {
    final controller = ref.read(guardianListProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);

    if (!controller.canRemove) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            controller.minimum == 1
                ? 'Keep at least one guardian in your circle.'
                : 'Keep at least ${controller.minimum} guardians in your circle.',
          ),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${guardian.name}?'),
        content: const Text(
          'This guardian will no longer receive your alerts or location.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final removed = await controller.remove(guardian.id);
    if (removed) {
      messenger.showSnackBar(
        SnackBar(content: Text('${guardian.name} was removed.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final guardians = ref.watch(guardianListProvider);
    final controller = ref.read(guardianListProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('Guardians'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                children: [
                  AppCard(
                    color: AppColors.mint,
                    borderColor: AppColors.mint,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.shield_outlined,
                          color: AppColors.tealDark,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Keep ${controller.minimum} to '
                            '${AppConstants.maxGuardians} trusted people. '
                            'Guardians with location on receive your live location '
                            'link when an alert starts.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: AppColors.tealDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final guardian in guardians)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _GuardianCard(
                        guardian: guardian,
                        onEdit: () =>
                            _openForm(context, ref, existing: guardian),
                        onRemove: () => _remove(context, ref, guardian),
                        onToggleLocation: (value) =>
                            controller.setCanSeeLocation(guardian.id, value),
                      ),
                    ),
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: controller.canAdd
                        ? () => _openForm(context, ref)
                        : null,
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Add guardian'),
                  ),
                  if (!controller.canAdd) ...[
                    const SizedBox(height: 8),
                    Text(
                      'You have the maximum of ${AppConstants.maxGuardians} guardians.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall,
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

class _GuardianCard extends StatelessWidget {
  const _GuardianCard({
    required this.guardian,
    required this.onEdit,
    required this.onRemove,
    required this.onToggleLocation,
  });

  final Guardian guardian;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final ValueChanged<bool> onToggleLocation;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.mint,
                child: Text(
                  guardian.name.isEmpty
                      ? '?'
                      : guardian.name.characters.first.toUpperCase(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: AppColors.tealDark,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(guardian.name, style: textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      '${guardian.relation} · ${guardian.phone}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Edit ${guardian.name}',
                onPressed: onEdit,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                tooltip: 'Remove ${guardian.name}',
                onPressed: onRemove,
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 10, bottom: 10, right: 8),
            child: Divider(),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Row(
              children: [
                Icon(
                  guardian.canSeeLocation
                      ? Icons.location_on_outlined
                      : Icons.location_off_outlined,
                  size: 20,
                  color: guardian.canSeeLocation
                      ? AppColors.teal
                      : AppColors.navyMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Can see live location',
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        guardian.canSeeLocation
                            ? 'Location link goes with alerts.'
                            : 'Alerts only. No location shared.',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: guardian.canSeeLocation,
                  onChanged: onToggleLocation,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
