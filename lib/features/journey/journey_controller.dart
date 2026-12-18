import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../core/utils/geo_math.dart';
import '../../domain/models/event_log.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/heartbeat.dart';
import '../../domain/models/journey.dart';
import '../../domain/models/wearable_status.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/cloud_service.dart';
import '../demo_panel/demo_metrics.dart';

/// Active journey state shown by the journey screen and the home card.
class JourneyState {
  const JourneyState({
    this.journey,
    this.position,
    this.route = const [],
    this.metersLeft = 0,
    this.initialMeters = 0,
    this.accuracy,
    this.locationError,
    this.live = false,
    this.remaining,
    this.atDestination = false,
    this.checkInDue = false,
    this.checkIns = const [],
    this.heartbeatsSent = 0,
    this.bandConnected = true,
    this.batteryPercent = 100,
    this.bandLinkLost = false,
    this.monitoring = false,
    this.phoneSilent = false,
    this.log = const [],
  });

  final Journey? journey;

  /// Latest phone position from [LocationService].
  final GeoPoint? position;

  /// Planned route points for the map, from [LocationService].
  final List<GeoPoint> route;
  final double metersLeft;
  final double initialMeters;
  final double? accuracy;
  final LocationFailure? locationError;
  final bool live;

  /// Time left until arrival, based on how much of the route is left.
  final Duration? remaining;
  final bool atDestination;
  final bool checkInDue;
  final List<DateTime> checkIns;
  final int heartbeatsSent;
  final bool bandConnected;
  final int batteryPercent;
  final bool bandLinkLost;

  /// True while the cloud heartbeat monitor is registered for this journey.
  final bool monitoring;

  /// True while the demo phone-off switch stops heartbeats.
  /// The cloud monitor keeps running.
  final bool phoneSilent;
  final List<EventLogEntry> log;

  bool get isActive => journey?.isActive ?? false;

  JourneyState copyWith({
    Journey? journey,
    GeoPoint? position,
    List<GeoPoint>? route,
    double? metersLeft,
    double? accuracy,
    LocationFailure? locationError,
    bool clearLocationError = false,
    Duration? remaining,
    bool? atDestination,
    bool? checkInDue,
    List<DateTime>? checkIns,
    int? heartbeatsSent,
    bool? bandConnected,
    int? batteryPercent,
    bool? bandLinkLost,
    bool? monitoring,
    bool? phoneSilent,
    List<EventLogEntry>? log,
  }) {
    return JourneyState(
      journey: journey ?? this.journey,
      position: position ?? this.position,
      route: route ?? this.route,
      metersLeft: metersLeft ?? this.metersLeft,
      initialMeters: initialMeters,
      accuracy: accuracy ?? this.accuracy,
      locationError: clearLocationError
          ? null
          : locationError ?? this.locationError,
      live: live,
      remaining: remaining ?? this.remaining,
      atDestination: atDestination ?? this.atDestination,
      checkInDue: checkInDue ?? this.checkInDue,
      checkIns: checkIns ?? this.checkIns,
      heartbeatsSent: heartbeatsSent ?? this.heartbeatsSent,
      bandConnected: bandConnected ?? this.bandConnected,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      bandLinkLost: bandLinkLost ?? this.bandLinkLost,
      monitoring: monitoring ?? this.monitoring,
      phoneSilent: phoneSilent ?? this.phoneSilent,
      log: log ?? this.log,
    );
  }
}

/// Owns the active journey: cloud monitoring, heartbeats, location, ETA,
/// check-ins, and the band link warnings.
final journeyControllerProvider =
    NotifierProvider<JourneyController, JourneyState>(JourneyController.new);

class JourneyController extends Notifier<JourneyState> {
  final Uuid _uuid = const Uuid();

  StreamSubscription<GeoPoint>? _positionsSub;
  StreamSubscription<WearableStatus>? _bandStatusSub;
  Timer? _heartbeatTimer;
  Timer? _checkInTimer;

