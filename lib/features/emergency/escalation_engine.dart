import 'dart:async';

import '../../core/constants/safety_config.dart';
import '../../domain/models/alert.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/guardian.dart';
import '../../domain/models/responder.dart';
import '../../domain/services/alert_gateway.dart';
import '../../domain/services/volunteer_directory.dart';

/// Receives one completed stage of the escalation.
///
/// [tier] is null for the battery-died notice, which goes to guardians only
/// and is not an escalation tier.
typedef EscalationStageCallback = void Function(
  EscalationTier? tier,
  String summary,
  List<AlertDispatch> dispatches,
);

/// Runs the response tiers for one alert.
///
/// - Battery-died notice: guardians only, no alarm, no further tiers.
/// - Tier 1, immediately: guardians with a phone number, plus 112.
/// - Tier 2, after [SafetyConfig.tier2Delay]: verified volunteers inside
///   [SafetyConfig.tier2RadiusMeters] (300 m), silent alert.
/// - Tier 3, after [SafetyConfig.tier3Delay]: new volunteers and fixed
///   responders inside [SafetyConfig.tier3RadiusMeters] (500 m).
///
/// Guardians with `canSeeLocation` false still receive the alert, but without
/// location or the live link.
class EscalationEngine {
  EscalationEngine({
    required this.gateway,
    required this.directory,
    required this.config,
    required this.isInternetAvailable,
  });

  final AlertGateway gateway;
  final VolunteerDirectory directory;
  final SafetyConfig config;

  /// Read for every send. When false, the gateway sends SMS fallback and
  /// queues the data alert for retry.
  final bool Function() isInternetAvailable;

  final Set<String> _notifiedVolunteerIds = <String>{};
  Timer? _tier2Timer;
  Timer? _tier3Timer;
  int _runId = 0;
  bool _stopped = false;

  Future<void> start({
    required String alertId,
    required AlertKind kind,
    required AlertTrigger trigger,
    required GeoPoint? location,
    required List<Guardian> guardians,
    required EscalationStageCallback onStage,
    String? destination,
  }) async {
    _stopped = false;
    final runId = ++_runId;

    if (kind == AlertKind.batteryDied) {
      await _sendBatteryNotice(
        runId,
        alertId,
        trigger,
        location,
        guardians,
        destination,
        onStage,
      );
      return;
    }

    _tier2Timer = Timer(config.tier2Delay, () {
      unawaited(
        _runTier2(
          runId,
          alertId,
          kind,
          trigger,
          location,
          destination,
          onStage,
        ),
      );
    });
    _tier3Timer = Timer(config.tier3Delay, () {
      unawaited(
        _runTier3(
          runId,
          alertId,
          kind,
          trigger,
          location,
          destination,
          onStage,
        ),
      );
    });
    await _runTier1(
      runId,
      alertId,
      kind,
      trigger,
      location,
      guardians,
      destination,
      onStage,
    );
  }

  /// Stops pending timers and ignores any delivery that finishes later.
  void stop() {
    _stopped = true;
    _runId++;
    _tier2Timer?.cancel();
    _tier2Timer = null;
    _tier3Timer?.cancel();
    _tier3Timer = null;
  }

  bool _isCurrent(int runId) => !_stopped && runId == _runId;

  Future<void> _runTier1(
    int runId,
    String alertId,
    AlertKind kind,
    AlertTrigger trigger,
    GeoPoint? location,
    List<Guardian> guardians,
    String? destination,
    EscalationStageCallback onStage,
  ) async {
    if (!_isCurrent(runId)) return;
    final withPhone = guardians
        .where((guardian) => guardian.phone.trim().isNotEmpty)
        .toList();
    final visible = withPhone.where((g) => g.canSeeLocation).toList();
    final hidden = withPhone.where((g) => !g.canSeeLocation).toList();

    final dispatches = <AlertDispatch>[];
    if (visible.isNotEmpty) {
      dispatches.addAll(
        await _send(
          alertId: alertId,
          kind: kind,
          trigger: trigger,
          recipients: visible.map(_guardianRecipient).toList(),
          location: location,
          shareLocation: true,
          audience: 'Asked to check on the walker.',
          destination: destination,
        ),
      );
    }
    if (hidden.isNotEmpty) {
      dispatches.addAll(
        await _send(
          alertId: alertId,
          kind: kind,
          trigger: trigger,
          recipients: hidden.map(_guardianRecipient).toList(),
          location: location,
          shareLocation: false,
          audience:
              'Asked to check on the walker. Location is hidden by the walker.',
          destination: destination,
        ),
      );
    }
    dispatches.addAll(
      await _send(
        alertId: alertId,
        kind: kind,
        trigger: trigger,
        recipients: const [
          AlertRecipient(
            id: 'police-112',
            name: '112 control room',
            kind: RecipientKind.police,
            phone: '112',
          ),
        ],
        location: location,
        shareLocation: true,
        audience: 'Sent to the emergency control room.',
        destination: destination,
      ),
    );
    if (!_isCurrent(runId)) return;
    onStage(
      EscalationTier.tier1,
      _summary(
        'Tier 1 activated',
        dispatches,
        empty: 'no guardians or 112 recipient available',
      ),
      dispatches,
    );
  }

