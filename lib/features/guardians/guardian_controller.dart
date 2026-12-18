import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../core/providers/app_providers.dart';
import '../../domain/models/guardian.dart';

/// The guardian circle. Saves changes separately for Live and Demo.
final guardianListProvider =
    NotifierProvider<GuardianController, List<Guardian>>(
      GuardianController.new,
    );

class GuardianController extends Notifier<List<Guardian>> {
  final Uuid _uuid = const Uuid();

  @override
  List<Guardian> build() {
    return ref.watch(guardianRepositoryProvider).load();
  }

  bool get canAdd => state.length < AppConstants.maxGuardians;

  int get minimum => ref.read(appModeProvider) == AppMode.demo
      ? AppConstants.minDemoGuardians
      : AppConstants.minGuardians;

  bool get canRemove => state.length > minimum;

  Future<bool> add({
    required String name,
    required String phone,
    required String relation,
    bool canSeeLocation = true,
  }) async {
    if (!canAdd) return false;
    final guardian = Guardian(
      id: _uuid.v4(),
      name: name.trim(),
      phone: phone.trim(),
      relation: relation,
      canSeeLocation: canSeeLocation,
    );
    if (!guardian.isValid) return false;
    state = [...state, guardian];
    await _persist();
    return true;
  }

  Future<void> update(Guardian guardian) async {
    if (!guardian.isValid) return;
    state = [
      for (final item in state)
        if (item.id == guardian.id) guardian else item,
    ];
    await _persist();
  }

  Future<bool> remove(String id) async {
    if (!canRemove) return false;
    state = state.where((guardian) => guardian.id != id).toList();
    await _persist();
    return true;
  }

  Future<void> setCanSeeLocation(String id, bool value) async {
    state = [
      for (final guardian in state)
        if (guardian.id == id)
          guardian.copyWith(canSeeLocation: value)
        else
          guardian,
    ];
    await _persist();
  }

  Future<void> _persist() => ref.read(guardianRepositoryProvider).save(state);
}
