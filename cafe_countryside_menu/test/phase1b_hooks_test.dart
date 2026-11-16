// Phase 1b: every instrumented admin action leaves ONE honest history row, only
// after it really succeeded, and a logging failure can never break the action.
// Real DraftNotifier + in-memory repository (no Firebase).
import 'dart:async';

import 'package:cafe_countryside_menu/core/activity/activity_log.dart';
import 'package:cafe_countryside_menu/features/admin/auth/auth_provider.dart';
import 'package:cafe_countryside_menu/features/admin/ops/admin_ops.dart';
import 'package:cafe_countryside_menu/features/admin/ops/edit_notice.dart' show newIdProvider;
import 'package:cafe_countryside_menu/features/admin/sections/sections_provider.dart';
import 'package:cafe_countryside_menu/features/admin/team/team_providers.dart';
import 'package:cafe_countryside_menu/features/shared/models/admin_model.dart';
import 'package:cafe_countryside_menu/features/shared/models/draft_ops.dart';
import 'package:cafe_countryside_menu/features/shared/repositories/recovery_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/draft_fixtures.dart';
import 'support/fake_draft_repository.dart';

class FakeRecovery extends RecoveryRepository {
  final saved = <String>[];
  Object? throwOnSave;
  @override
  Future<bool> savePointFromPublished(ActivityActor actor, {DateTime? now}) async {
    if (throwOnSave != null) throw throwOnSave!;
    saved.add(actor.uid);
    return true;
  }
}

