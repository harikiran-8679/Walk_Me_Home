import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/data/mock/mock_wearable_service.dart';
import 'package:walk_me_home/domain/models/wearable_event.dart';

void main() {
  test(
    'demo band emits button and low-battery events through the interface',
    () async {
      final service = MockWearableService();
      final events = <WearableEvent>[];
      final subscription = service.events.listen(events.add);

      expect(service.currentStatus.isConnected, isTrue);
      expect(service.simulateDoublePress(), isTrue);
      service.simulateBatteryLow();

      await Future<void>.delayed(Duration.zero);

      expect(events.map((event) => event.type).toList(), [
        WearableEventType.buttonDoublePress,
        WearableEventType.batteryUpdate,
        WearableEventType.batteryLow,
      ]);
      expect(service.currentStatus.batteryPercent, lessThanOrEqualTo(10));

      service.simulateDisconnect();
      await Future<void>.delayed(Duration.zero);
      expect(service.currentStatus.isConnected, isFalse);
      expect(service.simulateLongPress(), isFalse);
      expect(events.last.type, WearableEventType.disconnected);

      await subscription.cancel();
      await service.dispose();
    },
  );
}
