import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/app.dart';
import 'package:walk_me_home/core/config/app_config.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';

import 'guardian_fixture.dart';

void main() {
  testWidgets('first launch shows onboarding with the demo badge', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [keyValueStoreProvider.overrideWithValue(InMemoryStore())],
        child: const WalkMeHomeApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Walk Me Home'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text(AppConfig.demoBadgeText), findsOneWidget);
  });

  testWidgets('finished onboarding opens the home screen', (tester) async {
    final store = InMemoryStore();
    await saveLiveGuardian(store);
    await store.setBool(OnboardingController.storageKey, true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
        child: const WalkMeHomeApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stay safe on every walk.'), findsOneWidget);
    expect(find.text('Start a journey'), findsOneWidget);
    expect(find.text('Hold to send SOS'), findsOneWidget);
    expect(find.text(AppConfig.demoBadgeText), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Open guardian view (demo)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Open guardian view (demo)'), findsOneWidget);
  });
}
