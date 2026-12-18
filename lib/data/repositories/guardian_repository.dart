import 'dart:convert';

import '../../domain/models/guardian.dart';
import '../local/key_value_store.dart';
import '../mock/demo_seed.dart';

/// The legacy circle can contain simulated contacts. Keep it in Demo only.
abstract interface class GuardianRepository {
  List<Guardian> load();
  Future<void> save(List<Guardian> guardians);
}

class LocalGuardianRepository implements GuardianRepository {
  LocalGuardianRepository(this._store, {required this.demo});

  final KeyValueStore _store;
  final bool demo;
  static const liveKey = 'live_guardians_v1';
  String get _key => demo ? 'guardians_v1' : liveKey;

  List<Guardian> _fallback() => demo ? List.of(demoGuardians) : [];

  @override
  List<Guardian> load() {
    try {
      final raw = _store.getString(_key);
      if (raw == null) return _fallback();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return _fallback();
      final guardians = decoded
          .whereType<Map<String, dynamic>>()
          .map(Guardian.fromJson)
          .where((guardian) => demo || guardian.isValid)
          .toList();
      return guardians.isEmpty ? _fallback() : guardians;
    } catch (_) {
      return _fallback();
    }
  }

  @override
  Future<void> save(List<Guardian> guardians) {
    final payload = jsonEncode(guardians.map((g) => g.toJson()).toList());
    return _store.setString(_key, payload);
  }
}
