// phase25-pre C step 5: the menu's "My order" chip, for a link this browser
// opened in the last 6 hours.
import 'dart:convert';
import 'dart:io';

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/presentation/widgets/my_order_chip.dart';
import 'package:cafe_countryside_menu/features/order/providers/recent_order_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/order_link_fixtures.dart';

final _now = DateTime(2026, 12, 4, 14);

class _BrokenStore implements KeyValueStore {
  @override
  String? read(String key) => throw StateError('storage blocked $kLinkId');
  @override
  void write(String key, String value) => throw StateError('storage blocked');
  @override
  void remove(String key) => throw StateError('storage blocked');
}

String _saved(Duration age, [String id = kLinkId]) =>
    jsonEncode({'id': id, 'at': _now.subtract(age).millisecondsSinceEpoch});

Future<void> _pump(WidgetTester tester, KeyValueStore store) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      recentLinkClockProvider.overrideWithValue(() => _now),
    ],
    child: MaterialApp.router(
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Column(children: [MyOrderChip()]))),
        GoRoute(path: '/o/:id', builder: (_, s) => Text('LINK ${s.pathParameters['id']}')),
      ]),
    ),
  ));
  await tester.pump();
}

final _chip = find.byKey(const Key('my-order-chip'));

void main() {
  final logs = captureBugLogs();

  testWidgets('nothing saved: nothing shown', (tester) async {
    await _pump(tester, MemoryStore());
    expect(_chip, findsNothing);
  });

  testWidgets('a link from the last 6 hours: "My order" opens it', (tester) async {
    await _pump(tester, MemoryStore()..write(recentOrderLinkKey, _saved(const Duration(hours: 5, minutes: 59))));
    expect(find.text('मेरा ऑर्डर · My order'), findsOneWidget);
    await tester.tap(_chip);
    await tester.pumpAndSettle();
    expect(find.text('LINK $kLinkId'), findsOneWidget);
  });

  testWidgets('older than 6 hours: not offered', (tester) async {
    await _pump(tester, MemoryStore()..write(recentOrderLinkKey, _saved(const Duration(hours: 6))));
    expect(_chip, findsNothing);
  });

  testWidgets('a broken saved value is dropped, logged without its content', (tester) async {
    for (final bad in ['not json $kLinkId', _saved(Duration.zero, '../x'), '{"id":"$kLinkId"}']) {
      final store = MemoryStore()..write(recentOrderLinkKey, bad);
      await _pump(tester, store);
      expect(_chip, findsNothing);
      expect(store.read(recentOrderLinkKey), isNull);
      await tester.pumpWidget(const SizedBox());
    }
    await tester.pump();
    expect(logs, isNotEmpty);
    expect(logs.map(logText).join(), isNot(contains(kLinkId)));
  });

  testWidgets('blocked storage never breaks the menu', (tester) async {
    await _pump(tester, _BrokenStore());
    expect(tester.takeException(), isNull);
    expect(_chip, findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byType(MyOrderChip)));
    container.read(recentOrderLinkProvider.notifier).remember(kLinkId);
    await tester.pump();
    expect(_chip, findsOneWidget, reason: 'still remembered for this visit');
    container.read(recentOrderLinkProvider.notifier).forget(onlyId: kLinkId);
    await tester.pump();
    expect(_chip, findsNothing);
    expect(logs.map(logText).join(), isNot(contains(kLinkId)));
  });

  // Review C finding 2: two tabs share one storage.
  test('an old tab whose link ended keeps the newer link another tab saved', () {
    final store = MemoryStore();
    ProviderContainer tab() {
      final c = ProviderContainer(overrides: [localStoreProvider.overrideWithValue(store)]);
      addTearDown(c.dispose);
      return c;
    }

    final oldTab = tab(), newTab = tab();
    const other = 'ZzYyXx9876543210WwVvUu98';
    oldTab.read(recentOrderLinkProvider.notifier).remember(kLinkId);
    newTab.read(recentOrderLinkProvider.notifier).remember(other);
    oldTab.read(recentOrderLinkProvider.notifier).forget(onlyId: kLinkId);
    expect(store.read(recentOrderLinkKey), contains(other));
    expect(oldTab.read(recentOrderLinkProvider)?.linkId, other);
    expect(logs, isEmpty);
  });

  test('a link another tab saved is removed when it ends here', () {
    final store = MemoryStore();
    final c = ProviderContainer(overrides: [localStoreProvider.overrideWithValue(store)]);
    addTearDown(c.dispose);
    c.read(recentOrderLinkProvider.notifier).remember('ZzYyXx9876543210WwVvUu98');
    store.write(recentOrderLinkKey, _saved(Duration.zero));
    c.read(recentOrderLinkProvider.notifier).forget(onlyId: kLinkId);
    expect(store.read(recentOrderLinkKey), isNull);
    expect(c.read(recentOrderLinkProvider), isNull);
  });

  testWidgets('narrow phone with very large text: no overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, MemoryStore()..write(recentOrderLinkKey, _saved(Duration.zero)));
    expect(tester.takeException(), isNull);
  });

  test('the menu page shows the chip', () {
    // The menu page itself needs Firebase, so its wiring is checked here.
    expect(menuPageSource(), contains('const MyOrderChip(),'));
  });
}

String menuPageSource() => File('lib/features/menu/presentation/menu_page.dart').readAsStringSync();
