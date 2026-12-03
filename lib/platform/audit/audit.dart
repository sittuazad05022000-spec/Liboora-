/// **Audit Platform — R5** (BC-24)
///
/// Append-only by construction: this class exposes no update, delete or purge
/// method (forbidden edge X-10). A correction is a new entry, never an edit.
///
/// Queries are tenant-confined by construction (`AUD-FR-014`/`AUD-FR-015`):
/// every read resolves the ambient tenant and returns only that partition, a
/// query without a resolved context throws, and a cross-tenant query is an
/// error rather than an empty result (`AUD-XC-003`). The one exception is the
/// control-plane partition read below — the sentinel `autonomy` pseudo-tenant
/// belongs to no library's tenant.
library;

import 'package:liboora_contracts/liboora_contracts.dart';

final class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.eventId,
    required this.tenantId,
    required this.actor,
    required this.action,
    required this.target,
    required this.at,
    this.schemaVersion = 1,
    this.correlationId,
    this.causationId,
    this.aggregateId,
    this.detail = const {},
  });

  final String id;

  /// `AUD-FR-005`/`AUD-FR-006` — the envelope key recording idempotency is
  /// keyed on. For a fact delivered twice with the same [eventId], the trail
  /// produces exactly one entry (`AUD-AC-010`).
  final String eventId;
  final TenantId tenantId;

  /// `actorId` in the envelope.
  final String actor;

  /// `eventType` in the envelope.
  final String action;
  final String target;

  /// `AUD-FR-007` — server time, taken from the trail's [Clock] at the
  /// moment of recording. Never client-supplied: a caller-asserted moment can
  /// only enter as a distinct, non-authoritative field inside [detail].
  final DateTime at;
  final int schemaVersion;
  final String? correlationId;
  final String? causationId;
  final String? aggregateId;
  final Map<String, Object?> detail;
}

final class AuditTrail implements AuditSink {
  AuditTrail({
    required IdGenerator idGen,
    required Clock clock,
    required TenantContext tenantContext,
  }) : _idGen = idGen,
       _clock = clock,
       _tenantContext = tenantContext;

  final IdGenerator _idGen;
  final Clock _clock;
  final TenantContext _tenantContext;
  final List<AuditEntry> _entries = [];

  /// `AUD-FR-006` — eventIds already recorded. Keyed by the envelope, so a
  /// redelivered fact produces exactly one entry (`AUD-AC-010`).
  final Set<String> _seenEventIds = {};

  /// The ONLY mutation method. Intentional.
  ///
  /// `AUD-FR-005` — every entry carries the full envelope: [eventId],
  /// [schemaVersion], [correlationId], [causationId] and [aggregateId] join
  /// the event-type (`action`), `tenantId`, actor and payload (`detail`)
  /// fields the entry always carried. Facts appended without an `eventId`
  /// (direct governance facts, not bus deliveries) receive a freshly
  /// generated one, so they cannot collide.
  ///
  /// `AUD-FR-007` — there is deliberately **no time parameter**. The recorded
  /// moment is server time, taken from the injected [Clock] at the moment of
  /// recording; a caller-asserted moment can only enter as a distinct,
  /// non-authoritative field inside `detail`. This is what removed the old
  /// epoch-zero default for an absent `at`.
  @override
  void append({
    required TenantId tenantId,
    required String actor,
    required String action,
    required String target,
    Map<String, Object?>? detail,
    String? correlationId,
    String? eventId,
    String? causationId,
    String? aggregateId,
    int? schemaVersion,
  }) {
    final entryId = _idGen.next('audit');
    final envelopeId = eventId ?? entryId;
    if (!_seenEventIds.add(envelopeId)) return;

    _entries.add(
      AuditEntry(
        id: entryId,
        eventId: envelopeId,
        tenantId: tenantId,
        actor: actor,
        action: action,
        target: target,
        at: _clock.now(),
        schemaVersion: schemaVersion ?? 1,
        correlationId: correlationId,
        causationId: causationId,
        aggregateId: aggregateId ?? target,
        detail: detail ?? const {},
      ),
    );
  }

  /// `AUD-FR-014`/`AUD-FR-015` — confined to the resolved tenant. A query
  /// without a resolved context throws [TenantContextMissing] (via the
  /// context port); it never returns an empty list or a default tenant's
  /// data (`AUD-AC-008`).
  List<AuditEntry> recent([int n = 25]) {
    final tenant = _tenantContext.tenantId;
    final scoped = _entries.where((e) => e.tenantId == tenant).toList();
    return scoped.reversed.take(n).toList(growable: false);
  }

