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
    this.target,
    this.eventId,
    this.fixAt,
    this.trigger,
    this.batteryLow = false,
    this.location,
  });

  final PhoneAction action;
  final LiveIncident? target;
  final String? eventId, trigger;
  final DateTime? fixAt;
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
    this.liveIncidents,
    this.fixAt,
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
  final DateTime? fixAt;

  /// Null on the in-process demo monitor, empty when Live has no incident.
  final List<LiveIncident>? liveIncidents;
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

/// One device's incident in a server snapshot. Phone and band counters are independent.
class LiveIncident {
  const LiveIncident({
    required this.sessionId,
    required this.source,
    required this.number,
    required this.status,
    required this.trigger,
    required this.sent,
    required this.failed,
    required this.subscribers,
    this.deadline,
    this.location,
    this.fixAt,
    this.simulated = false,
    this.escalatedAt,
  });
  final String sessionId, source, status, trigger;
  final int number, sent, failed, subscribers;
  final DateTime? deadline, fixAt, escalatedAt;
  final GeoPoint? location;
  final bool simulated;
  String get id => '$sessionId:$source:$number';
  bool get band => source == 'band';
  int get tier => switch (status) {
    'tier1' => 1,
    'tier2' => 2,
    'tier3' => 3,
    _ => 0,
  };
  int get priority => tier > 0
      ? 3
      : status == 'confirming'
      ? 2
      : 1;
  String get label => band ? 'GSM band' : 'Phone';
  String get stage => tier > 0
      ? 'Server Tier $tier'
      : status == 'confirming'
      ? 'Awaiting confirmation'
      : 'Battery notice';
  String get delivery {
    if (subscribers == 0) return 'Telegram · No subscribed guardians';
    if (failed > 0) {
      return 'Telegram · $sent of $subscribers accepted, $failed failed. Retry pending.';
    }
    if (sent == 0) return 'Telegram · Awaiting delivery confirmation';
    return 'Telegram · $sent of $subscribers accepted by Telegram';
  }
}
