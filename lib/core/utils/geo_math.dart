import 'dart:math' as math;

import '../../domain/models/geo_point.dart';

const double _earthRadiusMeters = 6371000;

/// Great-circle distance in metres between two points.
double distanceMeters(GeoPoint a, GeoPoint b) {
  final lat1 = _radians(a.lat);
  final lat2 = _radians(b.lat);
  final dLat = lat2 - lat1;
  final dLng = _radians(b.lng - a.lng);

  final sinLat = math.sin(dLat / 2);
  final sinLng = math.sin(dLng / 2);
  final h = sinLat * sinLat + math.cos(lat1) * math.cos(lat2) * sinLng * sinLng;
  return 2 * _earthRadiusMeters * math.asin(math.min(1, math.sqrt(h)));
}

/// A point [meters] away from [origin] along [bearingDegrees] (0 = north, 90 = east).
GeoPoint offsetPoint(GeoPoint origin, double meters, double bearingDegrees) {
  final angularDistance = meters / _earthRadiusMeters;
  final bearing = _radians(bearingDegrees);
  final lat1 = _radians(origin.lat);
  final lng1 = _radians(origin.lng);

  final lat2 = math.asin(
    math.sin(lat1) * math.cos(angularDistance) +
        math.cos(lat1) * math.sin(angularDistance) * math.cos(bearing),
  );
  final lng2 =
      lng1 +
      math.atan2(
        math.sin(bearing) * math.sin(angularDistance) * math.cos(lat1),
        math.cos(angularDistance) - math.sin(lat1) * math.sin(lat2),
      );

  return GeoPoint(_degrees(lat2), _degrees(lng2));
}

/// Rough compass label for a direction, used on simple responder markers.
String compassLabel(double bearingDegrees) {
  const labels = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final normalised = ((bearingDegrees % 360) + 360) % 360;
  return labels[((normalised + 22.5) ~/ 45) % 8];
}

double _radians(double degrees) => degrees * math.pi / 180;
double _degrees(double radians) => radians * 180 / math.pi;

const walkingMetersPerSecond = 1.4;
const arrivalRadiusMeters = 30.0;

Duration walkingTime(double meters) =>
    Duration(seconds: (meters / walkingMetersPerSecond).ceil());

String formatDistance(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(2)} km';

double pathLength(List<GeoPoint> points) {
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += distanceMeters(points[i - 1], points[i]);
  }
  return total;
}
