/// Phone motion source used by the shake trigger.
///
/// The real implementation reads the phone accelerometer. Features see only
/// g-force magnitude, so a test or demo can supply its own stream.
abstract class MotionService {
  /// Magnitude of phone acceleration in g, with gravity removed.
  Stream<double> get gForce;

  Future<void> dispose();
}
