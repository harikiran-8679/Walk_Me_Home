import 'alert.dart';
import 'event_log.dart';
import 'geo_point.dart';

/// Follow-up progress for the evidence and status tracker.
enum FollowUpStage { reported, policeNotified, firRegistered, followUp }

extension FollowUpStageX on FollowUpStage {
  String get label => switch (this) {
    FollowUpStage.reported => 'Reported',
    FollowUpStage.policeNotified => 'Police notified',
    FollowUpStage.firRegistered => 'FIR registered',
    FollowUpStage.followUp => 'Follow-up',
  };

  int get stepIndex => index;
}

/// The permanent record of an emergency. Trip paths are not stored here.
class Incident {
  const Incident({
    required this.id,
    required this.kind,
    required this.trigger,
    required this.startedAt,
    this.endedAt,
    this.silent = false,
    this.destination,
    this.location,
    this.audioClipLabel = 'Audio clip (simulated)',
    this.liveLinkLabel = 'Live location link (simulated)',
    this.tiersActivated = const [],
    this.dispatches = const [],
    this.log = const [],
    this.followUpStage = FollowUpStage.reported,
    this.summary = '',
    this.heartbeatsSent = 0,
    this.missedHeartbeats = 0,
  });

  final String id;
  final AlertKind kind;
  final AlertTrigger trigger;
  final DateTime startedAt;
  final DateTime? endedAt;
  final bool silent;
  final String? destination;
  final GeoPoint? location;
  final String audioClipLabel;
  final String liveLinkLabel;
  final List<EscalationTier> tiersActivated;
  final List<AlertDispatch> dispatches;
  final List<EventLogEntry> log;
  final FollowUpStage followUpStage;
  final String summary;
  final int heartbeatsSent;
  final int missedHeartbeats;

  bool get isActive => endedAt == null;

  Incident copyWith({
    AlertKind? kind,
    AlertTrigger? trigger,
    DateTime? endedAt,
    bool? silent,
    String? destination,
    GeoPoint? location,
    String? audioClipLabel,
    String? liveLinkLabel,
    List<EscalationTier>? tiersActivated,
    List<AlertDispatch>? dispatches,
    List<EventLogEntry>? log,
    FollowUpStage? followUpStage,
    String? summary,
    int? heartbeatsSent,
    int? missedHeartbeats,
  }) {
    return Incident(
      id: id,
      kind: kind ?? this.kind,
      trigger: trigger ?? this.trigger,
      startedAt: startedAt,
      endedAt: endedAt ?? this.endedAt,
      silent: silent ?? this.silent,
      destination: destination ?? this.destination,
      location: location ?? this.location,
      audioClipLabel: audioClipLabel ?? this.audioClipLabel,
      liveLinkLabel: liveLinkLabel ?? this.liveLinkLabel,
      tiersActivated: tiersActivated ?? this.tiersActivated,
      dispatches: dispatches ?? this.dispatches,
      log: log ?? this.log,
      followUpStage: followUpStage ?? this.followUpStage,
      summary: summary ?? this.summary,
      heartbeatsSent: heartbeatsSent ?? this.heartbeatsSent,
      missedHeartbeats: missedHeartbeats ?? this.missedHeartbeats,
    );
  }
}
