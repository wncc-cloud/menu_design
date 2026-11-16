import '../../../core/constants/app_constants.dart';
import '../../menu/models/item_model.dart' show chefOnlySectionId;
import '../../../core/time_format.dart';
import 'draft_data.dart';
import 'draft_item_model.dart';
import 'draft_section_model.dart';
import 'team_models.dart';

// Phase 1b part R (plan/phase1b.md): menu recovery points. Pure logic, no
// Firebase, so it is tested on the plain Dart VM.

/// All recovery points of one India calendar day, newest first.
class RecoveryDay {
  final String day; // YYYY-MM-DD (India), from the server time of the Publish
  final List<RecoveryPoint> points;
  const RecoveryDay(this.day, this.points);
}

/// Groups points by India day (judged on the SERVER `at`, so a wrong device
/// clock cannot move a point to another day). Newest day first. A point with no
/// `at` yet (just written, timestamp pending) is skipped.
List<RecoveryDay> groupRecoveryDays(List<RecoveryPoint> points) {
  final byDay = <String, List<RecoveryPoint>>{};
  for (final p in points) {
    final at = p.at;
    if (at == null) continue;
    byDay.putIfAbsent(istDay(at), () => []).add(p);
  }
  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in days)
      RecoveryDay(d, byDay[d]!..sort((a, b) => b.at!.compareTo(a.at!))),
  ];
}

/// The days whose points stay: the [keep] newest days WITH a change.
Set<String> keptDays(List<RecoveryPoint> points, {int keep = kRecoveryKeepDays}) =>
    groupRecoveryDays(points).take(keep).map((d) => d.day).toSet();

/// Points older than the last [keep] change days: what "Delete older" removes.
/// Points without a server time are never selected.
List<RecoveryPoint> pointsToDelete(List<RecoveryPoint> points, {int keep = kRecoveryKeepDays}) {
  final kept = keptDays(points, keep: keep);
  return [
    for (final p in points)
      if (p.at != null && !kept.contains(istDay(p.at!))) p,
  ];
}

/// What restoring would change in the DRAFT, in plain numbers.
class RestoreSummary {
  final int itemsAdded; // in the point, not in the draft now
  final int itemsRemoved; // in the draft now, not in the point
  final int pricesChanged;
  final int itemsEdited; // other fields differ (name, section, flags...)
  final int sectionsAdded;
  final int sectionsRemoved;

  const RestoreSummary({
    required this.itemsAdded,
    required this.itemsRemoved,
    required this.pricesChanged,
    required this.itemsEdited,
    required this.sectionsAdded,
    required this.sectionsRemoved,
  });

  bool get isNoChange =>
      itemsAdded == 0 && itemsRemoved == 0 && pricesChanged == 0 && itemsEdited == 0 && sectionsAdded == 0 && sectionsRemoved == 0;
}

DraftData pointToDraft(RecoveryPoint p, {required DraftData base}) {
  final asDraft = DraftData.fromJson({'sections': p.sections, 'items': p.items});
  return base.copyWith(sections: asDraft.sections, items: asDraft.items);
}

/// The draft after restoring [point] onto [current].
///
/// Sold-out is a LIVE, day-to-day switch, not menu design: an item that still
/// exists keeps its CURRENT availability, so restoring last Monday's prices does
/// not also bring back Monday's sold-out list. Items that no longer exist come
/// back with the value they had.
DraftData restoreDraftFrom(DraftData current, RecoveryPoint point, {required DateTime now, required String adminUid}) {
  final restored = pointToDraft(point, base: current);
  final nowAvail = {for (final i in current.items) i.id: i.available};
  final items = [
    for (final i in restored.items)
      nowAvail.containsKey(i.id) && nowAvail[i.id] != i.available ? i.copyWith(available: nowAvail[i.id]) : i,
  ];
  return restored.copyWith(items: items, draftUpdatedAt: now, updatedBy: adminUid);
}

RestoreSummary summariseRestore(DraftData current, RecoveryPoint point) {
  final restored = restoreDraftFrom(current, point, now: DateTime(2000), adminUid: '');
  final cur = {for (final i in current.items) i.id: i};
  final res = {for (final i in restored.items) i.id: i};
  var added = 0, removed = 0, prices = 0, edited = 0;
  for (final id in res.keys) {
    final a = cur[id];
    final b = res[id]!;
    if (a == null) {
      added++;
    } else {
      if (a.price != b.price) prices++;
      if (_sig(a) != _sig(b)) edited++;
    }
  }
  for (final id in cur.keys) {
    if (!res.containsKey(id)) removed++;
  }
  final cs = current.sections.map((s) => s.id).toSet();
  final rs = restored.sections.map((s) => s.id).toSet();
  return RestoreSummary(
    itemsAdded: added,
    itemsRemoved: removed,
    pricesChanged: prices,
    itemsEdited: edited,
    sectionsAdded: rs.difference(cs).length,
    sectionsRemoved: cs.difference(rs).length,
  );
}

