/// Input events that a band can send to the app.
enum WearableEventType {
  connected,
  disconnected,
  buttonDoublePress,
  buttonLongPress,
  batteryUpdate,
  batteryLow,
  heartbeat,
}

/// A single event from the band. This is the only band input the features see.
class WearableEvent {
  const WearableEvent({
    required this.type,
    required this.at,
    this.batteryPercent,
    this.lat,
    this.lng,
  });

  final WearableEventType type;
  final DateTime at;
  final int? batteryPercent;
  final double? lat;
  final double? lng;

  @override
  String toString() =>
      'WearableEvent(${type.name}, battery: $batteryPercent, lat: $lat, lng: $lng)';
}

/// LED patterns the phone can ask the band to show.
enum LedPattern {
  off(0x00, 'Off'),
  idle(0x01, 'Calm teal'),
  journey(0x02, 'Journey teal'),
  warning(0x03, 'Battery warning'),
  emergency(0x04, 'Emergency red'),
  silent(0x05, 'Silent alert');

  const LedPattern(this.code, this.label);

  /// Byte written to the band command characteristic.
  final int code;
  final String label;
}
