import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../core/providers/app_providers.dart';
import '../../domain/models/alert.dart';
import '../../domain/services/cloud_service.dart';
import '../../domain/services/band_link.dart';
import '../../domain/models/event_log.dart';
import '../../domain/models/geo_point.dart';
import '../../domain/models/heartbeat.dart';
import '../../domain/models/incident.dart';
import '../../domain/models/wearable_event.dart';
import '../demo_panel/demo_metrics.dart';
import '../guardians/guardian_controller.dart';
import '../journey/journey_controller.dart';
import 'escalation_engine.dart';
import 'shake_detector.dart';

/// Lifecycle step of the emergency flow.
enum EmergencyPhase {
  /// No alert and no prompt.
  idle,

  /// A trigger fired and the 5 s cancel window is counting down.
  pendingCancel,

  /// The cloud dead-man signal asked "Are you OK?" and the confirm window runs.
  confirming,

  /// The alert is active and the escalation engine is running its tiers.
  active,

  /// Battery-died notice sent to guardians only. No alarm.
  notice,

  /// The walker stood the active alert down. Summary is shown until dismissed.
  resolved,
}

/// Result of a PIN entry on the cancel or stand-down prompt.
enum LiveRequest { none, sending, failed }

enum PinOutcome { cancelled, duress, standDown, wrongPin, ignored }

/// Emergency state shown by the emergency screen, Home, and guardian view.
class EmergencyState {
  const EmergencyState({
    this.phase = EmergencyPhase.idle,
    this.live,
    this.concurrent = const [],
    this.request = LiveRequest.none,
    this.kind,
    this.trigger,
    this.silent = false,
    this.confirmationExpired = false,
    this.secondsLeft = 0,
    this.tiersActivated = const [],
    this.dispatches = const [],
    this.log = const [],
    this.location,
    this.incidentId,
    this.startedAt,
    this.endedAt,
    this.summary = '',
    this.lastIncident,
  });

  final EmergencyPhase phase;
  final LiveIncident? live;
  final List<LiveIncident> concurrent;
  final LiveRequest request;
  final AlertKind? kind;
  final AlertTrigger? trigger;
  final bool silent;

  /// Distinguishes an unanswered cloud prompt from a manual request for help.
  final bool confirmationExpired;
  final int secondsLeft;
  final List<EscalationTier> tiersActivated;
  final List<AlertDispatch> dispatches;
  final List<EventLogEntry> log;
  final GeoPoint? location;
  final String? incidentId;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final String summary;

  /// The last finished incident. Guardian view can still show it after dismissal.
  final Incident? lastIncident;

  bool get isActive => phase == EmergencyPhase.active;

  bool get isPending => phase == EmergencyPhase.pendingCancel;

  bool get isConfirming => phase == EmergencyPhase.confirming;

  bool get isSilentActive => phase == EmergencyPhase.active && silent;

  /// True when the emergency screen must take over the app.
  ///
  /// A silent alert does not take over the screen. It must look like a normal
  /// cancel to someone watching the phone.
  bool get shouldForceScreen => switch (phase) {
    EmergencyPhase.idle => false,
    EmergencyPhase.pendingCancel => true,
    EmergencyPhase.confirming => true,
    EmergencyPhase.active => !silent,
    EmergencyPhase.notice => true,
    EmergencyPhase.resolved => !silent,
  };

  EmergencyState copyWith({
    EmergencyPhase? phase,
    LiveRequest? request,
    int? secondsLeft,
    List<EscalationTier>? tiersActivated,
    List<AlertDispatch>? dispatches,
    List<EventLogEntry>? log,
    DateTime? endedAt,
    String? summary,
    Incident? lastIncident,
  }) {
    return EmergencyState(
      phase: phase ?? this.phase,
      live: live,
      concurrent: concurrent,
      request: request ?? this.request,
      kind: kind,
      trigger: trigger,
      silent: silent,
      confirmationExpired: confirmationExpired,
      secondsLeft: secondsLeft ?? this.secondsLeft,
      tiersActivated: tiersActivated ?? this.tiersActivated,
      dispatches: dispatches ?? this.dispatches,
      log: log ?? this.log,
      location: location,
      incidentId: incidentId,
      startedAt: startedAt,
      endedAt: endedAt ?? this.endedAt,
      summary: summary ?? this.summary,
      lastIncident: lastIncident ?? this.lastIncident,
    );
  }
}