  SafetyConfig? _config;
  SafetyConfig? get monitorConfig => state.monitoring ? _config : null;
  List<GeoPoint> _route = const [];
  bool _starting = false;

  @override
  JourneyState build() {
    // An ended demo walk must never become a live journey's last position.
    ref.watch(appModeProvider);
    final wearable = ref.watch(bandLinkProvider);
    final status = wearable.currentStatus;

    unawaited(_bandStatusSub?.cancel());
    _bandStatusSub = wearable.status.listen(_onBandStatus);

    final connectivity = ref.watch(cloudServiceProvider).connectivity.listen((
      ok,
    ) {
      if (state.isActive) {
        ref.read(backendOfflineProvider.notifier).setOffline(!ok);
      }
    });
    ref.onDispose(() {
      unawaited(connectivity.cancel());
      _stopTimers();
      unawaited(_positionsSub?.cancel());
      unawaited(_bandStatusSub?.cancel());
    });

    return JourneyState(
      bandConnected: status.isConnected,
      batteryPercent: status.batteryPercent ?? 100,
      bandLinkLost: !status.isConnected,
    );
  }

  /// Start a journey, register the cloud monitor, and begin sending heartbeats.
  Future<bool> startJourney({
    required String destination,
    GeoPoint? target,
  }) async {
    if (_starting || state.isActive || destination.trim().isEmpty) return false;
    final live = ref.read(appModeProvider) == AppMode.live;
    if (live &&
        (target == null ||
            !(target.lat.abs() <= 90 && target.lng.abs() <= 180))) {
      return false;
    }
    _starting = true;
    try {
      return await _start(destination.trim(), live ? target : null);
    } finally {
      _starting = false;
    }
  }

  Future<bool> _start(String trimmed, GeoPoint? target) async {
    final config = ref.read(safetyConfigProvider);
    final location = ref.read(locationServiceProvider);
    final cloud = ref.read(cloudServiceProvider);
    await location.startTracking();
    if (!ref.mounted || location != ref.read(locationServiceProvider)) {
      await location.stopTracking();
      return false;
    }
    final startPoint = location.currentPosition;
    if (startPoint == null || (target == null && location.route.isEmpty)) {
      await location.stopTracking();
      throw LocationFailure.unavailable;
    }
    _config = config;
    _route = target == null ? location.route : [startPoint, target];
    final meters = target == null
        ? pathLength(_route)
        : distanceMeters(startPoint, target);
    final now = DateTime.now();
    final journey = Journey(
      id: _uuid.v4(),
      destination: trimmed,
      target: _route.last,
      startedAt: now,
    );
    final bandStatus = ref.read(bandLinkProvider).currentStatus;
    final bandBattery = bandStatus.batteryPercent ?? 100;
    _stopTimers();
    try {
      await cloud.startMonitoring(
        MonitoringSession(
          id: journey.id,
          startedAt: now,
          batteryPercent: bandBattery,
          heartbeatInterval: config.heartbeatInterval,
          missedHeartbeatThreshold: config.missedHeartbeatThreshold,
          batteryLowPercent: config.batteryLowPercent,
        ),
      );
    } on CloudFailure {
      await location.stopTracking();
      if (ref.mounted) {
        ref.read(backendOfflineProvider.notifier).setOffline(true);
      }
      rethrow;
    }
    if (!ref.mounted || cloud != ref.read(cloudServiceProvider)) return false;
    state = JourneyState(
      live: target != null,
      journey: journey,
      position: startPoint,
      route: _route,
      metersLeft: meters,
      initialMeters: meters,
      remaining: walkingTime(meters),
      atDestination:
          distanceMeters(startPoint, _route.last) <= arrivalRadiusMeters,
      accuracy: location.accuracyMeters,
      bandConnected: bandStatus.isConnected,
      batteryPercent: bandBattery,
      bandLinkLost: !bandStatus.isConnected,
      log: [
        _entry(
          EventLogType.journey,
          'Journey started to $trimmed. ${formatDistance(meters)} away.',
        ),
      ],
    );
    _positionsSub = location.positions.listen(
      _onPosition,
      onError: _locationError,
    );

    _heartbeatTimer = Timer.periodic(
      config.heartbeatInterval ~/ cloud.speed,
      (_) => unawaited(_sendHeartbeat()),
    );
    _checkInTimer = Timer.periodic(
      config.journeyCheckInInterval,
      (_) => _markCheckInDue(),
    );

    state = state.copyWith(
      monitoring: true,
      log: [
        ...state.log,
        _entry(
          EventLogType.cloud,
          'Cloud monitor running. Heartbeat every '
          '${config.heartbeatInterval.inSeconds ~/ cloud.speed} s, '
          '${config.missedHeartbeatThreshold} misses trigger a check.',
        ),
      ],
    );

    await _sendHeartbeat();
    return true;
  }

