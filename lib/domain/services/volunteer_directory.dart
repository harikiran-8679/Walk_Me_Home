import '../models/geo_point.dart';
import '../models/responder.dart';

/// Finds verified volunteers and fixed responders near a point.
abstract class VolunteerDirectory {
  Future<List<Responder>> findNearbyVolunteers({
    required GeoPoint center,
    required double radiusMeters,
  });

  Future<List<Responder>> findNearbyFixedResponders({
    required GeoPoint center,
    required double radiusMeters,
  });
}
