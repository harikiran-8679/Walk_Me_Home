/// Connection state of the band link.
enum BandConnection { disconnected, connecting, connected }

/// Current state of the band, independent of how it is connected.
class WearableStatus {
  const WearableStatus({
    required this.connection,
    this.batteryPercent,
    this.updatedAt,
    this.isMock = false,
  });

  final BandConnection connection;
  final int? batteryPercent;
  final DateTime? updatedAt;
  final bool isMock;

  bool get isConnected => connection == BandConnection.connected;
  bool get isConnecting => connection == BandConnection.connecting;

  /// Battery is low at 10% or less. The exact threshold is in SafetyConfig.
  bool isBatteryLow(int thresholdPercent) =>
      batteryPercent != null && batteryPercent! <= thresholdPercent;

  String get connectionLabel => switch (connection) {
    BandConnection.connected => 'Connected',
    BandConnection.connecting => 'Connecting',
    BandConnection.disconnected => 'Disconnected',
  };
}
