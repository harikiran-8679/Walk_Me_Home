import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/providers/app_providers.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';
import 'demo_controller.dart';

/// The six scripted demo scenarios.
enum DemoScenarioId {
  aBandSos,
  bSilentPhone,
  cBatteryDied,
  dDuressPin,
  eInternetOff,
  fShakeSos,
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

const List<ScenarioInfo> demoScenarios = [
  ScenarioInfo(
    id: DemoScenarioId.aBandSos,
    code: 'A',
    title: 'Band SOS — full escalation',
    summary:
        'Double press the band. Watch the 5 s cancel window, then Tier 1, '
        'Tier 2, and Tier 3.',
    steps: [
      'Double press the demo band.',
      'The cancel window counts down for 5 s. Do not enter a PIN.',
      'The alert becomes active. Tier 1 goes to guardians and 112.',
      'Tier 2 alerts verified volunteers within 300 m.',
      'Tier 3 widens to 500 m and adds fixed responders.',
      'Open guardian view to see deliveries. Stand down with PIN 1234.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.bSilentPhone,
    code: 'B',
    title: 'Phone goes silent — dead-man switch',
    summary:
        'Switch the phone off during a journey. The cloud monitor keeps '
        'running, asks "Are you OK?", then escalates when nobody answers.',
    steps: [
      'Start a journey if none is active.',
      'Phone off: heartbeats stop but the cloud monitor keeps ticking.',
      'After 3 missed heartbeats, "Are you OK?" opens with the confirm window.',
      'No answer starts the no-response alert and escalation.',
      'Stand down with PIN 1234, then switch the phone on in the Demo '
          'Control Panel.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.cBatteryDied,
    code: 'C',
    title: 'Battery dies — guardians-only notice',
    summary:
        'Drop the band battery, send one low-battery heartbeat, then switch '
        'the phone off. Guardians get a notice, not an alarm.',
    steps: [
      'Start a journey if none is active.',
      'Set the demo band battery to 5%.',
      'Send a check-in heartbeat so the cloud sees low battery.',
      'Phone off: heartbeats stop.',
      'The cloud monitor raises battery-died. Guardians get a notice only.',
      'No 112 alert, no volunteers, no alarm. Acknowledge the notice.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.dDuressPin,
    code: 'D',
    title: 'Duress PIN — silent SOS',
    summary:
        'Enter duress PIN 1122 at the cancel prompt. The screen looks '
        'cancelled while a silent alert runs in the background.',
    steps: [
      'In-app SOS starts the cancel window.',
      'PIN 1122 is entered at the cancel prompt.',
      'The screen returns to normal, as if cancelled.',
      'A silent alert escalates with no sound or vibration.',
      'Open guardian view from Home. Stand down with PIN 1234.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.eInternetOff,
    code: 'E',
    title: 'Internet off — SMS fallback and retry',
    summary:
        'Turn the internet off, raise an SOS, then restore internet. Alerts '
        'use simulated SMS fallback, queue, and retry.',
    steps: [
      'Simulated internet is switched off.',
      'SOS becomes active straight away.',
      'Each tier sends simulated SMS fallback and queues app alerts.',
      'Internet returns.',
      'Queued app alerts are delivered and added to the timeline.',
      'Stand down with PIN 1234.',
    ],
  ),
  ScenarioInfo(
    id: DemoScenarioId.fShakeSos,
    code: 'F',
    title: 'Shake SOS — hands-free trigger',
    summary:
        'Send three shake peaks above 2.7 g inside 900 ms and watch the '
        'shake trigger open the cancel window.',
    steps: [
      'Three shake peaks go to the motion service.',
      'The shake trigger opens the 5 s cancel window.',
      'The alert becomes active and escalation starts.',
      'Open guardian view to see deliveries. Stand down with PIN 1234.',
    ],
  ),
];

ScenarioInfo demoScenarioInfo(DemoScenarioId id) {
  return demoScenarios.firstWhere((scenario) => scenario.id == id);
}

/// State of the scripted Scenario Runner.
class ScenarioState {
  const ScenarioState({
    this.active,
    this.running = false,
    this.completed = false,
    this.narration = '',
  });

  final DemoScenarioId? active;
  final bool running;
  final bool completed;
  final String narration;

  ScenarioInfo? get info => active == null ? null : demoScenarioInfo(active!);

  ScenarioState copyWith({
    DemoScenarioId? active,
    bool? running,
    bool? completed,
    String? narration,
  }) {
    return ScenarioState(
      active: active ?? this.active,
      running: running ?? this.running,
      completed: completed ?? this.completed,
      narration: narration ?? this.narration,
    );
  }
}

final scenarioRunnerProvider =
    NotifierProvider<ScenarioRunnerController, ScenarioState>(
      ScenarioRunnerController.new,
    );

class ScenarioRunnerController extends Notifier<ScenarioState> {
  int _runId = 0;
  bool _disposed = false;

  @override
  ScenarioState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _runId++;
    });
    return const ScenarioState();
  }

  bool _live(int runId) => !_disposed && runId == _runId;

  /// Stop the running scenario. Phone and internet demo state stay as they are.
  void stop() {
    _runId++;
    state = const ScenarioState(narration: 'Scenario stopped.');
  }

  void dismissNarration() {
    if (!state.running) state = const ScenarioState();
  }

  Future<void> start(DemoScenarioId id) async {
    if (state.running) stop();
    final runId = ++_runId;

    final emergency = ref.read(emergencyControllerProvider);
    if (emergency.phase != EmergencyPhase.idle &&
        emergency.phase != EmergencyPhase.resolved) {
      state = ScenarioState(
        active: id,
        narration:
            'Finish or stand down the current alert first, then run this '
            'scenario.',
      );
      return;
    }
    if (emergency.phase == EmergencyPhase.resolved) {
      ref.read(emergencyControllerProvider.notifier).acknowledge();
    }

    final info = demoScenarioInfo(id);
    state = ScenarioState(
      active: id,
      running: true,
      narration: 'Running ${info.code}: ${info.title}...',
    );

    switch (id) {
      case DemoScenarioId.aBandSos:
        await _runBandSos(runId);
      case DemoScenarioId.bSilentPhone:
        await _runSilentPhone(runId);
      case DemoScenarioId.cBatteryDied:
        await _runBatteryDied(runId);
      case DemoScenarioId.dDuressPin:
        _runDuressPin(runId);
      case DemoScenarioId.eInternetOff:
        await _runInternetOff(runId);
      case DemoScenarioId.fShakeSos:
        await _runShakeSos(runId);
    }
  }

  void _narrate(int runId, String text) {
    if (!_live(runId)) return;
    state = state.copyWith(running: true, narration: text);
  }

  void _finish(int runId, String text) {
    if (!_live(runId)) return;
    state = ScenarioState(
      active: state.active,
      completed: true,
      narration: text,
    );
  }

  void _fail(int runId, String text) {
    if (!_live(runId)) return;
    state = ScenarioState(active: state.active, narration: text);
  }

  Future<bool> _wait(int runId, Duration duration) async {
    await Future<void>.delayed(duration);
    return _live(runId);
  }

  Future<bool> _ensureJourney(int runId, String narration) async {
    if (ref.read(journeyControllerProvider).isActive) return true;
    _narrate(runId, narration);
    final started = await ref
        .read(journeyControllerProvider.notifier)
        .startJourney(
          destination: AppConstants.demoDestination,
          expectedMinutes: 15,
        );
    return started && _live(runId);
  }

  Duration get _tier2ToTier3Gap {
    final config = ref.read(safetyConfigProvider);
    final gap = config.tier3Delay - config.tier2Delay;
    return gap.isNegative ? Duration.zero : gap;
  }

  Future<void> _runBandSos(int runId) async {
    final actions = ref.read(demoActionsProvider);
    if (!actions.isDemoBand) {
      _fail(
        runId,
        'This scenario needs the demo band (USE_MOCK_WEARABLE=true).',
      );
      return;
    }
    final config = ref.read(safetyConfigProvider);
    if (!actions.doublePressBand()) {
      _fail(
        runId,
        'The demo band is disconnected. Reconnect it in the Demo Control '
        'Panel, then run again.',
      );
      return;
    }
    _narrate(
      runId,
      'Band double press received. Cancel window '
      '${config.cancelWindow.inSeconds} s. Do not enter a PIN.',
    );
    if (!await _wait(
      runId,
      config.cancelWindow + const Duration(milliseconds: 300),
    )) {
      return;
    }
    _narrate(
      runId,
      'SOS active. Tier 1 sent to guardians and the 112 control room.',
    );
    if (!await _wait(
      runId,
      config.tier2Delay + const Duration(milliseconds: 200),
    )) {
      return;
    }
    _narrate(
      runId,
      'Tier 2 sent to verified volunteers within '
      '${config.tier2RadiusMeters.round()} m.',
    );
    if (!await _wait(
      runId,
      _tier2ToTier3Gap + const Duration(milliseconds: 250),
    )) {
      return;
    }
    _finish(
      runId,
      'Tier 3 widened to ${config.tier3RadiusMeters.round()} m and fixed '
      'responders. Open guardian view to see deliveries. Stand down with PIN '
      '1234.',
    );
  }

  Future<void> _runSilentPhone(int runId) async {
    final actions = ref.read(demoActionsProvider);
    if (!await _ensureJourney(
      runId,
      'Starting a journey for the phone-off scenario...',
    )) {
      _fail(runId, 'Could not start a journey for this scenario.');
      return;
    }
    if (!_live(runId)) return;
    await actions.setPhoneOff(false);
    if (!_live(runId)) return;
    final config = ref.read(safetyConfigProvider);
    if (!await actions.setPhoneOff(true)) {
      _fail(runId, 'Phone off needs an active journey.');
      return;
    }
    _narrate(
      runId,
      'Phone is off. Heartbeats stopped. The cloud monitor keeps running.',
    );
    final detectDelay =
        config.heartbeatInterval * (config.missedHeartbeatThreshold + 0.25) +
        const Duration(milliseconds: 300);
    if (!await _wait(runId, detectDelay)) return;
    _narrate(
      runId,
      '"Are you OK?" prompt is open with a '
      '${config.confirmWindow.inSeconds} s confirm window. Do not answer.',
    );
    if (!await _wait(
      runId,
      config.confirmWindow + const Duration(milliseconds: 350),
    )) {
      return;
    }
    _narrate(
      runId,
      'No answer. No-response alert active. Tier 1 sent to guardians and 112.',
    );
    if (!await _wait(
      runId,
      config.tier2Delay + const Duration(milliseconds: 200),
    )) {
      return;
    }
    _narrate(
      runId,
      'Tier 2 sent to verified volunteers within '
      '${config.tier2RadiusMeters.round()} m.',
    );
    if (!await _wait(
      runId,
      _tier2ToTier3Gap + const Duration(milliseconds: 250),
    )) {
      return;
    }
    _finish(
      runId,
      'Escalation complete. Stand down with PIN 1234, then switch the phone '
      'back on in the Demo Control Panel.',
    );
  }

  Future<void> _runBatteryDied(int runId) async {
    final actions = ref.read(demoActionsProvider);
    if (!actions.isDemoBand) {
      _fail(
        runId,
        'This scenario needs the demo band (USE_MOCK_WEARABLE=true).',
      );
      return;
    }
    if (!await _ensureJourney(
      runId,
      'Starting a journey for the battery-died scenario...',
    )) {
      _fail(runId, 'Could not start a journey for this scenario.');
      return;
    }
    if (!_live(runId)) return;
    await actions.setPhoneOff(false);
    if (!_live(runId)) return;
    actions.setBandBatteryLow(5);
    await ref.read(journeyControllerProvider.notifier).checkIn();
    if (!_live(runId)) return;
    _narrate(
      runId,
      'Band battery at 5%. Low-battery heartbeat sent to the cloud monitor.',
    );
    if (!await actions.setPhoneOff(true)) {
      _fail(runId, 'Phone off needs an active journey.');
      return;
    }
    final config = ref.read(safetyConfigProvider);
    _narrate(
      runId,
      'Phone off after low battery. Heartbeats stopped. Guardians will get a '
      'notice only.',
    );
    final detectDelay =
        config.heartbeatInterval * (config.missedHeartbeatThreshold + 0.25) +
        const Duration(milliseconds: 350);
    if (!await _wait(runId, detectDelay)) return;
    _finish(
      runId,
      'Battery-died notice sent to guardians only. No 112 alert, no '
      'volunteers, no alarm. Acknowledge the notice.',
    );
  }

  void _runDuressPin(int runId) {
    final controller = ref.read(emergencyControllerProvider.notifier);
    if (!controller.triggerInAppSos()) {
      _fail(
        runId,
        'Could not start the cancel window. Finish the alert first.',
      );
      return;
    }
    final outcome = controller.cancelWithPin(AppConstants.duressPin);
    if (outcome != PinOutcome.duress) {
      _fail(runId, 'The duress PIN path did not start.');
      return;
    }
    _finish(
      runId,
      'PIN 1122 entered at the cancel prompt. The screen looks cancelled. A '
      'silent alert is running in the background. Open Guardian view from '
      'Home to see it. Stand down with PIN 1234.',
    );
  }

  Future<void> _runInternetOff(int runId) async {
    final actions = ref.read(demoActionsProvider);
    await actions.setInternetAvailable(false);
    if (!_live(runId)) return;
    final config = ref.read(safetyConfigProvider);
    final controller = ref.read(emergencyControllerProvider.notifier);
    if (!controller.triggerInAppSos()) {
      await actions.setInternetAvailable(true);
      _fail(
        runId,
        'Could not start the alert. Finish the current alert first.',
      );
      return;
    }
    controller.sendNow();
    _narrate(
      runId,
      'Internet is off. SOS active. Tier 1 sends simulated SMS fallback and '
      'queues app alerts.',
    );
    if (!await _wait(
      runId,
      config.tier2Delay + const Duration(milliseconds: 200),
    )) {
      return;
    }
    _narrate(
      runId,
      'Tier 2 sends simulated SMS fallback and queues app alerts.',
    );
    if (!await _wait(
      runId,
      _tier2ToTier3Gap + const Duration(milliseconds: 250),
    )) {
      return;
    }
    _narrate(
      runId,
      'Tier 3 sends simulated SMS fallback and queues app alerts. Internet is '
      'still off.',
    );
    final retried = await actions.setInternetAvailable(true);
    if (!_live(runId)) return;
    _finish(
      runId,
      'Internet restored. $retried queued app alerts delivered (simulated) and '
      'added to the timeline. Stand down with PIN 1234.',
    );
  }

  Future<void> _runShakeSos(int runId) async {
    final actions = ref.read(demoActionsProvider);
    actions.simulateShake();
    _narrate(runId, 'Shaking phone: three peaks above 2.7 g inside 900 ms.');
    if (!await _wait(runId, const Duration(milliseconds: 80))) return;
    final emergency = ref.read(emergencyControllerProvider);
    if (emergency.phase != EmergencyPhase.pendingCancel) {
      _fail(
        runId,
        'Shake was not detected. Finish the current alert first, then try '
        'again.',
      );
      return;
    }
    final config = ref.read(safetyConfigProvider);
    _narrate(
      runId,
      'Shake detected. Cancel window ${config.cancelWindow.inSeconds} s. Do '
      'not enter a PIN.',
    );
    if (!await _wait(
      runId,
      config.cancelWindow + const Duration(milliseconds: 250),
    )) {
      return;
    }
    _narrate(runId, 'Shake SOS active. Tier 1 sent to guardians and 112.');
    if (!await _wait(
      runId,
      config.tier2Delay + const Duration(milliseconds: 200),
    )) {
      return;
    }
    _narrate(
      runId,
      'Tier 2 sent to verified volunteers within '
      '${config.tier2RadiusMeters.round()} m.',
    );
    if (!await _wait(
      runId,
      _tier2ToTier3Gap + const Duration(milliseconds: 250),
    )) {
      return;
    }
    _finish(
      runId,
      'Tier 3 widened to ${config.tier3RadiusMeters.round()} m and fixed '
      'responders. Stand down with PIN 1234.',
    );
  }
}
