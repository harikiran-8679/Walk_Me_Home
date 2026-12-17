import '../models/wearable_event.dart';
import '../models/wearable_status.dart';

/// Hardware abstraction for the safety band.
///
/// Every band input in the app goes through this interface. Features must not
/// read mock band data or talk to BLE directly.
abstract class WearableService {
  /// Button presses, battery changes, connection changes, and heartbeats.
  Stream<WearableEvent> get events;

  /// Connection and battery state. The UI listens here instead of polling.
  Stream<WearableStatus> get status;

  /// Latest known status. Useful for the first frame before a stream event arrives.
  WearableStatus get currentStatus;

  Future<void> connect();

  Future<void> disconnect();

  /// Ask the band to confirm a press with a short vibration.
  Future<void> confirmHaptic();

  /// Ask the band to show an LED pattern.
  Future<void> setLed(LedPattern p);

  Future<void> dispose();
}
