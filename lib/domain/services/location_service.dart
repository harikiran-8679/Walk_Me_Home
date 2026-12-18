import '../models/geo_point.dart';

enum LocationFailure implements Exception {
  disabled('Turn on device location, then retry.'),
  denied('Allow precise location while using the app, then retry.'),
  blocked('Allow precise location in the app settings, then retry.'),
  inaccurate(
    'Waiting for a more accurate GPS fix. Enable precise location or move outdoors.',
  ),
  timeout('No recent GPS fix. Check your signal and retry.'),
  unavailable('Location unavailable. Check device settings and retry.');

  const LocationFailure(this.message);
  final String message;
}

/// A journey's foreground location source. Errors leave the last fix intact.
abstract interface class LocationService {
  Stream<GeoPoint> get positions;
  GeoPoint? get currentPosition;
  double? get accuracyMeters;
  DateTime? get fixAt;
  List<GeoPoint> get route;

  /// Only simulated walks have a predetermined path.
  double? get remainingRouteMeters;
  bool get isTracking;
  Future<void> startTracking();
  Future<GeoPoint?> refreshCurrentPosition();
  Future<void> stopTracking({bool reset = true});
  Future<void> dispose();
}
