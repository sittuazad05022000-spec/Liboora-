/// Approval dialog for the Autonomy pilot (decision D4).
///
/// The pilot's only write-path gate is a Confirm/Cancel conversation with the
/// human in the loop. Per `integration_design.md` §5 the dialog shows the
/// operation, the reason, when it was requested, the run it belongs to and
/// the budget state — everything the human needs to decide. A write-approval
/// UX (D4's deferred scope) is a later decision and does not exist here.
library;

import 'package:flutter/material.dart';
import 'package:autonomy/autonomy.dart' as autonomy;

/// Asks the human to grant or deny [request]. Resolves `true` (grant),
/// `false` (deny) or `null` (dismissed — the pending approval stays pending
/// and can be resolved later from the pilot page).
Future<bool?> showAutonomyApprovalDialog(
  BuildContext context,
  autonomy.ApprovalRequest request, {
  String? runId,
  required autonomy.AutonomyBudget budget,
}) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Approval required'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            request.operation.displayName,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(request.reason),
          const SizedBox(height: 8),
          Text(
            'Requested at ${request.requestedAt}'
            '${runId == null ? '' : ' · run $runId'}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          Text(
            'Budget — max ${budget.maxTasksPerRun} tasks · '
            '${budget.maxStepsPerTask} steps per task · '
            '${budget.maxRunMinutes} min per run',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Deny'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Approve'),
        ),
      ],
    ),
  );
}
