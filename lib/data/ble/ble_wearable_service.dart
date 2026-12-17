import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../domain/models/wearable_event.dart';
import '../../domain/models/wearable_status.dart';
import '../../domain/services/wearable_service.dart';
import 'ble_constants.dart';

/// Real BLE band implementation. It compiles today, but it has not been tested
/// with hardware. Select it with `--dart-define=USE_MOCK_WEARABLE=false`.
///
/// REAL HARDWARE REQUIRED:
/// - Replace the placeholder GATT UUIDs in [BandGatt] with firmware UUIDs.
/// - Confirm button payloads (1 byte: 1 = double, 2 = long) and LED/haptic writes.
/// - Test scanning, permissions, bonding, reconnect, and battery notifications.
/// - The optional band SIM/GPS is not implemented here. Phone location is sent
///   in cloud heartbeats instead.
///
/// License note: flutter_blue_plus 2.x needs a license argument on connect.
/// This prototype uses [License.nonprofit] (personal, nonprofit, education).
/// Commercial use needs a paid [License.commercial] from the package owner.
class BleWearableService implements WearableService {
  BleWearableService({this.batteryLowThreshold = 10});

  final int batteryLowThreshold;

  final StreamController<WearableEvent> _events =
      StreamController<WearableEvent>.broadcast();
  final StreamController<WearableStatus> _statuses =
      StreamController<WearableStatus>.broadcast();

  WearableStatus _status = const WearableStatus(
    connection: BandConnection.disconnected,
    isMock: false,
  );

  BluetoothDevice? _device;
  BluetoothCharacteristic? _commandCharacteristic;
  StreamSubscription<List<int>>? _buttonSubscription;
  StreamSubscription<List<int>>? _batterySubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;

  int? _batteryPercent;
  bool _connecting = false;
  bool _remoteDisconnectHandled = false;

  @override
  Stream<WearableEvent> get events => _events.stream;

  @override
  Stream<WearableStatus> get status => _statuses.stream;

  @override
  WearableStatus get currentStatus => _status;

