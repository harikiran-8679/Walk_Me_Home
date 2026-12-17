/// Demo speed. `fast5x` runs every timed safety step five times faster.
enum DemoSpeed { real, fast5x }

/// All safety timings and thresholds in one place.
///
/// Defaults (real / demo-5x):
/// - heartbeat: 10 s / 2 s
/// - missed heartbeat threshold: 3 (both)
/// - "Are you OK?" confirm window: 60 s / 12 s
/// - accidental-press cancel window: 5 s (both)
/// - Tier 2: 10 s / 2 s
/// - Tier 3: 30 s / 6 s
/// - battery-low flag: 10% (both)
/// - journey check-in reminder: 2 min / 24 s
class SafetyConfig {
  const SafetyConfig({
    required this.speed,
    required this.heartbeatInterval,
    required this.missedHeartbeatThreshold,
    required this.confirmWindow,
    required this.cancelWindow,
    required this.tier2Delay,
    required this.tier3Delay,
    required this.batteryLowPercent,
    this.journeyCheckInInterval = const Duration(minutes: 2),
    this.tier2RadiusMeters = 300,
    this.tier3RadiusMeters = 500,
  });

  final DemoSpeed speed;
  final Duration heartbeatInterval;
  final int missedHeartbeatThreshold;
  final Duration confirmWindow;
  final Duration cancelWindow;
  final Duration tier2Delay;
  final Duration tier3Delay;
  final int batteryLowPercent;

  /// How often the journey screen asks the walker to check in.
  final Duration journeyCheckInInterval;
  final double tier2RadiusMeters;
  final double tier3RadiusMeters;

  /// Real-world timings.
  static const SafetyConfig real = SafetyConfig(
    speed: DemoSpeed.real,
    heartbeatInterval: Duration(seconds: 10),
    missedHeartbeatThreshold: 3,
    confirmWindow: Duration(seconds: 60),
    cancelWindow: Duration(seconds: 5),
    tier2Delay: Duration(seconds: 10),
    tier3Delay: Duration(seconds: 30),
    batteryLowPercent: 10,
    journeyCheckInInterval: Duration(minutes: 2),
  );

  /// Presentation timings. All timed intervals run 5x faster.
  static const SafetyConfig demo5x = SafetyConfig(
    speed: DemoSpeed.fast5x,
    heartbeatInterval: Duration(seconds: 2),
    missedHeartbeatThreshold: 3,
    confirmWindow: Duration(seconds: 12),
    cancelWindow: Duration(seconds: 5),
    tier2Delay: Duration(seconds: 2),
    tier3Delay: Duration(seconds: 6),
    batteryLowPercent: 10,
    journeyCheckInInterval: Duration(seconds: 24),
  );

  static SafetyConfig forSpeed(DemoSpeed speed) =>
      speed == DemoSpeed.fast5x ? demo5x : real;

  bool get isFastDemo => speed == DemoSpeed.fast5x;

  String get speedLabel =>
      isFastDemo ? 'Demo 5x (faster)' : 'Real timings (1x)';

  int get speedFactor => isFastDemo ? 5 : 1;

  /// Scales a base (real-time) duration by the selected demo speed.
  Duration scaled(Duration base) =>
      Duration(microseconds: (base.inMicroseconds / speedFactor).round());

  SafetyConfig copyWith({DemoSpeed? speed}) =>
      speed == null ? this : SafetyConfig.forSpeed(speed);
}
