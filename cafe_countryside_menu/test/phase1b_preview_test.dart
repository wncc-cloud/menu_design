// Phase 1b part R: the recovery-point PREVIEW (what is in it, what would change).
import 'package:cafe_countryside_menu/core/activity/activity_core.dart';
import 'package:cafe_countryside_menu/core/logging/client_log.dart' show DeleteResult;
import 'package:cafe_countryside_menu/features/admin/auth/auth_provider.dart';
import 'package:cafe_countryside_menu/features/admin/recovery/recovery_page.dart';
import 'package:cafe_countryside_menu/features/admin/recovery/recovery_preview_page.dart';
import 'package:cafe_countryside_menu/features/admin/sections/sections_provider.dart';
import 'package:cafe_countryside_menu/features/admin/team/team_providers.dart';
import 'package:cafe_countryside_menu/features/shared/models/admin_model.dart';
import 'package:cafe_countryside_menu/features/shared/models/draft_data.dart';
import 'package:cafe_countryside_menu/features/shared/models/recovery_core.dart';
import 'package:cafe_countryside_menu/features/shared/models/team_models.dart';
import 'package:cafe_countryside_menu/features/shared/repositories/recovery_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/draft_fixtures.dart';

RecoveryPoint pointFrom(String id, DraftData d, DateTime at) => RecoveryPoint(
      id: id,
      at: at,
      publishedByName: 'Anita',
      sections: [for (final s in d.sections) s.toJson()],
      items: [for (final i in d.items) i.toJson()],
    );

// The point (an earlier menu) ...
final pointDraft = tDraft(
  [tSec('s1', 'Tea'), tSec('s2', 'Snacks', sort: 1), tSec('s9', 'Old Section', sort: 2)],
  [
    tItem('i1', 's1', name: 'Chai', price: 40),
    tItem('i2', 's2', name: 'Samosa', price: 20),
    tItem('i4', 's1', name: 'Green Tea', price: 50, sort: 1),
    tItem('i5', 's9', name: 'Relic', price: 5),
  ],
);
// ... and the draft now.
final nowDraft = tDraft(
  [tSec('s1', 'Tea & Coffee'), tSec('s3', 'New Section', sort: 2)],
  [
    tItem('i1', 's1', name: 'Chai', price: 55, available: false), // price rose; sold out now
    tItem('i3', 's3', name: 'Brand New', price: 10),
    tItem('i4', 's1', name: 'Green Tea', price: 50, sort: 1).copyWith(description: 'new text'),
  ],
);
final point = pointFrom('p', pointDraft, DateTime.utc(2026, 11, 14, 6, 30));

class FakeRec extends RecoveryRepository {
  final restored = <String>[];
  List<RecoveryPoint> points = [];
  @override
  Future<List<RecoveryPoint>> fetchPoints({int limit = 400}) async => points;
  @override
  Future<RestoreStatus> restoreToDraft(RecoveryPoint p, ActivityActor actor, {DateTime Function()? now, Set<String>? only}) async {
    restored.add(only == null ? p.id : '${p.id}:${(only.toList()..sort()).join(",")}');
    return RestoreStatus.done;
  }

  @override
  Future<DeleteResult> deleteOlder({int keep = 5, ActivityActor? actor}) async => const DeleteResult(0, false);
}

List<Override> ov({int pending = 0, DraftData? draft, FakeRec? rec}) => [
      if (rec != null) recoveryRepositoryProvider.overrideWithValue(rec),
      currentAdminProvider.overrideWith((ref) async => tAdmin(AdminRole.owner)),
      signedInEmailProvider.overrideWithValue('singh.jitendra1620@gmail.com'),
      draftStreamProvider.overrideWith((ref) => Stream.value(draft ?? nowDraft)),
      pendingChangesProvider.overrideWithValue(PendingChanges(any: pending > 0, count: pending, canDiscard: true)),
    ];

