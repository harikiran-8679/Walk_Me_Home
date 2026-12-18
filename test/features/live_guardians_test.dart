import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/app.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/data/mock/mock_location_service.dart';
import 'package:walk_me_home/data/repositories/guardian_repository.dart';
import 'package:walk_me_home/domain/models/guardian.dart';
import 'package:walk_me_home/features/guardians/guardian_controller.dart';

void main() {
  ProviderContainer open(InMemoryStore store) {
    final scope = ProviderContainer(
      overrides: [keyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(scope.dispose);
    return scope;
  }

  test(
    'Live ignores legacy Demo contacts and rejects broken or empty storage',
    () async {
      final store = InMemoryStore();
      await store.setBool(OnboardingController.storageKey, true);
      final demo = LocalGuardianRepository(store, demo: true);
      await demo.save(demo.load());
      for (final data in [
        'broken',
        '[]',
        '[{"id":"a","name":"A","phone":"bad"}]',
      ]) {
        await store.setString(LocalGuardianRepository.liveKey, data);
        final scope = open(store);
        expect(scope.read(guardianListProvider), isEmpty);
        await scope.read(onboardingCompletedProvider.notifier).complete();
        expect(scope.read(onboardingCompletedProvider), isFalse);
        scope.read(appModeProvider.notifier).select(AppMode.demo);
        expect(scope.read(guardianListProvider), hasLength(3));
        expect(scope.read(onboardingCompletedProvider), isTrue);
        scope.read(appModeProvider.notifier).select(AppMode.live);
        expect(scope.read(onboardingCompletedProvider), isFalse);
      }
    },
  );

  test('Live validates adds and edits, protects the last guardian and persists separately', () async {
    final store = InMemoryStore();
    final scope = open(store);
    final controller = scope.read(guardianListProvider.notifier);
    expect(scope.read(guardianListProvider), isEmpty);
    for (final phone in [
      '',
      '123456789',
      '1234567890123456',
      '0000000000',
      '1234567890abc',
      '123+4567890',
      '+01234567890',
    ]) {
      expect(
        await controller.add(name: 'Friend', phone: phone, relation: 'Friend'),
        isFalse,
      );
    }
    expect(
      await controller.add(name: ' ', phone: '9876543210', relation: 'Friend'),
      isFalse,
    );
    expect(
      await controller.add(
        name: 'Priya',
        phone: '+91 98765 43210',
        relation: 'Friend',
      ),
      isTrue,
    );
    final first = scope.read(guardianListProvider).single;
    await controller.update(first.copyWith(phone: 'invalid'));
    expect(scope.read(guardianListProvider).single.phone, first.phone);
    expect(await controller.remove(first.id), isFalse);
    expect(
      await controller.add(
        name: 'Sam',
        phone: '98765-43211',
        relation: 'Friend',
      ),
      isTrue,
    );
    expect(
      await controller.remove(scope.read(guardianListProvider).last.id),
      isTrue,
    );
    await controller.setCanSeeLocation(first.id, false);
    await scope.read(onboardingCompletedProvider.notifier).complete();
    scope.read(appModeProvider.notifier).select(AppMode.demo);
    expect(
      scope.read(guardianListProvider).map((g) => g.id),
      isNot(contains(first.id)),
    );
    await controller.remove(scope.read(guardianListProvider).first.id);
    scope.read(appModeProvider.notifier).select(AppMode.live);
    expect(scope.read(guardianListProvider).single.id, first.id);
    final reopened = open(store);
    expect(reopened.read(onboardingCompletedProvider), isTrue);
    final Guardian saved = reopened.read(guardianListProvider).single;
    expect(saved.phone, first.phone);
    expect(saved.canSeeLocation, isFalse);
  });

  testWidgets('Skip still requires a valid Live guardian before Home', (
    tester,
  ) async {
    final scope = open(InMemoryStore());
    await tester.pumpWidget(
      UncontrolledProviderScope(container: scope, child: const WalkMeHomeApp()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    final finish = find.widgetWithText(
      FilledButton,
      'Start using Walk Me Home',
    );
    expect(tester.widget<FilledButton>(finish).onPressed, isNull);
    expect(find.text('Demo (simulated)'), findsOneWidget);
    await tester.tap(find.text('Add guardian'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Priya');
    final phone = find.byType(TextFormField).last;
    await tester.enterText(phone, '9876543210abc');
    final submit = find.widgetWithText(FilledButton, 'Add guardian');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid number with 10–15 digits'), findsOneWidget);
    expect(scope.read(onboardingCompletedProvider), isFalse);
    await tester.enterText(phone, '+91 98765 43210');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(scope.read(guardianListProvider).single.name, 'Priya');
    await tester.tap(finish);
    await tester.pumpAndSettle();
    expect(find.text('Stay safe on every walk.'), findsOneWidget);
    expect(scope.read(onboardingCompletedProvider), isTrue);
  });

  testWidgets('Demo onboarding cannot unlock Live with seeded guardians', (
    tester,
  ) async {
    final location = MockLocationService();
    addTearDown(location.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(InMemoryStore()),
          liveLocationProvider.overrideWithValue(location),
        ],
        child: const WalkMeHomeApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demo (simulated)'));
    await tester.pumpAndSettle();
    expect(find.text('Amma'), findsOneWidget);
    await tester.tap(find.text('Start using Walk Me Home'));
    await tester.pumpAndSettle();
    expect(find.text('Stay safe on every walk.'), findsOneWidget);
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    expect(find.text('Skip'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Amma'), findsNothing);
    expect(find.text('Add guardian'), findsOneWidget);
  });
}
