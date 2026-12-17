import 'dart:async';

import '../../domain/models/wearable_event.dart';
import '../../domain/models/wearable_status.dart';
import '../../domain/services/wearable_service.dart';

/// Simulated band used for the demo and scenario runner.
///
/// The Demo Control Panel and Scenario Runner drive it through the `simulate*`
/// methods. Features only ever see [WearableEvent]s and [WearableStatus].
class MockWearableService implements WearableService {
  MockWearableService({
    int initialBatteryPercent = 82,
    this.batteryLowThreshold = 10,
  }) : _status = WearableStatus(
         connection: BandConnection.connected,
         batteryPercent: _clampBattery(initialBatteryPercent),
         updatedAt: DateTime.now(),
         isMock: true,
       );

  final int batteryLowThreshold;

  final StreamController<WearableEvent> _events =
      StreamController<WearableEvent>.broadcast();
  final StreamController<WearableStatus> _statuses =
      StreamController<WearableStatus>.broadcast();

  WearableStatus _status;
  LedPattern _lastLedPattern = LedPattern.idle;
  int _hapticConfirmCount = 0;

  @override
  Stream<WearableEvent> get events => _events.stream;

  @override
  Stream<WearableStatus> get status => _statuses.stream;

  @override
  WearableStatus get currentStatus => _status;

  LedPattern get lastLedPattern => _lastLedPattern;

  int get hapticConfirmCount => _hapticConfirmCount;

  @override
  Future<void> connect() async {
    if (_events.isClosed || _status.isConnected) return;
    _updateStatus(BandConnection.connected);
    _emit(WearableEventType.connected);
  }

  @override
  Future<void> disconnect() async {
    _markDisconnected();
  }

  @override
  Future<void> confirmHaptic() async {
    if (_events.isClosed || !_status.isConnected) return;
    _hapticConfirmCount++;
  }

  @override
  Future<void> setLed(LedPattern p) async {
    if (_events.isClosed) return;
    _lastLedPattern = p;
  }

  // ---------------------------------------------------------------------------
  // Demo drivers. These are called only by the Demo Control Panel / scenarios.
  // ---------------------------------------------------------------------------

  /// Returns false when the simulated band is disconnected.
  bool simulateDoublePress() {
    if (_events.isClosed || !_status.isConnected) return false;
    _emit(WearableEventType.buttonDoublePress);
    return true;
  }

  /// Returns false when the simulated band is disconnected.
  bool simulateLongPress() {
    if (_events.isClosed || !_status.isConnected) return false;
    _emit(WearableEventType.buttonLongPress);
    return true;
  }

  /// Emits a normal battery update, plus batteryLow when at or below the threshold.
  void simulateBatteryUpdate(int percent) {
    if (_events.isClosed) return;
    final value = _clampBattery(percent);
    _updateStatus(_status.connection, batteryPercent: value);
    _emit(WearableEventType.batteryUpdate, batteryPercent: value);
    if (value <= batteryLowThreshold) {
      _emit(WearableEventType.batteryLow, batteryPercent: value);
    }
  }

  /// Drops the simulated band battery to a low value.
  void simulateBatteryLow([int percent = 5]) {
    final value = percent > batteryLowThreshold ? batteryLowThreshold : percent;
    simulateBatteryUpdate(value);
  }

  /// Simulates the band losing its Bluetooth link (or running out of battery).
  void simulateDisconnect() {
    _markDisconnected();
  }

  /// Simulates a band heartbeat. Cloud heartbeat pings are separate.
  void simulateHeartbeat() {
    if (_events.isClosed || !_status.isConnected) return;
    _emit(WearableEventType.heartbeat);
  }

  @override
  Future<void> dispose() async {
    if (_events.isClosed) return;
    await _events.close();
    await _statuses.close();
  }

  void _markDisconnected() {
    if (_events.isClosed || !_status.isConnected) return;
    _updateStatus(BandConnection.disconnected);
    _emit(WearableEventType.disconnected);
  }

  void _updateStatus(BandConnection connection, {int? batteryPercent}) {
    _status = WearableStatus(
      connection: connection,
      batteryPercent: batteryPercent ?? _status.batteryPercent,
      updatedAt: DateTime.now(),
      isMock: true,
    );
    if (!_statuses.isClosed) _statuses.add(_status);
  }

  void _emit(WearableEventType type, {int? batteryPercent}) {
    if (_events.isClosed) return;
    _events.add(
      WearableEvent(
        type: type,
        at: DateTime.now(),
        batteryPercent: batteryPercent ?? _status.batteryPercent,
      ),
    );
  }

  static int _clampBattery(int value) =>
      value < 0 ? 0 : (value > 100 ? 100 : value);
}
