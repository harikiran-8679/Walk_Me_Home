import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/providers/app_providers.dart';
import '../emergency/emergency_controller.dart';
import '../journey/journey_controller.dart';

/// Demo-only actions used by the Demo Control Panel and Scenario Runner.
///
/// Only this class drives the simulated band, the demo shake input, the phone
/// off switch, and the internet toggle. Features keep reading the normal
/// interfaces and providers.
final demoActionsProvider = Provider<DemoActions>((ref) {
  return DemoActions(ref);
});

class DemoActions {
  DemoActions(this._ref);

  final Ref _ref;

  bool get isDemoBand => AppConfig.useMockWearable;

  bool doublePressBand() {
    return _ref.read(mockWearableServiceProvider).simulateDoublePress();
  }

  bool longPressBand() {
    return _ref.read(mockWearableServiceProvider).simulateLongPress();
  }

  void setBandBattery(int percent) {
    _ref.read(mockWearableServiceProvider).simulateBatteryUpdate(percent);
  }

  void setBandBatteryLow([int percent = 5]) {
    _ref.read(mockWearableServiceProvider).simulateBatteryLow(percent);
  }

  void disconnectBand() {
    _ref.read(mockWearableServiceProvider).simulateDisconnect();
  }

  void bandHeartbeat() {
    _ref.read(mockWearableServiceProvider).simulateHeartbeat();
  }

  Future<void> reconnectBand() {
    return _ref.read(wearableServiceProvider).connect();
  }

  void simulateShake() {
    _ref.read(demoMotionServiceProvider).simulateShake();
  }

  /// Switches the phone off or on during an active journey.
  ///
  /// Phone off stops heartbeats. The cloud monitor keeps running.
  Future<bool> setPhoneOff(bool off) {
    return _ref.read(journeyControllerProvider.notifier).setPhoneSilent(off);
  }

  bool get internetAvailable => _ref.read(internetAvailableProvider);

  /// Sets the simulated internet state. When internet returns, queued alerts
  /// are retried as simulated deliveries and added to the emergency log.
  Future<int> setInternetAvailable(bool available) async {
    _ref.read(internetAvailableProvider.notifier).setAvailable(available);
    if (!available) return 0;
    final retried = await _ref.read(alertGatewayProvider).retryQueued();
    if (retried.isNotEmpty) {
      _ref
          .read(emergencyControllerProvider.notifier)
          .recordRetriedDispatches(retried);
    }
    return retried.length;
  }

  int get queuedAlerts => _ref.read(alertGatewayProvider).queuedCount;
}
