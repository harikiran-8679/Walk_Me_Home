import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../domain/models/alert.dart';
import '../../domain/services/alert_gateway.dart';

/// Simulated alert delivery. It never sends a real alert, SMS, or call.
class MockAlertGateway implements AlertGateway {
  MockAlertGateway({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Uuid _uuid = const Uuid();

  final StreamController<AlertDispatch> _dispatches =
      StreamController<AlertDispatch>.broadcast();
  final List<_QueuedAlert> _queue = [];

  @override
  Stream<AlertDispatch> get dispatches => _dispatches.stream;

  @override
  int get queuedCount => _queue.length;

  @override
  Future<List<AlertDispatch>> send(AlertRequest request) async {
    if (_dispatches.isClosed) return const [];
    final now = _clock();
    final results = <AlertDispatch>[];

    for (final recipient in request.recipients) {
      final id = _uuid.v4();
      if (request.internetAvailable) {
        final dispatch = AlertDispatch(
          id: id,
          alertId: request.alertId,
          recipient: recipient,
          channel: DeliveryChannel.appAlert,
          status: AlertDispatchStatus.delivered,
          at: now,
          note: _deliveredNote(request, recipient),
        );
        results.add(dispatch);
        _dispatches.add(dispatch);
      } else {
        // Internet is off: show SMS fallback now and queue the data alert retry.
        final dispatch = AlertDispatch(
          id: id,
          alertId: request.alertId,
          recipient: recipient,
          channel: DeliveryChannel.smsFallback,
          status: AlertDispatchStatus.delivered,
          at: now,
          queuedForRetry: true,
          note:
              'Internet is off. Simulated SMS fallback sent to ${_targetName(recipient)}. '
              'App alert queued for retry. Nothing was really sent.',
        );
        results.add(dispatch);
        _dispatches.add(dispatch);
        _queue.add(_QueuedAlert(request: request, recipient: recipient));
      }
    }
    return results;
  }

  @override
  Future<List<AlertDispatch>> retryQueued() async {
    if (_queue.isEmpty || _dispatches.isClosed) return const [];
    final now = _clock();
    final pending = List<_QueuedAlert>.of(_queue);
    _queue.clear();
    final results = <AlertDispatch>[];

    for (final queued in pending) {
      final dispatch = AlertDispatch(
        id: _uuid.v4(),
        alertId: queued.request.alertId,
        recipient: queued.recipient,
        channel: DeliveryChannel.appAlert,
        status: AlertDispatchStatus.delivered,
        at: now,
        note:
            'Queued alert delivered to ${_targetName(queued.recipient)} after internet returned '
            '(simulated). Nothing was really sent.',
      );
      results.add(dispatch);
      _dispatches.add(dispatch);
    }
    return results;
  }

  @override
  Future<void> reset() async {
    _queue.clear();
  }

  @override
  Future<void> dispose() async {
    _queue.clear();
    if (!_dispatches.isClosed) await _dispatches.close();
  }

  String _deliveredNote(AlertRequest request, AlertRecipient recipient) {
    final kind = request.kind == AlertKind.silentSos
        ? 'Silent SOS (no sound)'
        : request.kind.label;
    final target = _targetName(recipient);
    final location = request.shareLocation && request.location != null
        ? ' Location and live link included.'
        : '';
    return '$kind delivered to $target (simulated).$location Nothing was really sent.';
  }

  String _targetName(AlertRecipient recipient) {
    if (recipient.kind == RecipientKind.police) return '112 control room';
    return recipient.phone == null
        ? recipient.name
        : '${recipient.name} (${recipient.phone})';
  }
}

class _QueuedAlert {
  const _QueuedAlert({required this.request, required this.recipient});

  final AlertRequest request;
  final AlertRecipient recipient;
}
