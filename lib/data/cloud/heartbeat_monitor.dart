import 'dart:async';

import '../../domain/models/geo_point.dart';
import '../../domain/models/heartbeat.dart';

typedef HeartbeatSnapshotCallback = void Function(HeartbeatSnapshot snapshot);
typedef DeadManSignalCallback = void Function(DeadManSignal signal);

/// Server-side heartbeat monitor. It owns its own timer.
///
/// The phone sends heartbeats. This monitor never asks the phone to stop: when
/// the phone goes silent, the monitor keeps ticking and counts missed beats.
///
/// A missed beat is one full heartbeat interval without a heartbeat. After
/// [HeartbeatMonitor.start] sets `missedThreshold` (3 by default), it raises:
/// - [DeadManSignalKind.needsConfirmation] when no low-battery flag was seen;
/// - [DeadManSignalKind.batteryDied] when the last heartbeat flagged low battery.
///
/// One signal is raised per silence period. A new heartbeat resets missed count
/// and re-arms the signal.
class HeartbeatMonitor {
  HeartbeatMonitor({this.onSnapshot, this.onSignal, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final HeartbeatSnapshotCallback? onSnapshot;
  final DeadManSignalCallback? onSignal;
  final DateTime Function() _clock;

  Timer? _timer;
  String? _sessionId;
  DateTime? _lastHeartbeatAt;
  Duration _heartbeatInterval = const Duration(seconds: 10);
  int _missedThreshold = 3;
  int _batteryLowPercent = 10;
  int _receivedCount = 0;
  int _lastBatteryPercent = 100;
  bool _lastBatteryLow = false;
  GeoPoint? _lastLocation;
  int _reportedMissed = 0;
  bool _signalRaised = false;
  bool _running = false;

  bool get isRunning => _running;

  String? get sessionId => _sessionId;

  int get receivedCount => _receivedCount;

  /// Most recent missed count, or null when no session is running.
  int? get currentMissedCount {
    if (!_running) return null;
    return _missedAt(_clock());
  }

  /// Current snapshot, computed with the latest clock value.
  HeartbeatSnapshot? get latestSnapshot {
    if (!_running || _lastHeartbeatAt == null) return null;
    final now = _clock();
    return _buildSnapshot(now, _missedAt(now));
  }

  /// Start a new monitoring session. Any previous session is stopped first.
  void start({
    required String sessionId,
    required int batteryPercent,
    required Duration heartbeatInterval,
    required int missedThreshold,
    required int batteryLowPercent,
  }) {
    stop();
    if (heartbeatInterval <= Duration.zero) {
      throw ArgumentError.value(
        heartbeatInterval,
        'heartbeatInterval',
        'Must be greater than zero',
      );
    }
    if (missedThreshold < 1) {
      throw ArgumentError.value(
        missedThreshold,
        'missedThreshold',
        'Must be at least 1',
      );
    }

    final now = _clock();
    _sessionId = sessionId;
    _lastHeartbeatAt = now;
    _heartbeatInterval = heartbeatInterval;
    _missedThreshold = missedThreshold;
    _batteryLowPercent = batteryLowPercent;
    _receivedCount = 0;
    _lastBatteryPercent = _clampBattery(batteryPercent);
    _lastBatteryLow = _lastBatteryPercent <= _batteryLowPercent;
    _lastLocation = null;
    _reportedMissed = 0;
    _signalRaised = false;
    _running = true;

    // Check four times per heartbeat interval so detection is prompt.
    final quarterMs = heartbeatInterval.inMilliseconds ~/ 4;
    final tickMs = quarterMs < 50 ? 50 : (quarterMs > 2500 ? 2500 : quarterMs);
    _timer = Timer.periodic(Duration(milliseconds: tickMs), (_) => _tick());
    _emitSnapshot(now);
  }

  /// Record a heartbeat received from the phone. Late or unknown sessions are ignored.
  void recordHeartbeat(HeartbeatPing ping) {
    if (!_running || ping.sessionId != _sessionId) return;
    final now = _clock();
    _receivedCount++;
    _lastHeartbeatAt = now;
    _lastBatteryPercent = _clampBattery(ping.batteryPercent);
    _lastBatteryLow =
        ping.batteryLow || _lastBatteryPercent <= _batteryLowPercent;
    _lastLocation = ping.location ?? _lastLocation;
    _reportedMissed = 0;
    _signalRaised = false;
    _emitSnapshot(now);
  }

  /// Stop the monitor and clear the active session.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _running = false;
    _sessionId = null;
    _lastHeartbeatAt = null;
    _lastLocation = null;
    _receivedCount = 0;
    _reportedMissed = 0;
    _signalRaised = false;
  }

  void _tick() {
    if (!_running || _lastHeartbeatAt == null) return;
    final now = _clock();
    final missed = _missedAt(now);

    if (missed != _reportedMissed) {
      _reportedMissed = missed;
      _emitSnapshot(now, missed: missed);
    }

    if (missed >= _missedThreshold && !_signalRaised) {
      _signalRaised = true;
      onSignal?.call(
        DeadManSignal(
          sessionId: _sessionId!,
          kind: _lastBatteryLow
              ? DeadManSignalKind.batteryDied
              : DeadManSignalKind.needsConfirmation,
          at: now,
          missedHeartbeats: missed,
          lastHeartbeatAt: _lastHeartbeatAt,
          batteryPercent: _lastBatteryPercent,
          lastLocation: _lastLocation,
        ),
      );
    }
  }

  int _missedAt(DateTime now) {
    final last = _lastHeartbeatAt;
    if (last == null) return 0;
    final intervalUs = _heartbeatInterval.inMicroseconds;
    if (intervalUs <= 0) return 0;
    final elapsedUs = now.difference(last).inMicroseconds;
    if (elapsedUs < intervalUs) return 0;
    return elapsedUs ~/ intervalUs;
  }

  HeartbeatSnapshot _buildSnapshot(DateTime now, int missed) {
    return HeartbeatSnapshot(
      sessionId: _sessionId!,
      receivedCount: _receivedCount,
      missedCount: missed,
      missedThreshold: _missedThreshold,
      batteryPercent: _lastBatteryPercent,
      batteryLow: _lastBatteryLow,
      updatedAt: now,
      lastReceivedAt: _receivedCount > 0 ? _lastHeartbeatAt : null,
      lastLocation: _lastLocation,
    );
  }

  void _emitSnapshot(DateTime now, {int? missed}) {
    if (!_running) return;
    onSnapshot?.call(_buildSnapshot(now, missed ?? _missedAt(now)));
  }

  static int _clampBattery(int value) =>
      value < 0 ? 0 : (value > 100 ? 100 : value);
}
