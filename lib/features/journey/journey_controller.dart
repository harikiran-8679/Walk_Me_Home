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
import '../demo_panel/demo_metrics.dart';

/// Active journey state shown by the journey screen and the home card.
class JourneyState {
  const JourneyState({
    this.journey,
    this.position,
    this.route = const [],
    this.routeIndex = 0,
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
  final int routeIndex;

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
    int? routeIndex,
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
      routeIndex: routeIndex ?? this.routeIndex,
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
  double _totalMeters = 0;

  @override
  JourneyState build() {
    final wearable = ref.watch(wearableServiceProvider);
    final status = wearable.currentStatus;

    unawaited(_bandStatusSub?.cancel());
    _bandStatusSub = wearable.status.listen(_onBandStatus);

    ref.onDispose(() {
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
    required int expectedMinutes,
  }) async {
    if (state.isActive) return false;
    final trimmed = destination.trim();
    if (trimmed.isEmpty || expectedMinutes <= 0) return false;

    final config = ref.read(safetyConfigProvider);
    _config = config;

    final now = DateTime.now();
    final journey = Journey(
      id: _uuid.v4(),
      destination: trimmed,
      expectedMinutes: expectedMinutes,
      startedAt: now,
    );

    final location = ref.read(locationServiceProvider);
    final cloud = ref.read(cloudServiceProvider);
    final bandStatus = ref.read(wearableServiceProvider).currentStatus;
    final bandBattery = bandStatus.batteryPercent ?? 100;

    _stopTimers();
    await _positionsSub?.cancel();
    _route = List<GeoPoint>.of(location.route);
    _totalMeters = _routeLength(_route);
    _positionsSub = location.positions.listen(_onPosition);

    final startPoint =
        location.currentPosition ?? (_route.isNotEmpty ? _route.first : null);

    state = JourneyState(
      journey: journey,
      position: startPoint,
      route: _route,
      routeIndex: 0,
      remaining: Duration(minutes: expectedMinutes),
      heartbeatsSent: 0,
      bandConnected: bandStatus.isConnected,
      batteryPercent: bandBattery,
      bandLinkLost: !bandStatus.isConnected,
      monitoring: false,
      phoneSilent: false,
      checkIns: const [],
      log: [
        _entry(
          EventLogType.journey,
          'Journey started to $trimmed. Expected $expectedMinutes min.',
        ),
      ],
    );

    await location.startTracking();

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

    _heartbeatTimer = Timer.periodic(
      config.heartbeatInterval,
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
          '${config.heartbeatInterval.inSeconds} s, '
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
    if (journey == null || !journey.isActive) return false;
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
      await ref.read(locationServiceProvider).stopTracking();
      await cancelling;
      return true;
    }

    final SafetyConfig config = _config ?? ref.read(safetyConfigProvider);
    final location = ref.read(locationServiceProvider);
    _positionsSub = location.positions.listen(_onPosition);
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

    _stopTimers();
    await _positionsSub?.cancel();
    _positionsSub = null;

    await ref.read(locationServiceProvider).stopTracking();
    await ref
        .read(cloudServiceProvider)
        .stopMonitoring(sessionId: journey.id, reason: reason);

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
        ref.read(wearableServiceProvider).currentStatus.batteryPercent ??
        state.batteryPercent;
    final point =
        state.position ?? ref.read(locationServiceProvider).currentPosition;

    await ref
        .read(cloudServiceProvider)
        .recordHeartbeat(
          HeartbeatPing(
            sessionId: journey.id,
            batteryPercent: battery,
            batteryLow: battery <= config.batteryLowPercent,
            location: point,
          ),
        );

    final current = state.journey;
    if (current != null && current.id == journey.id && current.isActive) {
      state = state.copyWith(heartbeatsSent: state.heartbeatsSent + 1);
      ref.read(demoMetricsProvider.notifier).recordHeartbeatSent();
    }
  }

  void _onPosition(GeoPoint point) {
    final journey = state.journey;
    if (journey == null || !journey.isActive) return;

    final index = _nearestIndex(point);
    final remainingMeters = _remainingMeters(index);
    final fraction = _totalMeters <= 0
        ? 1.0
        : (remainingMeters / _totalMeters).clamp(0.0, 1.0);
    final expectedSeconds = journey.expectedMinutes * 60;
    final remaining = Duration(seconds: (expectedSeconds * fraction).round());
    final atDestination = _route.isNotEmpty && index >= _route.length - 1;

    state = state.copyWith(
      position: point,
      routeIndex: index,
      remaining: atDestination ? Duration.zero : remaining,
      atDestination: atDestination,
    );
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

  int _nearestIndex(GeoPoint point) {
    if (_route.isEmpty) return 0;
    var bestIndex = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < _route.length; i++) {
      final distance = distanceMeters(point, _route[i]);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  double _routeLength(List<GeoPoint> route) {
    var total = 0.0;
    for (var i = 0; i < route.length - 1; i++) {
      total += distanceMeters(route[i], route[i + 1]);
    }
    return total;
  }

  double _remainingMeters(int fromIndex) {
    if (_route.length < 2 || fromIndex >= _route.length - 1) return 0;
    var total = 0.0;
    for (var i = fromIndex; i < _route.length - 1; i++) {
      total += distanceMeters(_route[i], _route[i + 1]);
    }
    return total;
  }
}