  @override
  Future<void> connect() async {
    if (_connecting || _status.isConnected || _events.isClosed) return;
    _connecting = true;
    _updateStatus(BandConnection.connecting);

    StreamSubscription<List<ScanResult>>? scanSubscription;
    try {
      if (!await FlutterBluePlus.isSupported) {
        _updateStatus(BandConnection.disconnected);
        return;
      }
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        // REAL HARDWARE: prompt the user to switch Bluetooth on, then retry.
        _updateStatus(BandConnection.disconnected);
        return;
      }

      ScanResult? found;
      scanSubscription = FlutterBluePlus.scanResults.listen((results) {
        if (found != null) return;
        for (final result in results) {
          final name = result.device.platformName.isNotEmpty
              ? result.device.platformName
              : result.device.advName;
          if (name.isNotEmpty) {
            found = result;
            break;
          }
        }
      });

      await FlutterBluePlus.startScan(
        withServices: [BandGatt.serviceUuid],
        timeout: const Duration(seconds: 8),
      );
      await FlutterBluePlus.isScanning
          .where((scanning) => !scanning)
          .first
          .timeout(const Duration(seconds: 10), onTimeout: () => false);
      await scanSubscription.cancel();
      scanSubscription = null;

      final match = found;
      if (match == null) {
        // No band found. Stay disconnected; the UI shows the demo band instead.
        _updateStatus(BandConnection.disconnected);
        return;
      }

      final device = match.device;
      _device = device;
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 12),
      );

      final services = await device.discoverServices();
      final button = _findCharacteristic(
        services,
        BandGatt.serviceUuid,
        BandGatt.buttonCharacteristicUuid,
      );
      final command = _findCharacteristic(
        services,
        BandGatt.serviceUuid,
        BandGatt.commandCharacteristicUuid,
      );
      final battery = _findCharacteristic(
        services,
        BandGatt.batteryServiceUuid,
        BandGatt.batteryLevelCharacteristicUuid,
      );

      if (button == null || command == null) {
        // Firmware does not match the placeholder profile. Do not fake a link.
        await _teardown(disconnectDevice: true);
        _updateStatus(BandConnection.disconnected);
        return;
      }

      _commandCharacteristic = command;
      _buttonSubscription = button.onValueReceived.listen(_onButtonData);
      await button.setNotifyValue(true);

      if (battery != null) {
        _batterySubscription = battery.onValueReceived.listen(_onBatteryData);
      }

      _remoteDisconnectHandled = false;
      _connectionSubscription = device.connectionState.listen(
        _onConnectionState,
      );
      _updateStatus(BandConnection.connected, emitConnected: true);

      if (battery != null) {
        try {
          _onBatteryData(await battery.read());
        } catch (_) {
          // Battery read is optional. The next notification will update it.
        }
        try {
          await battery.setNotifyValue(true);
        } catch (_) {
          // Notify may be unsupported on some firmware; the read above still works.
        }
      }
    } catch (_) {
      // A stub must never crash the app when hardware is absent.
      await _teardown(disconnectDevice: true);
      _updateStatus(BandConnection.disconnected);
    } finally {
      await scanSubscription?.cancel();
      _connecting = false;
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {
        // Scan may already be stopped.
      }
    }
  }

  @override
  Future<void> disconnect() async {
    if (_events.isClosed) return;
    if (_connecting) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {
        // Scan may already be stopped.
      }
      return;
    }
    if (_device == null && _status.connection == BandConnection.disconnected) {
      return;
    }
    await _teardown(disconnectDevice: true);
    _updateStatus(BandConnection.disconnected, emitDisconnected: true);
  }

  @override
  Future<void> confirmHaptic() async {
    final characteristic = _commandCharacteristic;
    if (characteristic == null || !_status.isConnected) return;
    await characteristic.write(const <int>[BandGatt.hapticCommand]);
  }

  @override
  Future<void> setLed(LedPattern p) async {
    final characteristic = _commandCharacteristic;
    if (characteristic == null || !_status.isConnected) return;
    await characteristic.write(<int>[BandGatt.ledCommand, p.code]);
  }

  @override
  Future<void> dispose() async {
    if (_events.isClosed) return;
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {
      // Scan may already be stopped.
    }
    await _teardown(disconnectDevice: true);
    await _events.close();
    await _statuses.close();
  }

  void _onConnectionState(BluetoothConnectionState state) {
    if (state == BluetoothConnectionState.disconnected &&
        !_remoteDisconnectHandled) {
      _remoteDisconnectHandled = true;
      unawaited(_handleRemoteDisconnect());
    }
  }

  Future<void> _handleRemoteDisconnect() async {
    if (_events.isClosed) return;
    await _teardown(disconnectDevice: false);
    if (_status.connection != BandConnection.disconnected) {
      _updateStatus(BandConnection.disconnected, emitDisconnected: true);
    }
  }

  void _onButtonData(List<int> value) {
    if (value.isEmpty) return;
    switch (value.first) {
      case BandGatt.buttonDoublePress:
        _emitEvent(WearableEventType.buttonDoublePress);
      case BandGatt.buttonLongPress:
        _emitEvent(WearableEventType.buttonLongPress);
      default:
        // Unknown firmware byte. Ignore it safely.
        break;
    }
  }

  void _onBatteryData(List<int> value) {
    if (value.isEmpty) return;
    final percent = _clampBattery(value.first);
    _batteryPercent = percent;
    _updateStatus(_status.connection, batteryPercent: percent);
    _emitEvent(WearableEventType.batteryUpdate, batteryPercent: percent);
    if (percent <= batteryLowThreshold) {
      _emitEvent(WearableEventType.batteryLow, batteryPercent: percent);
    }
  }

  Future<void> _teardown({required bool disconnectDevice}) async {
    final device = _device;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    await _buttonSubscription?.cancel();
    _buttonSubscription = null;
    await _batterySubscription?.cancel();
    _batterySubscription = null;
    _commandCharacteristic = null;
    _device = null;

    if (disconnectDevice && device != null) {
      try {
        if (device.isConnected) await device.disconnect();
      } catch (_) {
        // The link may already be gone.
      }
    }
  }

  BluetoothCharacteristic? _findCharacteristic(
    List<BluetoothService> services,
    Guid serviceUuid,
    Guid characteristicUuid,
  ) {
    for (final service in services) {
      if (service.uuid != serviceUuid) continue;
      for (final characteristic in service.characteristics) {
        if (characteristic.uuid == characteristicUuid) return characteristic;
      }
    }
    return null;
  }

  void _updateStatus(
    BandConnection connection, {
    int? batteryPercent,
    bool emitConnected = false,
    bool emitDisconnected = false,
  }) {
    _status = WearableStatus(
      connection: connection,
      batteryPercent:
          batteryPercent ?? _batteryPercent ?? _status.batteryPercent,
      updatedAt: DateTime.now(),
      isMock: false,
    );
    if (!_statuses.isClosed) _statuses.add(_status);
    if (emitConnected) _emitEvent(WearableEventType.connected);
    if (emitDisconnected) _emitEvent(WearableEventType.disconnected);
  }

  void _emitEvent(WearableEventType type, {int? batteryPercent}) {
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
