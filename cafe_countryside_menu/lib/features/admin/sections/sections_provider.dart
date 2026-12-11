import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider, StreamProvider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../shared/models/admin_copy.dart';
import '../../shared/models/draft_data.dart';
import '../../shared/models/draft_diff.dart';
import '../../shared/models/draft_item_model.dart';
import '../../shared/models/draft_ops.dart';
import '../../shared/models/draft_section_model.dart';
import '../../shared/repositories/draft_repository.dart';
import '../../shared/repositories/recovery_repository.dart';
import '../auth/auth_provider.dart';
import '../ops/admin_ops.dart';
import '../ops/edit_notice.dart';
import '../../shared/models/draft_edits.dart';
import '../../menu/presentation/popup_logic.dart' show chefSectionVisible;
import '../../shared/models/business_model.dart';
import '../../menu/presentation/menu_provider.dart';
import '../../../core/activity/activity_log.dart';
import '../../../core/logging/client_log.dart';
import '../team/team_providers.dart' show actorFromAdmin, recoveryRepositoryProvider;

part 'sections_provider.g.dart';

@riverpod
DraftRepository draftRepository(Ref ref) =>
    DraftRepository(FirebaseFirestore.instance);

@riverpod
Stream<DraftData?> draftStream(Ref ref) =>
    ref.watch(draftRepositoryProvider).watchDraft();

/// What was last published (the draft exactly as published), or null before
/// the first Publish since the snapshot existed.
final publishedSnapshotProvider = StreamProvider.autoDispose<DraftData?>(
  (ref) => ref.watch(draftRepositoryProvider).watchPublishedSnapshot(),
);

/// Fix plan step 12: the live sold-out list (`menu/availability`).
final soldOutIdsProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(draftRepositoryProvider).watchSoldOut(),
);

/// Fix plan step 12: what the live switch needs, read from ref before any await.
typedef _LiveCtx = ({
  DraftRepository repo,
  EditNoticeNotifier notice,
  ActivityActor? actor,
  String adminUid,
  bool canManage,
});

/// What customers see for [item] right now: on in the menu and not in the live sold-out list.
bool liveAvailable(DraftItemModel item, Set<String> soldOut) => item.available && !soldOut.contains(item.id);

/// Phase 1 (L4): unpublished-change status for the Publish banner.
class PendingChanges {
  final bool any;

  /// Exact count, or null when it cannot be computed (no snapshot yet).
  final int? count;

  /// Discard needs the snapshot.
  final bool canDiscard;
  const PendingChanges({required this.any, this.count, required this.canDiscard});
}

final pendingChangesProvider = Provider.autoDispose<PendingChanges>((ref) {
  final draft = ref.watch(draftStreamProvider).asData?.value;
  if (draft == null) return const PendingChanges(any: false, canDiscard: false);
  final snap = ref.watch(publishedSnapshotProvider).asData?.value;
  if (snap == null) {
    // Never published since the snapshot was introduced: fall back to the
    // old timestamp rule, no count, Discard unavailable.
    return PendingChanges(any: draft.hasUnpublishedChanges, canDiscard: false);
  }
  final n = countDraftChanges(draft, snap);
  return PendingChanges(any: n > 0, count: n, canDiscard: true);
});

@riverpod
bool hasUnpublishedChanges(Ref ref) => ref.watch(pendingChangesProvider).any;

@riverpod
class DraftNotifier extends _$DraftNotifier {
  DraftRepository get _repo => ref.read(draftRepositoryProvider);

  String get _adminUid =>
      ref.read(currentAdminProvider).asData?.value?.uid ?? '';

  /// Who is acting, as plain values (see ActivityActor): read BEFORE any await.
  ActivityActor? get _actor => actorFromAdmin(ref.read(currentAdminProvider).asData?.value);

  DraftItemModel? _itemById(String id) => _draft()?.items.where((i) => i.id == id).firstOrNull;
  String _itemName(String id) => _itemById(id)?.name ?? 'an item';
  List<String> _itemNames(List<String> ids) => [for (final id in ids) _itemName(id)];
  String _sectionName(String id) => _draft()?.sections.where((s) => s.id == id).firstOrNull?.name ?? 'a section';