  /// Demo phone-off switch. Phone off stops heartbeats and location updates,
  /// but the cloud monitor keeps running. Phone on resumes them.
  Future<bool> setPhoneSilent(bool silent) async {
    final journey = state.journey;
    if (journey == null || !journey.isActive || state.live) return false;
    if (silent == state.phoneSilent) return true;

    if (silent) {
      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;
      _checkInTimer?.cancel();
      _checkInTimer = null;
      state = state.copyWith(
        phoneSilent: true,
        checkInDue: false,
        log: [
          ...state.log,
          _entry(
            EventLogType.system,
            'Demo: phone switched off. Heartbeats stopped. The cloud monitor '
            'keeps running.',
          ),
        ],
      );
      // Detach before awaiting so a quick restart keeps its new subscription.
      final cancelling = _positionsSub?.cancel();
      _positionsSub = null;
      await ref.read(locationServiceProvider).stopTracking(reset: false);
      await cancelling;
      return true;
    }

    final SafetyConfig config = _config ?? ref.read(safetyConfigProvider);
    final location = ref.read(locationServiceProvider);
    _positionsSub = location.positions.listen(
      _onPosition,
      onError: _locationError,
    );
    await location.startTracking();
    _heartbeatTimer = Timer.periodic(
      config.heartbeatInterval,
      (_) => unawaited(_sendHeartbeat()),
    );
    _checkInTimer = Timer.periodic(
      config.journeyCheckInInterval,
      (_) => _markCheckInDue(),
    );
    state = state.copyWith(
      phoneSilent: false,
      log: [
        ...state.log,
        _entry(
          EventLogType.system,
          'Demo: phone switched back on. Heartbeats resumed.',
        ),
      ],
    );
    await _sendHeartbeat();
    return true;
  }

  /// The walker confirms they are safe. Sends a heartbeat right away.
  Future<void> checkIn() async {
    final journey = state.journey;
    if (journey == null || !journey.isActive || state.phoneSilent) return;
    final now = DateTime.now();
    state = state.copyWith(
      checkInDue: false,
      checkIns: [...state.checkIns, now],
      log: [
        ...state.log,
        _entry(EventLogType.checkIn, 'Checked in: I am safe.'),
      ],
    );
    await _sendHeartbeat();
  }

  /// End the journey because the walker arrived.
  Future<void> arriveSafely() => _endJourney(
    JourneyStatus.completed,
    'arrived_safely',
    'Arrived safely. Journey ended and the cloud monitor stopped.',
  );

  /// End the journey without arriving.
  Future<void> endJourney() => _endJourney(
    JourneyStatus.endedByUser,
    'ended_by_user',
    'Journey ended by the user.',
  );

