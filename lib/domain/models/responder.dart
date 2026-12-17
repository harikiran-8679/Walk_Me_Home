import 'geo_point.dart';

/// Kinds of people and places in the response network.
enum ResponderKind { verifiedVolunteer, shop, securityGuard, petrolPump }

extension ResponderKindX on ResponderKind {
  bool get isVolunteer => this == ResponderKind.verifiedVolunteer;

  String get label => switch (this) {
    ResponderKind.verifiedVolunteer => 'Verified volunteer',
    ResponderKind.shop => 'Shop',
    ResponderKind.securityGuard => 'Security guard',
    ResponderKind.petrolPump => 'Petrol pump',
  };
}

/// A nearby volunteer or fixed responder returned by the directory.
///
/// The volunteer UI must show only [distanceMeters] until the volunteer accepts.
class Responder {
  const Responder({
    required this.id,
    required this.name,
    required this.kind,
    required this.location,
    required this.distanceMeters,
    this.phone,
    this.rating = 0,
    this.isVerified = true,
  });

  final String id;
  final String name;
  final ResponderKind kind;
  final GeoPoint location;
  final double distanceMeters;
  final String? phone;
  final double rating;
  final bool isVerified;

  Responder copyWith({double? distanceMeters, bool? isVerified}) {
    return Responder(
      id: id,
      name: name,
      kind: kind,
      location: location,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      phone: phone,
      rating: rating,
      isVerified: isVerified ?? this.isVerified,
    );
  }
}
