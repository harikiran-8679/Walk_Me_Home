import 'geo_point.dart';

/// Lifecycle of a journey.
enum JourneyStatus { active, completed, endedByUser, emergency }

/// A journey plan and its current status.
class Journey {
  const Journey({
    required this.id,
    required this.destination,
    required this.target,
    required this.startedAt,
    this.status = JourneyStatus.active,
    this.endedAt,
    this.endReason,
  });

  final String id;
  final String destination;
  final GeoPoint target;
  final DateTime startedAt;
  final JourneyStatus status;
  final DateTime? endedAt;
  final String? endReason;

  bool get isActive => status == JourneyStatus.active;

  Journey copyWith({
    String? id,
    String? destination,
    GeoPoint? target,
    DateTime? startedAt,
    JourneyStatus? status,
    DateTime? endedAt,
    String? endReason,
  }) {
    return Journey(
      id: id ?? this.id,
      destination: destination ?? this.destination,
      target: target ?? this.target,
      startedAt: startedAt ?? this.startedAt,
      status: status ?? this.status,
      endedAt: endedAt ?? this.endedAt,
      endReason: endReason ?? this.endReason,
    );
  }
}