  Future<void> _endJourney(
    JourneyStatus status,
    String reason,
    String message,
  ) async {
    final journey = state.journey;
    if (journey == null || !journey.isActive) return;

    try {
      await ref
          .read(cloudServiceProvider)
          .stopMonitoring(sessionId: journey.id, reason: reason);
    } on CloudFailure {
      ref.read(backendOfflineProvider.notifier).setOffline(true);
      return;
    }
    if (!ref.mounted || state.journey?.id != journey.id || !state.isActive) {
      return;
    }
    ref.read(backendOfflineProvider.notifier).setOffline(false);
    _stopTimers();
    await _positionsSub?.cancel();
    _positionsSub = null;

    await ref.read(locationServiceProvider).stopTracking();

    final endedAt = DateTime.now();
    state = state.copyWith(
      journey: journey.copyWith(
        status: status,
        endedAt: endedAt,
        endReason: reason,
      ),
      monitoring: false,
      phoneSilent: false,
      checkInDue: false,
      atDestination: false,
      remaining: Duration.zero,
      log: [...state.log, _entry(EventLogType.journey, message)],
    );
  }

  Future<void> _sendHeartbeat() async {
    final journey = state.journey;
    final config = _config;
    if (journey == null || !journey.isActive) return;
    if (config == null || !state.monitoring) return;
    if (state.phoneSilent) return;

    final battery =
        ref.read(bandLinkProvider).currentStatus.batteryPercent ??
        state.batteryPercent;
    final point =
        state.position ?? ref.read(locationServiceProvider).currentPosition;

    try {
      await ref
          .read(cloudServiceProvider)
          .recordHeartbeat(
            HeartbeatPing(
              sessionId: journey.id,
              batteryPercent: battery,
              batteryLow: battery <= config.batteryLowPercent,
              location: point,
              fixAt: ref.read(locationServiceProvider).fixAt,
            ),
          );
    } on CloudFailure {
      if (ref.mounted) {
        ref.read(backendOfflineProvider.notifier).setOffline(true);
      }
      return;
    }
    if (!ref.mounted) return;
    final current = state.journey;
    if (current != null && current.id == journey.id && current.isActive) {
      state = state.copyWith(heartbeatsSent: state.heartbeatsSent + 1);
      ref.read(demoMetricsProvider.notifier).recordHeartbeatSent();
    }
  }

  void _onPosition(GeoPoint point) {
    final journey = state.journey;
    if (journey == null || !journey.isActive || state.phoneSilent) return;

    final source = ref.read(locationServiceProvider);
    final direct = distanceMeters(point, journey.target);
    final meters = state.live ? direct : source.remainingRouteMeters ?? direct;
    state = state.copyWith(
      position: point,
      metersLeft: meters,
      accuracy: source.accuracyMeters,
      remaining: walkingTime(meters),
      atDestination: direct <= arrivalRadiusMeters,
      clearLocationError: true,
    );
  }

  void _locationError(Object error) {
    if (!ref.mounted || !state.isActive) return;
    state = state.copyWith(
      locationError: error is LocationFailure
          ? error
          : LocationFailure.unavailable,
      atDestination: false,
    );
  }

  Future<void> retryLocation() async {
    if (!state.live || !state.isActive) return;
    final source = ref.read(locationServiceProvider);
    try {
      await source.startTracking();
    } on LocationFailure catch (failure) {
      _locationError(failure);
    }
  }

  void _onBandStatus(WearableStatus status) {
    state = state.copyWith(
      bandConnected: status.isConnected,
      batteryPercent: status.batteryPercent ?? state.batteryPercent,
      bandLinkLost: !status.isConnected,
    );
  }

  void _markCheckInDue() {
    if (!state.isActive || state.checkInDue) return;
    state = state.copyWith(checkInDue: true);
  }

  void _stopTimers() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _checkInTimer?.cancel();
    _checkInTimer = null;
  }

  EventLogEntry _entry(EventLogType type, String message) {
    return EventLogEntry(
      id: _uuid.v4(),
      at: DateTime.now(),
      type: type,
      message: message,
    );
  }
}
