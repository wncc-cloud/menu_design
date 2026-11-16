import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/activity/activity_log.dart';
import '../../../core/time_format.dart';
import '../../shared/models/team_models.dart';
import '../../shared/permissions/permission_service.dart';
import '../auth/auth_provider.dart';
import '../team/team_providers.dart';

const _green = Color(0xFF2E7D32);

/// Admin > Activity history (owner only, plan/phase1b.md): who did what, where
/// (which screen / item) and when (India time), newest first. Rows older than
/// their retention (7 days; 90 for access changes) can be deleted with one
/// button; the rules refuse to delete anything younger, whatever this app says.
class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  final List<ActivityEntry> _entries = [];
  DocumentSnapshot<Map<String, dynamic>>? _last;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String _person = ''; // actor uid, '' = everyone
  String _area = ''; // '' = every area
  int _deletable = 0;
  bool _deletableCapped = false;
  bool _deleting = false;

  bool _started = false;

  /// Loads once, and only for someone allowed to read the history (the rules
  /// would refuse anyone else; do not even ask).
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
      final repo = ref.read(activityRepositoryProvider);
      final page = await repo.fetchPage();
      final count = await repo.countDeletable();
      if (!mounted) return;
      setState(() {
        _entries
          ..clear()
          ..addAll(page.entries);
        _last = page.last;
        _hasMore = page.hasMore;
        _deletable = count.count;
        _deletableCapped = count.capped;
        _loading = false;
      });
    } catch (e, st) {
      // Not written to Bug Logs on purpose (same reason as the Bug logs page).
      debugPrint('[Activity] load failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _more() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ref.read(activityRepositoryProvider).fetchPage(after: _last);
      if (!mounted) return;
      setState(() {
        _entries.addAll(page.entries);
        _last = page.last ?? _last;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      _say('Could not load more: $e');
    }
  }

  void _say(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _deleteOld() async {
    final n = _deletable;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete old history?'),
        content: Text('This permanently deletes $n entr${n == 1 ? 'y' : 'ies'}${_deletableCapped ? ' (or more)' : ''}: '
            'everything older than 7 days, and access changes older than 90 days. Newer entries are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deleting = true);
    final admin = ref.read(currentAdminProvider).asData?.value;
    final actor = actorFromAdmin(admin);
    String message;
    try {
      final r = await ref.read(activityRepositoryProvider).deleteOld();
      message = r.moreRemain ? 'Deleted ${r.deleted}. More remain — press the button again.' : 'Deleted ${r.deleted} old entr${r.deleted == 1 ? 'y' : 'ies'}.';
      if (r.deleted > 0) {
        activityLog.record(
          actor,
          ActivityEvent(action: 'logs.activity.delete', area: 'logs', summary: 'Deleted ${r.deleted} old history entr${r.deleted == 1 ? 'y' : 'ies'}'),
          window: Duration.zero,
        );
      }
    } catch (e, st) {
      debugPrint('[Activity] delete failed: $e\n$st');
      message = e.toString().contains('permission-denied')
          ? 'The server refused: this device\'s clock may be wrong (it must match the real date and time). Nothing was deleted.'
          : 'Could not delete: $e';
    }
    if (!mounted) return;
    setState(() => _deleting = false);
    _say(message);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(currentAdminProvider).asData?.value;
    final allowed = admin != null && PermissionService(admin).canViewActivity;
    _startIfAllowed(allowed);
    final team = ref.watch(teamProvider).asData?.value ?? const <TeamMember>[];
    final names = {for (final m in team) m.uid: m.display};

    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('Activity history', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          if (allowed)
            IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: !allowed
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Only the owner can open this page.', key: Key('activity-owner-only'))))
          : _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load history: $_error', textAlign: TextAlign.center)))
                  : _list(names),
    );
  }

  Widget _list(Map<String, String> names) {
    final people = <String, String>{};
    for (final e in _entries) {
      people.putIfAbsent(e.actorUid, () => names[e.actorUid] ?? (e.actorName.isNotEmpty ? e.actorName : e.actorEmail));
    }
    final shown = [
      for (final e in _entries)
        if ((_person.isEmpty || e.actorUid == _person) && (_area.isEmpty || e.area == _area)) e,
    ];
    final now = DateTime.now();
    final filtered = _person.isNotEmpty || _area.isNotEmpty;

    final children = <Widget>[
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DropdownButton<String>(
            key: const Key('filter-person'),
            value: people.containsKey(_person) ? _person : '',
            items: [
              const DropdownMenuItem(value: '', child: Text('Everyone')),
              for (final p in people.entries) DropdownMenuItem(value: p.key, child: Text(p.value.isEmpty ? p.key : p.value)),
            ],
            onChanged: (v) => setState(() => _person = v ?? ''),
          ),
          DropdownButton<String>(
            key: const Key('filter-area'),
            value: _area,
            items: [
              const DropdownMenuItem(value: '', child: Text('All areas')),
              for (final a in kActivityAreas) DropdownMenuItem(value: a, child: Text(areaLabel(a))),
            ],
            onChanged: (v) => setState(() => _area = v ?? ''),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Card(
        child: ListTile(
          key: const Key('delete-old-card'),
          leading: const Icon(Icons.delete_sweep_outlined, color: Colors.red),
          title: const Text('Delete history older than 7 days'),
          subtitle: Text(_deletable == 0
              ? 'Nothing to delete right now.'
              : '$_deletable${_deletableCapped ? '+' : ''} old entr${_deletable == 1 ? 'y' : 'ies'} can be deleted.'),
          trailing: _deleting
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : FilledButton(
                  key: const Key('delete-old-button'),
                  onPressed: _deletable == 0 ? null : _deleteOld,
                  style: FilledButton.styleFrom(backgroundColor: Colors.red),
                  child: const Text('Delete'),
                ),
        ),
      ),
      const SizedBox(height: 8),
    ];

    if (shown.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Text(
            _entries.isEmpty ? 'Nothing recorded yet.' : 'No entries match${_hasMore ? ' in the ${_entries.length} loaded — load more' : ''}.',
            key: const Key('activity-empty'),
          ),
        ),
      ));
    } else {
      String? lastDay;
      for (final e in shown) {
        final at = e.at;
        final day = at == null ? 'Just now' : istDayHeader(at, now);
        if (day != lastDay) {
          lastDay = day;
          children.add(Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(day, style: const TextStyle(fontWeight: FontWeight.bold, color: _green)),
          ));
        }
        children.add(_Row(entry: e, name: names[e.actorUid], now: now));
      }
    }

    if (_hasMore) {
      children.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: _loadingMore
              ? const CircularProgressIndicator()
              : OutlinedButton(
                  key: const Key('activity-load-more'),
                  onPressed: _more,
                  child: Text(filtered ? 'Load older entries (filter applies to loaded ones)' : 'Load older entries'),
                ),
        ),
      ));
    }

    return ListView(padding: const EdgeInsets.all(16), children: children);
  }
}

class _Row extends StatelessWidget {
  final ActivityEntry entry;
  final String? name; // live name from the Team list
  final DateTime now;
  const _Row({required this.entry, required this.name, required this.now});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final who = name ?? (e.actorName.isNotEmpty ? e.actorName : (e.actorEmail.isNotEmpty ? e.actorEmail : e.actorUid));
    final old = e.isPastRetention(now);
    final time = e.at == null ? 'just now' : formatIstTime(e.at!);
    final style = TextStyle(color: old ? Colors.grey : null);
    return Card(
      color: old ? Colors.grey.shade100 : null,
      child: ListTile(
        key: Key('activity-${e.id}'),
        dense: true,
        title: Text(e.summary, style: style.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [
            '$time · $who${e.actorRole.isEmpty ? '' : ' (${roleTitle(e.actorRole)})'}',
            areaLabel(e.area),
            if (e.device.isNotEmpty) e.device,
            if (e.clientTimeDiffers) 'device time ${formatIstTime(e.clientAt!)}',
            if (old) 'older than ${e.retainDays} days',
          ].join(' · '),
          style: style.copyWith(fontSize: 12),
        ),
      ),
    );
  }
}
