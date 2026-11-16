import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time_format.dart';
import '../../shared/models/draft_data.dart';
import '../../shared/models/draft_item_model.dart';
import '../../shared/models/recovery_core.dart';
import '../../shared/models/team_models.dart';
import '../sections/sections_provider.dart';

const _green = Color(0xFF2E7D32);

/// What the owner chose on the Preview: [only] null = restore EVERYTHING in the
/// point; otherwise just those change keys (see [RestoreChange.key]).
class PreviewChoice {
  final Set<String>? only;
  const PreviewChoice(this.only);
}

/// Look inside a recovery point BEFORE restoring it (plan 1b part R):
///  * "What changes": every difference between your draft now and that version,
///    item by item, each with a check box. Untick what you do NOT want and
///    restore only the rest;
///  * "Full menu": the whole menu as it was then.
/// Pops a [PreviewChoice] when the owner restores; the caller does the write.
/// Nothing is written from this page.
class RecoveryPreviewPage extends ConsumerStatefulWidget {
  final RecoveryPoint point;
  const RecoveryPreviewPage({super.key, required this.point});

  @override
  ConsumerState<RecoveryPreviewPage> createState() => _RecoveryPreviewPageState();
}

class _RecoveryPreviewPageState extends ConsumerState<RecoveryPreviewPage> {
  /// Keys of the ticked changes. Null until the first list is known (then all ticked).
  Set<String>? _ticked;

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(draftStreamProvider).asData?.value;
    final pending = ref.watch(pendingChangesProvider);
    final point = widget.point;
    final when = point.at == null ? 'this point' : formatIstDateTime(point.at!);
    final changes = draft == null ? const <RestoreChange>[] : describeRestore(draft, point);
    final allKeys = {for (final c in changes) c.key};
    // Keep only keys that still exist (the draft may change while this is open).
    final ticked = (_ticked ?? allKeys).intersection(allKeys);
    final everything = ticked.length == allKeys.length;

    SelectiveResult? partial;
    if (draft != null && !everything && ticked.isNotEmpty) {
      partial = applySelectedChanges(draft, point, ticked, now: DateTime(2000), adminUid: '');
    }

