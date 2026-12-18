import 'package:walk_me_home/data/local/key_value_store.dart';
import 'package:walk_me_home/data/repositories/guardian_repository.dart';
import 'package:walk_me_home/domain/models/guardian.dart';

Future<void> saveLiveGuardian(KeyValueStore store) =>
    LocalGuardianRepository(store, demo: false).save(const [
      Guardian(
        id: 'test',
        name: 'Test contact',
        phone: '+1 202 555 0123',
        relation: 'Friend',
      ),
    ]);
