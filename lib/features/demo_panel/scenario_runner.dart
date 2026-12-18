import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/safety_config.dart';
import '../../core/providers/app_providers.dart';
import '../../domain/models/alert.dart';
import '../../domain/models/heartbeat.dart';
import '../guardians/guardian_controller.dart';
import 'demo_metrics.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';
import 'demo_controller.dart';

/// The six scripted demo scenarios.
enum DemoScenarioId {
  aBandSos,
  bSilentPhone,
  cBatteryDied,
  dInternetOff,
  eAccidentalPress,
  fDuressPin,
}

class ScenarioInfo {
  const ScenarioInfo({
    required this.id,
    required this.code,
    required this.title,
    required this.summary,
    required this.steps,
  });

  final DemoScenarioId id;
  final String code;
  final String title;
  final String summary;
  final List<String> steps;
}

const demoScenarios = [
  ScenarioInfo(
    id: DemoScenarioId.aBandSos,
    code: 'A',
    title: 'Band pressed',
    summary: 'Can the band reach help within 15 seconds?',
    steps: ['Double press the band.', 'Check delivery to guardians and 112.'],
  ),
  ScenarioInfo(
    id: DemoScenarioId.bSilentPhone,
    code: 'B',
    title: 'Phone switched off',
    summary: 'The phone goes silent. The cloud keeps watch.',
    steps: [
      'Send a healthy heartbeat, then switch off the phone.',
      'Wait for the unanswered safety check to trigger help.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.cBatteryDied,
    code: 'C',
    title: 'Battery dies',
    summary: 'A low battery explains the silence.',
    steps: [
      'Send a heartbeat at 5% battery and switch off the phone.',
      'Check that only guardians receive a battery notice.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.dInternetOff,
    code: 'D',
    title: 'No internet',
    summary: 'SMS reaches help while the app is offline.',
    steps: [
      'Send an offline SOS and check the retry queue.',
      'Reconnect and verify every app delivery.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.eAccidentalPress,
    code: 'E',
    title: 'Accidental press',
    summary: 'The walker cancels before help is called.',
    steps: [
      'Press the band and enter the normal PIN.',
      'Check that no alert goes out.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.fDuressPin,
    code: 'F',
    title: 'Phone snatched',
    summary: 'The duress PIN looks like a cancellation.',
    steps: [
      'Enter the duress PIN during the cancel window.',
      'Check for a silent delivery to guardians and 112.',
    ],
  ),
];

class ScenarioState {
  const ScenarioState({
    this.active,
    this.running = false,
    this.narration = '',
    this.passed,
  });
  final DemoScenarioId? active;
  final bool running;
  final String narration;
  final bool? passed;
  ScenarioInfo? get info =>
      active == null ? null : demoScenarios.firstWhere((s) => s.id == active);
}

final scenarioRunnerProvider =
    NotifierProvider<ScenarioRunnerController, ScenarioState>(
      ScenarioRunnerController.new,
    );

class ScenarioRunnerController extends Notifier<ScenarioState> {
  _Run? _run;

  @override
  ScenarioState build() {
    ref.listen(emergencyControllerProvider, (_, next) => _run?.observe(next));
    ref.onDispose(() => _run?.abort('Runner closed.'));
    return const ScenarioState();
  }

  void stop() => _run?.abort('Stopped before verification.');

  void dismissNarration() {
    if (!state.running) state = const ScenarioState();
  }

  Future<void> start(DemoScenarioId id) async {
    if (_run != null) return;
    if (ref.read(appModeProvider) != AppMode.demo) {
      state = const ScenarioState(
        narration: 'Select Demo (simulated) on Home first.',
      );
      return;
    }
    final emergency = ref.read(emergencyControllerProvider);
    if (emergency.phase == EmergencyPhase.resolved) {
      ref.read(emergencyControllerProvider.notifier).acknowledge();
    } else if (emergency.phase != EmergencyPhase.idle) {
      state = const ScenarioState(
        narration:
            'Finish the current alert or notice before starting another run.',
      );
      return;
    }

    void narrate(String message) {
      state = ScenarioState(active: id, running: true, narration: message);
    }

    final run = _Run(ref, id, narrate);
    _run = run;
    final metrics = ref.read(demoMetricsProvider.notifier);
    metrics.beginScenario(demoScenarios.firstWhere((s) => s.id == id).code);
    narrate('Preparing the simulation.');
    var passed = false;
    String reason;
    try {
      reason = await run.execute();
      passed = true;
    } on _Failure catch (failure) {
      reason = failure.message;
    } catch (error, stack) {
      debugPrint('Scenario $id failed: $error\n$stack');
      reason = 'The simulation could not finish.';
    } finally {
      run.close();
    }
    if (!ref.mounted) return;
    metrics.finishScenario(passed: passed, reason: reason);
    _run = null;
    state = ScenarioState(active: id, passed: passed, narration: reason);
  }
}

class _Failure implements Exception {
  const _Failure(this.message);
  final String message;
}

/// A fresh observer and deadline for each run. Only controller events and
/// gateway records from this run can satisfy its checks.
class _Run {
  _Run(this.ref, this.id, this.say)
    : config = ref.read(safetyConfigProvider),
      actions = ref.read(demoActionsProvider),
      controller = ref.read(emergencyControllerProvider.notifier);

  final Ref ref;
  final DemoScenarioId id;
  final void Function(String) say;
  final SafetyConfig config;
  final DemoActions actions;
  final EmergencyController controller;
  final _abort = Completer<String>();
  final _deliveries = <AlertDispatch>[];
  Timer? _deadline;
  Timer? _window;
  StreamSubscription<AlertDispatch>? _gateway;
  StreamSubscription<DeadManSignal>? _signals;
  Completer<void>? _change;
  bool _alarmObserved = false;
  bool _promptObserved = false;

  EmergencyState get emergency => ref.read(emergencyControllerProvider);
  JourneyState get journey => ref.read(journeyControllerProvider);
  Set<String> get guardians => ref
      .read(guardianListProvider)
      .where((g) => g.phone.trim().isNotEmpty)
      .map((g) => g.id)
      .toSet();

  void observe(EmergencyState next) {
    _alarmObserved |= next.isActive || next.tiersActivated.isNotEmpty;
    _promptObserved |= next.isConfirming;
    final change = _change;
    if (change != null && !change.isCompleted) change.complete();
  }

  void abort(String reason) {
    if (!_abort.isCompleted) _abort.complete(reason);
  }

  void close() {
    _deadline?.cancel();
    _window?.cancel();
    _gateway?.cancel();
    _signals?.cancel();
  }

  Future<T> _guard<T>(Future<T> work) async {
    final value = await Future.any<T>([
      work,
      _abort.future.then<T>((reason) => throw _Failure(reason)),
    ]);
    if (_abort.isCompleted) throw _Failure(await _abort.future);
    return value;
  }

  Future<void> _until(bool Function(EmergencyState) matches) async {
    while (!matches(emergency)) {
      _change = Completer<void>();
      await _guard(_change!.future);
    }
    _change = null;
  }

  void _require(bool ok, String message) {
    if (!ok) throw _Failure(message);
  }

  Future<String> execute() async {
    final silence =
        id == DemoScenarioId.bSilentPhone || id == DemoScenarioId.cBatteryDied;
    final interval =
        ref.read(journeyControllerProvider.notifier).monitorConfig ?? config;
    final budget = silence
        ? interval.heartbeatInterval * (interval.missedHeartbeatThreshold + 1) +
              config.confirmWindow
        : config.cancelWindow;
    _deadline = Timer(
      id == DemoScenarioId.aBandSos
          ? const Duration(seconds: 15)
          : budget + config.scaled(const Duration(seconds: 10)),
      () => abort('Timed out waiting for the required safety events.'),
    );
    if (id != DemoScenarioId.dInternetOff && id != DemoScenarioId.fDuressPin) {
      _require(
        actions.isDemoBand,
        'This scenario requires the simulated band.',
      );
    }
    if (!actions.internetAvailable || actions.queuedAlerts > 0) {
      await _guard(actions.setInternetAvailable(true));
    }
    if (journey.phoneSilent) {
      if (actions.isDemoBand) actions.setBandBattery(82);
      await _guard(actions.setPhoneOff(false));
    }
    _gateway = ref
        .read(alertGatewayProvider)
        .dispatches
        .listen(_deliveries.add);
    return switch (id) {
      DemoScenarioId.aBandSos => _band(),
      DemoScenarioId.bSilentPhone => _silence(false),
      DemoScenarioId.cBatteryDied => _silence(true),
      DemoScenarioId.dInternetOff => _offline(),
      DemoScenarioId.eAccidentalPress => _cancel(),
      DemoScenarioId.fDuressPin => _duress(),
    };
  }

  Future<String> _press() async {
    _require(
      actions.doublePressBand(),
      'Reconnect the demo band and try again.',
    );
    await _until(
      (s) => s.isPending && s.trigger == AlertTrigger.bandDoublePress,
    );
    return emergency.incidentId!;
  }

  Future<List<AlertDispatch>> _tierOne(
    String incident,
    AlertTrigger trigger,
  ) async {
    await _until(
      (s) =>
          s.incidentId == incident &&
          s.isActive &&
          s.trigger == trigger &&
          s.tiersActivated.contains(EscalationTier.tier1),
    );
    final delivered = emergency.dispatches
        .where(
          (d) =>
              d.alertId == incident &&
              d.status == AlertDispatchStatus.delivered &&
              (d.recipient.kind == RecipientKind.guardian ||
                  d.recipient.kind == RecipientKind.police),
        )
        .toList();
    final ids = delivered.map((d) => d.recipient.id).toSet();
    _require(
      guardians.isNotEmpty &&
          ids.containsAll(guardians) &&
          delivered.any(
            (d) =>
                d.recipient.kind == RecipientKind.police &&
                d.recipient.phone == AppConstants.emergencyNumber,
          ),
      'Missing a Tier 1 delivery to a guardian or 112.',
    );
    return delivered;
  }

  Future<String> _band() async {
    final pressed = DateTime.now();
    final incident = await _press();
    say('The band was pressed. Waiting for the cancel window to close.');
    final deliveries = await _tierOne(incident, AlertTrigger.bandDoublePress);
    _require(
      deliveries.every(
        (d) => d.at.difference(pressed) <= const Duration(seconds: 15),
      ),
      'The alert took longer than 15 seconds.',
    );
    return 'The band reached guardians and 112 within 15 seconds.';
  }

  Future<String> _silence(bool low) async {
    final phone = ref.read(journeyControllerProvider.notifier);
    final cloud = ref.read(cloudServiceProvider);
    if (low) {
      actions.setBandBatteryLow();
    } else {
      actions.setBandBattery(82);
    }
    if (!journey.isActive) {
      _require(
        await _guard(phone.startJourney(destination: 'Simulated walk')),
        'Could not start a journey.',
      );
    } else {
      await _guard(phone.checkIn());
    }
    final beat = cloud.latestHeartbeat;
    if (beat == null ||
        beat.sessionId != journey.journey?.id ||
        beat.lastReceivedAt == null ||
        beat.batteryLow != low) {
      throw const _Failure(
        'The cloud did not receive the expected battery reading.',
      );
    }
    final signal = Completer<DeadManSignal>();
    _signals = cloud.deadManSignals.listen((event) {
      if (event.sessionId == beat.sessionId && !signal.isCompleted) {
        signal.complete(event);
      }
    });
    _require(
      await _guard(actions.setPhoneOff(true)),
      'Could not switch off the phone.',
    );
    say(
      low ? 'The cloud saw 5% battery before the phone went silent.' : 'Phone switched off. Heartbeats stopped. The cloud is still watching.',
    );
    final event = await _guard(signal.future);
    _require(
      event.lastHeartbeatAt == beat.lastReceivedAt &&
          event.missedHeartbeats >= beat.missedThreshold &&
          event.kind ==
              (low
                  ? DeadManSignalKind.batteryDied
                  : DeadManSignalKind.needsConfirmation),
      'Unexpected cloud signal after silence.',
    );
    if (low) {
      await _until(
        (s) =>
            s.phase == EmergencyPhase.notice &&
            s.kind == AlertKind.batteryDied &&
            s.dispatches.isNotEmpty,
      );
      final notices = emergency.dispatches;
      _require(
        !_alarmObserved &&
            !_promptObserved &&
            guardians.isNotEmpty &&
            notices.every(
              (d) =>
                  d.alertId == emergency.incidentId &&
                  d.status == AlertDispatchStatus.delivered &&
                  d.recipient.kind == RecipientKind.guardian,
            ) &&
            notices.map((d) => d.recipient.id).toSet().containsAll(guardians) &&
            _deliveries.every(
              (d) => d.recipient.kind == RecipientKind.guardian,
            ),
        'The battery notice was incomplete or triggered an alarm.',
      );
    } else {
      await _until((s) => s.isConfirming);
      final prompt = emergency;
      say(
        'The cloud missed ${event.missedHeartbeats} heartbeats. Nobody can answer the safety check.',
      );
      await _tierOne(prompt.incidentId!, AlertTrigger.deadManSwitch);
      _require(
        emergency.kind == AlertKind.deadManSwitch &&
            emergency.confirmationExpired,
        'Help was requested before the safety check expired.',
      );
    }
    _require(
      journey.phoneSilent &&
          journey.monitoring &&
          cloud.latestHeartbeat?.receivedCount == beat.receivedCount &&
          cloud.latestHeartbeat?.sessionId == beat.sessionId,
      'The phone did not stay silent.',
    );
    return low
        ? 'Only guardians received the battery notice. No alarm was raised.'
        : 'Phone still off. The cloud alerted guardians and 112 after no answer.';
  }

  Future<void> _pause(Duration duration) {
    final window = Completer<void>();
    _window = Timer(duration, window.complete);
    return _guard(window.future);
  }

  Future<String> _offline() async {
    await _guard(actions.setInternetAvailable(false));
    say('The internet is off. Waiting for SMS fallback.');
    _require(controller.triggerInAppSos(), 'Could not start SOS.');
    final incident = emergency.incidentId!;
    controller.sendNow();
    final sms = await _tierOne(incident, AlertTrigger.inAppSos);
    _require(
      sms.every(
            (d) => d.channel == DeliveryChannel.smsFallback && d.queuedForRetry,
          ) &&
          actions.queuedAlerts >= sms.length,
      'SMS fallback or the retry queue was missing.',
    );
    say('SMS reached help. Reconnecting to deliver the queued app alerts.');
    await _pause(config.scaled(const Duration(seconds: 4)));
    final queued = emergency.dispatches
        .where((d) => d.alertId == incident && d.queuedForRetry)
        .toList();
    final count = await _guard(actions.setInternetAvailable(true));
    final retries = emergency.dispatches.where(
      (d) =>
          d.alertId == incident &&
          d.channel == DeliveryChannel.appAlert &&
          d.status == AlertDispatchStatus.delivered &&
          emergency.log.any((entry) => entry.message == d.note),
    );
    _require(
      count == queued.length &&
          count >= sms.length &&
          actions.queuedAlerts == 0 &&
          actions.internetAvailable &&
          retries
              .map((d) => d.recipient.id)
              .toSet()
              .containsAll(queued.map((d) => d.recipient.id)),
      'Some queued alerts were not delivered and logged.',
    );
    return 'SMS reached help offline. All $count queued app alerts were delivered and logged after reconnection.';
  }

  Future<String> _cancel() async {
    say('The band was pressed by mistake. Entering the normal PIN.');
    await _press();
    _require(
      controller.cancelWithPin(AppConstants.normalPin) ==
              PinOutcome.cancelled &&
          emergency.phase == EmergencyPhase.idle,
      'The normal PIN did not cancel the alert.',
    );
    say('Cancellation accepted. Checking that no alert goes out.');
    // Observe the entire risk window after the positive cancellation event.
    await _pause(config.cancelWindow);
    _require(
      !_alarmObserved &&
          _deliveries.isEmpty &&
          emergency.phase == EmergencyPhase.idle &&
          emergency.dispatches.isEmpty,
      'An alert followed the cancellation.',
    );
    return 'The normal PIN cancelled the accidental press. No alert went out.';
  }

  Future<String> _duress() async {
    say('The phone was snatched. The walker enters the duress PIN.');
    await _pause(config.scaled(const Duration(seconds: 4)));
    _require(
      controller.triggerInAppSos() && emergency.isPending,
      'Could not open the cancel window.',
    );
    final incident = emergency.incidentId!;
    _require(
      controller.cancelWithPin(AppConstants.duressPin) == PinOutcome.duress,
      'The duress PIN was not accepted.',
    );
    await _tierOne(incident, AlertTrigger.duressPin);
    _require(
      emergency.isSilentActive &&
          emergency.kind == AlertKind.silentSos &&
          !emergency.shouldForceScreen,
      'The alert did not stay silent.',
    );
    return 'The duress PIN silently alerted guardians and 112.';
  }
}
