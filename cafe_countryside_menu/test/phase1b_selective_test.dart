// Phase 1b part R: restore only SOME of the changes of a recovery point.
import 'package:cafe_countryside_menu/features/admin/recovery/recovery_page.dart';
import 'package:cafe_countryside_menu/features/admin/recovery/recovery_preview_page.dart';
import 'package:cafe_countryside_menu/features/shared/models/draft_data.dart';
import 'package:cafe_countryside_menu/features/shared/models/draft_item_model.dart';
import 'package:cafe_countryside_menu/features/shared/models/recovery_core.dart';
import 'package:cafe_countryside_menu/features/shared/models/team_models.dart' show RecoveryPoint;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'phase1b_preview_test.dart' as base;
import 'support/draft_fixtures.dart';

void main() {
  final now = DateTime(2026, 11, 16, 12);
  SelectiveResult run(Set<String> keys, {DraftData? current, RecoveryPoint? from}) =>
      applySelectedChanges(current ?? base.nowDraft, from ?? base.point, keys, now: now, adminUid: 'owner1');
  DraftItemModel? item(SelectiveResult r, String id) => r.draft.items.where((i) => i.id == id).firstOrNull;

  group('applySelectedChanges: only the ticked changes', () {
    test('ONE price: only that price moves, nothing else in the draft changes', () {
      final r = run({'item:i1:price'});
      expect(item(r, 'i1')!.price, 40);
      expect(item(r, 'i1')!.available, isFalse, reason: 'sold-out untouched');
      expect(item(r, 'i4')!.description, 'new text', reason: 'other edits untouched');
      expect(r.draft.items.map((i) => i.id).toSet(), {'i1', 'i3', 'i4'}, reason: 'nothing added or removed');
      expect(r.draft.sections.map((s) => s.id).toSet(), {'s1', 's3'});
      expect(r.alsoBrought, isEmpty);
      expect(r.draft.updatedBy, 'owner1');
      expect(r.draft.draftUpdatedAt, now);
    });

    test('nothing ticked: the draft content is unchanged', () {
      expect(tShape(run({}).draft), tShape(base.nowDraft));
    });

    test('an unknown key is ignored', () {
      expect(tShape(run({'item:zzz:price', 'nonsense'}).draft), tShape(base.nowDraft));
    });

    test('an item that comes back brings the section it needs (and says so)', () {
      final r = run({'item:i2:add'});
      expect(item(r, 'i2')!.name, 'Samosa');
      expect(r.draft.sections.map((s) => s.id), contains('s2'));
      expect(r.alsoBrought, ['Snacks']);
    });

    test('ticking the section too does not report it as "also"', () {
      final r = run({'item:i2:add', 'sec:s2:add'});
      expect(r.draft.sections.map((s) => s.id), contains('s2'));
      expect(r.alsoBrought, isEmpty);
    });

    test('remove one item', () {
      final r = run({'item:i3:remove'});
      expect(item(r, 'i3'), isNull);
      expect(item(r, 'i1')!.price, 55, reason: 'untouched');
    });

    test('edit copies content but NOT price and NOT sold-out', () {
      final r = run({'item:i4:edit'});
      expect(item(r, 'i4')!.description, '');
      expect(item(r, 'i1')!.price, 55);
      expect(item(r, 'i1')!.available, isFalse);
    });

    test('price and edit of one item are independent', () {
      final both = run({'item:i4:edit', 'item:i1:price'});
      expect(item(both, 'i4')!.description, '');
      expect(item(both, 'i1')!.price, 40);
      final onlyEdit = run({'item:i4:edit'});
      expect(item(onlyEdit, 'i1')!.price, 55);
    });

    test('rename a section only', () {
      final r = run({'sec:s1:edit'});
      expect(r.draft.sections.firstWhere((s) => s.id == 's1').name, 'Tea');
      expect(item(r, 'i1')!.price, 55);
    });

    test('removing a section that still holds items is skipped and reported', () {
      final r = run({'sec:s3:remove'});
      expect(r.draft.sections.map((s) => s.id), contains('s3'));
      expect(r.skipped, ['New Section']);
    });

    test('removing the section together with its items works', () {
      final r = run({'sec:s3:remove', 'item:i3:remove'});
      expect(r.draft.sections.map((s) => s.id), isNot(contains('s3')));
      expect(r.skipped, isEmpty);
    });

    test('section order is kept: current order first, new sections after', () {
      final r = run({'sec:s2:add', 'sec:s9:add'});
      final ids = r.draft.sections.map((s) => s.id).toList();
      expect(ids.sublist(0, 2), ['s1', 's3']);
      expect(ids.toSet(), {'s1', 's3', 's2', 's9'});
    });

    test('ticking EVERYTHING gives the same menu content as a full restore', () {
      final keys = {for (final c in describeRestore(base.nowDraft, base.point)) c.key};
      final partial = run(keys).draft;
      final full = restoreDraftFrom(base.nowDraft, base.point, now: now, adminUid: 'owner1');
      List<T> byId<T>(List<T> l, String Function(T) id) => [...l]..sort((a, b) => id(a).compareTo(id(b)));
      expect(
        tShape(partial.copyWith(sections: byId(partial.sections, (s) => s.id), items: byId(partial.items, (i) => i.id))),
        tShape(full.copyWith(sections: byId(full.sections, (s) => s.id), items: byId(full.items, (i) => i.id))),
      );
    });

    test('every key describeRestore produces is unique', () {
      final keys = describeRestore(base.nowDraft, base.point).map((c) => c.key).toList();
      expect(keys.toSet().length, keys.length);
    });

    test('an item with a chef-only home needs no section', () {
      final d = tDraft([tSec('s1', 'Tea')], [tItem('c1', '__chef_only__', name: 'Biryani', chef: true, only: true)]);
      final p = base.pointFrom('c', d, DateTime.utc(2026, 11, 14));
      final r = applySelectedChanges(tDraft([tSec('s1', 'Tea')], const []), p, {'item:c1:add'}, now: now, adminUid: 'o');
      expect(r.draft.items.single.name, 'Biryani');
      expect(r.alsoBrought, isEmpty);
    });
  });

  group('Preview: tick and untick', () {
    late base.FakeRec rec;
    setUp(() => rec = base.FakeRec()..points = [base.point]);

    testWidgets('everything is ticked at first; the button restores everything', (tester) async {
      await base.pump(tester, RecoveryPreviewPage(point: base.point), base.ov());
      expect(find.text('Restore everything into draft'), findsOneWidget);
    });

    testWidgets('unticking changes the button and restores ONLY the ticked change', (tester) async {
      await base.pump(tester, const RecoveryPage(), base.ov(rec: rec));
      await tester.tap(find.byKey(const Key('preview-p')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preview-none')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('preview-restore'))).onPressed, isNull, reason: 'nothing ticked: nothing to restore');
      await tester.tap(find.byKey(const Key('change-item:i1:price')));
      await tester.pumpAndSettle();
      expect(find.text('Restore 1 selected into draft'), findsOneWidget);
      await tester.tap(find.byKey(const Key('preview-restore')));
      await tester.pumpAndSettle();
      expect(rec.restored, ['p:item:i1:price']);
      expect(find.text('DASHBOARD'), findsOneWidget);
    });

    testWidgets('untick one of many: "Restore N selected", and "Tick all" goes back to "everything"', (tester) async {
      await base.pump(tester, RecoveryPreviewPage(point: base.point), base.ov());
      await tester.tap(find.byKey(const Key('change-item:i3:remove')));
      await tester.pumpAndSettle();
      expect(find.textContaining('selected into draft'), findsOneWidget);
      await tester.tap(find.byKey(const Key('preview-all')));
      await tester.pumpAndSettle();
      expect(find.text('Restore everything into draft'), findsOneWidget);
    });

    testWidgets('a ticked item that needs a missing section says it brings the section', (tester) async {
      await base.pump(tester, RecoveryPreviewPage(point: base.point), base.ov());
      await tester.tap(find.byKey(const Key('preview-none')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('change-item:i2:add')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('preview-note-brought')), findsOneWidget);
    });

    testWidgets('a ticked section removal that still has items warns it will stay', (tester) async {
      await base.pump(tester, RecoveryPreviewPage(point: base.point), base.ov());
      await tester.tap(find.byKey(const Key('preview-none')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('change-sec:s3:remove')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('preview-note-skipped')), findsOneWidget);
    });

    testWidgets('Back with some unticked restores nothing', (tester) async {
      await base.pump(tester, const RecoveryPage(), base.ov(rec: rec));
      await tester.tap(find.byKey(const Key('preview-p')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preview-none')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(rec.restored, isEmpty);
    });
  });
}