/// Owns the triggers, the 5 s cancel window, the dead-man confirm flow, the
/// escalation tiers, and the emergency log.
///
/// It runs for the whole app session, so band presses, shakes, and cloud
/// dead-man signals are handled on any screen.
final emergencyControllerProvider =
    NotifierProvider<EmergencyController, EmergencyState>(
      EmergencyController.new,
    );

class EmergencyController extends Notifier<EmergencyState> {
  final Uuid _uuid = const Uuid();
  final ShakeDetector _shakeDetector = ShakeDetector();

  StreamSubscription<WearableEvent>? _wearableSub;
  StreamSubscription<DeadManSignal>? _cloudSub;
  StreamSubscription<double>? _motionSub;
  Timer? _ticker;
  DateTime? _deadline;
  EscalationEngine? _engine;
  DeadManSignal? _pendingSignal;
  String? _alertId;
  int _runToken = 0;
  final _dismissed = <String>{};
  final _inFlight = <String>{};
  DateTime? _alertStartedAt;
  DateTime? _tier1At;

  @override
  EmergencyState build() {
    final wearable = ref.watch(bandLinkProvider);
    final cloud = ref.watch(cloudServiceProvider);
    final motion = ref.watch(motionServiceProvider);

    unawaited(_wearableSub?.cancel());
    unawaited(_cloudSub?.cancel());
    unawaited(_motionSub?.cancel());

    _wearableSub = wearable is InteractiveBand
        ? wearable.events.listen(_onWearableEvent)
        : null;
    _cloudSub = cloud.deadManSignals.listen((signal) {
      if (cloud.latestHeartbeat?.liveIncidents == null) {
        _onDeadManSignal(signal);
      }
    });
    final updates = cloud.heartbeatUpdates.listen(_syncLive);
    ref.onDispose(updates.cancel);
    ref.listen(journeyControllerProvider.select((s) => s.live && s.isActive), (
      before,
      active,
    ) {
      if (before == true && !active) {
        _stopRunningWork();
        _dismissed.clear();
        _pendingSignal = null;
        state = const EmergencyState();
      }
    });
    _motionSub = motion.gForce.listen(
      _onGForce,
      onError: (Object _, StackTrace _) {},
    );

    ref.onDispose(() {
      _ticker?.cancel();
      _engine?.stop();
      unawaited(_wearableSub?.cancel());
      unawaited(_cloudSub?.cancel());
      unawaited(_motionSub?.cancel());
    });

    return const EmergencyState();
  }

  bool get _canStartNew =>
      state.phase == EmergencyPhase.idle ||
      state.phase == EmergencyPhase.notice ||
      state.phase == EmergencyPhase.resolved;

  // ---------------------------------------------------------------------------
  // Public actions
  // ---------------------------------------------------------------------------

  /// In-app hold-to-SOS. Returns false if an alert is already running.
  bool triggerInAppSos() => _startPending(AlertKind.sos, AlertTrigger.inAppSos);

  /// Skip the rest of the cancel window and send the alert now.
  void sendNow() {
    if (state.phase != EmergencyPhase.pendingCancel) return;
    final kind = state.kind ?? AlertKind.sos;
    final trigger = state.trigger ?? AlertTrigger.inAppSos;
    _activate(
      kind: kind,
      trigger: trigger,
      silent: kind == AlertKind.silentSos,
    );
  }

  /// Cancel the pending alert with a PIN.
  ///
  /// The normal PIN cancels. The duress PIN looks like a normal cancel, but
  /// sends a silent SOS immediately.
  PinOutcome cancelWithPin(String pin) {
    if (state.phase != EmergencyPhase.pendingCancel) return PinOutcome.ignored;
    if (pin == AppConstants.normalPin) {
      _cancelPending();
      return PinOutcome.cancelled;
    }
    if (pin == AppConstants.duressPin) {
      _activate(
        kind: AlertKind.silentSos,
        trigger: AlertTrigger.duressPin,
        silent: true,
      );
      return PinOutcome.duress;
    }
    return PinOutcome.wrongPin;
  }

