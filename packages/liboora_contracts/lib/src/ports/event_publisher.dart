/// Liboora Shared Kernel (R0) — event publish port.
///
/// ADR-0012 wave 2 (edge `domain/library -> platform/event`, time-boxed under
/// §11): the domain stages and publishes facts but must not know the bus. The
/// seam is declared here at rank 0 and `EventBus` implements it, alongside the
/// wave-1 [EventStream] read side — producers name this port, consumers name
/// `EventStream`, and neither names the bus; a future broker behind the same
/// two interfaces changes nothing above them.
library;

import '../events/domain_event.dart';

/// Write side of the event log: stage into the outbox, then publish.
abstract interface class EventPublisher {
  /// Stage [events] into the transactional outbox. Called by repositories
  /// inside the same unit of work as the state mutation they describe —
  /// that ordering is what makes "event emitted but state rolled back"
  /// impossible.
  void enqueue(Iterable<DomainEvent> events);

  /// Publish everything staged. At-least-once delivery.
  Future<void> drain();
}