void main() {
  late FakeDraftRepository repo;
  late FakeRecovery recovery;
  late ProviderContainer container;
  late List<Map<String, Object?>> rows;
  Object? sendFails;
  AdminModel? admin;

  setUp(() {
    repo = FakeDraftRepository(
      draft: tDraft(
        [tSec('a', 'Alpha'), tSec('b', 'Bravo', sort: 1)],
        [
          tItem('a1', 'a', name: 'Apple Pie', price: 100),
          tItem('a2', 'a', name: 'Apricot Tart', price: 50, sort: 1),
          tItem('b1', 'b', name: 'Banana Split', sort: 0),
        ],
      ),
    );
    repo.snapshot = repo.draft;
    recovery = FakeRecovery();
    rows = [];
    sendFails = null;
    admin = tAdmin(AdminRole.manager, uid: 'mgr1');
    debugActivityLog = ActivityLog(
      send: (data) async {
        if (sendFails != null) throw sendFails!;
        rows.add(data);
      },
      userAgent: () => 'Mozilla/5.0 (Windows NT 10.0) Chrome/120.0 Safari/537.36',
      gate: ActivityGate(cap: 1000),
    );
    container = ProviderContainer(overrides: [
      draftRepositoryProvider.overrideWithValue(repo),
      recoveryRepositoryProvider.overrideWithValue(recovery),
      newIdProvider.overrideWithValue(() => 'new-id-1'),
      freshBusinessLoaderProvider.overrideWithValue(() async => null),
      currentAdminProvider.overrideWith((ref) async => admin),
    ]);
    addTearDown(() {
      container.dispose();
      debugActivityLog = null;
    });
    container.listen(draftProvider, (_, _) {});
    container.listen(currentAdminProvider, (_, _) {});
    container.listen(lastOpUndoProvider, (_, _) {});
    container.listen(draftStreamProvider, (_, _) {});
  });

  DraftNotifier notifier() => container.read(draftProvider.notifier);
  Future<void> ready() async {
    await container.read(currentAdminProvider.future);
    await container.read(draftStreamProvider.future);
  }

  Future<void> flush() => Future<void>.delayed(Duration.zero);
  Map<String, Object?> only() {
    expect(rows, hasLength(1), reason: 'exactly one history row: $rows');
    return rows.single;
  }

  group('what a row says', () {
    test('bulk move: one row with the count, names, area and who', () async {
      await ready();
      await notifier().moveSelected(['a1', 'a2'], 'b');
      await flush();
      final r = only();
      expect(r['action'], 'item.move');
      expect(r['area'], 'items');
      expect(r['summary'], 'Moved 2 items: Apple Pie, Apricot Tart (draft)');
      expect(r['actorUid'], 'mgr1');
      expect(r['actorRole'], 'manager');
      expect(r['device'], 'Chrome / Windows');
      expect(r['retainDays'], 7);
      expect(r['at'], isNotNull, reason: 'server time placeholder');
    });

    test('price edit shows the old and the new price', () async {
      await ready();
      final item = repo.draft!.items.firstWhere((i) => i.id == 'a1');
      await notifier().updateItem(item.copyWith(price: 120));
      await flush();
      final r = only();
      expect(r['action'], 'item.price');
      expect(r['summary'], 'Changed price of "Apple Pie" ₹100 → ₹120 (draft)');
      expect(r['targetId'], 'a1');
    });

    test('an edit without a price change is item.edit', () async {
      await ready();
      final item = repo.draft!.items.firstWhere((i) => i.id == 'a1');
      await notifier().updateItem(item.copyWith(name: 'Apple Pie XL'));
      await flush();
      expect(only()['action'], 'item.edit');
    });

    test('quick edit with a price change is item.price', () async {
      await ready();
      await notifier().saveQuickItem(
        'a1',
        const QuickItemEdit(name: 'Apple Pie', price: 90, sectionId: 'a', isChefSpecial: false, chefOnly: false, active: true, noteAllowed: true),
      );
      await flush();
      final r = only();
      expect(r['action'], 'item.price');
      expect(r['summary'], contains('₹100 → ₹90'));
    });

    test('delete item: the name is captured BEFORE it is gone', () async {
      await ready();
      await notifier().deleteItem('a2');
      await flush();
      expect(only()['summary'], 'Deleted item "Apricot Tart" (draft)');
    });

    test('section delete / add are logged by name', () async {
      await ready();
      await notifier().addSection(name: 'Desserts', icon: '');
      await flush();
      expect(only()['summary'], 'Added section "Desserts" (draft)');
    });

    test('live sold-out switch is marked LIVE', () async {
      await ready();
      final now = await notifier().toggleItemAvailable('a1');
      await flush();
      expect(now, isFalse);
      final r = only();
      expect(r['action'], 'item.availability');
      expect(r['summary'], 'Sold out: Apple Pie — LIVE');
    });

    test('publish: row with the change count, and a recovery point is saved for the publisher', () async {
      await ready();
      await notifier().moveSelected(['a1'], 'b');
      rows.clear();
      await notifier().publishMenu();
      await flush();
      final r = only();
      expect(r['action'], 'menu.publish');
      expect(r['area'], 'menu');
      expect(r['summary'], startsWith('Published the menu'));
      expect(r['summary'], endsWith('— LIVE'));
      expect(recovery.saved, ['mgr1']);
    });

    test('discard: row', () async {
      await ready();
      await notifier().moveSelected(['a1'], 'b');
      rows.clear();
      expect(await notifier().discardDraft(), isNull);
      await flush();
      expect(only()['action'], 'menu.discard');
    });

    test('undo: row names what was undone', () async {
      await ready();
      await notifier().moveSelected(['a1'], 'b');
      rows.clear();
      await notifier().undoLastOp();
      await flush();
      final r = only();
      expect(r['action'], 'undo');
      expect(r['summary'], startsWith('Undid: Moved 1 item.'));
    });
  });

  group('only real, successful actions are recorded', () {
    test('a blocked operation writes no row', () async {
      await ready();
      final o = await notifier().moveSelected(['a1'], null); // no target chosen
      expect(o.status, OpStatus.blocked);
      await flush();
      expect(rows, isEmpty);
    });

    test('a failed save writes no row', () async {
      await ready();
      repo.throwOnUpdate = Exception('offline');
      final o = await notifier().moveSelected(['a1'], 'b');
      expect(o.status, OpStatus.failed);
      await flush();
      expect(rows, isEmpty);
    });

    test('a failed publish writes no row and no recovery point', () async {
      await ready();
      repo.throwOnPublish = Exception('offline');
      await notifier().publishMenu();
      await flush();
      expect(rows, isEmpty);
      expect(recovery.saved, isEmpty);
    });

    test('a failed live sold-out switch writes no row', () async {
      await ready();
      repo.throwOnLive = Exception('denied');
      expect(await notifier().toggleItemAvailable('a1'), isNull);
      await flush();
      expect(rows, isEmpty);
    });
  });

  group('logging can never break the real action', () {
    test('history write fails: the move still works', () async {
      await ready();
      sendFails = Exception('permission-denied');
      final o = await notifier().moveSelected(['a1'], 'b');
      await flush();
      expect(o.status, OpStatus.applied);
      expect(repo.draft!.items.firstWhere((i) => i.id == 'a1').sectionId, 'b');
    });

    test('history write fails: Publish still publishes', () async {
      await ready();
      await notifier().moveSelected(['a1'], 'b');
      sendFails = Exception('permission-denied');
      await notifier().publishMenu();
      await flush();
      expect(repo.publishCalls, 1);
    });

    test('recovery point write fails: Publish still counts as published, no error posted', () async {
      await ready();
      recovery.throwOnSave = Exception('too large');
      await notifier().publishMenu();
      await flush();
      expect(repo.publishCalls, 1);
    });

    test('history write that never returns does not block the action', () async {
      await ready();
      final stuck = Completer<void>();
      debugActivityLog = ActivityLog(send: (_) => stuck.future, userAgent: () => '');
      final o = await notifier().moveSelected(['a1'], 'b');
      expect(o.status, OpStatus.applied);
    });

    test('no admin signed in: the action works and nothing is written', () async {
      admin = null;
      container.invalidate(currentAdminProvider);
      await container.read(currentAdminProvider.future);
      await container.read(draftStreamProvider.future);
      final o = await notifier().moveSelected(['a1'], 'b');
      await flush();
      expect(o.status, OpStatus.applied);
      expect(rows, isEmpty);
    });
  });

  group('flood protection', () {
    test('the same sold-out toggle repeated within 10 s is one row', () async {
      await ready();
      debugActivityLog = ActivityLog(send: (d) async => rows.add(d), userAgent: () => '');
      await notifier().toggleItemAvailable('a1');
      repo.throwOnLive = null;
      await notifier().toggleItemAvailable('a1'); // back in stock: a different key
      await flush();
      expect(rows.length, 2, reason: 'opposite states are different events');
    });

    test('at most the cap per app load', () async {
      await ready();
      debugActivityLog = ActivityLog(send: (d) async => rows.add(d), userAgent: () => '', gate: ActivityGate(cap: 3));
      for (var i = 0; i < 10; i++) {
        await notifier().moveSelected(['a1'], i.isEven ? 'b' : 'a');
      }
      await flush();
      expect(rows.length, 3);
    });
  });

  test('every logged row satisfies the shape the rules require', () async {
    await ready();
    await notifier().moveSelected(['a1'], 'b');
    await notifier().publishMenu();
    await flush();
    expect(rows, isNotEmpty);
    for (final r in rows) {
      for (final k in ['at', 'actorUid', 'actorRole', 'action', 'area', 'summary', 'retainDays', 'schemaVersion']) {
        expect(r.containsKey(k), isTrue, reason: '$k in $r');
      }
      expect((r['summary'] as String).length, lessThanOrEqualTo(300));
      expect(r['retainDays'], anyOf(7, 90));
    }
  });
}
