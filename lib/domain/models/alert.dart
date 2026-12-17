import 'geo_point.dart';

/// The nature of an alert.
enum AlertKind { sos, silentSos, deadManSwitch, batteryDied }

extension AlertKindX on AlertKind {
  bool get isEmergency => this != AlertKind.batteryDied;

  String get label => switch (this) {
    AlertKind.sos => 'SOS alert',
    AlertKind.silentSos => 'Silent SOS',
    AlertKind.deadManSwitch => 'No-response alert',
    AlertKind.batteryDied => 'Battery died notice',
  };
}

/// What started the alert. Shown in logs, evidence, and the demo narration.
enum AlertTrigger {
  bandDoublePress,
  bandLongPress,
  inAppSos,
  shake,
  duressPin,
  deadManSwitch,
}

extension AlertTriggerX on AlertTrigger {
  String get label => switch (this) {
    AlertTrigger.bandDoublePress => 'Band double press',
    AlertTrigger.bandLongPress => 'Band long press',
    AlertTrigger.inAppSos => 'In-app SOS',
    AlertTrigger.shake => 'Shake gesture',
    AlertTrigger.duressPin => 'Duress PIN',
    AlertTrigger.deadManSwitch => 'Dead-man\'s switch',
  };
}

/// The three response tiers.
enum EscalationTier { tier1, tier2, tier3 }

extension EscalationTierX on EscalationTier {
  String get title => switch (this) {
    EscalationTier.tier1 => 'Guardians + 112',
    EscalationTier.tier2 => 'Verified volunteers nearby',
    EscalationTier.tier3 => 'Wider circle + fixed responders',
  };

  String get detail => switch (this) {
    EscalationTier.tier1 =>
      'Live location link + simulated audio clip + plain-language alert.',
    EscalationTier.tier2 => 'Verified volunteers within 300 m, silent alert.',
    EscalationTier.tier3 =>
      'Widen to 500 m and add fixed responders: shops, guards, petrol pumps.',
  };
}

/// Who receives an alert.
enum RecipientKind { guardian, police, volunteer, fixedResponder }

extension RecipientKindX on RecipientKind {
  String get label => switch (this) {
    RecipientKind.guardian => 'Guardian',
    RecipientKind.police => '112 control room',
    RecipientKind.volunteer => 'Verified volunteer',
    RecipientKind.fixedResponder => 'Fixed responder',
  };
}

/// A single alert recipient.
class AlertRecipient {
  const AlertRecipient({
    required this.id,
    required this.name,
    required this.kind,
    this.phone,
  });

  final String id;
  final String name;
  final RecipientKind kind;
  final String? phone;
}

/// Input for one simulated alert broadcast.
class AlertRequest {
  const AlertRequest({
    required this.alertId,
    required this.kind,
    required this.message,
    required this.recipients,
    this.location,
    this.shareLocation = true,
    this.internetAvailable = true,
    this.audioClipLabel,
    this.liveLinkLabel,
  });

  final String alertId;
  final AlertKind kind;
  final String message;
  final List<AlertRecipient> recipients;
  final GeoPoint? location;
  final bool shareLocation;
  final bool internetAvailable;
  final String? audioClipLabel;
  final String? liveLinkLabel;
}

/// How an alert was delivered. SMS is always simulated; no real SMS is sent.
enum DeliveryChannel { appAlert, smsFallback }

extension DeliveryChannelX on DeliveryChannel {
  String get label => switch (this) {
    DeliveryChannel.appAlert => 'App alert',
    DeliveryChannel.smsFallback => 'SMS fallback',
  };
}

enum AlertDispatchStatus { delivered, queued }

extension AlertDispatchStatusX on AlertDispatchStatus {
  String get label => switch (this) {
    AlertDispatchStatus.delivered => 'Simulated delivered',
    AlertDispatchStatus.queued => 'Queued',
  };
}

/// Record of one simulated delivery to one recipient.
class AlertDispatch {
  const AlertDispatch({
    required this.id,
    required this.alertId,
    required this.recipient,
    required this.channel,
    required this.status,
    required this.at,
    required this.note,
    this.queuedForRetry = false,
  });

  final String id;
  final String alertId;
  final AlertRecipient recipient;
  final DeliveryChannel channel;
  final AlertDispatchStatus status;
  final DateTime at;

  /// Human-readable note for the event log. Always says that the send is simulated.
  final String note;

  /// True when the data alert is queued to retry after internet returns.
  final bool queuedForRetry;
}