  /// Stop an active alert with the normal PIN. The duress PIN is not accepted
  /// here; it is only for the cancel prompt.
  FutureOr<PinOutcome> standDownWithPin(String pin) {
    if (state.phase != EmergencyPhase.active) return PinOutcome.ignored;
    if (pin != AppConstants.normalPin) return PinOutcome.wrongPin;
    final target = state.live;
    if (target != null) {
      return _remoteAction(
        PhoneAction.resolve,
        target: target,
      ).then((ok) => ok ? PinOutcome.standDown : PinOutcome.ignored);
    }
    if (state.request == LiveRequest.sending) return PinOutcome.ignored;
    if (state.request == LiveRequest.failed) {
      // Dismiss only this unconfirmed local request. Never resolve a device
      // incident without a device and incident number from the server.
      state = const EmergencyState();
      return PinOutcome.standDown;
    }
    _resolve();
    return PinOutcome.standDown;
  }

  /// Answer "Yes, I am OK" to the dead-man confirm prompt. Sends a heartbeat so
  /// the cloud monitor re-arms.
  Future<void> confirmSafe() async {
    if (state.phase != EmergencyPhase.confirming) return;
    if (ref.read(journeyControllerProvider).phoneSilent) return;
    if (state.live != null) {
      await _remoteAction(PhoneAction.confirm, target: state.live);
      return;
    }
    final signal = _pendingSignal;
    final config = ref.read(safetyConfigProvider);

    final status = ref.read(bandLinkProvider).currentStatus;
    final battery = status.batteryPercent ?? 100;
    final point = _currentLocation();
    if (signal != null) {
      try {
        await ref
            .read(cloudServiceProvider)
            .recordHeartbeat(
              HeartbeatPing(
                sessionId: signal.sessionId,
                action: PhoneAction.confirm,
                batteryPercent: battery,
                batteryLow: battery <= config.batteryLowPercent,
                location: point,
              ),
            );
      } on CloudFailure {
        return;
      }
      if (!ref.mounted) return;
      ref.read(demoMetricsProvider.notifier).recordHeartbeatSent();
    }
    if (state.phase != EmergencyPhase.confirming) return;
    _ticker?.cancel();
    _ticker = null;
    _deadline = null;
    _pendingSignal = null;
    _runToken++;

    state = EmergencyState(
      phase: EmergencyPhase.idle,
      lastIncident: state.lastIncident,
    );
    _applyBandLed(LedPattern.idle);
  }

  // Live escalation belongs to the server. Only the visible countdown ticks
  // locally. Never infer a delivery or activate another tier from a timer.
  void _syncLive(HeartbeatSnapshot snapshot) {
    final all = snapshot.liveIncidents;
    if (all == null || !ref.mounted) return;
    final journey = ref.read(journeyControllerProvider);
    if (!journey.isActive || journey.journey?.id != snapshot.sessionId) return;
    final visible = all.where((item) => !_dismissed.contains(item.id)).toList();
    if (visible.isEmpty) {
      if (state.phase == EmergencyPhase.resolved) return;
      if (state.live != null) {
        _stopRunningWork();
        if (state.isActive) {
          _resolve();
        } else {
          state = EmergencyState(lastIncident: state.lastIncident);
        }
      }
      return;
    }
    // An active tier takes priority over a pending prompt or battery notice.
    // Keep an equally urgent incident selected while the user enters a PIN.
    var primary = visible.first;
    for (final item in visible) {
      if (item.priority > primary.priority ||
          (item.priority == primary.priority && item.id == state.live?.id)) {
        primary = item;
      }
    }
    // A low-battery notice must not cancel a manual SOS in progress.
    if (primary.status == 'battery_died' &&
        (state.isPending || state.request != LiveRequest.none)) {
      return;
    }
    final same = state.live?.id == primary.id;
    final notice = primary.status == 'battery_died';
    final confirming = primary.status == 'confirming';
    final trigger = switch (primary.trigger) {
      'button_double' => AlertTrigger.bandDoublePress,
      'button_long' => AlertTrigger.bandLongPress,
      'sos' => AlertTrigger.inAppSos,
      'shake' => AlertTrigger.shake,
      'duress' => AlertTrigger.duressPin,
      _ => AlertTrigger.deadManSwitch,
    };
    final silent = trigger == AlertTrigger.duressPin || notice;
    final kind = notice
        ? AlertKind.batteryDied
        : trigger == AlertTrigger.deadManSwitch
        ? AlertKind.deadManSwitch
        : silent
        ? AlertKind.silentSos
        : AlertKind.sos;
    _stopRunningWork();
    _pendingSignal = null;
    _alertId = primary.id;
    final now = DateTime.now();
    if (confirming && primary.deadline != null) {
      _deadline = now.add(primary.deadline!.difference(snapshot.updatedAt));
      _startTicker();
    }
    final changed = !same || state.live?.status != primary.status;
    state = EmergencyState(
      live: primary,
      concurrent: visible.where((i) => i.id != primary.id).toList(),
      phase: notice
          ? EmergencyPhase.notice
          : confirming
          ? EmergencyPhase.confirming
          : EmergencyPhase.active,
      incidentId: primary.id,
      kind: kind,
      trigger: trigger,
      silent: silent,
      secondsLeft: _secondsLeft(now),
      tiersActivated: EscalationTier.values.take(primary.tier).toList(),
      startedAt:
          primary.escalatedAt ??
          (same ? state.startedAt : null) ??
          snapshot.updatedAt,
      location: primary.location,
      lastIncident: state.lastIncident,
      log: [
        if (same) ...state.log,
        if (changed)
          EventLogEntry(
            id: _uuid.v4(),
            at: snapshot.updatedAt.toLocal(),
            type: EventLogType.cloud,
            message: '${primary.label} · Server ${primary.status}',
            silent: silent,
          ),
      ],
    );
  }

