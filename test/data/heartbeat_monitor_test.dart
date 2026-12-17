import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_me_home/data/cloud/heartbeat_monitor.dart';
import 'package:walk_me_home/domain/models/heartbeat.dart';

class _FakeClock {
  DateTime now = DateTime(2026, 1, 1, 12);
}

/// Advances the monitor clock and the fake timer queue together.
void _advance(FakeAsync async, _FakeClock clock, Duration duration) {
  clock.now = clock.now.add(duration);
  async.elapse(duration);
}

HeartbeatMonitor _startMonitor(
  _FakeClock clock, {
  List<HeartbeatSnapshot>? snapshots,
  List<DeadManSignal>? signals,
}) {
  final monitor = HeartbeatMonitor(
    clock: () => clock.now,
    onSnapshot: snapshots?.add,
    onSignal: signals?.add,
  );
  monitor.start(
    sessionId: 'journey-1',
    batteryPercent: 80,
    heartbeatInterval: const Duration(seconds: 10),
    missedThreshold: 3,
    batteryLowPercent: 10,
  );
  return monitor;
}

void main() {
  group('HeartbeatMonitor (server-side dead-man\'s switch)', () {
    test('raises needsConfirmation after 3 missed heartbeats when the phone goes silent', () {
      fakeAsync((async) {
        final clock = _FakeClock();
        final signals = <DeadManSignal>[];
        final snapshots = <HeartbeatSnapshot>[];
        final monitor = _startMonitor(
          clock,
          snapshots: snapshots,
          signals: signals,
        );

        monitor.recordHeartbeat(
          const HeartbeatPing(sessionId: 'journey-1', batteryPercent: 80),
        );

        // The phone switches off here: no more heartbeats are sent.
        _advance(async, clock, const Duration(seconds: 29, milliseconds: 900));
        expect(signals, isEmpty);
        expect(monitor.currentMissedCount, 2);

        _advance(async, clock, const Duration(milliseconds: 200));
        expect(signals, hasLength(1));
        expect(signals.single.kind, DeadManSignalKind.needsConfirmation);
        expect(signals.single.missedHeartbeats, 3);
        expect(signals.single.sessionId, 'journey-1');
        expect(snapshots.last.missedCount, 3);
        expect(monitor.receivedCount, 1);

        monitor.stop();
      });
    });

    test('low battery flagged before silence raises batteryDied only', () {
      fakeAsync((async) {
        final clock = _FakeClock();
        final signals = <DeadManSignal>[];
        final monitor = _startMonitor(clock, signals: signals);

        monitor.recordHeartbeat(
          const HeartbeatPing(
            sessionId: 'journey-1',
            batteryPercent: 8,
            batteryLow: true,
          ),
        );

        _advance(async, clock, const Duration(seconds: 31));

        expect(signals, hasLength(1));
        expect(signals.single.kind, DeadManSignalKind.batteryDied);
        expect(signals.single.batteryPercent, 8);

        monitor.stop();
      });
    });

    test('a new heartbeat resets missed count and re-arms the signal', () {
      fakeAsync((async) {
        final clock = _FakeClock();
        final signals = <DeadManSignal>[];
        final monitor = _startMonitor(clock, signals: signals);

        monitor.recordHeartbeat(
          const HeartbeatPing(sessionId: 'journey-1', batteryPercent: 80),
        );
        _advance(async, clock, const Duration(seconds: 21));
        expect(signals, isEmpty);
        expect(monitor.currentMissedCount, 2);

        // Phone back on: one heartbeat.
        monitor.recordHeartbeat(
          const HeartbeatPing(sessionId: 'journey-1', batteryPercent: 79),
        );
        expect(monitor.currentMissedCount, 0);
        expect(monitor.receivedCount, 2);

        _advance(async, clock, const Duration(seconds: 9, milliseconds: 900));
        expect(signals, isEmpty);
        expect(monitor.currentMissedCount, 0);

        // Silence again for 3 full intervals.
        _advance(async, clock, const Duration(seconds: 20, milliseconds: 200));
        expect(signals, hasLength(1));
        expect(signals.single.kind, DeadManSignalKind.needsConfirmation);
        expect(signals.single.missedHeartbeats, 3);
        expect(
          signals.single.lastHeartbeatAt,
          clock.now.subtract(const Duration(seconds: 30, milliseconds: 100)),
        );

        monitor.stop();
      });
    });

    test('ignores heartbeats for a different session', () {
      fakeAsync((async) {
        final clock = _FakeClock();
        final signals = <DeadManSignal>[];
        final monitor = _startMonitor(clock, signals: signals);

        monitor.recordHeartbeat(
          const HeartbeatPing(sessionId: 'old-journey', batteryPercent: 80),
        );
        _advance(async, clock, const Duration(seconds: 30, milliseconds: 100));

        expect(monitor.receivedCount, 0);
        expect(signals, hasLength(1));
        expect(signals.single.kind, DeadManSignalKind.needsConfirmation);

        monitor.stop();
      });
    });
  });
}
