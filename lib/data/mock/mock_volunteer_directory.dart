import '../../core/utils/geo_math.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/responder.dart';
import '../../domain/services/volunteer_directory.dart';

/// Mock response network. Each responder is placed a fixed distance from the
/// search centre so the tier radii (300 m, 500 m) always produce a useful demo.
///
/// Verified volunteers: 140 m and 260 m (Tier 2), plus 385 m and 460 m (Tier 3).
/// Fixed responders: shop 170 m, security desk 320 m, petrol pump 450 m.
class MockVolunteerDirectory implements VolunteerDirectory {
  const MockVolunteerDirectory();

  static const List<_ResponderSeed> _volunteers = [
    _ResponderSeed(
      id: 'volunteer-meera',
      name: 'Meera Nair',
      kind: ResponderKind.verifiedVolunteer,
      distanceMeters: 140,
      bearingDegrees: 35,
      phone: '+91 90000 10001',
      rating: 4.9,
    ),
    _ResponderSeed(
      id: 'volunteer-rahul',
      name: 'Rahul Verma',
      kind: ResponderKind.verifiedVolunteer,
      distanceMeters: 260,
      bearingDegrees: 150,
      phone: '+91 90000 10002',
      rating: 4.8,
    ),
    _ResponderSeed(
      id: 'volunteer-divya',
      name: 'Divya Rao',
      kind: ResponderKind.verifiedVolunteer,
      distanceMeters: 385,
      bearingDegrees: 250,
      phone: '+91 90000 10003',
      rating: 4.7,
    ),
    _ResponderSeed(
      id: 'volunteer-imran',
      name: 'Imran Khan',
      kind: ResponderKind.verifiedVolunteer,
      distanceMeters: 460,
      bearingDegrees: 310,
      phone: '+91 90000 10004',
      rating: 4.6,
    ),
  ];

  static const List<_ResponderSeed> _fixedResponders = [
    _ResponderSeed(
      id: 'fixed-sai-medical',
      name: 'Sai Medical Shop',
      kind: ResponderKind.shop,
      distanceMeters: 170,
      bearingDegrees: 70,
      phone: '+91 90000 20001',
      rating: 4.5,
    ),
    _ResponderSeed(
      id: 'fixed-metro-security',
      name: 'Metro Security Desk',
      kind: ResponderKind.securityGuard,
      distanceMeters: 320,
      bearingDegrees: 200,
      phone: '+91 90000 20002',
      rating: 4.4,
    ),
    _ResponderSeed(
      id: 'fixed-petrol-pump',
      name: 'City Petrol Pump',
      kind: ResponderKind.petrolPump,
      distanceMeters: 450,
      bearingDegrees: 330,
      phone: '+91 90000 20003',
      rating: 4.3,
    ),
  ];

  @override
  Future<List<Responder>> findNearbyVolunteers({
    required GeoPoint center,
    required double radiusMeters,
  }) async {
    return _nearby(_volunteers, center, radiusMeters);
  }

  @override
  Future<List<Responder>> findNearbyFixedResponders({
    required GeoPoint center,
    required double radiusMeters,
  }) async {
    return _nearby(_fixedResponders, center, radiusMeters);
  }

  static List<Responder> _nearby(
    List<_ResponderSeed> seeds,
    GeoPoint center,
    double radiusMeters,
  ) {
    final matches =
        seeds
            .where((seed) => seed.distanceMeters <= radiusMeters)
            .map((seed) => seed.toResponder(center))
            .toList()
          ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return List<Responder>.unmodifiable(matches);
  }
}

class _ResponderSeed {
  const _ResponderSeed({
    required this.id,
    required this.name,
    required this.kind,
    required this.distanceMeters,
    required this.bearingDegrees,
    required this.phone,
    required this.rating,
  });

  final String id;
  final String name;
  final ResponderKind kind;
  final double distanceMeters;
  final double bearingDegrees;
  final String phone;
  final double rating;

  Responder toResponder(GeoPoint center) {
    return Responder(
      id: id,
      name: name,
      kind: kind,
      location: offsetPoint(center, distanceMeters, bearingDegrees),
      distanceMeters: distanceMeters,
      phone: phone,
      rating: rating,
      isVerified: true,
    );
  }
}
