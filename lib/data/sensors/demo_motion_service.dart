import 'dart:async';

import '../../domain/services/motion_service.dart';

/// Wraps the real motion source and lets demo tooling inject shake samples.
///
/// Features still read [MotionService] through `motionServiceProvider`. Only
/// the Demo Control Panel and Scenario Runner call [simulateShake].
class DemoMotionService implements MotionService {
  DemoMotionService({required this.base});

  final MotionService base;

  final StreamController<double> _demoSamples =
      StreamController<double>.broadcast();
  final List<StreamSubscription<double>> _subscriptions = [];
  StreamController<double>? _merged;

  @override
  Stream<double> get gForce {
    final existing = _merged;
    if (existing != null) return existing.stream;
    late final StreamController<double> controller;
    controller = StreamController<double>.broadcast(
      onListen: () {
        _subscriptions.add(
          base.gForce.listen(
            controller.add,
            onError: (Object _, StackTrace _) {
              // Keep the demo samples working when the sensor is missing.
            },
          ),
        );
        _subscriptions.add(_demoSamples.stream.listen(controller.add));
      },
      onCancel: _cancelSubscriptions,
    );
    _merged = controller;
    return controller.stream;
  }

  /// Emits three peaks above the 2.7 g shake threshold.
  void simulateShake() {
    if (_demoSamples.isClosed) return;
    _demoSamples.add(2.8);
    _demoSamples.add(2.9);
    _demoSamples.add(3.0);
  }

  Future<void> _cancelSubscriptions() async {
    final subscriptions = List<StreamSubscription<double>>.of(_subscriptions);
    _subscriptions.clear();
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }

  @override
  Future<void> dispose() async {
    await _cancelSubscriptions();
    if (!_demoSamples.isClosed) await _demoSamples.close();
    final controller = _merged;
    _merged = null;
    if (controller != null && !controller.isClosed) await controller.close();
    await base.dispose();
  }
}