  /// Tenant-confined, like [recent]. A query for another tenant is an ERROR,
  /// not an empty result (`AUD-AC-007`).
  List<AuditEntry> forTenant(TenantId t) {
    final resolved = _tenantContext.tenantId;
    if (t != resolved) {
      throw DomainError(
        DomainErrorCode.crossTenantAccess,
        'Audit queries are confined to the tenant in scope; "$t" is not the '
        'resolved tenant (AUD-FR-014, AUD-XC-003).',
        context: {'requested': t.value, 'resolved': resolved.value},
      );
    }
    return _entries.where((e) => e.tenantId == t).toList(growable: false);
  }

  /// Tenant-confined count of the resolved tenant's entries.
  int get count {
    final tenant = _tenantContext.tenantId;
    return _entries.where((e) => e.tenantId == tenant).length;
  }

  /// The control-plane partition: entries mirrored under the sentinel
  /// pseudo-tenant `autonomy` by the D5 bridge (PO-approved Task D10,
  /// decisions D1–D8a). This is lex specialis to `AUD-FR-014`/`AUD-FR-015`,
  /// which govern TENANT queries: the sentinel partition belongs to no
  /// library's tenant, so this method can never return, count or mix a
  /// tenant's entries — `AUD-FR-016` and `AUD-AC-009` still hold for every
  /// tenant read above. It requires no tenant context, because the control
  /// plane is device-global, not tenant-scoped.
  List<AuditEntry> controlPlaneEntries() => _entries
      .where((e) => e.tenantId == const TenantId('autonomy'))
      .toList(growable: false);

  /// `IMPL-438` / `MM-NFR-009` — records a domain fact as an audit entry.
  ///
  /// Takes a [DomainEvent] rather than an `EventBus` deliberately. §6 of the
  /// module manifest grants `platform/audit` (R5) only a `contracts` import;
  /// subscribing here would require `platform/event` (R3). The subscription
  /// is therefore wired in the composition root — the one place allowed to
  /// know two modules — and this method takes the R0 event it is handed.
  ///
  /// **Never synchronous.** BC Map `E-20`: *"Domain never calls audit
  /// synchronously"*. Because this runs as a bus consumer during `drain`,
  /// the emitting transaction has already committed; audit being slow or
  /// down cannot fail it. `AU-3` says the same from the other side:
  /// *"unavailability of this platform delays audit visibility only"*.
  ///
  /// **Envelope pass-through** (`AUD-FR-005`/`AUD-FR-006`): the event's
  /// `eventId`, `schemaVersion`, `correlationId`, `causationId` and
  /// `aggregateId` carry into the entry, so idempotency is keyed on the
  /// envelope the bus delivered.
  ///
  /// **Append-only** (`X-10`): delegates to [append], the only mutation
  /// method that exists.
  void recordDomainFact(DomainEvent event) {
    // MM-BR-015 / MP-GBR-34, restated in §17 for locality: "audit records
    // carry no mobile number, name or other BC-10 field." The bus already
    // refuses to publish such a payload, so this is defence in depth. It is
    // worth having anyway: audit is where a leaked field would persist
    // longest, and X-10 means it could never be deleted afterwards.
    final detail = <String, Object?>{};
    for (final entry in event.payload.entries) {
      if (kForbiddenAuditDetailKeys.contains(entry.key)) continue;
      detail[entry.key] = entry.value;
    }

    // AUD-FR-007 — the producer-asserted moment is retained only as a
    // distinct, non-authoritative field. The authoritative `at` is stamped
    // by the trail's clock in [append].
    detail['sourceOccurredAt'] = event.occurredAt.toIso8601String();

    append(
      tenantId: event.tenantId,
      // §17: for the expiry job the actor "MUST NOT be recorded as a human".
      // A scheduled job carries no actorId, so it becomes 'system'.
      actor: event.actorId ?? 'system',
      action: event.eventType,
      target: (event.payload['membershipId'] as String?) ?? event.aggregateId,
      detail: detail,
      eventId: event.eventId,
      schemaVersion: event.schemaVersion,
      correlationId: event.correlationId,
      causationId: event.causationId,
      aggregateId: event.aggregateId,
    );
  }
}

/// `MM-NFR-009` / `MP-GBR-34` — keys an audit entry must never carry.
///
/// Deliberately a superset of the event bus's deny-list. Audit is
/// append-only, so a mistake here is permanent in a way a mistake on the bus
/// is not: there is no delete path to clean it up with.
const Set<String> kForbiddenAuditDetailKeys = {
  'mobile',
  'mobileNumber',
  'phone',
  'phoneNumber',
  'name',
  'studentName',
  'fullName',
  'displayName',
  'email',
  'emailAddress',
  'photo',
  'photoUrl',
  'photograph',
  'avatar',
  'address',
  'dateOfBirth',
  'dob',
  'guardianName',
  'guardianPhone',
  'aadhaar',
  'aadhaarNumber',
  'pan',
  'panNumber',
};
