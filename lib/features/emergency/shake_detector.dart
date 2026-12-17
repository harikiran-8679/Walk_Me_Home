import '../../core/constants/app_constants.dart';

/// Detects the shake gesture: [hitsRequired] peaks of at least [thresholdG]
/// inside [window].
class ShakeDetector {
  ShakeDetector({
    this.thresholdG = AppConstants.shakeThresholdG,
    this.hitsRequired = AppConstants.shakeHits,
    this.window = AppConstants.shakeWindow,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final double thresholdG;
  final int hitsRequired;
  final Duration window;
  final DateTime Function() _clock;

  final List<DateTime> _hits = [];

  /// Adds one g-force sample. Returns true when the shake is detected.
  bool addSample(double gForce) {
    final now = _clock();
    _hits.removeWhere((hit) => now.difference(hit) > window);
    if (gForce < thresholdG) return false;
    _hits.add(now);
    if (_hits.length >= hitsRequired) {
      _hits.clear();
      return true;
    }
    return false;
  }

  void reset() => _hits.clear();
}