  Future<bool> _remoteAction(
    PhoneAction action, {
    LiveIncident? target,
    String? eventId,
    String? trigger,
  }) async {
    final journey = ref.read(journeyControllerProvider);
    if (!journey.live || !journey.isActive || journey.phoneSilent) return false;
    final id = journey.journey!.id;
    final key = target?.id ?? eventId!;
    if (!_inFlight.add(key)) return false;
    final cloud = ref.read(cloudServiceProvider);
    try {
      await cloud.recordHeartbeat(
        HeartbeatPing(
          sessionId: id,
          batteryPercent: journey.batteryPercent,
          location: journey.position,
          fixAt: ref.read(locationServiceProvider).fixAt,
          action: action,
          target: target,
          eventId: eventId,
          trigger: trigger,
        ),
      );
      if (!ref.mounted ||
          ref.read(journeyControllerProvider).journey?.id != id) {
        return false;
      }
      final latest = cloud.latestHeartbeat;
      if (latest != null) _syncLive(latest);
      return true;
    } on CloudFailure {
      if (ref.mounted &&
          ref.read(journeyControllerProvider).journey?.id == id) {
        ref.read(backendOfflineProvider.notifier).setOffline(true);
        if (state.incidentId == key) {
          state = state.copyWith(request: LiveRequest.failed);
        }
      }
      return false;
    } finally {
      _inFlight.remove(key);
    }
  }

  void retrySos() {
    if (state.live != null || state.request != LiveRequest.failed) return;
    state = state.copyWith(request: LiveRequest.sending);
    _submitSos();
  }

  void _submitSos() {
    unawaited(
      _remoteAction(
        PhoneAction.sos,
        eventId: state.incidentId,
        trigger: state.silent
            ? 'duress'
            : state.trigger == AlertTrigger.shake
            ? 'shake'
            : 'sos',
      ),
    );
  }

  /// Answer the dead-man prompt by asking for help straight away.
  void sendHelpNow() {
    if (state.phase != EmergencyPhase.confirming) return;
    if (state.live != null) {
      unawaited(_remoteAction(PhoneAction.help, target: state.live));
      return;
    }
    _activate(
      kind: AlertKind.deadManSwitch,
      trigger: AlertTrigger.deadManSwitch,
      silent: false,
    );
  }

