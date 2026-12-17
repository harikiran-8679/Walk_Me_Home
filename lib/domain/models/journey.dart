/// Lifecycle of a journey.
enum JourneyStatus { active, completed, endedByUser, emergency }

/// A journey plan and its current status.
class Journey {
  const Journey({
    required this.id,
    required this.destination,
    required this.expectedMinutes,
    required this.startedAt,
    this.status = JourneyStatus.active,
    this.endedAt,
    this.endReason,
  });

  final String id;
  final String destination;
  final int expectedMinutes;
  final DateTime startedAt;
  final JourneyStatus status;
  final DateTime? endedAt;
  final String? endReason;

  bool get isActive => status == JourneyStatus.active;

  DateTime get expectedArrivalAt =>
      startedAt.add(Duration(minutes: expectedMinutes));

  Journey copyWith({
    String? id,
    String? destination,
    int? expectedMinutes,
    DateTime? startedAt,
    JourneyStatus? status,
    DateTime? endedAt,
    String? endReason,
  }) {
    return Journey(
      id: id ?? this.id,
      destination: destination ?? this.destination,
      expectedMinutes: expectedMinutes ?? this.expectedMinutes,
      startedAt: startedAt ?? this.startedAt,
      status: status ?? this.status,
      endedAt: endedAt ?? this.endedAt,
      endReason: endReason ?? this.endReason,
    );
  }
}
