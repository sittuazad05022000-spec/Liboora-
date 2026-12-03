/// Read-only Autonomy Control Plane pilot page (Task D10, decisions D1–D8a).
///
/// Displays the frozen pilot posture — mode, budget, run log — and offers the
/// two pilot operations (D2). Higher autonomy modes stay hidden (D3): no
/// control here can edit settings, raise the mode or unblock a floor. The
/// page receives its store and its run-id factory from the boundary that owns
/// the container; it names no role and derives nothing from one.
library;

import 'package:flutter/material.dart';
import 'package:autonomy/autonomy.dart' as autonomy;

import 'autonomy_approval_dialog.dart';
import 'autonomy_controller.dart';
import 'theme.dart';

class AutonomyPilotPage extends StatefulWidget {
  const AutonomyPilotPage({
    super.key,
    required this.store,
    required this.newRunId,
  });

  final autonomy.AutonomyStore store;

  /// Run identifiers come from the container's generator (D5 traceability).
  final String Function() newRunId;

  @override
  State<AutonomyPilotPage> createState() => _AutonomyPilotPageState();
}

class _AutonomyPilotPageState extends State<AutonomyPilotPage> {
  late final AutonomyPilotController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AutonomyPilotController(
      store: widget.store,
      newRunId: widget.newRunId,
    );
  }

  @override
  void dispose() {
    // `try/finally end()` per integration_design.md §9: a run abandoned by
    // navigating away is still closed and traced, never left dangling.
    if (_controller.isRunning) {
      _controller.endRun();
    }
    _controller.dispose();
    super.dispose();
  }

  Future<void> _request(autonomy.AutonomyOperation operation) async {
    try {
      final result = _controller.request(operation);
      switch (result) {
        case final autonomy.RequiresApproval requiresApproval:
          final approved = await showAutonomyApprovalDialog(
            context,
            requiresApproval.request,
            runId: _controller.runId,
            budget: _controller.settings.budget,
          );
          if (approved != null) {
            _controller.resolvePendingApproval(approved);
          }
        case autonomy.Allowed():
        case autonomy.Blocked():
          break;
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  void _resolve(bool approved) {
    try {
      _controller.resolvePendingApproval(approved);
    } on StateError catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      appBar: AppBar(title: const Text('Autonomy pilot')),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (!store.isInitialized) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(LiblSpace.lg),
                child: Text(
                  'The autonomy pilot is unavailable on this device.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final settings = _controller.settings;
          final budget = settings.budget;
          return ListView(
            padding: const EdgeInsets.all(LiblSpace.lg),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(LiblSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MODE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: LiblColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: LiblSpace.sm),
                      Text(
                        settings.mode.displayName,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: LiblSpace.xs),
                      Text(
                        'Budget — max ${budget.maxTasksPerRun} tasks · '
                        '${budget.maxStepsPerTask} steps per task · '
                        '${budget.maxFixAttempts} fix attempts · '
                        '${budget.maxRunMinutes} min per run',
                        style: const TextStyle(
                          fontSize: 12,
                          color: LiblColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: LiblSpace.xs),
                      const Text(
                        'Read-only pilot. Higher autonomy modes stay hidden.',
                        style: TextStyle(
                          fontSize: 12,
                          color: LiblColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: LiblSpace.md),
              if (_controller.pendingApproval != null)
                _PendingApprovalCard(
                  request: _controller.pendingApproval!,
                  onResolve: _resolve,
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(LiblSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _controller.isRunning
                            ? 'Run active — ${_controller.runId ?? ''}'
                            : 'No run active',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: LiblSpace.md),
                      FilledButton(
                        onPressed: _controller.isRunning
                            ? null
                            : _controller.startRun,
                        child: const Text('Start run'),
                      ),
                      const SizedBox(height: LiblSpace.sm),
                      OutlinedButton(
                        onPressed: _controller.isRunning
                            ? _controller.endRun
                            : null,
                        child: const Text('End run'),
                      ),
                      const SizedBox(height: LiblSpace.md),
                      for (final operation in kPilotOperations)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(operation.displayName),
                          subtitle: Text(
                            settings
                                    .operationPolicies[operation]
                                    ?.displayName ??
                                'Requires approval',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: LiblColors.textMuted,
                            ),
                          ),
                          trailing: TextButton(
                            onPressed: _controller.isRunning
                                ? () => _request(operation)
                                : null,
                            child: Text('Request'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: LiblSpace.md),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(LiblSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'RUN LOG',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: LiblColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: LiblSpace.sm),
                      if (_controller.runRecords.isEmpty)
                        const Text(
                          'Nothing recorded yet.',
                          style: TextStyle(
                            fontSize: 12,
                            color: LiblColors.textMuted,
                          ),
                        )
                      else
                        for (final record
                            in _controller.runRecords.reversed.take(10))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              record,
                              style: const TextStyle(
                                fontSize: 12,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PendingApprovalCard extends StatelessWidget {
  const _PendingApprovalCard({required this.request, required this.onResolve});

  final autonomy.ApprovalRequest request;
  final void Function(bool approved) onResolve;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: LiblColors.accent.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(LiblSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AWAITING YOUR DECISION',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: LiblColors.warning,
              ),
            ),
            const SizedBox(height: LiblSpace.sm),
            Text(
              request.operation.displayName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              request.reason,
              style: const TextStyle(fontSize: 12, color: LiblColors.textMuted),
            ),
            const SizedBox(height: LiblSpace.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => onResolve(false),
                  child: const Text('Deny'),
                ),
                const SizedBox(width: LiblSpace.sm),
                FilledButton(
                  onPressed: () => onResolve(true),
                  child: const Text('Approve'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
