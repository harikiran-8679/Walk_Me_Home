import 'dart:async';

import '../../domain/models/heartbeat.dart';
import '../../domain/models/wearable_status.dart';
import '../../domain/services/cloud_service.dart';
import 'heartbeat_monitor.dart';

/// Local stand-in for the backend.
///
/// [HeartbeatMonitor] runs inside this class with its own timer. Simulating
/// "phone switched off" stops heartbeats from the phone, not this monitor.
class MockCloud implements CloudService {
  MockCloud({DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _monitor = HeartbeatMonitor(
      clock: _clock,
      onSnapshot: _handleSnapshot,
      onSignal: _handleSignal,
    );
  }

  final DateTime Function() _clock;
  late final HeartbeatMonitor _monitor;

  final StreamController<HeartbeatSnapshot> _heartbeatUpdates =
      StreamController<HeartbeatSnapshot>.broadcast();
  final StreamController<DeadManSignal> _deadManSignals =
      StreamController<DeadManSignal>.broadcast();

  String? _activeSessionId;
  HeartbeatSnapshot? _latestHeartbeat;

  @override
  Future<bool> healthy() async => true;
  @override
  Future<void> pairBand(String id, String code) => throw const CloudFailure();
  @override
  WearableStatus get currentStatus =>
      const WearableStatus(connection: BandConnection.disconnected);
  @override
  Stream<WearableStatus> get status => const Stream.empty();
  @override
  int get speed => 1;
  @override
  Future<String> guardianInvite(bool shareLocation) =>
      throw const CloudFailure();
  @override
  Stream<bool> get connectivity => const Stream.empty();

  HeartbeatMonitor get monitor => _monitor;

  @override
  Stream<HeartbeatSnapshot> get heartbeatUpdates => _heartbeatUpdates.stream;

  @override
  Stream<DeadManSignal> get deadManSignals => _deadManSignals.stream;

  @override
  HeartbeatSnapshot? get latestHeartbeat => _latestHeartbeat;

  @override
  Future<void> startMonitoring(MonitoringSession session) async {
    if (_heartbeatUpdates.isClosed) return;
    _monitor.stop();
    _activeSessionId = session.id;
    _latestHeartbeat = null;
    _monitor.start(
      sessionId: session.id,
      batteryPercent: session.batteryPercent,
      heartbeatInterval: session.heartbeatInterval,
      missedThreshold: session.missedHeartbeatThreshold,
      batteryLowPercent: session.batteryLowPercent,
    );
  }

  @override
  Future<void> recordHeartbeat(HeartbeatPing ping) async {
    if (_heartbeatUpdates.isClosed) return;
    if (_activeSessionId == null || ping.sessionId != _activeSessionId) return;
    _monitor.recordHeartbeat(ping);
  }

  @override
  Future<void> stopMonitoring({
    required String sessionId,
    String reason = 'journey_ended',
  }) async {
    if (_activeSessionId != sessionId) return;
    _monitor.stop();
    _activeSessionId = null;
  }

  @override
  Future<void> dispose() async {
    _monitor.stop();
    _activeSessionId = null;
    if (!_heartbeatUpdates.isClosed) await _heartbeatUpdates.close();
    if (!_deadManSignals.isClosed) await _deadManSignals.close();
  }

  void _handleSnapshot(HeartbeatSnapshot snapshot) {
    _latestHeartbeat = snapshot;
    if (!_heartbeatUpdates.isClosed) _heartbeatUpdates.add(snapshot);
  }

  void _handleSignal(DeadManSignal signal) {
    if (!_deadManSignals.isClosed) _deadManSignals.add(signal);
  }
}
