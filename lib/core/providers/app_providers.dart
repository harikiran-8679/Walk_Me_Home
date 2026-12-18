import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../data/location/nominatim_search.dart';
import '../../domain/services/place_search.dart';

import '../../data/ble/ble_wearable_service.dart';
import '../../data/cloud/mock_cloud.dart';
import '../../data/cloud/remote_cloud_service.dart';
import '../../data/local/key_value_store.dart';
import '../../data/location/geolocator_location_service.dart';
import '../../domain/models/geo_point.dart';
import '../../data/mock/mock_alert_gateway.dart';
import '../../data/mock/mock_location_service.dart';
import '../../data/mock/mock_volunteer_directory.dart';
import '../../data/mock/mock_wearable_service.dart';
import '../../data/repositories/guardian_repository.dart';
import '../../data/sensors/demo_motion_service.dart';
import '../../data/sensors/sensor_motion_service.dart';
import '../../domain/models/wearable_status.dart';
import '../../domain/services/alert_gateway.dart';
import '../../domain/services/cloud_service.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/motion_service.dart';
import '../../domain/services/volunteer_directory.dart';
import '../../domain/services/wearable_service.dart';
import '../config/app_config.dart';
import '../constants/safety_config.dart';

/// Local storage used by repositories. Overridden in `main()` with
/// shared_preferences, and in tests with an in-memory store.
final keyValueStoreProvider = Provider<KeyValueStore>((ref) {
  throw UnimplementedError('keyValueStoreProvider must be overridden');
});

/// Persisted guardian circle.
final guardianRepositoryProvider = Provider<GuardianRepository>((ref) {
  return LocalGuardianRepository(
    ref.watch(keyValueStoreProvider),
    demo: ref.watch(appModeProvider) == AppMode.demo,
  );
});

/// Whether the 3-step onboarding is finished. Persisted locally.
final onboardingCompletedProvider =
    NotifierProvider<OnboardingController, bool>(OnboardingController.new);

class OnboardingController extends Notifier<bool> {
  static const String storageKey = 'onboarding_completed_v1';

  @override
  bool build() {
    final repository = ref.watch(guardianRepositoryProvider);
    return (ref.watch(keyValueStoreProvider).getBool(storageKey) ?? false) &&
        repository.load().isNotEmpty;
  }

  Future<void> complete() async {
    if (ref.read(guardianRepositoryProvider).load().isEmpty) return;
    state = true;
    await ref.read(keyValueStoreProvider).setBool(storageKey, true);
  }
}

/// Simulated internet state for the Demo Control Panel and alert gateway.
final internetAvailableProvider =
    NotifierProvider<InternetAvailableController, bool>(
      InternetAvailableController.new,
    );

class InternetAvailableController extends Notifier<bool> {
  @override
  bool build() => true;

  void setAvailable(bool value) => state = value;
}

/// Timing speed for the timed safety steps. Persisted locally.
final demoSpeedProvider = NotifierProvider<DemoSpeedController, DemoSpeed>(
  DemoSpeedController.new,
);

class DemoSpeedController extends Notifier<DemoSpeed> {
  static const String storageKey = 'demo_speed_v1';

  @override
  DemoSpeed build() {
    final stored = ref.watch(keyValueStoreProvider).getString(storageKey);
    return stored == DemoSpeed.real.name ? DemoSpeed.real : DemoSpeed.fast5x;
  }

  Future<void> setSpeed(DemoSpeed speed) async {
    state = speed;
    await ref.read(keyValueStoreProvider).setString(storageKey, speed.name);
  }
}

/// Active safety timings, chosen from [demoSpeedProvider].
final safetyConfigProvider = Provider<SafetyConfig>((ref) {
  if (ref.watch(appModeProvider) == AppMode.live) return SafetyConfig.real;
  return SafetyConfig.forSpeed(ref.watch(demoSpeedProvider));
});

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

/// Live band connection and battery state.
final bandStatusProvider = StreamProvider<WearableStatus>((ref) {
  return ref.watch(wearableServiceProvider).status;
});

final backendUrlProvider = NotifierProvider<BackendUrl, String>(BackendUrl.new);

class BackendUrl extends Notifier<String> {
  @override
  String build() =>
      ref.watch(keyValueStoreProvider).getString('backend_url') ??
      const String.fromEnvironment('BACKEND_URL');
  Future<void> save(String url) async {
    await ref.read(keyValueStoreProvider).setString('backend_url', url);
    state = url;
  }
}

final backendProbeProvider = Provider<Future<bool> Function(String)>(
  (ref) => (url) async {
    final service = RemoteCloudService(url, http.Client());
    try {
      return await service.healthy();
    } finally {
      await service.dispose();
    }
  },
);

final backendOfflineProvider = NotifierProvider<OfflineFlag, bool>(
  OfflineFlag.new,
);

class OfflineFlag extends Notifier<bool> {
  @override
  bool build() => false;
  void setOffline(bool value) => state = value;
}

/// Live never registers a journey on the simulated monitor.
final cloudServiceProvider = Provider<CloudService>((ref) {
  final CloudService service = ref.watch(appModeProvider) == AppMode.demo
      ? MockCloud()
      : RemoteCloudService(ref.watch(backendUrlProvider), http.Client());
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

enum AppMode { live, demo }

final appModeProvider = NotifierProvider<AppModeController, AppMode>(
  AppModeController.new,
);

class AppModeController extends Notifier<AppMode> {
  GeoPoint? _origin;
  GeoPoint? get origin => _origin;

  @override
  AppMode build() => AppMode.live;

  void select(AppMode mode, {GeoPoint? origin}) {
    _origin = mode == AppMode.demo ? origin : null;
    state = mode;
  }
}

final liveLocationProvider = Provider<LocationService>((ref) {
  final service = GeolocatorLocationService();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

final locationServiceProvider = Provider<LocationService>((ref) {
  if (ref.watch(appModeProvider) == AppMode.live) {
    return ref.watch(liveLocationProvider);
  }
  final service = MockLocationService(
    origin: ref.read(appModeProvider.notifier).origin,
  );
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Nearby volunteers and fixed responders.
final volunteerDirectoryProvider = Provider<VolunteerDirectory>((ref) {
  return const MockVolunteerDirectory();
});

/// Real sensor stream plus demo shake injection. Demo tooling calls this.
final demoMotionServiceProvider = Provider<DemoMotionService>((ref) {
  final service = DemoMotionService(base: SensorMotionService());
  ref.onDispose(() {
    unawaited(service.dispose());
  });
  return service;
});

/// Phone motion for the shake trigger. Tests override this with a fake stream.
final motionServiceProvider = Provider<MotionService>((ref) {
  return ref.watch(demoMotionServiceProvider);
});

final placeSearchProvider = Provider<PlaceSearch>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return NominatimSearch(client);
});
