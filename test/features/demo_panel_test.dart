import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/app.dart';
import 'package:walk_me_home/core/config/app_config.dart';
import 'package:walk_me_home/core/constants/safety_config.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/cloud/mock_cloud.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/features/demo_panel/demo_control_panel.dart';
import 'package:walk_me_home/features/demo_panel/scenario_runner.dart';
import 'package:walk_me_home/features/emergency/emergency_screen.dart';
import 'package:walk_me_home/features/journey/journey_controller.dart';

Future<ProviderContainer> launch(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 740);
  addTearDown(tester.view.reset);
  final store = InMemoryStore();
  await store.setBool(OnboardingController.storageKey, true);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        cloudServiceProvider.overrideWith((ref) {
          final cloud = MockCloud(clock: tester.binding.clock.now);
          ref.onDispose(cloud.dispose);
          return cloud;
        }),
      ],
      child: const WalkMeHomeApp(),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(WalkMeHomeApp)),
  );
  container.read(appModeProvider.notifier).select(AppMode.demo);
  await tester.pumpAndSettle();
  return container;
}

Future<void> openPanel(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.tap(find.text('Walk Me Home'));
    await tester.pump(const Duration(milliseconds: 120));
  }
  expect(find.byType(DemoControlPanel), findsNothing);
  await tester.tap(find.byIcon(Icons.health_and_safety_rounded).first);
  await tester.pumpAndSettle();
  expect(find.text('Demo Control Panel'), findsOneWidget);
  expect(
    find.descendant(
      of: find.byType(DemoControlPanel),
      matching: find.text(AppConfig.demoBadgeText),
    ),
    findsOneWidget,
  );
}

Future<void> panelTap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.scrollUntilVisible(
    target,
    230,
    scrollable: find
        .descendant(
          of: find.byType(DemoControlPanel),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('drawer requires five quick taps and opens Metrics', (
    tester,
  ) async {
    await launch(tester);
    await tester.dragFrom(const Offset(1, 300), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.byType(DemoControlPanel), findsNothing);
    await tester.tap(find.text('Walk Me Home'));
    await tester.pump(const Duration(seconds: 4));
    await openPanel(tester);
    await tester.tap(find.byTooltip('Close demo panel'));
    await tester.pumpAndSettle();
    await openPanel(tester);
    await panelTap(tester, 'Open Metrics');
    expect(find.text('Demo metrics'), findsOneWidget);
    expect(find.byType(DemoControlPanel), findsNothing);
  });

  testWidgets('panel controls update speed, band, phone and internet', (
    tester,
  ) async {
    final container = await launch(tester);
    await openPanel(tester);
    await panelTap(tester, 'Real 1x');
    expect(container.read(demoSpeedProvider), DemoSpeed.real);
    await panelTap(tester, 'Battery low (5%)');
    expect(
      container.read(wearableServiceProvider).currentStatus.batteryPercent,
      5,
    );
    await panelTap(tester, 'Battery 82%');
    await tester.tap(find.byTooltip('Close demo panel'));
    await tester.pumpAndSettle();
    await container
        .read(journeyControllerProvider.notifier)
        .startJourney(destination: 'Home');
    await tester.pumpAndSettle();
    await openPanel(tester);
    await panelTap(tester, 'Phone off');
    expect(container.read(journeyControllerProvider).phoneSilent, isTrue);
    expect(container.read(locationServiceProvider).isTracking, isFalse);
    await panelTap(tester, 'Phone on');
    expect(container.read(journeyControllerProvider).phoneSilent, isFalse);
    expect(container.read(locationServiceProvider).isTracking, isTrue);
    await panelTap(tester, 'Internet off (simulated)');
    expect(container.read(internetAvailableProvider), isFalse);
    await panelTap(tester, 'Internet off (simulated)');
    expect(container.read(internetAvailableProvider), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'phone off leaves the cloud prompt visible and disables confirmation',
    (tester) async {
      final container = await launch(tester);
      await container
          .read(journeyControllerProvider.notifier)
          .startJourney(destination: 'Home');
      await openPanel(tester);
      await panelTap(tester, 'Phone off');
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.byType(EmergencyScreen), findsOneWidget);
      expect(find.textContaining('The demo phone is off'), findsOneWidget);
      final button = find.ancestor(
        of: find.text("Yes, I'm OK"),
        matching: find.bySubtype<FilledButton>(),
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(find.text('Send help now'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('narration survives emergency takeover and leaves SOS usable', (
    tester,
  ) async {
    await launch(tester);
    await openPanel(tester);
    await panelTap(tester, 'Open Scenario Runner');
    expect(find.text('Scenario Runner'), findsOneWidget);
    final run = find.text('Run scenario').first;
    await tester.ensureVisible(run);
    await tester.pumpAndSettle();
    await tester.tap(run);
    await tester.pumpAndSettle();
    expect(find.byType(EmergencyScreen), findsOneWidget);
    expect(find.textContaining('Scenario A ·'), findsOneWidget);
    expect(find.text(AppConfig.demoBadgeText), findsOneWidget);
    final send = find.text('Send SOS now');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Emergency active'), findsOneWidget);
    expect(find.textContaining('Scenario A ·'), findsOneWidget);
    expect(find.text('PASS'), findsOneWidget);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Scenario A ·'), findsNothing);
    expect(find.text('Emergency active'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Stop ends verification without standing down a pending SOS', (
    tester,
  ) async {
    await launch(tester);
    await openPanel(tester);
    await panelTap(tester, 'Open Scenario Runner');
    final run = find.text('Run scenario').first;
    await tester.ensureVisible(run);
    await tester.pumpAndSettle();
    await tester.tap(run);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(find.text('FAIL'), findsOneWidget);
    expect(find.text('Send SOS now'), findsOneWidget);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Scenario A ·'), findsNothing);
    expect(find.byType(EmergencyScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'cancellation and duress return to a non-emergency route with stored results',
    (tester) async {
      final container = await launch(tester);
      await openPanel(tester);
      await panelTap(tester, 'Open Scenario Runner');
      final runner = container.read(scenarioRunnerProvider.notifier);
      runner.start(DemoScenarioId.eAccidentalPress);
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('PASS'), findsOneWidget);
      expect(find.byType(EmergencyScreen), findsNothing);
      runner.start(DemoScenarioId.fDuressPin);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('PASS'), findsOneWidget);
      expect(find.byType(EmergencyScreen), findsNothing);
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to home'));
      await tester.pumpAndSettle();
      await openPanel(tester);
      await panelTap(tester, 'Open Metrics');
      expect(find.text('Last run · Scenario F · PASS'), findsOneWidget);
      expect(find.text('Scenario E · PASS'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