    final String label = changes.isEmpty
        ? 'Restore into draft'
        : everything
            ? 'Restore everything into draft'
            : 'Restore ${ticked.length} selected into draft';

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          title: Text('Preview: $when', style: const TextStyle(fontWeight: FontWeight.bold)),
          bottom: const TabBar(
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [Tab(key: Key('tab-changes'), text: 'What changes'), Tab(key: Key('tab-menu'), text: 'Full menu')],
          ),
        ),
        body: TabBarView(
          children: [
            _ChangesTab(
              draft: draft,
              changes: changes,
              ticked: ticked,
              pendingCount: pending.any ? (pending.count ?? -1) : 0,
              notes: partial,
              onToggle: (key, on) => setState(() {
                final s = {...ticked};
                on ? s.add(key) : s.remove(key);
                _ticked = s;
              }),
              onAll: (on) => setState(() => _ticked = on ? allKeys : <String>{}),
            ),
            _MenuTab(point: point),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back'))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    key: const Key('preview-restore'),
                    // With a change list, nothing ticked means nothing to restore.
                    onPressed: draft == null || (changes.isNotEmpty && ticked.isEmpty)
                        ? null
                        : () => Navigator.of(context).pop(PreviewChoice(everything ? null : ticked)),
                    icon: const Icon(Icons.restore),
                    label: Text(label),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChangesTab extends StatelessWidget {
  final DraftData? draft;
  final List<RestoreChange> changes;
  final Set<String> ticked;
  final int pendingCount; // 0 none, -1 unknown number
  final SelectiveResult? notes;
  final void Function(String key, bool on) onToggle;
  final void Function(bool on) onAll;
  const _ChangesTab({
    required this.draft,
    required this.changes,
    required this.ticked,
    required this.pendingCount,
    required this.notes,
    required this.onToggle,
    required this.onAll,
  });

  static (IconData, Color) _look(RestoreChangeKind k) => switch (k) {
        RestoreChangeKind.itemAdded || RestoreChangeKind.sectionAdded => (Icons.add_circle_outline, Colors.green),
        RestoreChangeKind.itemRemoved || RestoreChangeKind.sectionRemoved => (Icons.remove_circle_outline, Colors.red),
        RestoreChangeKind.priceChanged => (Icons.currency_rupee, Colors.orange),
        _ => (Icons.edit_outlined, Colors.blueGrey),
      };

  @override
  Widget build(BuildContext context) {
    if (draft == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('The draft is not ready yet. Open Items once, then come back.', key: Key('preview-no-draft'), textAlign: TextAlign.center),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Compared with your DRAFT right now. Restoring puts the ticked changes into the draft; customers see nothing until you press Publish.'),
        const SizedBox(height: 4),
        const Text('Sold-out switches keep their current state.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        if (pendingCount != 0) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('preview-pending-warning'),
            color: Colors.orange.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Your draft has ${pendingCount < 0 ? 'unpublished' : '$pendingCount unpublished'} change(s). '
                'Restoring changes the draft, and "Discard" on the Publish bar afterwards returns to the live menu, not to this draft.',
                style: TextStyle(color: Colors.orange.shade900, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (changes.isEmpty)
          const Card(
            child: ListTile(key: Key('preview-no-change'), leading: Icon(Icons.check_circle_outline, color: _green), title: Text('Your draft already matches this version')),
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${ticked.length} of ${changes.length} change${changes.length == 1 ? '' : 's'} ticked',
                  key: const Key('preview-count'),
                  style: const TextStyle(fontWeight: FontWeight.bold, color: _green),
                ),
              ),
              TextButton(key: const Key('preview-all'), onPressed: () => onAll(true), child: const Text('Tick all')),
              TextButton(key: const Key('preview-none'), onPressed: () => onAll(false), child: const Text('Untick all')),
            ],
          ),
          for (final c in changes)
            Card(
              child: CheckboxListTile(
                key: Key('change-${c.key}'),
                dense: true,
                value: ticked.contains(c.key),
                onChanged: (v) => onToggle(c.key, v ?? false),
                secondary: Icon(_look(c.kind).$1, color: _look(c.kind).$2),
                title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(c.detail),
              ),
            ),
          if (notes != null && notes!.alsoBrought.isNotEmpty)
            Card(
              key: const Key('preview-note-brought'),
              color: Colors.blue.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Also brings back the section${notes!.alsoBrought.length == 1 ? '' : 's'} ${notes!.alsoBrought.map((s) => '"$s"').join(', ')}, because a ticked item needs ${notes!.alsoBrought.length == 1 ? 'it' : 'them'}.'),
              ),
            ),
          if (notes != null && notes!.skipped.isNotEmpty)
            Card(
              key: const Key('preview-note-skipped'),
              color: Colors.orange.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Section${notes!.skipped.length == 1 ? '' : 's'} ${notes!.skipped.map((s) => '"$s"').join(', ')} will stay: it still holds items. Tick those items\' changes too to remove it.'),
              ),
            ),
        ],
      ],
    );
  }
}

class _MenuTab extends StatelessWidget {
  final RecoveryPoint point;
  const _MenuTab({required this.point});

  @override
  Widget build(BuildContext context) {
    final d = DraftData.fromJson({'sections': point.sections, 'items': point.items});
    final sections = d.sortedSections;
    final knownIds = sections.map((s) => s.id).toSet();
    final loose = d.sortedItems.where((i) => !knownIds.contains(i.sectionId)).toList();

    String rs(double v) => '₹${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';
    Widget itemRow(DraftItemModel i) => ListTile(
          dense: true,
          title: Text(i.name, style: TextStyle(decoration: i.active ? null : TextDecoration.lineThrough)),
          subtitle: Text([
            if (!i.active) 'hidden',
            if (i.isChefSpecial) i.chefOnly ? 'Chef Special only' : 'Chef Special',
            if (i.isBestseller) 'bestseller',
            if (!i.isVeg) 'non-veg',
          ].join(' · ')),
          trailing: Text(rs(i.price), style: const TextStyle(fontWeight: FontWeight.w600)),
        );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('${point.itemCount} items in ${point.sectionCount} sections'
            '${point.publishedByName.isEmpty ? '' : ' · published by ${point.publishedByName}'}',
            key: const Key('preview-menu-header')),
        const SizedBox(height: 8),
        for (final s in sections)
          Card(
            child: ExpansionTile(
              key: Key('menu-section-${s.id}'),
              initiallyExpanded: false,
              title: Text(s.name + (s.active ? '' : '  (hidden)'), style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${d.itemsForSection(s.id).length} items'),
              children: [for (final i in d.itemsForSection(s.id)) itemRow(i)],
            ),
          ),
        if (loose.isNotEmpty)
          Card(
            child: ExpansionTile(
              title: const Text('Chef Special only', style: TextStyle(fontWeight: FontWeight.w600)),
              children: [for (final i in loose) itemRow(i)],
            ),
          ),
      ],
    );
  }
}
