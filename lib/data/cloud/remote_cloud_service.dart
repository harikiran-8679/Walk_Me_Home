import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../domain/models/geo_point.dart';
import '../../domain/models/heartbeat.dart';
import '../../domain/models/wearable_status.dart';
import '../../domain/services/cloud_service.dart';

Future<int?> phoneBattery() async {
  try {
    final level = await const MethodChannel('walk_me_home/battery')
        .invokeMethod<int>('percent');
    return level != null && level >= 0 && level <= 100 ? level : null;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

class RemoteCloudService implements CloudService {
  RemoteCloudService(this.base, this.client, {this.battery = phoneBattery});
  final String base;
  int _speed = 1;
  @override
  int get speed => _speed;

  @override
  Future<String> guardianInvite(bool shareLocation) async {
    final id = _session;
    if (id == null) throw const CloudFailure();
    final data = await _request(
      '/sessions/$id/invite?share_location=$shareLocation',
      {},
    );
    final token = data['token'] as String;
    final bot = data['bot'] as String;
    final page = Uri.parse(base).resolve('/guardian').replace(fragment: token);
    return 'Walk Me Home • Private journey ${id.substring(0, 8)}\n$page\n'
        '${bot.isEmpty ? "Telegram is not configured." : "Join Telegram alerts and press Start: https://t.me/$bot?start=$token"}\n'
        'Keep this link private. SMS and 112 are simulated.';
  }

  final http.Client client;
  final Future<int?> Function() battery;
  final _updates = StreamController<HeartbeatSnapshot>.broadcast();
  final _signals = StreamController<DeadManSignal>.broadcast();
  final _connectivity = StreamController<bool>.broadcast();
  String? _session;
  String? _token;
  Timer? _timer;
  DateTime? _lastResponse;
  String? _incident;
  bool _bandAlarm = false;
  final _bands = StreamController<WearableStatus>.broadcast();
  WearableStatus _band = const WearableStatus(
    connection: BandConnection.disconnected,
  );
  @override
  WearableStatus get currentStatus => _band;
  @override
  Stream<WearableStatus> get status => _bands.stream;
  @override
  Future<void> pairBand(String id, String code) async {
    final session = _session;
    if (session == null) throw const CloudFailure();
    await _request('/sessions/$session/pair', {'band_id': id, 'code': code});
    await _poll(session);
  }

  bool _polling = false;
  HeartbeatSnapshot? _latest;

  @override
  Stream<bool> get connectivity => _connectivity.stream;
  @override
  Stream<HeartbeatSnapshot> get heartbeatUpdates => _updates.stream;
  @override
  Stream<DeadManSignal> get deadManSignals => _signals.stream;
  @override
  HeartbeatSnapshot? get latestHeartbeat => _latest;

  Future<Map<String, dynamic>> _request(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    try {
      final uri = Uri.parse(base).resolve(path);
      if (uri.scheme != 'https' || uri.host.isEmpty) throw const CloudFailure();
      final req = http.Request(body == null ? 'GET' : 'POST', uri)
        ..followRedirects = false;
      if (path != '/health') req.headers['Authorization'] = 'Bearer $_token';
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      final response = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) throw const CloudFailure();
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const CloudFailure();
    }
  }

  @override
  Future<bool> healthy() async {
    try {
      return (await _request('/health'))['status'] == 'ok';
    } on CloudFailure {
      return false;
    }
  }

  @override
  Future<void> startMonitoring(MonitoringSession session) async {
    if (_session != null) throw const CloudFailure();
    final rng = Random.secure();
    _token = base64Url.encode(List.generate(32, (_) => rng.nextInt(256)));
    final registered = await _request('/sessions/${session.id}', {
      'event_id': const Uuid().v4(),
      'type': 'start',
    });
    if (_updates.isClosed || registered['status'] != 'pending') {
      throw const CloudFailure();
    }
    _speed = registered['speed'] == 5 ? 5 : 1;
    _session = session.id;
    _incident = null;
    _lastResponse = null;
    _latest = null;
    _timer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _poll(session.id),
    );
  }

  Future<void> _poll(String id) async {
    if (_polling) return;
    _polling = true;
    try {
      final data = await _request('/sessions/$id');
      if (_session != id) return;
      _accept(id, data);
      _connectivity.add(data['status'] != 'pending');
    } catch (_) {
      if (_session == id) _connectivity.add(false);
    } finally {
      _polling = false;
    }
  }

  @override
  Future<void> recordHeartbeat(HeartbeatPing ping) async {
    final id = ping.sessionId;
    if (id != _session) return;
    final bandAction = _bandAlarm && ping.action != PhoneAction.heartbeat;
    final percent = await battery();
    if (_session != id) return;
    final body = {
      'event_id': const Uuid().v4(),
      'type': ping.action.name,
      'source': bandAction ? 'band' : 'phone',
      'battery': percent,
      'battery_low': percent != null && percent <= 10,
      ...?ping.location?.toJson(),
    };
    try {
      final data = await _request('/sessions/$id', body);
      if (_session != id) return;
      _accept(id, data);
      if ((ping.action == PhoneAction.confirm ||
              ping.action == PhoneAction.resolve) &&
          (bandAction
              ? (data['band'] == null || data['band']['status'] != 'pending')
              : data['status'] != 'watching')) {
        throw const CloudFailure();
      }
    } catch (_) {
      if (_session == id) _connectivity.add(false);
      throw const CloudFailure();
    }
  }

  void _accept(String id, Map<String, dynamic> data) {
    final now = DateTime.parse(data['server_time']);
    if (_lastResponse?.isAfter(now) ?? false) return;
    _lastResponse = now;
    final last = DateTime.tryParse(data['last_heartbeat'] ?? '');
    if (last == null) return;
    final missed = now.difference(last).inSeconds ~/ (10 ~/ speed);
    final snapshot = HeartbeatSnapshot(
      sessionId: id,
      receivedCount: data['received'],
      missedCount: missed,
      missedThreshold: 3,
      batteryPercent: data['battery'] ?? -1,
      batteryLow: data['battery_low'],
      updatedAt: now,
      lastReceivedAt: last,
      lastLocation: data['lat'] == null ? null : GeoPoint.fromJson(data),
    );
    _latest = snapshot;
    _updates.add(snapshot);
    final band = data['band'] as Map<String, dynamic>?;
    if (band != null) {
      final seen = DateTime.tryParse(band['last_heartbeat'] ?? '');
      final connected =
          seen != null && now.difference(seen).inSeconds < 30 ~/ speed;
      _band = WearableStatus(
        connection: connected
            ? BandConnection.connected
            : BandConnection.disconnected,
        bandId: band['band_id'],
        signal: band['signal'],
        lat: (band['lat'] as num?)?.toDouble(),
        lng: (band['lng'] as num?)?.toDouble(),
        batteryPercent: band['battery'],
        monitorStatus: band['status'],
        updatedAt: seen,
      );
      _bands.add(_band);
    }
    bool alert(Map<String, dynamic>? s) =>
        s != null && !['pending', 'watching'].contains(s['status']);
    if (!alert(data) && !alert(band)) {
      _incident = null;
      _bandAlarm = false;
      return;
    }
    if (_incident != null) {
      final active = _bandAlarm ? band : data;
      if (alert(active) && _incident == '$_bandAlarm:${active!['incident']}') {
        return;
      }
      _incident = null;
      return;
    }
    _bandAlarm = alert(band) && !alert(data);
    final source = _bandAlarm ? band! : data;
    final status = source['status'] as String;
    _incident = '$_bandAlarm:${source['incident']}';
    final deadline = DateTime.tryParse(source['deadline'] ?? '');
    _signals.add(
      DeadManSignal(
        sessionId: id,
        kind: status == 'battery_died'
            ? DeadManSignalKind.batteryDied
            : DeadManSignalKind.needsConfirmation,
        at: now,
        fromBand: _bandAlarm,
        bandButton: source["button"],
        missedHeartbeats: max(3, missed),
        lastHeartbeatAt: _bandAlarm ? _band.updatedAt : last,
        confirmRemaining: status == 'confirming'
            ? deadline!.difference(now)
            : Duration.zero,
        batteryPercent: _bandAlarm
            ? _band.batteryPercent ?? -1
            : snapshot.batteryPercent,
        lastLocation: _bandAlarm && _band.lat != null
            ? GeoPoint(_band.lat!, _band.lng!)
            : snapshot.lastLocation,
      ),
    );
  }

  @override
  Future<void> stopMonitoring({
    required String sessionId,
    String reason = 'journey_ended',
  }) async {
    if (sessionId != _session) return;
    final ended = await _request('/sessions/$sessionId', {
      'type': 'end',
      'event_id': const Uuid().v4(),
    });
    if (ended['status'] != 'ended') throw const CloudFailure();
    _clear();
  }

  void _clear() {
    _timer?.cancel();
    _session = null;
    _token = null;
    _bandAlarm = false;
    _band = const WearableStatus(connection: BandConnection.disconnected);
    if (!_bands.isClosed) _bands.add(_band);
    _latest = null;
  }

  @override
  Future<void> dispose() async {
    _clear();
    client.close();
    await _bands.close();
    await _updates.close();
    await _signals.close();
    await _connectivity.close();
  }
}