  Future<void> _runTier2(
    int runId,
    String alertId,
    AlertKind kind,
    AlertTrigger trigger,
    GeoPoint? location,
    String? destination,
    EscalationStageCallback onStage,
  ) async {
    if (!_isCurrent(runId)) return;
    if (location == null) {
      onStage(
        EscalationTier.tier2,
        'Tier 2 skipped: no location available.',
        const [],
      );
      return;
    }
    final radius = config.tier2RadiusMeters;
    final volunteers = await directory.findNearbyVolunteers(
      center: location,
      radiusMeters: radius,
    );
    if (!_isCurrent(runId)) return;
    final fresh = volunteers
        .where((volunteer) => !_notifiedVolunteerIds.contains(volunteer.id))
        .toList();
    _notifiedVolunteerIds.addAll(fresh.map((volunteer) => volunteer.id));

    final dispatches = await _send(
      alertId: alertId,
      kind: kind,
      trigger: trigger,
      recipients: fresh.map(_responderRecipient).toList(),
      location: location,
      shareLocation: true,
      audience: 'Silent alert to verified volunteers nearby.',
      destination: destination,
    );
    if (!_isCurrent(runId)) return;
    onStage(
      EscalationTier.tier2,
      _summary(
        'Tier 2 activated',
        dispatches,
        empty: 'no verified volunteers within ${radius.round()} m',
      ),
      dispatches,
    );
  }

  Future<void> _runTier3(
    int runId,
    String alertId,
    AlertKind kind,
    AlertTrigger trigger,
    GeoPoint? location,
    String? destination,
    EscalationStageCallback onStage,
  ) async {
    if (!_isCurrent(runId)) return;
    if (location == null) {
      onStage(
        EscalationTier.tier3,
        'Tier 3 skipped: no location available.',
        const [],
      );
      return;
    }
    final radius = config.tier3RadiusMeters;
    final volunteers = await directory.findNearbyVolunteers(
      center: location,
      radiusMeters: radius,
    );
    final fixed = await directory.findNearbyFixedResponders(
      center: location,
      radiusMeters: radius,
    );
    if (!_isCurrent(runId)) return;

    final freshVolunteers = volunteers
        .where((volunteer) => !_notifiedVolunteerIds.contains(volunteer.id))
        .toList();
    _notifiedVolunteerIds.addAll(
      freshVolunteers.map((volunteer) => volunteer.id),
    );
    final recipients = <AlertRecipient>[
      ...freshVolunteers.map(_responderRecipient),
      ...fixed.map(_responderRecipient),
    ];

    final dispatches = await _send(
      alertId: alertId,
      kind: kind,
      trigger: trigger,
      recipients: recipients,
      location: location,
      shareLocation: true,
      audience: 'Wider circle alert to volunteers and fixed responders nearby.',
      destination: destination,
    );
    if (!_isCurrent(runId)) return;
    onStage(
      EscalationTier.tier3,
      _summary(
        'Tier 3 activated',
        dispatches,
        empty:
            'no new volunteers or fixed responders within ${radius.round()} m',
      ),
      dispatches,
    );
  }