  @override
  Future<void> build() async {}

  Future<void> initializeDraftIfNeeded() async {
    final exists = await _repo.draftExists();
    if (exists) return;
    final menu = await ref.read(menuControllerProvider.future);
    if (menu != null) await _repo.initFromMenu(menu, _adminUid);
  }

  DraftData? _draft() => ref.read(draftStreamProvider).asData?.value;

  /// Runs ONE classic edit on the FRESHEST draft inside a transaction (plan
  /// 1a-7). There is no other way to write the draft from here: a stale
  /// in-memory copy can never overwrite what someone else did meanwhile (a live
  /// sold-out toggle, a section another admin added). A failure or timeout is
  /// logged and shown to the admin through [editNoticeProvider]; it never hangs
  /// silently and never throws into the page.
  ///
  /// R3: auto-disposed notifier, so everything needed is captured BEFORE the
  /// first await and `state` / `ref` are not touched after it.
  Future<void> _edit(
    DraftData? Function(DraftData fresh) change, {
    String source = 'Draft.edit',
    ActivityEvent? event,
    String? logKey,
    Duration logWindow = const Duration(seconds: 10),
  }) async {
    final repo = _repo;
    final adminUid = _adminUid;
    final actor = _actor; // Activity history (plan 1b): plain value, read before the await
    final notice = ref.read(editNoticeProvider.notifier);
    try {
      final status = await repo.updateDraft(change, adminUid: adminUid);
      switch (status) {
        case DraftUpdateStatus.timedOut:
          logClientWarn(source, 'timed out; outcome unknown');
          notice.post(AdminCopy.savingTimedOut);
        case DraftUpdateStatus.noDraft:
          notice.post(AdminCopy.draftNotReady);
        case DraftUpdateStatus.written:
          if (event != null) activityLog.record(actor, event, key: logKey, window: logWindow);
        case DraftUpdateStatus.noWrite:
          break;
      }
    } catch (e, st) {
      logClientError(source, e, stackTrace: st);
      notice.post(AdminCopy.couldNotSave);
    }
  }

  // ── Sections ──────────────────────────────────────────────────────────────