  /// Adds simulated deliveries that were queued while internet was off.
  void recordRetriedDispatches(List<AlertDispatch> retried) {
    if (retried.isEmpty) return;
    // A reconnect can arrive after dismissal or during a different alert.
    final last = state.lastIncident;
    final previous = retried.where((d) => d.alertId == last?.id).toList();
    EventLogEntry entry(AlertDispatch dispatch) => _entry(
      EventLogType.alert,
      dispatch.note,
      silent: dispatch.alertId == last?.id ? last!.silent : state.silent,
    );
    state = state.copyWith(
      dispatches: [
        ...state.dispatches,
        ...retried.where((d) => d.alertId == state.incidentId),
      ],
      log: [...state.log, ...retried.map(entry)],
      lastIncident: previous.isEmpty
          ? last
          : last!.copyWith(
              dispatches: [...last.dispatches, ...previous],
              log: [...last.log, ...previous.map(entry)],
            ),
    );
  }

  /// Close the resolved summary or battery notice and go back to idle.
  void acknowledge() {
    if (state.phase != EmergencyPhase.notice &&
        state.phase != EmergencyPhase.resolved) {
      return;
    }
    if (state.live != null && state.phase == EmergencyPhase.notice) {
      _dismissed.add(state.live!.id);
    }
    final endedAt = state.endedAt ?? DateTime.now();
    final incident = _buildIncident(
      endedAt: endedAt,
      summary: state.summary,
      log: state.log,
    );
    _stopRunningWork();
    _pendingSignal = null;
    _shakeDetector.reset();
    state = EmergencyState(phase: EmergencyPhase.idle, lastIncident: incident);
    _applyBandLed(LedPattern.idle);
    final latest = ref.read(cloudServiceProvider).latestHeartbeat;
    if (latest != null) _syncLive(latest);
  }

  // ---------------------------------------------------------------------------
  // Input listeners
  // ---------------------------------------------------------------------------

  void _onWearableEvent(WearableEvent event) {
    if (event.type == WearableEventType.buttonDoublePress) {
      _startPending(AlertKind.sos, AlertTrigger.bandDoublePress);
    } else if (event.type == WearableEventType.buttonLongPress) {
      _startPending(AlertKind.sos, AlertTrigger.bandLongPress);
    }
  }

  void _onGForce(double gForce) {
    if (!_canStartNew) return;
    if (_shakeDetector.addSample(gForce)) {
      _startPending(AlertKind.sos, AlertTrigger.shake);
    }
  }

  void _onDeadManSignal(DeadManSignal signal) {
    if (state.phase == EmergencyPhase.pendingCancel ||
        state.phase == EmergencyPhase.confirming ||
        state.phase == EmergencyPhase.active ||
        state.phase == EmergencyPhase.notice) {
      return;
    }
    final config = ref.read(safetyConfigProvider);
    final now = DateTime.now();
    _stopRunningWork();
    _shakeDetector.reset();

    final alertId = _uuid.v4();
    _alertId = alertId;
    final location = signal.lastLocation ?? _currentLocation();

    if (signal.bandButton != null) {
      _pendingSignal = signal;
      state = EmergencyState(
        location: location,
        startedAt: now,
        lastIncident: state.lastIncident,
      );
      _activate(
        kind: AlertKind.sos,
        trigger: signal.bandButton == 'button_long'
            ? AlertTrigger.bandLongPress
            : AlertTrigger.bandDoublePress,
        silent: false,
      );
      return;
    }
    if (signal.kind == DeadManSignalKind.batteryDied) {
      _pendingSignal = null;
      _alertStartedAt = now;
      _tier1At = null;
      ref
          .read(demoMetricsProvider.notifier)
          .recordAlertStarted(
            kind: AlertKind.batteryDied,
            trigger: AlertTrigger.deadManSwitch,
            silent: true,
            notice: true,
          );
      state = EmergencyState(
        phase: EmergencyPhase.notice,
        kind: AlertKind.batteryDied,
        trigger: AlertTrigger.deadManSwitch,
        silent: true,
        incidentId: alertId,
        location: location,
        startedAt: now,
        log: [
          _entry(
            EventLogType.cloud,
            'Cloud monitor: low battery was flagged and '
            '${signal.missedHeartbeats} heartbeats were missed. Battery notice '
            'goes to guardians only. No alarm.',
          ),
        ],
        lastIncident: state.lastIncident,
      );
      _applyBandLed(LedPattern.idle);
      unawaited(_sendBatteryNotice(alertId, location));
      return;
    }

    _pendingSignal = signal;
    ref.read(demoMetricsProvider.notifier).recordDeadManPrompt();
    _deadline = now.add(signal.confirmRemaining ?? config.confirmWindow);
    state = EmergencyState(
      phase: EmergencyPhase.confirming,
      kind: AlertKind.deadManSwitch,
      trigger: AlertTrigger.deadManSwitch,
      secondsLeft: _secondsLeft(now),
      incidentId: alertId,
      location: location,
      startedAt: now,
      log: [
        _entry(
          EventLogType.cloud,
          "Cloud monitor: ${signal.missedHeartbeats} ${signal.fromBand ? 'band' : 'phone'} heartbeats missed. Asking "
          '"Are you OK?" for ${config.confirmWindow.inSeconds} s.',
        ),
      ],
      lastIncident: state.lastIncident,
    );
    _applyBandLed(LedPattern.warning);
    _startTicker();
  }

