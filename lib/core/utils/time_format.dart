import 'package:intl/intl.dart';

final DateFormat _clockFormat = DateFormat.jm();

/// Short local clock time, for example "9:42 PM".
String formatClock(DateTime time) => _clockFormat.format(time);

/// Compact remaining time for the journey screen.
String formatRemaining(Duration? remaining) {
  if (remaining == null) return '--';
  final seconds = remaining.inSeconds;
  if (seconds <= 0) return 'Arriving now';
  if (seconds < 60) return 'Under 1 min';
  final minutes = (seconds / 60).ceil();
  return '$minutes min';
}