  Future<void> _sendBatteryNotice(
    int runId,
    String alertId,
    AlertTrigger trigger,
    GeoPoint? location,
    List<Guardian> guardians,
    String? destination,
    EscalationStageCallback onStage,
  ) async {
    final withPhone = guardians
        .where((guardian) => guardian.phone.trim().isNotEmpty)
        .toList();
    final visible = withPhone.where((g) => g.canSeeLocation).toList();
    final hidden = withPhone.where((g) => !g.canSeeLocation).toList();

    final dispatches = <AlertDispatch>[];
    if (visible.isNotEmpty) {
      dispatches.addAll(
        await _send(
          alertId: alertId,
          kind: AlertKind.batteryDied,
          trigger: trigger,
          recipients: visible.map(_guardianRecipient).toList(),
          location: location,
          shareLocation: true,
          audience: 'Battery-died notice. No alarm is requested.',
          destination: destination,
        ),
      );
    }
    if (hidden.isNotEmpty) {
      dispatches.addAll(
        await _send(
          alertId: alertId,
          kind: AlertKind.batteryDied,
          trigger: trigger,
          recipients: hidden.map(_guardianRecipient).toList(),
          location: location,
          shareLocation: false,
          audience:
              'Battery-died notice. No alarm is requested. Location is hidden.',
          destination: destination,
        ),
      );
    }
    if (!_isCurrent(runId)) return;
    onStage(
      null,
      _summary(
        'Guardians notified of battery low (no alarm)',
        dispatches,
        empty: 'no guardian phone available',
      ),
      dispatches,
    );
  }

  Future<List<AlertDispatch>> _send({
    required String alertId,
    required AlertKind kind,
    required AlertTrigger trigger,
    required List<AlertRecipient> recipients,
    required GeoPoint? location,
    required bool shareLocation,
    required String audience,
    String? destination,
  }) async {
    if (recipients.isEmpty) return const [];
    return gateway.send(
      AlertRequest(
        alertId: alertId,
        kind: kind,
        message: _message(kind, trigger, audience, destination),
        recipients: recipients,
        location: shareLocation ? location : null,
        shareLocation: shareLocation,
        internetAvailable: isInternetAvailable(),
        audioClipLabel: 'Audio clip (simulated)',
        liveLinkLabel: shareLocation ? 'Live location link (simulated)' : null,
      ),
    );
  }

  String _message(
    AlertKind kind,
    AlertTrigger trigger,
    String audience,
    String? destination,
  ) {
    final lead = switch (kind) {
      AlertKind.sos => 'SOS alert from a Walk Me Home user.',
      AlertKind.silentSos => 'Silent SOS from a Walk Me Home user. The user may not be able to speak.',
      AlertKind.deadManSwitch => 'No-response alert: the phone went silent and the user did not answer the check prompt.',
      AlertKind.batteryDied => 'Battery-died notice: the phone battery was low and then the phone went silent.',
    };
    final trimmedDestination = destination?.trim() ?? '';
    final journey = trimmedDestination.isEmpty
        ? ''
        : ' Journey: $trimmedDestination.';
    return '$lead Trigger: ${trigger.label}.$journey $audience '
        'Simulated alert only.';
  }

  String _summary(
    String label,
    List<AlertDispatch> dispatches, {
    required String empty,
  }) {
    if (dispatches.isEmpty) return '$label: $empty.';
    final names = <String>[];
    var usesSmsFallback = false;
    for (final dispatch in dispatches) {
      if (!names.contains(dispatch.recipient.name)) {
        names.add(dispatch.recipient.name);
      }
      if (dispatch.channel == DeliveryChannel.smsFallback) {
        usesSmsFallback = true;
      }
    }
    final via = usesSmsFallback
        ? 'simulated SMS fallback'
        : 'simulated app alerts';
    return '$label: $via sent to ${names.join(', ')}.';
  }

  AlertRecipient _guardianRecipient(Guardian guardian) {
    return AlertRecipient(
      id: guardian.id,
      name: guardian.name,
      kind: RecipientKind.guardian,
      phone: guardian.phone,
    );
  }

  AlertRecipient _responderRecipient(Responder responder) {
    return AlertRecipient(
      id: responder.id,
      name: responder.name,
      kind: responder.kind.isVolunteer
          ? RecipientKind.volunteer
          : RecipientKind.fixedResponder,
      phone: responder.phone,
    );
  }
}
