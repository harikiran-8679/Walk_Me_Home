import 'dart:async';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';

import '../../domain/models/geo_point.dart';
import '../../domain/services/location_service.dart';

class GeolocatorLocationService implements LocationService {
  GeolocatorLocationService({GeolocatorPlatform? platform})
    : _gps = platform ?? GeolocatorPlatform.instance;

  final GeolocatorPlatform _gps;
  final _updates = StreamController<GeoPoint>.broadcast();
  StreamSubscription<Position>? _subscription;
  Position? _fix;
  int _generation = 0;

  @override
  Stream<GeoPoint> get positions => _updates.stream;
  @override
  GeoPoint? get currentPosition =>
      _fix == null ? null : GeoPoint(_fix!.latitude, _fix!.longitude);
  @override
  DateTime? get fixAt => _fix?.timestamp;
  @override
  double? get accuracyMeters => _fix?.accuracy;
  @override
  List<GeoPoint> get route => const [];
  @override
  double? get remainingRouteMeters => null;
  @override
  bool get isTracking => _subscription != null;

  Future<void> _permission() async {
    if (!await _gps.isLocationServiceEnabled()) throw LocationFailure.disabled;
    var permission = await _gps.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await _gps.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw LocationFailure.blocked;
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      throw LocationFailure.denied;
    }
  }

  LocationFailure _failure(Object error) => switch (error) {
    LocationFailure failure => failure,
    TimeoutException() => LocationFailure.timeout,
    LocationServiceDisabledException() => LocationFailure.disabled,
    PermissionDeniedException() => LocationFailure.denied,
    _ => LocationFailure.unavailable,
  };

  GeoPoint _accept(Position position) {
    if (!position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > 30 ||
        !(position.latitude.abs() <= 90) ||
        !(position.longitude.abs() <= 180)) {
      throw LocationFailure.inaccurate;
    }
    if (DateTime.now().difference(position.timestamp).abs() >
            const Duration(seconds: 30) ||
        (_fix != null && position.timestamp.isBefore(_fix!.timestamp))) {
      throw LocationFailure.timeout;
    }
    _fix = position;
    return currentPosition!;
  }

  @override
  Future<GeoPoint> refreshCurrentPosition() async {
    try {
      await _permission();
      final fix = await _gps
          .getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 15),
            ),
          )
          .timeout(const Duration(seconds: 16));
      return _accept(fix);
    } catch (error) {
      throw _failure(error);
    }
  }

  @override
  Future<void> startTracking() async {
    await stopTracking(reset: false);
    final generation = _generation;
    final first = await refreshCurrentPosition();
    if (generation != _generation || _updates.isClosed) return;
    if (Platform.isAndroid) {
      try {
        await AndroidFlutterLocalNotificationsPlugin()
            .requestNotificationsPermission();
      } on MissingPluginException {
        // No notification plugin on a headless test engine.
      } on PlatformException {
        // Android still allows the foreground service if notifications are denied.
      }
    }
    if (generation != _generation || _updates.isClosed) return;
    _updates.add(first);
    try {
      _subscription = _gps
          .getPositionStream(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              intervalDuration: const Duration(seconds: 5),
              foregroundNotificationConfig: const ForegroundNotificationConfig(
                notificationTitle: 'Walk Me Home • Live journey',
                notificationText:
                    'Location and safety heartbeats active. Tap to return.',
                notificationChannelName: 'Live journeys',
                setOngoing: true,
                enableWakeLock: true,
              ),
            ),
          )
          .timeout(const Duration(seconds: 30))
          .listen(
            (position) {
              if (generation != _generation) return;
              try {
                _updates.add(_accept(position));
              } on LocationFailure catch (failure) {
                _updates.addError(failure);
              }
            },
            onError: (Object error) {
              if (generation == _generation) _updates.addError(_failure(error));
            },
            onDone: () {
              if (generation != _generation) return;
              _subscription = null;
              _updates.addError(LocationFailure.unavailable);
            },
          );
    } catch (error) {
      throw _failure(error);
    }
  }

  @override
  Future<void> stopTracking({bool reset = true}) async {
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    if (reset) _fix = null;
    await subscription?.cancel();
  }

  @override
  Future<void> dispose() async {
    await stopTracking();
    await _updates.close();
  }
}
