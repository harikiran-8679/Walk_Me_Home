import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import 'journey_controller.dart';

/// Plan a journey: destination, expected time, and timing speed.
class JourneySetupScreen extends ConsumerStatefulWidget {
  const JourneySetupScreen({super.key});

  @override
  ConsumerState<JourneySetupScreen> createState() => _JourneySetupScreenState();
}

class _JourneySetupScreenState extends ConsumerState<JourneySetupScreen> {
  final TextEditingController _destinationController = TextEditingController();
  int _minutes = 15;
  String? _destinationError;
  bool _busy = false;

  @override
  void dispose() {
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final destination = _destinationController.text.trim();
    if (destination.isEmpty) {
      setState(() => _destinationError = 'Enter a destination');
      return;
    }

    setState(() {
      _busy = true;
      _destinationError = null;
    });

    final started = await ref
        .read(journeyControllerProvider.notifier)
        .startJourney(destination: destination, expectedMinutes: _minutes);

    if (!mounted) return;
    setState(() => _busy = false);
    if (started) {
      context.go(AppRoutes.journey);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not start the journey. Check the details.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final journeyState = ref.watch(journeyControllerProvider);
    final speed = ref.watch(demoSpeedProvider);
    final config = ref.watch(safetyConfigProvider);

    if (journeyState.isActive) {
      return Scaffold(
        appBar: AppBar(title: const Text('New journey')),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Spacer(),
                AppCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.directions_walk_rounded,
                        size: 36,
                        color: AppColors.teal,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'You already have a journey in progress',
                        textAlign: TextAlign.center,
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'To ${journeyState.journey?.destination ?? ''}',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.navyMuted,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => context.go(AppRoutes.journey),
                        child: const Text('Open journey'),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                const DemoBadge(),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => context.go(AppRoutes.home),
        ),
        title: const Text('New journey'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                children: [
                  Text('Where are you going?', style: textTheme.titleMedium),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _destinationController,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: 'Destination',
                      hintText: 'For example, Charminar',
                      prefixIcon: const Icon(Icons.place_outlined),
                      errorText: _destinationError,
                    ),
                    onChanged: (_) {
                      if (_destinationError != null) {
                        setState(() => _destinationError = null);
                      } else {
                        setState(() {});
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final suggestion
                          in AppConstants.destinationSuggestions)
                        ChoiceChip(
                          label: Text(suggestion),
                          selected:
                              _destinationController.text.trim() == suggestion,
                          onSelected: (_) {
                            setState(() {
                              _destinationController.text = suggestion;
                              _destinationError = null;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'How long will it take?',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        '$_minutes min',
                        style: textTheme.titleMedium?.copyWith(
                          color: AppColors.tealDark,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _minutes.toDouble(),
                    min: 5,
                    max: 60,
                    divisions: 11,
                    label: '$_minutes min',
                    onChanged: (value) =>
                        setState(() => _minutes = value.round()),
                  ),
                  const SizedBox(height: 8),
                  AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Timed safety steps', style: textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(
                          'Demo 5x runs every timed step five times faster for '
                          'presentations.',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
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
                        const SizedBox(height: 12),
                        Text(
                          'Heartbeat every ${config.heartbeatInterval.inSeconds} s · '
                          'Check-in every ${config.journeyCheckInInterval.inSeconds} s',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    color: AppColors.surfaceBlue,
                    borderColor: AppColors.surfaceBlue,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('What starts now', style: textTheme.titleSmall),
                        const SizedBox(height: 10),
                        const _InfoLine(
                          icon: Icons.cloud_done_outlined,
                          text:
                              'The cloud monitor registers this journey and runs '
                              'on its own timer.',
                        ),
                        const _InfoLine(
                          icon: Icons.favorite_outline_rounded,
                          text:
                              'Your phone sends a heartbeat with battery and '
                              'location at each interval.',
                        ),
                        const _InfoLine(
                          icon: Icons.notifications_active_outlined,
                          text:
                              'A check-in reminder asks if you are safe during '
                              'the journey.',
                        ),
                        const _InfoLine(
                          icon: Icons.map_outlined,
                          text:
                              'Demo GPS follows the fixed Koti to Charminar route. '
                              'No real GPS is used.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _busy ? null : _start,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.play_arrow_rounded),
                    label: Text(_busy ? 'Starting...' : 'Start journey'),
                  ),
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

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.tealDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.navy, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
