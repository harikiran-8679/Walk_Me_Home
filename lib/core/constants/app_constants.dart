/// App-wide constants that are not timing values.
///
/// Timing values live only in [SafetyConfig].
abstract final class AppConstants {
  static const String appName = 'Walk Me Home';
  static const String tagline =
      'A safety net that works even when your phone goes silent.';
  static const String teamName = 'Team YUKTHI';
  static const String emergencyNumber = '112';

  /// Demo PINs. The duress PIN looks like a normal cancel but sends a silent alert.
  static const String normalPin = '1234';
  static const String duressPin = '1122';

  static const int minGuardians = 1;
  static const int minDemoGuardians = 2;
  static const int maxGuardians = 3;

  /// Hold time for the in-app SOS button.
  static const Duration inAppSosHold = Duration(seconds: 2);

  /// Shake trigger settings: g-force needed, and hits needed inside the window.
  static const double shakeThresholdG = 2.7;
  static const int shakeHits = 3;
  static const Duration shakeWindow = Duration(milliseconds: 900);

  /// The mock location service uses this fixed 12-point route in Hyderabad.
  static const String demoDestination = 'Charminar';
  static const int demoRoutePoints = 12;

  static const List<String> relationOptions = [
    'Mother',
    'Father',
    'Brother',
    'Sister',
    'Friend',
    'Husband',
    'Partner',
    'Daughter',
    'Son',
    'Other',
  ];

  static const List<String> destinationSuggestions = [
    'Charminar',
    'Koti Bus Station',
    'Hussain Sagar',
    'Secunderabad Station',
    'Home',
  ];
}