/// An item's content without timestamps and without price (price has its own count).
String _sig(DraftItemModel i) {
  final m = Map<String, dynamic>.from(i.toJson())
    ..remove('updatedAt')
    ..remove('createdAt')
    ..remove('price');
  final keys = m.keys.toList()..sort();
  return [for (final k in keys) '$k=${m[k]}'].join('|');
}

// ── Preview: the same comparison, item by item, in plain words ──────────────

enum RestoreChangeKind { itemAdded, itemRemoved, priceChanged, itemEdited, sectionAdded, sectionRemoved, sectionEdited }

/// One line of "what restoring will change in the draft".
class RestoreChange {
  final RestoreChangeKind kind;
  final String title; // the item / section name
  final String detail; // "₹55 → ₹40", "in Snacks", "changed: name, section"

  /// Stable id of this one change: `item:<id>:add|remove|price|edit` or
  /// `sec:<id>:add|remove|edit`. The Preview's check boxes and
  /// [applySelectedChanges] speak in these keys.
  final String key;
  const RestoreChange(this.kind, this.title, this.detail, this.key);
}

const _fieldLabels = <String, String>{
  'name': 'name',
  'sectionId': 'section',
  'description': 'description',
  'ingredients': 'ingredients',
  'imageUrl': 'photo',
  'cloudinaryPublicId': 'photo',
  'active': 'shown/hidden',
  'isVeg': 'veg flag',
  'isBestseller': 'bestseller',
  'isChefSpecial': 'Chef Special',
  'chefOnly': 'Chef Special only',
  'noteAllowed': 'notes',
  'requiresKitchen': 'kitchen flag',
  'availableFrom': 'serving time',
  'availableTill': 'serving time',
  'sortOrder': 'position',
};

String _rs(double v) => '₹${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';

/// Every difference between the draft now and the draft after restoring
/// [point] (sold-out is never part of it: it keeps its current state).
/// Order: sections first, then items by name.
List<RestoreChange> describeRestore(DraftData current, RecoveryPoint point) {
  final restored = restoreDraftFrom(current, point, now: DateTime(2000), adminUid: '');
  final out = <RestoreChange>[];

  final curSec = {for (final s in current.sections) s.id: s};
  final resSec = {for (final s in restored.sections) s.id: s};
  final secName = {...{for (final s in current.sections) s.id: s.name}, ...{for (final s in restored.sections) s.id: s.name}};
  for (final s in restored.sections) {
    final c = curSec[s.id];
    if (c == null) {
      out.add(RestoreChange(RestoreChangeKind.sectionAdded, s.name, s.active ? 'section comes back' : 'section comes back (hidden)', 'sec:${s.id}:add'));
    } else {
      final what = [if (c.name != s.name) 'renamed from "${c.name}"', if (c.active != s.active) (s.active ? 'shown' : 'hidden')];
      if (what.isNotEmpty) out.add(RestoreChange(RestoreChangeKind.sectionEdited, s.name, what.join(', '), 'sec:${s.id}:edit'));
    }
  }
  for (final s in current.sections) {
    if (!resSec.containsKey(s.id)) out.add(RestoreChange(RestoreChangeKind.sectionRemoved, s.name, 'section is removed', 'sec:${s.id}:remove'));
  }

  final cur = {for (final i in current.items) i.id: i};
  final res = {for (final i in restored.items) i.id: i};
  final items = <RestoreChange>[];
  for (final b in restored.items) {
    final a = cur[b.id];
    if (a == null) {
      items.add(RestoreChange(RestoreChangeKind.itemAdded, b.name, 'comes back · ${_rs(b.price)} · ${secName[b.sectionId] ?? 'Chef Special only'}', 'item:${b.id}:add'));
      continue;
    }
    if (a.price != b.price) {
      items.add(RestoreChange(RestoreChangeKind.priceChanged, b.name, '${_rs(a.price)} → ${_rs(b.price)}', 'item:${b.id}:price'));
    }
    final ja = a.toJson(), jb = b.toJson();
    final changed = <String>{
      for (final k in _fieldLabels.keys)
        if ('${ja[k]}' != '${jb[k]}') _fieldLabels[k]!,
    };
    if (changed.isNotEmpty) items.add(RestoreChange(RestoreChangeKind.itemEdited, b.name, 'changed: ${changed.join(', ')}', 'item:${b.id}:edit'));
  }
  for (final a in current.items) {
    if (!res.containsKey(a.id)) items.add(RestoreChange(RestoreChangeKind.itemRemoved, a.name, 'is removed (added after this point)', 'item:${a.id}:remove'));
  }
  items.sort((x, y) => x.title.toLowerCase().compareTo(y.title.toLowerCase()));
  return [...out, ...items];
}

