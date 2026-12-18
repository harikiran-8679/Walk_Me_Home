import '../models/heartbeat.dart';
import 'band_link.dart';

class CloudFailure implements Exception {
  const CloudFailure();
}

/// The backend boundary. Heartbeat monitoring belongs to this side, not the phone.
abstract class CloudService implements BandLink {
  Future<void> pairBand(String id, String code);
  Future<bool> healthy();
  int get speed;
  Future<String> guardianInvite(bool shareLocation);
  Stream<bool> get connectivity;

  /// Live view of what the server-side monitor sees.
  Stream<HeartbeatSnapshot> get heartbeatUpdates;

  /// Dead-man's switch signals raised by the server-side monitor.
  Stream<DeadManSignal> get deadManSignals;

  /// Most recent monitor snapshot, or null before the first session starts.
  HeartbeatSnapshot? get latestHeartbeat;

  /// Register a journey and start the server-side heartbeat monitor.
  Future<void> startMonitoring(MonitoringSession session);

  /// Receive a heartbeat from the phone. Unknown or old sessions are ignored.
  Future<void> recordHeartbeat(HeartbeatPing ping);

  /// Stop monitoring when a journey ends. This is never called for "phone off".
  Future<void> stopMonitoring({
    required String sessionId,
    String reason = 'journey_ended',
  });

  Future<void> dispose();
}
