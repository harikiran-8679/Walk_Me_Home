import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/providers/app_providers.dart';
import 'features/demo_panel/metrics_screen.dart';
import 'features/demo_panel/scenario_runner_screen.dart';
import 'features/emergency/emergency_controller.dart';
import 'features/emergency/emergency_screen.dart';
import 'features/guardians/guardians_screen.dart';
import 'features/guardian_view/guardian_view_screen.dart';
import 'features/home/home_screen.dart';
import 'features/journey/journey_screen.dart';
import 'features/journey/journey_setup_screen.dart';
import 'features/onboarding/onboarding_screen.dart';

abstract final class AppRoutes {
  static const String onboarding = '/onboarding';
  static const String home = '/home';
  static const String guardians = '/guardians';
  static const String journeyStart = '/journey/start';
  static const String journey = '/journey';
  static const String emergency = '/emergency';
  static const String guardianView = '/guardian-view';
  static const String demoScenarios = '/demo/scenarios';
  static const String demoMetrics = '/demo/metrics';
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen<bool>(onboardingCompletedProvider, (_, _) {
    refresh.value++;
  });
  ref.listen<EmergencyState>(emergencyControllerProvider, (_, _) {
    refresh.value++;
  });
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: AppRoutes.home,
    refreshListenable: refresh,
    redirect: (context, state) {
      // The emergency screen takes over while an alert, prompt, or notice runs.
      final emergency = ref.read(emergencyControllerProvider);
      if (emergency.shouldForceScreen) {
        final allowed =
            state.matchedLocation == AppRoutes.emergency ||
            state.matchedLocation == AppRoutes.guardianView;
        return allowed ? null : AppRoutes.emergency;
      }

      final done = ref.read(onboardingCompletedProvider);
      final atOnboarding = state.matchedLocation == AppRoutes.onboarding;
      if (!done && !atOnboarding) return AppRoutes.onboarding;
      if (done && atOnboarding) return AppRoutes.home;
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.guardians,
        builder: (context, state) => const GuardiansScreen(),
      ),
      GoRoute(
        path: AppRoutes.journeyStart,
        builder: (context, state) => const JourneySetupScreen(),
      ),
      GoRoute(
        path: AppRoutes.journey,
        builder: (context, state) => const JourneyScreen(),
      ),
      GoRoute(
        path: AppRoutes.emergency,
        builder: (context, state) => const EmergencyScreen(),
      ),
      GoRoute(
        path: AppRoutes.guardianView,
        builder: (context, state) => const GuardianViewScreen(),
      ),
      GoRoute(
        path: AppRoutes.demoScenarios,
        builder: (context, state) => const ScenarioRunnerScreen(),
      ),
      GoRoute(
        path: AppRoutes.demoMetrics,
        builder: (context, state) => const MetricsScreen(),
      ),
    ],
  );
});