// ── Restore only SOME of the changes ────────────────────────────────────────

/// What a partial restore produced.
class SelectiveResult {
  final DraftData draft;

  /// Sections brought back only because a selected item needs a home.
  final List<String> alsoBrought;

  /// Selected section removals that were NOT done because the section still
  /// holds items in the result (select those items' removal/move too).
  final List<String> skipped;
  const SelectiveResult(this.draft, this.alsoBrought, this.skipped);
}

/// The draft after restoring ONLY the changes in [keys] (see
/// [RestoreChange.key]) from [point] onto [current]. Everything else in the
/// draft is left exactly as it is, including sold-out switches and the order
/// of sections.
///
/// Rules that keep the menu valid:
///  * a selected item that needs a section the draft does not have brings that
///    section back with it (reported in [SelectiveResult.alsoBrought]);
///  * a selected section removal is skipped while the section still holds items;
///  * `price` and `edit` of one item are independent: "edit" copies everything
///    except price and sold-out; "price" copies only the price.
SelectiveResult applySelectedChanges(
  DraftData current,
  RecoveryPoint point,
  Set<String> keys, {
  required DateTime now,
  required String adminUid,
}) {
  final full = restoreDraftFrom(current, point, now: now, adminUid: adminUid);
  final pointSec = {for (final s in full.sections) s.id: s};
  final pointItem = {for (final i in full.items) i.id: i};

  final sections = <String, DraftSectionModel>{for (final s in current.sections) s.id: s};
  final items = <String, DraftItemModel>{for (final i in current.items) i.id: i};
  final alsoBrought = <String>[];
  final skipped = <String>[];

  void ensureSection(String id) {
    if (id == chefOnlySectionId || sections.containsKey(id)) return;
    final s = pointSec[id];
    if (s == null) return;
    sections[id] = s;
    if (!keys.contains('sec:$id:add')) alsoBrought.add(s.name);
  }

  bool has(String k) => keys.contains(k);

  // sections: add, edit
  for (final s in full.sections) {
    if (has('sec:${s.id}:add') && !sections.containsKey(s.id)) sections[s.id] = s;
    if (has('sec:${s.id}:edit') && sections.containsKey(s.id)) {
      sections[s.id] = sections[s.id]!.copyWith(name: s.name, active: s.active, updatedAt: now);
    }
  }

  // items
  for (final id in {...pointItem.keys, ...items.keys}) {
    final p = pointItem[id];
    if (has('item:$id:remove')) {
      items.remove(id);
      continue;
    }
    if (p != null && !items.containsKey(id) && has('item:$id:add')) {
      items[id] = p;
      ensureSection(p.sectionId);
      continue;
    }
    final cur = items[id];
    if (cur == null || p == null) continue;
    var next = cur;
    if (has('item:$id:edit')) {
      next = p.copyWith(price: cur.price, available: cur.available);
      ensureSection(next.sectionId);
    }
    if (has('item:$id:price')) next = next.copyWith(price: p.price);
    if (!identical(next, cur)) items[id] = next;
  }

  // section removals last: only when nothing in the result still lives there
  for (final s in current.sections) {
    if (!has('sec:${s.id}:remove')) continue;
    if (items.values.any((i) => i.sectionId == s.id)) {
      skipped.add(s.name);
    } else {
      sections.remove(s.id);
    }
  }

  // keep the current order; newly added sections go after, in the point's order
  final order = <DraftSectionModel>[
    for (final s in current.sections)
      if (sections.containsKey(s.id)) sections[s.id]!,
    for (final s in full.sections)
      if (sections.containsKey(s.id) && !current.sections.any((c) => c.id == s.id)) sections[s.id]!,
  ];
  final itemOrder = <DraftItemModel>[
    for (final i in current.items)
      if (items.containsKey(i.id)) items[i.id]!,
    for (final i in full.items)
      if (items.containsKey(i.id) && !current.items.any((c) => c.id == i.id)) items[i.id]!,
  ];
  return SelectiveResult(
    current.copyWith(sections: order, items: itemOrder, draftUpdatedAt: now, updatedBy: adminUid),
    alsoBrought,
    skipped,
  );
}
