import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/core/providers/app_providers.dart';
import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/features/guardians/guardian_controller.dart';

void main() {
  test('keeps 2 to 3 guardians and persists visibility changes', () async {
    final store = InMemoryStore();
    final container = ProviderContainer(
      overrides: [keyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    container.read(appModeProvider.notifier).select(AppMode.demo);
    final initial = container.read(guardianListProvider);
    expect(initial, hasLength(3));

    final controller = container.read(guardianListProvider.notifier);
    expect(controller.canAdd, isFalse);
    expect(
      await controller.add(
        name: 'Fourth',
        phone: '+91 90000 00004',
        relation: 'Friend',
      ),
      isFalse,
    );
    expect(container.read(guardianListProvider), hasLength(3));

    await controller.setCanSeeLocation(initial.first.id, false);
    expect(container.read(guardianListProvider).first.canSeeLocation, isFalse);

    expect(await controller.remove(initial[1].id), isTrue);
    expect(container.read(guardianListProvider), hasLength(2));
    expect(controller.canRemove, isFalse);
    expect(await controller.remove(initial[2].id), isFalse);
    expect(container.read(guardianListProvider), hasLength(2));

    // A fresh container loads the saved circle from the same store.
    final second = ProviderContainer(
      overrides: [keyValueStoreProvider.overrideWithValue(store)],
    );
    addTearDown(second.dispose);
    second.read(appModeProvider.notifier).select(AppMode.demo);
    final reloaded = second.read(guardianListProvider);
    expect(reloaded, hasLength(2));
    expect(reloaded.first.canSeeLocation, isFalse);
    expect(reloaded.map((guardian) => guardian.id), contains(initial.first.id));
  });
}
