import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import 'scenario_runner.dart';

/// Lives above the router so emergency redirects cannot remove narration.
/// Reserve space for the banner so it never covers an emergency action.
class ScenarioOverlay extends ConsumerWidget {
  const ScenarioOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runner = ref.watch(scenarioRunnerProvider);
    final controller = ref.read(scenarioRunnerProvider.notifier);
    final visible = runner.narration.isNotEmpty;
    final info = runner.info;
    final theme = Theme.of(context).textTheme;

    return Column(
      children: [
        if (visible)
          Material(
            color: switch (runner.passed) {
              true => AppColors.greenSoft,
              false => AppColors.redSoft,
              null => AppColors.orangeSoft,
            },
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  Expanded(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.28,
                      ),
                      child: SingleChildScrollView(
                        key: ValueKey(runner.narration),
                        primary: false,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Semantics(
                          liveRegion: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (info != null)
                                Text(
                                  'Scenario ${info.code} · ${info.title}',
                                  style: theme.titleSmall,
                                ),
                              if (runner.passed != null)
                                Text(
                                  runner.passed! ? 'PASS' : 'FAIL',
                                  style: theme.titleSmall?.copyWith(
                                    color: runner.passed!
                                        ? AppColors.tealDark
                                        : AppColors.redDark,
                                  ),
                                ),
                              Text(runner.narration, style: theme.bodyMedium),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: runner.running
                        ? controller.stop
                        : controller.dismissNarration,
                    child: Text(runner.running ? 'Stop' : 'Dismiss'),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: visible,
            child: child,
          ),
        ),
      ],
    );
  }
}
