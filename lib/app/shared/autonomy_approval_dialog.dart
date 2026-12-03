/// Approval dialog for the Autonomy pilot (decision D4).
///
/// The pilot's only write-path gate is a Confirm/Cancel conversation with the
/// human in the loop: the request is shown, the human grants or denies, and
/// nothing else happens. A write-approval UX (D4's deferred scope) is a later
/// decision and does not exist here.
library;

import 'package:flutter/material.dart';
import 'package:autonomy/autonomy.dart' as autonomy;

/// Asks the human to grant or deny [request]. Resolves `true` (grant),
/// `false` (deny) or `null` (dismissed — the pending approval stays pending
/// and can be resolved later from the pilot page).
Future<bool?> showAutonomyApprovalDialog(
  BuildContext context,
  autonomy.ApprovalRequest request,
) {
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
