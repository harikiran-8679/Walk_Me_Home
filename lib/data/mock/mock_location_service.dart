import 'dart:async';

import '../../domain/models/geo_point.dart';
import '../../domain/services/location_service.dart';

/// Simulated GPS along a fixed 12-point route in Hyderabad: Koti to Charminar.
///
/// The route belongs to this mock, behind [LocationService]. Features read the
/// route through the interface, never from a feature file or a demo constant.
class MockLocationService implements LocationService {
  MockLocationService({this.stepInterval = const Duration(seconds: 2)});

  final Duration stepInterval;

  static const List<GeoPoint> _demoRoute = [
    GeoPoint(17.3850, 78.4867), // Koti
    GeoPoint(17.3838, 78.4846),
    GeoPoint(17.3822, 78.4820),
    GeoPoint(17.3801, 78.4793),
    GeoPoint(17.3780, 78.4768),
    GeoPoint(17.3757, 78.4749),
    GeoPoint(17.3733, 78.4735),
    GeoPoint(17.3709, 78.4728),
    GeoPoint(17.3686, 78.4730),
    GeoPoint(17.3663, 78.4734),
    GeoPoint(17.3640, 78.4740),
    GeoPoint(17.3616, 78.4747), // Charminar
  ];

  final StreamController<GeoPoint> _positions =
      StreamController<GeoPoint>.broadcast();

  Timer? _timer;
  int _index = 0;
  GeoPoint _current = _demoRoute.first;

  @override
  Stream<GeoPoint> get positions => _positions.stream;

  @override
  GeoPoint? get currentPosition => _current;

  @override
  List<GeoPoint> get route => List<GeoPoint>.unmodifiable(_demoRoute);

  @override
  bool get isTracking => _timer != null;

  @override
  Future<void> startTracking() async {
    if (_positions.isClosed) return;
    _timer?.cancel();
    _index = 0;
    _current = _demoRoute.first;
    _positions.add(_current);

    _timer = Timer.periodic(stepInterval, (_) {
      if (_index >= _demoRoute.length - 1) {
        _stopTimer();
        return;
      }
      _index++;
      _current = _demoRoute[_index];
      if (!_positions.isClosed) _positions.add(_current);
      if (_index >= _demoRoute.length - 1) _stopTimer();
    });
  }

  @override
  Future<GeoPoint?> refreshCurrentPosition() async => _current;

  @override
  Future<void> stopTracking() async {
    _stopTimer();
    _index = 0;
    _current = _demoRoute.first;
  }

  @override
  Future<void> dispose() async {
    _stopTimer();
    if (!_positions.isClosed) await _positions.close();
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }
}
