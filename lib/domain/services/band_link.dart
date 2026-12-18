import '../models/wearable_event.dart';
import '../models/wearable_status.dart';

abstract interface class BandLink {
  Stream<WearableStatus> get status;
  WearableStatus get currentStatus;
}

/// Local interactive controls used by the simulated band.
abstract interface class InteractiveBand implements BandLink {
  Stream<WearableEvent> get events;
  Future<void> connect();
  Future<void> disconnect();
  Future<void> confirmHaptic();
  Future<void> setLed(LedPattern pattern);
  Future<void> dispose();
}
