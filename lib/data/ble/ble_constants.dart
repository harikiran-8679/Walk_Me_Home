import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// Placeholder GATT profile for the Walk Me Home band.
///
/// REAL HARDWARE REQUIRED: these UUIDs and payloads are placeholders. Replace
/// them with the firmware team's profile and keep the same characteristic
/// meanings. Nothing here is tested against a physical band.
///
/// Profile:
/// - Custom band service: 0000a000-0000-1000-8000-00805f9b34fb
/// - Button characteristic (notify): 0000a001-0000-1000-8000-00805f9b34fb
///     One byte per press: 0x01 = double press, 0x02 = long press.
/// - Command characteristic (write): 0000a002-0000-1000-8000-00805f9b34fb
///     LED:        [0x01, patternCode]  (see [LedPattern.code])
///     Haptic:     [0x02]
/// - Battery Service (standard): 0x180F
///   0000180f-0000-1000-8000-00805f9b34fb
/// - Battery Level characteristic (standard): 0x2A19, read + notify
///   00002a19-0000-1000-8000-00805f9b34fb
///     First byte = battery percent from 0 to 100.
///
/// Not in this stub: band-side GPS, bonding/pairing, firmware version, and
/// reconnect logic. Phone location is sent in cloud heartbeats.
abstract final class BandGatt {
  static const String deviceName = 'Walk Me Home Band';

  static const String serviceUuidString =
      '0000a000-0000-1000-8000-00805f9b34fb';
  static const String buttonCharacteristicUuidString =
      '0000a001-0000-1000-8000-00805f9b34fb';
  static const String commandCharacteristicUuidString =
      '0000a002-0000-1000-8000-00805f9b34fb';
  static const String batteryServiceUuidString =
      '0000180f-0000-1000-8000-00805f9b34fb';
  static const String batteryLevelCharacteristicUuidString =
      '00002a19-0000-1000-8000-00805f9b34fb';

  static final Guid serviceUuid = Guid(serviceUuidString);
  static final Guid buttonCharacteristicUuid = Guid(
    buttonCharacteristicUuidString,
  );
  static final Guid commandCharacteristicUuid = Guid(
    commandCharacteristicUuidString,
  );
  static final Guid batteryServiceUuid = Guid(batteryServiceUuidString);
  static final Guid batteryLevelCharacteristicUuid = Guid(
    batteryLevelCharacteristicUuidString,
  );

  // Button payload (notify, 1 byte).
  static const int buttonDoublePress = 0x01;
  static const int buttonLongPress = 0x02;

  // Command opcodes (write characteristic).
  static const int ledCommand = 0x01;
  static const int hapticCommand = 0x02;
}
