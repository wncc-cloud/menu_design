/// Fix plan step 12: the live "sold out" list lives in its own document, `menu/availability`
/// (`{soldOut: [itemId, ...], updatedAt, updatedBy}`), so a staff account can mark an item sold out without
/// being allowed to write the menu (and its prices). Readers (customer menu, order link, checkout check, and
/// the billing counter) merge it into `menu/current`: an item listed there is shown as not available.
/// Publishing a menu does not touch this document, so sold-out states survive a publish.
library;

const String availabilityDocId = 'availability';

/// The rules refuse a longer list (a menu has a few hundred items at most).
const int kMaxSoldOutIds = 1500;

/// The ids in the document, ignoring anything that is not a string. A missing document means none.
Set<String> soldOutIdsFrom(Map<String, dynamic>? data) {
  final raw = data?['soldOut'];
  if (raw is! List) return const {};
  return {for (final v in raw) if (v is String && v.isNotEmpty) v};
}

/// [menuJson] (the raw `menu/current` data) with every listed item set to `available: false`.
/// Returns [menuJson] itself when nothing is listed. Never changes the input.
Map<String, dynamic> withSoldOut(Map<String, dynamic> menuJson, Set<String> soldOut) {
  if (soldOut.isEmpty) return menuJson;
  final items = menuJson['items'];
  if (items is! List) return menuJson;
  return {
    ...menuJson,
    'items': [
      for (final raw in items)
        if (raw is Map && soldOut.contains(raw['id'])) {...raw.cast<String, dynamic>(), 'available': false} else raw,
    ],
  };
}

/// The new list after marking [itemId] sold out (or available again). Sorted, so the same set is always
/// written the same way.
List<String> nextSoldOut(Set<String> current, String itemId, {required bool soldOut}) {
  final next = {...current};
  soldOut ? next.add(itemId) : next.remove(itemId);
  return next.toList()..sort();
}