  // ---------------------------------------------------------------------------
  // Pending cancel window
  // ---------------------------------------------------------------------------

  bool _startPending(AlertKind kind, AlertTrigger trigger) {
    if (!_canStartNew) return false;
    final config = ref.read(safetyConfigProvider);
    final now = DateTime.now();
    _stopRunningWork();
    _shakeDetector.reset();
    _pendingSignal = null;

    final alertId = _uuid.v4();
    _alertId = alertId;
    _deadline = now.add(config.cancelWindow);

    state = EmergencyState(
      phase: EmergencyPhase.pendingCancel,
      kind: kind,
      trigger: trigger,
      silent: kind == AlertKind.silentSos,
      secondsLeft: _secondsLeft(now),
      incidentId: alertId,
      location: _currentLocation(),
      startedAt: now,
      log: [
        _entry(
          EventLogType.trigger,
          '${trigger.label} started ${kind.label}. Cancel window '
          '${config.cancelWindow.inSeconds} s.',
        ),
      ],
      lastIncident: state.lastIncident,
    );
    _applyBandLed(LedPattern.warning);
    _confirmHaptic();
    _startTicker();
    return true;
  }

  void _cancelPending() {
    _stopRunningWork();
    _shakeDetector.reset();
    _pendingSignal = null;
    state = EmergencyState(
      phase: EmergencyPhase.idle,
      lastIncident: state.lastIncident,
    );
    _applyBandLed(LedPattern.idle);
  }

  // ---------------------------------------------------------------------------
  // Activation and resolution
  // ---------------------------------------------------------------------------

  void _activate({
    required AlertKind kind,
    required AlertTrigger trigger,
    required bool silent,
    bool confirmationExpired = false,
  }) {
    final config = ref.read(safetyConfigProvider);
    final now = DateTime.now();
    _ticker?.cancel();
    _ticker = null;
    _deadline = null;
    final token = ++_runToken;
    final alertId = _alertId ?? _uuid.v4();
    _alertId = alertId;
    final location = state.location ?? _currentLocation();
    if (ref.read(appModeProvider) == AppMode.live &&
        ref.read(journeyControllerProvider).isActive) {
      state = EmergencyState(
        phase: EmergencyPhase.active,
        request: LiveRequest.sending,
        incidentId: alertId,
        kind: kind,
        trigger: trigger,
        silent: silent,
        location: location,
        startedAt: now,
        lastIncident: state.lastIncident,
      );
      _submitSos();
      return;
    }

    state = EmergencyState(
      phase: EmergencyPhase.active,
      confirmationExpired: confirmationExpired,
      kind: kind,
      trigger: trigger,
      silent: silent,
      incidentId: alertId,
      location: location,
      startedAt: state.startedAt ?? now,
      log: [
        ...state.log,
        _entry(
          EventLogType.trigger,
          silent
              ? 'Silent SOS active. No sound or vibration. Escalation started.'
              : '${kind.label} active. Escalation started.',
          silent: silent,
        ),
      ],
      lastIncident: state.lastIncident,
    );
    _applyBandLed(silent ? LedPattern.silent : LedPattern.emergency);
    _alertStartedAt = state.startedAt ?? now;
    _tier1At = null;
    ref
        .read(demoMetricsProvider.notifier)
        .recordAlertStarted(
          kind: kind,
          trigger: trigger,
          silent: silent,
          lastHeartbeatAt: _pendingSignal?.lastHeartbeatAt,
        );
    _pendingSignal = null;

    final engine = EscalationEngine(
      gateway: ref.read(alertGatewayProvider),
      directory: ref.read(volunteerDirectoryProvider),
      config: config,
      isInternetAvailable: () => ref.read(internetAvailableProvider),
    );
    _engine = engine;
    unawaited(
      engine.start(
        alertId: alertId,
        kind: kind,
        trigger: trigger,
        location: location,
        guardians: ref.read(guardianListProvider),
        destination: _journeyDestination(),
        onStage: (tier, summary, dispatches) =>
            _onStage(token, tier, summary, dispatches),
      ),
    );
  }

