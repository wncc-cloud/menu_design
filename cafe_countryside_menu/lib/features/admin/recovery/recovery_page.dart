import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/logging/client_log.dart';
import '../../../core/time_format.dart';
import '../../shared/models/recovery_core.dart';
import '../../shared/models/team_models.dart';
import '../../shared/permissions/permission_service.dart';
import '../../shared/repositories/recovery_repository.dart';
import '../auth/auth_provider.dart';
import '../sections/sections_provider.dart';
import 'recovery_preview_page.dart';
import '../team/team_providers.dart';

const _green = Color(0xFF2E7D32);

/// Admin > Menu recovery (owner only, plan/phase1b.md part R): the menu as it
/// was after each Publish, for the last [kRecoveryKeepDays] change days. Restore
/// puts a point into the DRAFT (never straight onto the live menu); the owner
/// checks it and presses Publish. Only one account may delete older points.
class RecoveryPage extends ConsumerStatefulWidget {
  const RecoveryPage({super.key});

  @override
  ConsumerState<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends ConsumerState<RecoveryPage> {
  List<RecoveryPoint> _points = const [];
  bool _loading = true;
  String? _error;
  bool _busy = false;

  bool _started = false;

  void _startIfAllowed(bool allowed) {
    if (!allowed || _started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await ref.read(recoveryRepositoryProvider).fetchPoints();
      if (!mounted) return;
      setState(() {
        _points = p;
        _loading = false;
      });
    } catch (e, st) {
      debugPrint('[Recovery] load failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _say(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _restore(RecoveryPoint p) async {
    final draft = ref.read(draftStreamProvider).asData?.value;
    if (draft == null) {
      _say('The draft is not ready yet. Open Items once, then try again.');
      return;
    }
    final pending = ref.read(pendingChangesProvider);
    final s = summariseRestore(draft, p);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        key: const Key('restore-dialog'),
        title: Text('Restore ${p.at == null ? 'this point' : formatIstDateTime(p.at!)}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('This puts that version of the menu into your DRAFT. Customers see nothing until you press Publish.'),
            const SizedBox(height: 12),
            if (s.isNoChange)
              const Text('Your draft already matches this point.')
            else ...[
              const Text('Compared with your draft now:', style: TextStyle(fontWeight: FontWeight.w600)),
              if (s.itemsAdded > 0) Text('• ${s.itemsAdded} item(s) come back'),
              if (s.itemsRemoved > 0) Text('• ${s.itemsRemoved} item(s) added since will be removed'),
              if (s.pricesChanged > 0) Text('• ${s.pricesChanged} price(s) change'),
              if (s.itemsEdited > 0) Text('• ${s.itemsEdited} item(s) edited differently'),
              if (s.sectionsAdded > 0) Text('• ${s.sectionsAdded} section(s) come back'),
              if (s.sectionsRemoved > 0) Text('• ${s.sectionsRemoved} section(s) will be removed'),
            ],
            const SizedBox(height: 8),
            const Text('Sold-out switches keep their CURRENT state.', style: TextStyle(fontSize: 12)),
            if (pending.any) ...[
              const SizedBox(height: 8),
              Text(
                'You have ${pending.count == null ? 'unpublished' : '${pending.count} unpublished'} change(s) in the draft. They will be replaced. '
                '"Discard" on the Publish bar afterwards returns to the live menu.',
                style: TextStyle(color: Colors.orange.shade900, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(key: const Key('restore-confirm'), onPressed: () => Navigator.pop(context, true), child: const Text('Restore into draft')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _doRestore(p);
  }

  /// Opens the Preview (what changes, item by item + the full menu). Restore
  /// happens only if the owner presses "Restore into draft" there.
  Future<void> _preview(RecoveryPoint p) async {
    final choice = await Navigator.of(context).push<PreviewChoice>(MaterialPageRoute(builder: (_) => RecoveryPreviewPage(point: p)));
    if (choice != null && mounted) await _doRestore(p, only: choice.only);
  }

  /// [only] = null: the whole point; otherwise just those change keys.
  Future<void> _doRestore(RecoveryPoint p, {Set<String>? only}) async {
    setState(() => _busy = true);
    final actor = actorFromAdmin(ref.read(currentAdminProvider).asData?.value);
    String message;
    var done = false;
    try {
      if (actor == null) throw StateError('Not signed in as an admin.');
      final r = await ref.read(recoveryRepositoryProvider).restoreToDraft(p, actor, only: only);
      done = r == RestoreStatus.done;
      message = switch (r) {
        RestoreStatus.done => only == null
            ? 'Restored into the draft. Review it, then press Publish to make it live.'
            : 'Restored ${only.length} selected change${only.length == 1 ? '' : 's'} into the draft. Review them, then press Publish to make them live.',
        RestoreStatus.noDraft => 'There is no draft yet. Open Items once, then try again.',
        RestoreStatus.failed => 'Could not restore.',
      };
    } catch (e, st) {
      logClientError('Recovery.restore', e, stackTrace: st);
      message = 'Could not restore: $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(message);
    if (done) context.go('/admin/dashboard');
  }

  Future<void> _deleteOlder() async {
    final n = pointsToDelete(_points).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete old recovery points?'),
        content: Text('This permanently deletes $n recovery point${n == 1 ? '' : 's'} older than the last $kRecoveryKeepDays change days. '
            'They cannot be brought back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('recovery-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final actor = actorFromAdmin(ref.read(currentAdminProvider).asData?.value);
    String message;
    try {
      final r = await ref.read(recoveryRepositoryProvider).deleteOlder(actor: actor);
      message = 'Deleted ${r.deleted} recovery point${r.deleted == 1 ? '' : 's'}.';
    } catch (e, st) {
      debugPrint('[Recovery] delete failed: $e\n$st');
      message = e.toString().contains('permission-denied') ? 'Only the main owner account can delete recovery points.' : 'Could not delete: $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(message);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(currentAdminProvider).asData?.value;
    final perms = admin == null ? null : PermissionService(admin);
    final allowed = perms != null && perms.canRestoreMenu;
    _startIfAllowed(allowed);
    // Keep the (auto-disposed) draft stream and the change count alive while this
    // page is open: Restore reads them, and a read of a stream nobody listens to
    // would see "no draft".
    if (allowed) {
      ref.watch(draftStreamProvider);
      ref.watch(pendingChangesProvider);
    }
    final email = ref.watch(signedInEmailProvider);
    final canDelete = perms != null && perms.canDeleteRecoveryPoints(email);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('Menu recovery', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [if (allowed) IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: !allowed
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Only the owner can open this page.', key: Key('recovery-owner-only'))))
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load recovery points: $_error', textAlign: TextAlign.center)))
                  : _body(canDelete),
    );
  }

  Widget _body(bool canDelete) {
    final days = groupRecoveryDays(_points);
    final kept = days.take(kRecoveryKeepDays).toList();
    final older = days.skip(kRecoveryKeepDays).toList();
    final doomed = pointsToDelete(_points).length;
    final now = DateTime.now();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Every time the menu is published, a copy is saved. Pick one of the last 5 days that had a change, press Preview to see what is in it and what would change, then restore it into the draft.',
        ),
        const SizedBox(height: 12),
        if (kept.isEmpty)
          const Card(
            child: ListTile(
              key: Key('recovery-empty'),
              leading: Icon(Icons.history),
              title: Text('No recovery points yet'),
              subtitle: Text('One is saved after the next Publish.'),
            ),
          ),
        for (final d in kept) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(istDayLabel(d.day, now), style: const TextStyle(fontWeight: FontWeight.bold, color: _green)),
          ),
          for (final p in d.points)
            Card(
              child: ListTile(
                key: Key('point-${p.id}'),
                leading: const Icon(Icons.history, color: _green),
                title: Text('${formatIstTime(p.at!)} · ${p.itemCount} items in ${p.sectionCount} sections'),
                subtitle: Text(p.publishedByName.isEmpty ? 'Published' : 'Published by ${p.publishedByName}'),
                trailing: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.tonal(
                      key: Key('preview-${p.id}'),
                      onPressed: _busy ? null : () => _preview(p),
                      child: const Text('Preview'),
                    ),
                    FilledButton(
                      key: Key('restore-${p.id}'),
                      onPressed: _busy ? null : () => _restore(p),
                      child: const Text('Restore'),
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (older.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            color: Colors.grey.shade100,
            child: ListTile(
              key: const Key('older-points'),
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text('$doomed older recovery point${doomed == 1 ? '' : 's'} (before the last $kRecoveryKeepDays change days)'),
              subtitle: Text(canDelete
                  ? 'They cannot be restored. You can delete them.'
                  : 'They cannot be restored. Only the main owner account can delete them.'),
              trailing: canDelete
                  ? FilledButton(
                      key: const Key('recovery-delete'),
                      onPressed: _busy ? null : _deleteOlder,
                      style: FilledButton.styleFrom(backgroundColor: Colors.red),
                      child: const Text('Delete'),
                    )
                  : null,
            ),
          ),
        ],
      ],
    );
  }
}

