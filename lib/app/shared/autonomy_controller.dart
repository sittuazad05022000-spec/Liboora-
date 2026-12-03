/// UI-layer controller for the Autonomy Control Plane pilot.
///
/// Task D10 pilot, decisions D1–D8a. Read-only by approved scope: this
/// controller offers the two pilot operations and nothing else. Every other
/// operation is RESERVED and fails closed **here** (D2), even where the
/// underlying engine would allow it under `ModeTemplates.assist` (D8a) — that
/// composition is deliberate: the engine keeps its frozen contract untouched,
/// and the pilot narrows what the app actually surfaces.
///
/// The surface below is exactly the one `integration_design.md` §9 approved:
/// `settings`, `isRunning`, `runId`, `pendingApproval`, `runRecords` plus the
/// four lifecycle verbs. The raw engine, run controller and store are
/// deliberately NOT exposed — no app code can reach `authorize` without
/// passing the D2 gate in [request].
library;

import 'package:flutter/foundation.dart';
import 'package:autonomy/autonomy.dart' as autonomy;

/// The operations the PO-approved pilot surfaces (D2).
const Set<autonomy.AutonomyOperation> kPilotOperations = {
  autonomy.AutonomyOperation.taskPlanning,
  autonomy.AutonomyOperation.architectureReview,
};

final class AutonomyPilotController extends ChangeNotifier {
  AutonomyPilotController({
    required autonomy.AutonomyStore store,
    String Function()? newRunId,
  }) : _store = store,
       _newRunId = newRunId;

  final autonomy.AutonomyStore _store;
  final String Function()? _newRunId;
  autonomy.AutonomyRunController? _run;
  autonomy.ApprovalRequest? _pendingApproval;

  autonomy.AutonomySettings get settings => _store.settings;
  List<String> get runRecords => _store.runRecords;
  autonomy.ApprovalRequest? get pendingApproval => _pendingApproval;
  bool get isRunning => _run?.isRunning ?? false;
  String? get runId => _run?.runId;

  void startRun() {
    if (_run?.isRunning ?? false) {
      throw StateError('Run already started');
    }
    final run = autonomy.AutonomyRunController(
      settings: _store.settings,
      auditLog: _store.auditLog,
      onRunRecord: _store.appendRunRecord,
      runId: _newRunId?.call(),
    );
    run.start();
    _run = run;
    notifyListeners();
  }

  void endRun() {
    final run = _run;
    if (run == null || !run.isRunning) {
      throw StateError('Run not started');
    }
    run.end();
    _run = null;
    _pendingApproval = null;
    notifyListeners();
  }

  autonomy.AuthorizationResult request(autonomy.AutonomyOperation operation) {
    if (!kPilotOperations.contains(operation)) {
      throw StateError(
        '${operation.displayName} is RESERVED in this pilot and is not '
        'offered. Higher autonomy modes stay hidden.',
      );
    }
    final run = _run;
    if (run == null || !run.isRunning) {
      throw StateError('Start a run first');
    }
    final result = run.authorize(operation);
    switch (result) {
      case final autonomy.RequiresApproval requiresApproval:
        _pendingApproval = requiresApproval.request;
      case autonomy.Allowed():
      case autonomy.Blocked():
        break;
    }
    notifyListeners();
    return result;
  }

  autonomy.ApprovalResolution resolvePendingApproval(bool approved) {
    final run = _run;
    final pending = _pendingApproval;
    if (run == null || pending == null) {
      throw StateError('No approval is pending');
    }
    final resolution = run.resolveApproval(pending, approved);
    _pendingApproval = null;
    if (resolution == autonomy.ApprovalResolution.granted) {
      _store.appendRunRecord('${pending.operation.name}:performed');
    }
    notifyListeners();
    return resolution;
  }
}
