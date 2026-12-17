import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import 'scenario_runner.dart';

/// Scenario Runner A to F. Each scenario runs scripted demo actions and
/// narrates what the safety net is doing.
class ScenarioRunnerScreen extends ConsumerWidget {
  const ScenarioRunnerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final runner = ref.watch(scenarioRunnerProvider);
    final controller = ref.read(scenarioRunnerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back to home',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('Scenario Runner'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                children: [
                  Text('Guided demo scenarios', style: textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Each scenario drives the demo band, phone, or internet '
                    'simulation and narrates the result. Alerts stay active '
                    'until you stand them down with PIN 1234.',
                    style: textTheme.bodySmall,
                  ),
                  if (runner.narration.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _NarrationCard(runner: runner, onStop: controller.stop),
                  ],
                  const SizedBox(height: 14),
                  for (final scenario in demoScenarios) ...[
                    _ScenarioCard(
                      scenario: scenario,
                      running: runner.running,
                      isActive: runner.active == scenario.id,
                      onRun: () => controller.start(scenario.id),
                    ),
                    const SizedBox(height: 12),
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

class _NarrationCard extends StatelessWidget {
  const _NarrationCard({required this.runner, required this.onStop});

  final ScenarioState runner;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final info = runner.info;
    final color = runner.running
        ? AppColors.orangeSoft
        : runner.completed
        ? AppColors.greenSoft
        : AppColors.surfaceBlue;
    final borderColor = runner.running
        ? AppColors.orange.withValues(alpha: 0.4)
        : runner.completed
        ? AppColors.green.withValues(alpha: 0.35)
        : AppColors.border;

    return AppCard(
      color: color,
      borderColor: borderColor,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                runner.running
                    ? Icons.play_circle_outline_rounded
                    : runner.completed
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                size: 22,
                color: runner.running
                    ? AppColors.orange
                    : runner.completed
                    ? AppColors.green
                    : AppColors.tealDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  info == null
                      ? 'Scenario'
                      : 'Scenario ${info.code} · ${info.title}',
                  style: textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            runner.narration,
            style: textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
          if (runner.running) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onStop,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Stop scenario'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScenarioCard extends StatelessWidget {
  const _ScenarioCard({
    required this.scenario,
    required this.running,
    required this.isActive,
    required this.onRun,
  });

  final ScenarioInfo scenario;
  final bool running;
  final bool isActive;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: isActive ? AppColors.orangeSoft : AppColors.mint,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  scenario.code,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isActive ? AppColors.orangeText : AppColors.tealDark,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(scenario.title, style: textTheme.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            scenario.summary,
            style: textTheme.bodySmall?.copyWith(height: 1.35),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < scenario.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 18,
                    child: Text(
                      '${i + 1}.',
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      scenario.steps[i],
                      style: textTheme.bodySmall?.copyWith(height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: running ? null : onRun,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(
                isActive && running ? 'Running...' : 'Run scenario',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
