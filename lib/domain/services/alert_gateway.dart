import '../models/alert.dart';

/// Sends guardian, 112, and responder alerts.
///
/// The mock never sends a real alert, SMS, or call. It only records simulated
/// deliveries and queues a retry when internet is off.
abstract class AlertGateway {
  /// Every simulated delivery, in order, for the event log and metrics.
  Stream<AlertDispatch> get dispatches;

  /// Number of data alerts waiting to retry after internet returns.
  int get queuedCount;

  /// Simulate sending an alert. Uses SMS fallback when internet is not available.
  Future<List<AlertDispatch>> send(AlertRequest request);

  /// Retry queued data alerts after internet returns, as simulated deliveries.
  Future<List<AlertDispatch>> retryQueued();

  /// Clear queued retries without sending anything.
  Future<void> reset();

  Future<void> dispose();
}
