import 'dart:async';
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

import '../../domain/services/motion_service.dart';

/// Real phone motion from the accelerometer, with gravity removed.
///
/// sensors_plus reports m/s^2. This class converts the magnitude to g-force
/// (1 g = 9.80665 m/s^2) for the shake trigger.
class SensorMotionService implements MotionService {
  StreamController<double>? _controller;
  StreamSubscription<UserAccelerometerEvent>? _subscription;

  @override
  Stream<double> get gForce {
    final existing = _controller;
    if (existing != null) return existing.stream;
    final controller = StreamController<double>.broadcast(
      onListen: _listen,
      onCancel: _cancel,
    );
    _controller = controller;
    return controller.stream;
  }

  void _listen() {
    if (_subscription != null) return;
    try {
      _subscription =
          userAccelerometerEventStream(
            samplingPeriod: SensorInterval.gameInterval,
          ).listen(
            (event) {
              final g =
                  math.sqrt(
                    event.x * event.x + event.y * event.y + event.z * event.z,
                  ) /
                  9.80665;
              final controller = _controller;
              if (controller != null && !controller.isClosed) controller.add(g);
            },
            onError: (Object _, StackTrace _) {
              // Sensors are not available on every platform or test host.
            },
            cancelOnError: false,
          );
    } catch (_) {
      // Keep the app running when the motion sensor is missing.
    }
  }

  Future<void> _cancel() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  @override
  Future<void> dispose() async {
    await _cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) await controller.close();
  }
}