  Future<void> addSection({required String name, required String icon}) async {
    final id = ref.read(newIdProvider)();
    final now = DateTime.now();
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _edit((d) => addSectionTo(d, id: id, name: name, icon: icon, now: now), source: 'Draft.addSection',
        event: ActivityEvent(action: 'section.add', area: 'sections', summary: 'Added section "$name" (draft)', targetName: name)));
  }

  Future<void> updateSection(DraftSectionModel section) async {
    final now = DateTime.now();
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _edit((d) => updateSectionIn(d, section, now), source: 'Draft.updateSection',
        event: ActivityEvent(action: 'section.edit', area: 'sections', summary: 'Edited section "${section.name}" (draft)', targetId: section.id, targetName: section.name)));
  }

  /// Returns a message when the section still has items (checked on the fresh
  /// draft, inside the transaction), else null.
  Future<String?> deleteSection(String sectionId) async {
    String? blocked;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _edit((d) {
          blocked = deleteSectionBlockedReason(d, sectionId); // reset on every run
          return blocked != null ? null : deleteSectionFrom(d, sectionId);
        }, source: 'Draft.deleteSection',
        event: ActivityEvent(action: 'section.delete', area: 'sections', summary: 'Deleted section "${_sectionName(sectionId)}" (draft)', targetId: sectionId, targetName: _sectionName(sectionId))));
    return blocked;
  }

  /// The admin's new ORDER (ids) is applied to the CURRENT sections.
  Future<void> reorderSections(List<DraftSectionModel> reordered) {
    final ids = [for (final s in reordered) s.id];
    final now = DateTime.now();
    return _edit((d) => reorderSectionsIn(d, ids, now),
        source: 'Draft.reorderSections',
        event: const ActivityEvent(action: 'section.reorder', area: 'sections', summary: 'Reordered the sections (draft)'),
        logKey: 'section.reorder',
        logWindow: const Duration(seconds: 30));
  }

  Future<void> toggleSectionActive(String sectionId) {
    final now = DateTime.now();
    return _edit((d) => toggleSectionActiveIn(d, sectionId, now),
        source: 'Draft.toggleSectionActive',
        event: ActivityEvent(action: 'section.toggle', area: 'sections', summary: 'Showed or hid section "${_sectionName(sectionId)}" (draft)', targetId: sectionId, targetName: _sectionName(sectionId)));
  }

  // ── Items ─────────────────────────────────────────────────────────────────

  Future<void> addItem(DraftItemModel item) async {
    final id = ref.read(newIdProvider)();
    final now = DateTime.now();
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _edit((d) => addItemTo(d, item, id: id, now: now), source: 'Draft.addItem',
        event: ActivityEvent(action: 'item.add', area: 'items', summary: 'Added item "${item.name}" at ${rupeesText(item.price)} (draft)', targetId: id, targetName: item.name)));
  }

  /// The full Edit form. `available` is the LIVE sold-out switch, so the
  /// draft's current value always wins over the form's copy.
  Future<void> updateItem(DraftItemModel item) async {
    final now = DateTime.now();
    final old = _itemById(item.id);
    final priceMoved = old != null && old.price != item.price;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _edit((d) => updateItemIn(d, item, now), source: 'Draft.updateItem',
        event: ActivityEvent(
          action: priceMoved ? 'item.price' : 'item.edit',
          area: 'items',
          summary: priceMoved
              ? 'Changed price of "${item.name}" ${priceChangeText(old.price, item.price)} (draft)'
              : 'Edited item "${item.name}" (draft)',
          targetId: item.id,
          targetName: item.name,
        )));
  }

  Future<void> deleteItem(String itemId) async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() => _edit((d) => deleteItemFrom(d, itemId), source: 'Draft.deleteItem',
        event: ActivityEvent(action: 'item.delete', area: 'items', summary: 'Deleted item "${_itemName(itemId)}" (draft)', targetId: itemId, targetName: _itemName(itemId))));
  }

  /// L2b: the sold-out switch is LIVE for every role and is not an unpublished change. Fix plan step 12: it
  /// writes only the live sold-out list `menu/availability` (staff may not write the menu or the draft).
  /// Returns the new value (null if item unknown or nothing changed).
  Future<bool?> toggleItemAvailable(String itemId) async {
    final draft = _draft();
    if (draft == null) return null;
    final item = draft.items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return null;
    // R3: everything read from ref BEFORE the first await (this notifier is auto-disposed).
    final live = _liveCtx();
    var soldOut = ref.read(soldOutIdsProvider).asData?.value;
    if (soldOut == null) {
      try {
        soldOut = await live.repo.watchSoldOut().first.timeout(const Duration(seconds: 5));
      } catch (_) {
        soldOut = const <String>{};
      }
    }
    final next = !liveAvailable(item, soldOut);
    final ok = await _setLive(live, itemId, next,
        source: 'Draft.toggleAvailable', name: item.name, offInMenu: !item.available);
    return ok ? next : null;
  }

  /// Sets availability live (used by the item form's "Available now" switch).
  Future<void> setItemAvailableLive(String itemId, bool available) => _setLive(_liveCtx(), itemId, available,
      source: 'Draft.setAvailableLive', name: _itemName(itemId), offInMenu: !(_itemById(itemId)?.available ?? true));

  _LiveCtx _liveCtx() => (
        repo: _repo,
        notice: ref.read(editNoticeProvider.notifier),
        actor: _actor,
        adminUid: _adminUid,
        canManage: ref.read(permissionServiceProvider)?.canManageItems ?? false,
      );

  /// Never throws: a failure is logged and shown as a notice (nothing changed).
  /// [offInMenu]: the menu itself has the item off (`available: false`, as the switch wrote it before step 12).
  /// Turning such an item on also writes the menu, so only owner and manager may.
  Future<bool> _setLive(_LiveCtx c, String itemId, bool available,
      {required String source, String? name, bool offInMenu = false}) async {
    final notice = c.notice;
    final actor = c.actor;
    if (available && offInMenu && !c.canManage) {
      notice.post(AdminCopy.offInMenuItself);
      return false;
    }
    try {
      await c.repo.setSoldOut(itemId, soldOut: !available, adminUid: c.adminUid);
      if (available && offInMenu) await c.repo.setAvailabilityLive(itemId, true);
      activityLog.record(
        actor,
        ActivityEvent(
          action: 'item.availability',
          area: 'items',
          summary: soldOutSummary(name ?? 'an item', available),
          targetId: itemId,
          targetName: name,
        ),
        key: 'item.availability|$itemId|$available',
      );
      return true;
    } catch (e, st) {
      logClientError(source, e, stackTrace: st);
      notice.post(AdminCopy.couldNotSave);
      return false;
    }
  }

  /// L4: draft := what customers see now (from the publish-time snapshot).
  Future<String?> discardDraft() async {
    final undo = ref.read(lastOpUndoProvider.notifier);
    final actor = _actor;
    final n = ref.read(pendingChangesProvider).count;
    try {
      await _repo.discardDraft(_adminUid);
      undo.clear();
      activityLog.record(
        actor,
        ActivityEvent(
          action: 'menu.discard',
          area: 'menu',
          summary: n == null ? 'Discarded the unpublished changes' : 'Discarded $n unpublished change${n == 1 ? '' : 's'}',
        ),
        window: Duration.zero,
      );
      return null;
    } catch (e, st) {
      logClientError('Sections.discardDraft', e, stackTrace: st);
      return e.toString().replaceFirst('Bad state: ', '');
    }
  }

  /// Phase 1 (Part E): turn notes on/off for every item of one section at once.
  /// Draft only: needs Publish like any other item edit.
  Future<void> setNotesAllowedForSection(String sectionId, bool allowed) {
    final now = DateTime.now();
    return _edit((d) => setNotesAllowedForSectionIn(d, sectionId, allowed, now),
        source: 'Draft.setNotesAllowedForSection',
        event: ActivityEvent(action: 'section.notes', area: 'sections', summary: 'Turned notes ${allowed ? 'on' : 'off'} for all items in "${_sectionName(sectionId)}" (draft)', targetId: sectionId, targetName: _sectionName(sectionId)));
  }

  /// L8: reorder inside a section (draft: needs Publish like any item edit).
  Future<void> moveItem(String itemId, int delta) =>
      _edit((d) => moveItemIn(d, itemId, delta),
          source: 'Draft.moveItem',
          event: ActivityEvent(action: 'item.move', area: 'items', summary: 'Moved "${_itemName(itemId)}" ${delta < 0 ? 'up' : 'down'} (draft)', targetId: itemId, targetName: _itemName(itemId)),
          logWindow: const Duration(seconds: 30));

  Future<void> toggleItemActive(String itemId) {
    final now = DateTime.now();
    return _edit((d) => toggleItemActiveIn(d, itemId, now),
        source: 'Draft.toggleItemActive',
        event: ActivityEvent(action: 'item.visibility', area: 'items', summary: 'Showed or hid "${_itemName(itemId)}" (draft)', targetId: itemId, targetName: _itemName(itemId)));
  }

  // ── Bulk Import ───────────────────────────────────────────────────────────

  /// Appends to the CURRENT lists inside a transaction. Unlike the other edits
  /// this THROWS on failure: BulkImportPage catches it, logs it and tells the
  /// admin the import did not happen.
  Future<void> appendBulkImport({
    required List<DraftSectionModel> newSections,
    required List<DraftItemModel> newItems,
  }) async {
    // Don't touch `state` here: BulkImportPage never ref.watches draftProvider,
    // so the notifier may be auto-disposed by the time the write returns.
    final actor = _actor;
    final status = await _repo.updateDraft(
      (d) => appendImportTo(d, newSections: newSections, newItems: newItems),
      adminUid: _adminUid,
    );
    if (status == DraftUpdateStatus.timedOut) throw StateError(AdminCopy.savingTimedOut);
    if (status == DraftUpdateStatus.noDraft) throw StateError(AdminCopy.draftNotReady);
    activityLog.record(
      actor,
      ActivityEvent(
        action: 'item.import',
        area: 'items',
        summary: 'Imported ${newItems.length} item${newItems.length == 1 ? '' : 's'} and ${newSections.length} section${newSections.length == 1 ? '' : 's'} (draft)',
      ),
      window: Duration.zero,
    );
  }

  // ── Phase 1a admin tools: transactional operations + Undo ─────────────────

  /// Runs a pure operation (see draft_ops.dart) on the FRESHEST draft inside a
  /// transaction. Never throws; the result says what happened.
  ///
  /// R3: this notifier is auto-disposed, so everything needed is captured
  /// BEFORE the first await and `state` / `ref` are never touched afterwards.
  /// The keep-alive undo notifier is captured up front for the same reason.
  Future<OpOutcome> applyOp(
    OpResult Function(DraftData fresh, OpContext ctx) op, {
    required String Function(OpResult r) doneText,
    bool needsBusiness = true,
    String action = 'item.bulk',
    String area = 'items',
    String detail = '',
  }) async {
    final repo = _repo;
    final adminUid = _adminUid;
    final actor = _actor;
    final undo = ref.read(lastOpUndoProvider.notifier);
    final loadBusiness = ref.read(freshBusinessLoaderProvider);
    final clock = ref.read(adminClockProvider);

    BusinessModel? biz;
    var readable = !needsBusiness;
    if (needsBusiness) {
      try {
        biz = await loadBusiness();
        readable = true;
      } catch (e, st) {
        logClientWarn('Draft.businessRead', e, stackTrace: st);
      }
    }
    final ctx = OpContext(
      now: DateTime.now(),
      chefSectionVisible: chefSectionVisible(biz),
      firstLoadChoice: readable ? (biz?.firstLoadPopup.choice ?? 'none') : null,
    );

    OpResult? last;
    final DraftUpdateStatus status;
    try {
      status = await repo.updateDraft((fresh) {
        last = op(fresh, ctx); // runs again on a contention retry: keep it pure
        return last!.draftToWrite;
      }, adminUid: adminUid);
    } catch (e, st) {
      logClientError('Draft.update', e, stackTrace: st);
      return const OpOutcome(OpStatus.failed, AdminCopy.couldNotSave);
    }

    OpOutcome applied(OpResult r) {
      final text = doneText(r);
      undo.set(LastOp(label: text, patch: r.inverse, until: clock().add(undoWindow)));
      activityLog.record(
        actor,
        ActivityEvent(action: action, area: area, summary: '${text.endsWith('.') ? text.substring(0, text.length - 1) : text}${detail.isEmpty ? '' : ': $detail'} (draft)'),
        window: Duration.zero,
      );
      return OpOutcome(OpStatus.applied, text, r);
    }

    switch (status) {
      case DraftUpdateStatus.written:
        return applied(last!);
      case DraftUpdateStatus.noWrite:
        final r = last;
        if (r == null) return const OpOutcome(OpStatus.nothing, '');
        if (r.isBlocked) return OpOutcome(OpStatus.blocked, r.blocked!, r);
        return OpOutcome(OpStatus.nothing, '', r);
      case DraftUpdateStatus.noDraft:
        return const OpOutcome(OpStatus.failed, AdminCopy.draftNotReady);
      case DraftUpdateStatus.timedOut:
        // A Dart timeout cannot cancel the transaction: look at the draft.
        final r = last;
        try {
          final now = await repo.fetchDraft();
          if (now != null && r != null) {
            switch (patchState(now, r.inverse)) {
              case PatchState.applied:
                return applied(r);
              case PatchState.notApplied:
                logClientWarn('Draft.update', 'timed out; verified not saved');
                return const OpOutcome(OpStatus.failed, AdminCopy.notSaved, null, true);
              case PatchState.mixed:
                break;
            }
          }
        } catch (e, st) {
          logClientWarn('Draft.verify', e, stackTrace: st);
        }
        logClientWarn('Draft.update', 'timed out; outcome unknown');
        return const OpOutcome(OpStatus.timedOut, AdminCopy.savingTimedOut, null, true);
    }
  }

  /// Undo the last operation (inverse patch, field level) inside a transaction.
  Future<OpOutcome> undoLastOp() async {
    final op = ref.read(lastOpUndoProvider);
    if (op == null) return const OpOutcome(OpStatus.nothing, '');
    final repo = _repo;
    final adminUid = _adminUid;
    final actor = _actor;
    final undo = ref.read(lastOpUndoProvider.notifier);

    UndoResult? res;
    final DraftUpdateStatus status;
    try {
      status = await repo.updateDraft((fresh) {
        res = applyUndo(fresh, op.patch);
        return res!.changed ? res!.newDraft : null;
      }, adminUid: adminUid);
    } catch (e, st) {
      logClientError('Draft.undo', e, stackTrace: st);
      return const OpOutcome(OpStatus.failed, AdminCopy.couldNotSave);
    }
    // Keep the Undo bar when nothing happened for sure, so it can be retried.
    if (status == DraftUpdateStatus.timedOut) {
      return const OpOutcome(OpStatus.timedOut, AdminCopy.savingTimedOut);
    }
    if (status == DraftUpdateStatus.noDraft) {
      return const OpOutcome(OpStatus.failed, AdminCopy.draftNotReady);
    }
    undo.clear();
    final r = res;
    if (r == null) return const OpOutcome(OpStatus.failed, AdminCopy.draftNotReady);
    if (r.changed) {
      activityLog.record(
        actor,
        ActivityEvent(action: 'undo', area: 'items', summary: 'Undid: ${op.label} (draft)'),
        window: Duration.zero,
      );
    }
    return OpOutcome(
      r.changed ? OpStatus.applied : OpStatus.nothing,
      AdminCopy.undoOutcome(r.restored, r.skipped),
    );
  }

  // The operations the UI uses ------------------------------------------------

  static String _n(int n) => '$n item${n == 1 ? '' : 's'}';

  Future<OpOutcome> moveSelected(List<String> ids, String? target) => applyOp(
        (d, c) => moveItems(d, ids, target, c),
        doneText: (r) => 'Moved ${_n(r.changed)}.',
        action: 'item.move',
        detail: namesPreview(_itemNames(ids)),
      );

  Future<OpOutcome> mergeSection(String from, String? into, {required bool deleteSource}) => applyOp(
        (d, c) => mergeSections(d, from: from, into: into, deleteSource: deleteSource, c: c),
        doneText: (r) =>
            'Merged. ${_n(r.changed)} moved${r.inverse.removedSections.isNotEmpty ? ', section deleted' : ''}.',
        action: 'section.merge',
        area: 'sections',
        detail: '"${_sectionName(from)}" into ${into == null ? 'Chef Special only' : '"${_sectionName(into)}"'}',
      );

  Future<OpOutcome> bulkActive(List<String> ids, bool active) => applyOp(
        (d, c) => bulkSetActive(d, ids, active, c),
        doneText: (r) => 'Updated ${_n(r.changed)}.',
        needsBusiness: false,
        action: 'item.visibility',
        detail: '${active ? 'shown' : 'hidden'}: ${namesPreview(_itemNames(ids))}',
      );

  Future<OpOutcome> bulkNotes(List<String> ids, bool allowed) => applyOp(
        (d, c) => bulkSetNoteAllowed(d, ids, allowed, c),
        doneText: (r) => 'Updated ${_n(r.changed)}.',
        needsBusiness: false,
        action: 'item.notes',
        detail: 'notes ${allowed ? 'on' : 'off'}: ${namesPreview(_itemNames(ids))}',
      );

  Future<OpOutcome> bulkChef(List<String> ids, bool on) => applyOp(
        (d, c) => bulkSetChefSpecial(d, ids, on, c),
        doneText: (r) => 'Updated ${_n(r.changed)}.',
        needsBusiness: false,
        action: 'item.chef',
        detail: 'Chef Special ${on ? 'on' : 'off'}: ${namesPreview(_itemNames(ids))}',
      );

  Future<OpOutcome> saveQuickItem(String id, QuickItemEdit edit) {
    final old = _itemById(id);
    final priceMoved = old != null && old.price != edit.price;
    return applyOp(
      (d, c) => quickEditItem(d, id, edit, c),
      doneText: (r) => 'Saved “${edit.name.trim()}”.',
      action: priceMoved ? 'item.price' : 'item.edit',
      detail: priceMoved ? 'price ${priceChangeText(old.price, edit.price)}' : '',
    );
  }

  Future<OpOutcome> saveQuickSection(String id, {required String name, required bool active}) => applyOp(
        (d, c) => quickEditSection(d, id, name: name, active: active, c: c),
        doneText: (r) => 'Section saved.',
        needsBusiness: false,
        action: 'section.edit',
        area: 'sections',
        detail: '"${name.trim()}"',
      );

  /// Bulk price. After a timeout that could not be verified the price tool is
  /// locked for [priceLockWindow]: the change may still land, and repeating a
  /// percentage would compound it.
  Future<OpOutcome> bulkPriceSelected(List<String> ids, PriceChange change) async {
    final lock = ref.read(priceLockProvider.notifier);
    final clock = ref.read(adminClockProvider);
    final outcome = await applyOp(
      (d, c) => bulkPrice(d, ids, change, c),
      doneText: (r) => 'Changed ${r.changed} price${r.changed == 1 ? '' : 's'}.',
      needsBusiness: false,
      action: 'item.bulk.price',
      detail: '${change.mode == PriceMode.percent ? '${change.amount}%' : '₹${change.amount}'} on ${namesPreview(_itemNames(ids))}',
    );
    if (outcome.afterTimeout) lock.lockUntil(clock().add(priceLockWindow));
    return outcome;
  }

  Future<OpOutcome> deleteSelected(List<String> ids) => applyOp(
        (d, c) => deleteItems(d, ids, c),
        doneText: (r) => 'Deleted ${_n(r.changed)}.',
        needsBusiness: false,
        action: 'item.delete',
        detail: namesPreview(_itemNames(ids)),
      );

  // ── Publish ───────────────────────────────────────────────────────────────

  /// Static-style helper: takes everything it needs as arguments, so it keeps
  /// working after this auto-disposed notifier is gone.
  static Future<void> _saveRecoveryPoint(RecoveryRepository recovery, ActivityActor actor) async {
    try {
      await recovery.savePointFromPublished(actor);
    } catch (e, st) {
      logClientWarn('Recovery.save', e, stackTrace: st);
    }
  }

  Future<void> publishMenu() async {
    final undo = ref.read(lastOpUndoProvider.notifier);
    final notice = ref.read(editNoticeProvider.notifier);
    final actor = _actor;
    final recovery = ref.read(recoveryRepositoryProvider);
    final changes = ref.read(pendingChangesProvider).count;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final draft = _draft();
      if (draft == null) return;
      try {
        await _repo.publishMenu(draft: draft, publishedBy: _adminUid);
      } catch (e, st) {
        logClientError('Draft.publish', e, stackTrace: st);
        notice.post(AdminCopy.couldNotPublish);
        return; // Undo stays: nothing was published
      }
      undo.clear(); // published: nothing left to undo against
      activityLog.record(
        actor,
        ActivityEvent(
          action: 'menu.publish',
          area: 'menu',
          summary: changes == null ? 'Published the menu — LIVE' : 'Published the menu ($changes change${changes == 1 ? '' : 's'}) — LIVE',
        ),
        window: Duration.zero,
      );
      // Recovery point (plan 1b part R): best effort, never blocks or fails the Publish.
      if (actor != null) unawaited(_saveRecoveryPoint(recovery, actor));
      ref.invalidate(menuControllerProvider);
    });
  }
}