  Future<void> _sendBatteryNotice(String alertId, GeoPoint? location) async {
    final token = _runToken;
    final config = ref.read(safetyConfigProvider);
    final engine = EscalationEngine(
      gateway: ref.read(alertGatewayProvider),
      directory: ref.read(volunteerDirectoryProvider),
      config: config,
      isInternetAvailable: () => ref.read(internetAvailableProvider),
    );
    _engine = engine;
    await engine.start(
      alertId: alertId,
      kind: AlertKind.batteryDied,
      trigger: AlertTrigger.deadManSwitch,
      location: location,
      guardians: ref.read(guardianListProvider),
      destination: _journeyDestination(),
      onStage: (tier, summary, dispatches) =>
          _onStage(token, tier, summary, dispatches),
    );
  }

  void _onStage(
    int token,
    EscalationTier? tier,
    String summary,
    List<AlertDispatch> dispatches,
  ) {
    if (token != _runToken) return;
    if (state.phase != EmergencyPhase.active &&
        state.phase != EmergencyPhase.notice) {
      return;
    }
    final now = DateTime.now();
    final tiers = [...state.tiersActivated];
    if (tier != null && !tiers.contains(tier)) tiers.add(tier);
    final logs = <EventLogEntry>[
      ...state.log,
      _entry(EventLogType.escalation, summary),
      for (final dispatch in dispatches)
        _entry(EventLogType.alert, dispatch.note),
    ];
    state = state.copyWith(
      tiersActivated: tiers,
      dispatches: [...state.dispatches, ...dispatches],
      log: logs,
      endedAt: state.kind == AlertKind.batteryDied ? now : null,
      summary: state.kind == AlertKind.batteryDied ? summary : null,
    );
    if (tier != null) {
      final startedAt = _alertStartedAt ?? state.startedAt;
      final elapsed = startedAt == null
          ? Duration.zero
          : now.difference(startedAt);
      if (tier == EscalationTier.tier1) {
        final delivered = dispatches.where(
          (d) => d.status == AlertDispatchStatus.delivered,
        );
        if (delivered.isEmpty) return;
        final tier1At = delivered.last.at;
        _tier1At = tier1At;
        ref
            .read(demoMetricsProvider.notifier)
            .recordTier(
              tier: tier,
              triggerToTier: startedAt == null
                  ? elapsed
                  : tier1At.difference(startedAt),
              deliveredAt: tier1At,
            );
      } else {
        final tier1At = _tier1At;
        ref
            .read(demoMetricsProvider.notifier)
            .recordTier(
              tier: tier,
              triggerToTier: elapsed,
              tier1ToTier: tier1At == null ? null : now.difference(tier1At),
            );
      }
    }
  }

  void _resolve() {
    final endedAt = DateTime.now();
    if (state.kind != AlertKind.batteryDied) {
      ref.read(demoMetricsProvider.notifier).recordAlertResolved();
    }
    _stopRunningWork();
    _pendingSignal = null;
    _shakeDetector.reset();
    _alertStartedAt = null;
    _tier1At = null;
    final summary = state.live != null
        ? 'Server confirmed stand-down for ${state.live!.label}.'
        : '${state.kind?.label ?? 'Alert'} ended by walker with PIN. Escalation '
              'stopped. ${state.dispatches.length} simulated deliveries recorded.';
    final log = [
      ...state.log,
      _entry(
        EventLogType.system,
        'Alert stood down with PIN. Escalation stopped.',
      ),
    ];
    final incident = _buildIncident(
      endedAt: endedAt,
      summary: summary,
      log: log,
    );
    if (state.silent) {
      state = EmergencyState(
        phase: EmergencyPhase.idle,
        lastIncident: incident,
      );
    } else {
      state = state.copyWith(
        phase: EmergencyPhase.resolved,
        endedAt: endedAt,
        summary: summary,
        log: log,
        lastIncident: incident,
      );
    }
    _applyBandLed(LedPattern.idle);
  }

