import 'dart:convert';

import '../../domain/models/guardian.dart';
import '../local/key_value_store.dart';
import '../mock/demo_seed.dart';

/// Saves and loads the guardian circle.
///
/// On first run, or when stored data is damaged, the demo guardians are
/// returned so the safety net is never empty.
class GuardianRepository {
  GuardianRepository(this._store);

  final KeyValueStore _store;

  static const String storageKey = 'guardians_v1';

  List<Guardian> load() {
    final raw = _store.getString(storageKey);
    if (raw == null) return List<Guardian>.of(demoGuardians);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return List<Guardian>.of(demoGuardians);
      final guardians = decoded
          .whereType<Map<String, dynamic>>()
          .map(Guardian.fromJson)
          .toList();
      return guardians.isEmpty ? List<Guardian>.of(demoGuardians) : guardians;
    } catch (_) {
      return List<Guardian>.of(demoGuardians);
    }
  }

  Future<void> save(List<Guardian> guardians) {
    final payload = jsonEncode(guardians.map((g) => g.toJson()).toList());
    return _store.setString(storageKey, payload);
  }
}
