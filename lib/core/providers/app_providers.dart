import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/ble/ble_wearable_service.dart';
import '../../data/cloud/mock_cloud.dart';
import '../../data/mock/mock_alert_gateway.dart';
import '../../data/mock/mock_location_service.dart';
import '../../data/mock/mock_volunteer_directory.dart';
import '../../data/mock/mock_wearable_service.dart';
import '../../domain/services/alert_gateway.dart';
import '../../domain/services/cloud_service.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/volunteer_directory.dart';
import '../../domain/services/wearable_service.dart';
import '../config/app_config.dart';

/// Concrete simulated band. Demo Panel and Scenario Runner use this driver.
/// Features must read [wearableServiceProvider], never this provider.
final mockWearableServiceProvider = Provider<MockWearableService>((ref) {
  final service = MockWearableService();
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// The one band entry point for features.
///
/// [AppConfig.useMockWearable] chooses between the demo band and the real BLE
/// stub. No feature needs to change when hardware arrives.
final wearableServiceProvider = Provider<WearableService>((ref) {
  if (AppConfig.useMockWearable) {
    return ref.watch(mockWearableServiceProvider);
  }
  final service = BleWearableService();
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Local stand-in for the backend, including the server-side heartbeat monitor.
final cloudServiceProvider = Provider<CloudService>((ref) {
  final service = MockCloud();
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Simulated alert delivery with SMS fallback and queued retry.
final alertGatewayProvider = Provider<AlertGateway>((ref) {
  final service = MockAlertGateway();
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Simulated GPS source for journey mode.
final locationServiceProvider = Provider<LocationService>((ref) {
  final service = MockLocationService();
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Nearby volunteers and fixed responders.
final volunteerDirectoryProvider = Provider<VolunteerDirectory>((ref) {
  return const MockVolunteerDirectory();
});
