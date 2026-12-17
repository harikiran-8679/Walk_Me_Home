import '../models/geo_point.dart';

/// Source of phone location for journeys and alerts.
abstract class LocationService {
  /// Location updates. The mock emits the fixed 12-point demo route.
  Stream<GeoPoint> get positions;

  /// Last emitted point, or the route start before tracking begins.
  GeoPoint? get currentPosition;

  /// Planned route for the map. The mock returns the 12-point demo polyline.
  /// A real implementation may return an empty list.
  List<GeoPoint> get route;

  bool get isTracking;

  /// Begin emitting the simulated route (or real GPS updates).
  Future<void> startTracking();

  /// Read the latest position immediately, if available.
  Future<GeoPoint?> refreshCurrentPosition();

  /// Stop tracking and reset the mock route for the next journey.
  Future<void> stopTracking();

  Future<void> dispose();
}