Future<void> pump(WidgetTester tester, Widget home, List<Override> overrides) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => home),
    GoRoute(path: '/admin/dashboard', builder: (_, _) => const Scaffold(body: Text('DASHBOARD'))),
  ]);
  await tester.pumpWidget(ProviderScope(overrides: overrides, child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
}

void main() {
  group('describeRestore (item by item)', () {
    final changes = describeRestore(nowDraft, point);
    RestoreChange find(RestoreChangeKind k, String title) => changes.firstWhere((c) => c.kind == k && c.title == title, orElse: () => throw 'no $k $title in ${changes.map((c) => '${c.kind}:${c.title}')}');

    test('price change shows old → new', () {
      expect(find(RestoreChangeKind.priceChanged, 'Chai').detail, '₹55 → ₹40');
    });
    test('an item that is gone comes back, with price and section', () {
      final c = find(RestoreChangeKind.itemAdded, 'Samosa');
      expect(c.detail, contains('₹20'));
      expect(c.detail, contains('Snacks'));
    });
    test('an item added after the point is removed', () {
      expect(find(RestoreChangeKind.itemRemoved, 'Brand New').detail, contains('added after'));
    });
    test('an edited field is named', () {
      expect(find(RestoreChangeKind.itemEdited, 'Green Tea').detail, 'changed: description');
    });
    test('sections: renamed, added back, removed', () {
      expect(find(RestoreChangeKind.sectionEdited, 'Tea').detail, contains('renamed from "Tea & Coffee"'));
      expect(find(RestoreChangeKind.sectionAdded, 'Snacks').detail, contains('comes back'));
      expect(find(RestoreChangeKind.sectionRemoved, 'New Section').detail, contains('removed'));
    });
    test('sold-out is NEVER listed (it keeps its current state)', () {
      expect(changes.any((c) => c.detail.contains('sold') || c.detail.contains('available')), isFalse);
    });
    test('sections come first, items are alphabetical', () {
      final firstItem = changes.indexWhere((c) => c.kind == RestoreChangeKind.itemAdded || c.kind == RestoreChangeKind.priceChanged || c.kind == RestoreChangeKind.itemRemoved || c.kind == RestoreChangeKind.itemEdited);
      expect(changes.take(firstItem).every((c) => c.kind.name.startsWith('section')), isTrue);
      final names = changes.skip(firstItem).map((c) => c.title.toLowerCase()).toList();
      expect([...names]..sort(), names);
    });
    test('identical menus: no changes', () {
      final same = restoreDraftFrom(nowDraft, point, now: DateTime(2026), adminUid: '');
      expect(describeRestore(same, point), isEmpty);
    });
    test('the number of lines matches the summary counts', () {
      final s = summariseRestore(nowDraft, point);
      final n = changes.where((c) => c.kind == RestoreChangeKind.itemAdded).length;
      expect(n, s.itemsAdded);
      expect(changes.where((c) => c.kind == RestoreChangeKind.itemRemoved).length, s.itemsRemoved);
      expect(changes.where((c) => c.kind == RestoreChangeKind.priceChanged).length, s.pricesChanged);
    });
  });

  group('Preview page', () {
    testWidgets('"What changes" lists every difference and a count', (tester) async {
      await pump(tester, RecoveryPreviewPage(point: point), ov());
      expect(find.byKey(const Key('preview-count')), findsOneWidget);
      expect(find.text('₹55 → ₹40'), findsOneWidget);
      expect(find.textContaining('changed: description'), findsOneWidget);
      expect(find.textContaining('added after this point'), findsOneWidget);
      expect(find.textContaining('Sold-out switches keep their current state'), findsOneWidget);
    });

    testWidgets('"Full menu" shows the whole menu as it was, with sections and prices', (tester) async {
      await pump(tester, RecoveryPreviewPage(point: point), ov());
      await tester.tap(find.byKey(const Key('tab-menu')));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 items in 3 sections'), findsNothing, reason: 'counts come from the stored point, which here has none');
      await tester.tap(find.byKey(const Key('menu-section-s1')));
      await tester.pumpAndSettle();
      expect(find.text('Chai'), findsOneWidget);
      expect(find.text('₹40'), findsOneWidget);
      expect(find.text('Green Tea'), findsOneWidget);
      expect(find.text('Tea'), findsOneWidget);
    });

    testWidgets('a draft that already matches says so', (tester) async {
      final same = restoreDraftFrom(nowDraft, point, now: DateTime(2026), adminUid: '');
      await pump(tester, RecoveryPreviewPage(point: point), ov(draft: same));
      expect(find.byKey(const Key('preview-no-change')), findsOneWidget);
    });

    testWidgets('unpublished work in the draft is called out', (tester) async {
      await pump(tester, RecoveryPreviewPage(point: point), ov(pending: 3));
      expect(find.byKey(const Key('preview-pending-warning')), findsOneWidget);
      expect(find.textContaining('3 unpublished change(s)'), findsOneWidget);
    });

    testWidgets('no draft yet: asked to open Items first and Restore is disabled', (tester) async {
      await pump(tester, RecoveryPreviewPage(point: point), [
        currentAdminProvider.overrideWith((ref) async => tAdmin(AdminRole.owner)),
        draftStreamProvider.overrideWith((ref) => Stream<DraftData?>.value(null)),
        pendingChangesProvider.overrideWithValue(const PendingChanges(any: false, canDiscard: false)),
      ]);
      expect(find.byKey(const Key('preview-no-draft')), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('preview-restore'))).onPressed, isNull);
    });

    testWidgets('hidden items and hidden sections are marked in the full menu', (tester) async {
      final d = tDraft([tSec('a', 'Alpha'), tSec('h', 'Hush', sort: 1, active: false)], [tItem('x', 'a', name: 'Secret', active: false), tItem('y', 'h', name: 'Why')]);
      await pump(tester, RecoveryPreviewPage(point: pointFrom('q', d, DateTime.utc(2026, 11, 14))), ov());
      await tester.tap(find.byKey(const Key('tab-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Hush  (hidden)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('menu-section-a')));
      await tester.pumpAndSettle();
      expect(find.text('hidden'), findsOneWidget);
    });
  });

  group('Recovery page → Preview → Restore', () {
    late FakeRec rec;
    setUp(() => rec = FakeRec()..points = [point]);

    testWidgets('Preview opens first, nothing is written until "Restore into draft"', (tester) async {
      await pump(tester, const RecoveryPage(), ov(rec: rec));
      await tester.tap(find.byKey(const Key('preview-p')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tab-changes')), findsOneWidget);
      expect(rec.restored, isEmpty);
      await tester.tap(find.byKey(const Key('preview-restore')));
      await tester.pumpAndSettle();
      expect(rec.restored, ['p']);
      expect(find.text('DASHBOARD'), findsOneWidget);
    });

    testWidgets('Back from the Preview restores nothing', (tester) async {
      await pump(tester, const RecoveryPage(), ov(rec: rec));
      await tester.tap(find.byKey(const Key('preview-p')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(rec.restored, isEmpty);
      expect(find.byKey(const Key('preview-p')), findsOneWidget);
    });

    testWidgets('the quick Restore button still works with its own confirmation', (tester) async {
      await pump(tester, const RecoveryPage(), ov(rec: rec));
      await tester.tap(find.byKey(const Key('restore-p')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('restore-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('restore-confirm')));
      await tester.pumpAndSettle();
      expect(rec.restored, ['p']);
    });
  });
}
