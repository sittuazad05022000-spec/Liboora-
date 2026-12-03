/// **Liboora Shared Kernel — R0**
///
/// Law L5: this package imports NOTHING. No Flutter, no third-party packages,
/// no `dart:io`, no `dart:ui`. It must compile in a pure-Dart server context
/// so the outbox publisher, migration tooling and test fixtures can all share
/// one definition of the domain language.
///
/// Enforced by the compiler (empty `dependencies:` in pubspec) rather than by
/// a lint rule that can be suppressed.
library;

// ── Value objects ────────────────────────────────────────────
export 'src/value_objects/identifiers.dart';
export 'src/value_objects/money.dart';
export 'src/value_objects/date_range.dart';

// ── App-facing library read models and ports (PRD-004 §3.4) ──
export 'src/read/library_reads.dart';

// ── Errors ───────────────────────────────────────────────────
export 'src/errors/domain_error.dart';

// ── Events ───────────────────────────────────────────────────
export 'src/events/domain_event.dart';

// ── Universal ports ──────────────────────────────────────────
export 'src/ports/account_resolution.dart';
export 'src/ports/audit_sink.dart';
export 'src/ports/clock.dart';
export 'src/ports/durable_store.dart';
export 'src/ports/event_publisher.dart';
export 'src/ports/event_stream.dart';
export 'src/ports/file_access.dart';
export 'src/ports/id_generator.dart';
export 'src/ports/identity_directory.dart';
export 'src/ports/job_runtime.dart';
export 'src/ports/membership_config.dart';
export 'src/ports/otp_delivery.dart';
export 'src/ports/person_identity_factory.dart';
export 'src/ports/random_source.dart';
export 'src/ports/student_directory_config.dart';
export 'src/ports/telemetry.dart';
export 'src/ports/tenant_context.dart';