  // ---------------------------------------------------------------------------
  // Tick, helpers, and log
  // ---------------------------------------------------------------------------

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _onTick(),
    );
  }

  void _onTick() {
    final deadline = _deadline;
    if (deadline == null) return;
    final now = DateTime.now();
    final remainingMs = deadline.difference(now).inMilliseconds;
    if (remainingMs <= 0) {
      _ticker?.cancel();
      _ticker = null;
      _deadline = null;
      if (state.phase == EmergencyPhase.pendingCancel) {
        final kind = state.kind ?? AlertKind.sos;
        final trigger = state.trigger ?? AlertTrigger.inAppSos;
        _activate(
          kind: kind,
          trigger: trigger,
          silent: kind == AlertKind.silentSos,
        );
      } else if (state.live != null) {
        state = state.copyWith(secondsLeft: 0);
      } else if (state.phase == EmergencyPhase.confirming) {
        _activate(
          kind: AlertKind.deadManSwitch,
          trigger: AlertTrigger.deadManSwitch,
          silent: false,
          confirmationExpired: true,
        );
      }
      return;
    }
    final seconds = (remainingMs / 1000).ceil();
    if ((state.phase == EmergencyPhase.pendingCancel ||
            state.phase == EmergencyPhase.confirming) &&
        seconds != state.secondsLeft) {
      state = state.copyWith(secondsLeft: seconds);
    }
  }

  int _secondsLeft(DateTime now) {
    final deadline = _deadline;
    if (deadline == null) return 0;
    final remainingMs = deadline.difference(now).inMilliseconds;
    if (remainingMs <= 0) return 0;
    return (remainingMs / 1000).ceil();
  }

  void _stopRunningWork() {
    _ticker?.cancel();
    _ticker = null;
    _deadline = null;
    _engine?.stop();
    _engine = null;
    _runToken++;
  }

  GeoPoint? _currentLocation() {
    final journey = ref.read(journeyControllerProvider);
    if (journey.isActive) return journey.position;
    return ref.read(locationServiceProvider).currentPosition;
  }

  String? _journeyDestination() {
    final journey = ref.read(journeyControllerProvider);
    return journey.isActive ? journey.journey?.destination : null;
  }

  Incident _buildIncident({
    required DateTime endedAt,
    required String summary,
    required List<EventLogEntry> log,
  }) {
    final journey = ref.read(journeyControllerProvider);
    final snapshot = ref.read(cloudServiceProvider).latestHeartbeat;
    return Incident(
      id: state.incidentId ?? '',
      kind: state.kind ?? AlertKind.sos,
      trigger: state.trigger ?? AlertTrigger.inAppSos,
      startedAt: state.startedAt ?? endedAt,
      endedAt: endedAt,
      silent: state.silent,
      destination: journey.journey?.destination,
      location: state.location,
      tiersActivated: state.tiersActivated,
      dispatches: state.dispatches,
      log: log,
      summary: summary,
      heartbeatsSent: journey.heartbeatsSent,
      missedHeartbeats: snapshot?.missedCount ?? 0,
    );
  }

  void _applyBandLed(LedPattern pattern) {
    final band = ref.read(bandLinkProvider);
    if (band is InteractiveBand) {
      unawaited(_ignoreErrors(band.setLed(pattern)));
    }
  }

  void _confirmHaptic() {
    final band = ref.read(bandLinkProvider);
    if (band is InteractiveBand) {
      unawaited(_ignoreErrors(band.confirmHaptic()));
    }
  }

  Future<void> _ignoreErrors(Future<void> future) async {
    try {
      await future;
    } catch (_) {
      // A missing or disconnected band must not break the alert flow.
    }
  }

  EventLogEntry _entry(
    EventLogType type,
    String message, {
    bool silent = false,
  }) {
    return EventLogEntry(
      id: _uuid.v4(),
      at: DateTime.now(),
      type: type,
      message: message,
      silent: silent,
    );
  }
}
