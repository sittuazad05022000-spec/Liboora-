/// Liboora Shared Kernel (R0) — audit sink port.
///
/// ADR-0012 wave 2 (edge `domain/library -> platform/audit`, time-boxed under
/// §11): the domain appends governance facts but must not know the audit
/// platform. The port is deliberately **append-only** — X-10 keeps the audit
/// trail immutable, so this seam has no read surface to leak across tenants
/// (X-13, `AUD-FR-016`). Reads stay behind the audit platform's own
/// tenant-confined API.
library;

import '../value_objects/identifiers.dart';

/// Append-only write side of the audit trail (BC-24).
abstract interface class AuditSink {
  /// Records one audit fact.
  ///
  /// The server-authoritative time, envelope identity and idempotency
  /// (`AUD-FR-005`/`AUD-FR-006`/`AUD-FR-007`) are the sink's concern, not the
  /// caller's: there is no time parameter to misuse, and [eventId] — when the
  /// fact arrives through the event envelope — keys the sink's idempotency.
  void append({
    required TenantId tenantId,
    required String actor,
    required String action,
    required String target,
    Map<String, Object?>? detail,
    String? correlationId,
  });
}
