/// Build-time switches for Walk Me Home.
///
/// To try real BLE hardware later, run with:
///   flutter run --dart-define=USE_MOCK_WEARABLE=false
/// and implement the marked parts of `BleWearableService`.
abstract final class AppConfig {
  /// The single switch that selects the band implementation.
  ///
  /// `true`  -> MockWearableService (demo and scenario runner).
  /// `false` -> BleWearableService (real band, hardware required).
  static const bool useMockWearable = bool.fromEnvironment(
    'USE_MOCK_WEARABLE',
    defaultValue: true,
  );

  static const String demoBadgeText =
      'Demo: simulated alerts, nothing is really sent';

  static const String bandModeLabel = useMockWearable
      ? 'Band: demo mode (simulated)'
      : 'Band: real BLE';

  /// Alerts, SMS fallback, and audio clips are always simulated in this build.
  static const bool simulatedAlertsOnly = true;
}
