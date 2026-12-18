import 'geo_point.dart';

/// Session registered with the cloud-side heartbeat monitor.
class MonitoringSession {
  const MonitoringSession({
    required this.id,
    required this.startedAt,
    required this.batteryPercent,
    required this.heartbeatInterval,
    required this.missedHeartbeatThreshold,
    required this.batteryLowPercent,
  });

  final String id;
  final DateTime startedAt;
  final int batteryPercent;
  final Duration heartbeatInterval;
  final int missedHeartbeatThreshold;
  final int batteryLowPercent;
}

enum PhoneAction { heartbeat, confirm, help, resolve, sos }

/// One heartbeat sent by the phone to the cloud monitor.
class HeartbeatPing {
  const HeartbeatPing({
    required this.sessionId,
    required this.batteryPercent,
    this.action = PhoneAction.heartbeat,
    this.batteryLow = false,
    this.location,
  });

  final PhoneAction action;
  final String sessionId;
  final int batteryPercent;

  /// True when the device has flagged low battery (10% or less) before going offline.
  final bool batteryLow;
  final GeoPoint? location;
}

/// A snapshot of what the cloud monitor sees. Kept for the UI and metrics.
class HeartbeatSnapshot {
  const HeartbeatSnapshot({
    required this.sessionId,
    required this.receivedCount,
    required this.missedCount,
    required this.missedThreshold,
    required this.batteryPercent,
    required this.batteryLow,
    required this.updatedAt,
    this.lastReceivedAt,
    this.lastLocation,
  });

  final String sessionId;

  /// Total heartbeats received in this monitoring session.
  final int receivedCount;

  /// Consecutive expected heartbeats not received. Resets to zero on a heartbeat.
  final int missedCount;
  final int missedThreshold;
  final int batteryPercent;
  final bool batteryLow;
  final DateTime updatedAt;
  final DateTime? lastReceivedAt;
  final GeoPoint? lastLocation;
}

/// Why the cloud monitor raised a dead-man's switch signal.
enum DeadManSignalKind {
  /// No heartbeat and no low-battery flag: ask "Are you OK?" then escalate.
  needsConfirmation,

  /// Low battery was flagged before silence: notify guardians only, no alarm.
  batteryDied,
}

/// Event emitted by the cloud monitor; the phone never decides this on its own.
class DeadManSignal {
  const DeadManSignal({
    required this.sessionId,
    required this.kind,
    required this.at,
    this.confirmRemaining,
    this.bandButton,
    this.fromBand = false,
    required this.missedHeartbeats,
    required this.lastHeartbeatAt,
    required this.batteryPercent,
    this.lastLocation,
  });

  final String sessionId;
  final DeadManSignalKind kind;
  final DateTime at;
  final Duration? confirmRemaining;
  final String? bandButton;
  final bool fromBand;
  final int missedHeartbeats;
  final DateTime? lastHeartbeatAt;
  final int batteryPercent;
  final GeoPoint? lastLocation;
}
