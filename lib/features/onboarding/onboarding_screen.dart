import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app_router.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/demo_badge.dart';
import '../guardians/guardian_controller.dart';
import '../guardians/guardian_form_sheet.dart';
import '../mode_switch.dart';

/// Three-step onboarding: welcome, how it works, and the guardian circle.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _pageCount = 3;

  final PageController _pageController = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finish() async {
    await ref.read(onboardingCompletedProvider.notifier).complete();
    if (!mounted) return;
    context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (page) => setState(() => _page = page),
                children: const [
                  _WelcomePage(),
                  _HowItWorksPage(),
                  _GuardiansPage(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _pageCount; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? AppColors.teal : AppColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: _page < _pageCount - 1
                  ? Row(
                      children: [
                        TextButton(
                          onPressed: () => _goTo(_pageCount - 1),
                          child: const Text('Skip'),
                        ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () => _goTo(_page + 1),
                          child: const Text('Next'),
                        ),
                      ],
                    )
                  : SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: ref.watch(guardianListProvider).isEmpty
                            ? null
                            : _finish,
                        child: const Text('Start using Walk Me Home'),
                      ),
                    ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: DemoBadge(),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 20),
      child: Column(
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              color: AppColors.mint,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.border),
            ),
            child: const Icon(
              Icons.health_and_safety_rounded,
              size: 48,
              color: AppColors.teal,
            ),
          ),
          const SizedBox(height: 26),
          Semantics(
            header: true,
            child: Text(
              AppConstants.appName,
              textAlign: TextAlign.center,
              style: textTheme.displaySmall,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            AppConstants.tagline,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(color: AppColors.navyMuted),
          ),
          const SizedBox(height: 28),
          const AppCard(
            padding: EdgeInsets.all(18),
            child: Column(
              children: [
                Icon(
                  Icons.wifi_tethering_rounded,
                  color: AppColors.teal,
                  size: 28,
                ),
                SizedBox(height: 10),
                Text(
                  'A safety band and your phone work as one net. '
                  'Even if your phone goes silent, the cloud still calls for help.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: AppColors.navyMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            '${AppConstants.teamName} · SEVA First Innovation Challenge 2026',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _HowItWorksPage extends StatelessWidget {
  const _HowItWorksPage();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How your safety net works', style: textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Three steps, from a calm walk to a full alarm.',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.navyMuted),
          ),
          const SizedBox(height: 18),
          const _NumberedStep(
            number: '1',
            title: 'Start a journey',
            detail:
                'Your band and phone send a heartbeat to the cloud monitor. '
                'Each heartbeat carries your battery level and location.',
          ),
          const _NumberedStep(
            number: '2',
            title: 'Your phone goes silent',
            detail:
                'If 3 heartbeats are missed, the cloud starts a no-response '
                'check. The alarm does not depend on the phone being awake.',
          ),
          const _NumberedStep(
            number: '3',
            title: 'Help is called in stages',
            detail:
                'First your guardians and 112. Then verified volunteers '
                'within 300 m. Then a wider 500 m circle with shops, guards, '
                'and petrol pumps.',
          ),
          const SizedBox(height: 6),
          const AppCard(
            color: AppColors.orangeSoft,
            borderColor: AppColors.orangeSoft,
            padding: EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.science_outlined, size: 20, color: AppColors.orange),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Demo build: the band input and every alert are simulated. '
                    'Nothing is really sent. Timed steps can run 5x faster '
                    'for the demo.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: AppColors.orangeText,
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

class _NumberedStep extends StatelessWidget {
  const _NumberedStep({
    required this.number,
    required this.title,
    required this.detail,
  });

  final String number;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.mint,
                shape: BoxShape.circle,
              ),
              child: Text(
                number,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.tealDark,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.navyMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuardiansPage extends ConsumerWidget {
  const _GuardiansPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final guardians = ref.watch(guardianListProvider);
    final controller = ref.read(guardianListProvider.notifier);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Choose your guardians', style: textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Keep ${controller.minimum} to ${AppConstants.maxGuardians} '
            'trusted people in your circle. You can edit them any time from Home.',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.navyMuted),
          ),
          const SizedBox(height: 18),
          const ModeSwitch(),
          const SizedBox(height: 12),
          if (guardians.isEmpty)
            const Text(
              'Add a guardian with a valid phone number to continue in Live.',
            ),
          if (controller.canAdd)
            OutlinedButton.icon(
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Add guardian'),
              onPressed: () async {
                final draft = await showGuardianFormSheet(context);
                if (draft == null || !context.mounted) return;
                await controller.add(
                  name: draft.name,
                  phone: draft.phone,
                  relation: draft.relation,
                );
              },
            ),
          const SizedBox(height: 12),
          for (final guardian in guardians)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: AppColors.mint,
                      child: Text(
                        guardian.name.isEmpty
                            ? '?'
                            : guardian.name.characters.first.toUpperCase(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.tealDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(guardian.name, style: textTheme.titleSmall),
                          Text(
                            '${guardian.relation} · ${guardian.phone}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            guardian.canSeeLocation
                                ? 'Can see your live location'
                                : 'Alerts only, no location',
                            style: textTheme.bodySmall?.copyWith(
                              color: guardian.canSeeLocation
                                  ? AppColors.tealDark
                                  : AppColors.navyMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: guardian.canSeeLocation,
                      onChanged: (value) =>
                          controller.setCanSeeLocation(guardian.id, value),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'Location sharing is your choice. Turn it off for any guardian.',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
