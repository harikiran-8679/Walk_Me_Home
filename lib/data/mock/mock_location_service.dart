import 'dart:async';
import 'dart:math' as math;

import '../../core/utils/geo_math.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/services/location_service.dart';

/// A short local walk. The origin is a single fix, never a live GPS stream.
class MockLocationService implements LocationService {
  MockLocationService({
    GeoPoint? origin,
    this.stepInterval = const Duration(milliseconds: 250),
  }) {
    final start = origin ?? const GeoPoint(17.3850, 78.4867);
    const bearings = [212, 225, 209, 234, 210, 200, 192, 175, 169, 165, 160];
    final points = [start];
    for (final bearing in bearings) {
      points.add(offsetPoint(points.last, 42, bearing.toDouble()));
    }
    _route = List.unmodifiable(points);
    _reset();
  }

  final Duration stepInterval;
  final _positions = StreamController<GeoPoint>.broadcast();
  late final List<GeoPoint> _route;
  late GeoPoint _current;
  late double _remaining;
  int _segment = 0;
  Timer? _timer;

  @override
  Stream<GeoPoint> get positions => _positions.stream;
  @override
  GeoPoint get currentPosition => _current;
  @override
  DateTime? get fixAt => null;
  @override
  double? get accuracyMeters => null;
  @override
  List<GeoPoint> get route => _route;
  @override
  double get remainingRouteMeters => _remaining;
  @override
  bool get isTracking => _timer != null;

  void _reset() {
    _segment = 0;
    _current = route.first;
    _remaining = pathLength(route);
  }

  void _advance(double meters) {
    _remaining = math.max(0, _remaining - meters);
    while (meters > 0 && _segment < route.length - 1) {
      final next = route[_segment + 1];
      final distance = distanceMeters(_current, next);
      if (meters >= distance) {
        meters -= distance;
        _current = next;
        _segment++;
      } else {
        final fraction = meters / distance;
        _current = GeoPoint(
          _current.lat + (next.lat - _current.lat) * fraction,
          _current.lng + (next.lng - _current.lng) * fraction,
        );
        break;
      }
    }
    if (_segment == route.length - 1 || _remaining < 0.001) {
      _remaining = 0;
      _current = route.last;
      _timer?.cancel();
      _timer = null;
    }
    _positions.add(_current);
  }

  @override
  Future<void> startTracking() async {
    if (_positions.isClosed || isTracking) return;
    _positions.add(_current);
    if (_remaining == 0) return;
    var tick = 0;
    _timer = Timer.periodic(stepInterval, (timer) {
      final elapsed = stepInterval * (timer.tick - tick);
      tick = timer.tick;
      _advance(
        elapsed.inMicroseconds /
            Duration.microsecondsPerSecond *
            walkingMetersPerSecond,
      );
    });
  }

  @override
  Future<GeoPoint> refreshCurrentPosition() async => _current;

  @override
  Future<void> stopTracking({bool reset = true}) async {
    _timer?.cancel();
    _timer = null;
    if (reset) _reset();
  }

  @override
  Future<void> dispose() async {
    await stopTracking();
    await _positions.close();
  }
}
