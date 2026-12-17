/// Categories used to colour and filter the incident log.
enum EventLogType {
  trigger,
  alert,
  escalation,
  cloud,
  band,
  checkIn,
  journey,
  evidence,
  system,
}

/// One timestamped line in the emergency or evidence timeline.
class EventLogEntry {
  const EventLogEntry({
    required this.id,
    required this.at,
    required this.type,
    required this.message,
    this.detail,
    this.silent = false,
  });

  final String id;
  final DateTime at;
  final EventLogType type;
  final String message;
  final String? detail;
  final bool silent;
}
