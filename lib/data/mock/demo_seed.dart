import '../../domain/models/guardian.dart';

/// Demo guardians. Persisted data lives in the guardian repository in Stage 2.
const List<Guardian> demoGuardians = [
  Guardian(
    id: 'guardian-mother',
    name: 'Amma',
    phone: '+91 90000 00001',
    relation: 'Mother',
    canSeeLocation: true,
  ),
  Guardian(
    id: 'guardian-brother',
    name: 'Arjun',
    phone: '+91 90000 00002',
    relation: 'Brother',
    canSeeLocation: true,
  ),
  Guardian(
    id: 'guardian-friend',
    name: 'Sneha',
    phone: '+91 90000 00003',
    relation: 'Friend',
    canSeeLocation: true,
  ),
];
