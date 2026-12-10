// phase25-pre C steps 2, 3 and 7: every state of the customer's order link page
// (03 C1-C4, C6, C8, M7, T2, T11, V1, X2, X4, Y9, A1, A4, A6). Widget tests use
// the wide 'Ahem' font, which makes the narrow-phone check stricter than a real
// phone; the real fonts are checked in the browser.
import 'dart:convert';

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_strings.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/recent_order_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

late MemoryStore store;

Future<ScriptedClient> pumpPage(
  WidgetTester tester,
  List<Object> script, {
  Size size = const Size(480, 2400),
  double textScale = 1.0,
}) async {
  final client = ScriptedClient(script);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      orderLinkRepositoryProvider.overrideWithValue(linkRepo(client)),
      cafeOverride(),
      localStoreProvider.overrideWithValue(store),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const OrderLinkPage(linkId: kLinkId),
    ),
  ));
  await settle(tester);
  return client;
}

/// Not pumpAndSettle: the loading spinner never settles.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Lets the Refresh cooldown run out, so no timer is left behind.
Future<void> coolDown(WidgetTester tester) async {
  await tester.pump(orderLinkRefreshCooldown);
  await tester.pump();
}

Finder text(String s) => find.textContaining(s, findRichText: true);

String allText(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((w) => w.text.toPlainText())
    .join('\n');

TextDecoration? decorationOf(WidgetTester tester, String s) {
  final w = tester.widget<Text>(find.textContaining(s));
  return w.style?.decoration;
}

final refreshButton = find.byKey(const Key('link-refresh'));

bool refreshEnabled(WidgetTester tester) => tester.widget<ButtonStyleButton>(refreshButton).onPressed != null;

/// A fixture with some top-level fields replaced.
http.Response changed(String name, Map<String, Object> fields) {
  final doc = jsonDecode(linkFixture(name)) as Map<String, dynamic>;
  (doc['fields'] as Map<String, dynamic>).addAll(fields);
  return http.Response.bytes(utf8Bytes(jsonEncode(doc)), 200);
}

void main() {
  final logs = captureBugLogs();
  setUp(() => store = MemoryStore());

  testWidgets('loading: a spinner while the one read is on its way', (tester) async {
    await pumpPage(tester, [Future<http.Response>.delayed(const Duration(seconds: 1), () => linkReply('valid'))]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('page_valid_state: number, table, name, items, prices, total, times', (tester) async {
    await pumpPage(tester, [linkReply('valid')]);
    expect(text('#105'), findsOneWidget);
    expect(text('Table 5'), findsOneWidget);
    expect(text('Ravi'), findsOneWidget);
    expect(text('Veg Burger × 2'), findsOneWidget);
    expect(text('French Fries × 1'), findsOneWidget);
    expect(text('₹120'), findsOneWidget);
    expect(text('₹59.50'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('link-total-amount'))).data, '₹179.50');
    expect(find.byKey(const Key('link-balance')), findsNothing);
    expect(find.byKey(const Key('link-unpaid')), findsNothing);
    expect(find.byKey(const Key('link-discount')), findsNothing);
    expect(find.byKey(const Key('link-closed')), findsNothing);
    expect(text('Last updated'), findsOneWidget);
    expect(text('Anyone with this link can see this order'), findsOneWidget);
    expect(refreshEnabled(tester), isTrue);
  });

  testWidgets('page_ist_time_format: the end time is India time whatever the phone says', (tester) async {
    await pumpPage(tester, [linkReply('valid')]); // expires 12:00 UTC
    expect(text('Ends at 5:30 pm'), findsOneWidget);
  });

  testWidgets('page_shows_all_lines_of_order: cancelled lines stay, struck through', (tester) async {
    await pumpPage(tester, [linkReply('valid')]);
    expect(decorationOf(tester, 'Cold Coffee × 1'), TextDecoration.lineThrough);
    expect(decorationOf(tester, 'Veg Burger × 2'), isNot(TextDecoration.lineThrough));
    expect(text('Cancelled'), findsOneWidget);
    final y = ['Veg Burger', 'French Fries', 'Cold Coffee'].map((n) => tester.getTopLeft(text(n)).dy).toList();
    expect(y, [...y]..sort());
  });

  testWidgets('page_delivered_marker: Delivered / Not delivered yet, English only', (tester) async {
    await pumpPage(tester, [linkReply('valid')]);
    expect(find.text('Delivered'), findsOneWidget);
    expect(find.text('दिया गया'), findsNothing);
    expect(find.text('Not delivered yet'), findsOneWidget);
    expect(find.text('अभी नहीं दिया गया'), findsNothing);
  });

  // D2 added "Add items": it is offered only while the link takes more items
  // (order_link_add_page_test.dart); without that, Refresh is the only button.
  testWidgets('no kitchen status words, no pay button, no add button when nothing can be added', (tester) async {
    for (final name in ['valid', 'balance', 'unpaid', 'closed']) {
      await pumpPage(tester, [
        changed(name, {
          'addOnsAllowed': {'booleanValue': false}
        })
      ]);
      final all = allText(tester).toLowerCase();
      for (final word in ['preparing', 'ready', 'kitchen', 'cooking', 'add items', 'pay now']) {
        expect(all, isNot(contains(word)), reason: '$name: $word');
      }
      expect(find.bySubtype<ButtonStyleButton>(), findsOneWidget, reason: '$name: only Refresh');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('page_balance_state: the added money still owing', (tester) async {
    await pumpPage(tester, [linkReply('balance')]);
    expect(text('₹120 to pay at the counter'), findsOneWidget);
    expect(find.byKey(const Key('link-unpaid')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('link-total-amount'))).data, '₹299.50');
  });

  testWidgets('page_unpaid_state: "Not paid yet" with the total, once', (tester) async {
    await pumpPage(tester, [linkReply('unpaid')]);
    expect(text('Not paid yet: ₹179.50 to pay at the counter'), findsOneWidget);
    expect(find.byKey(const Key('link-balance')), findsNothing);
    expect(text('Takeaway'), findsOneWidget);
    expect(text('Ravi'), findsNothing);
  });

  testWidgets('a discount gets its own row and the total is the counter total', (tester) async {
    await pumpPage(tester, [linkReply('discount')]);
    expect(find.byKey(const Key('link-discount')), findsOneWidget);
    expect(text('−₹17.95'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('link-total-amount'))).data, '₹161.55');
  });

  testWidgets('page_hides_prices_when_off: no line prices, the total stays', (tester) async {
    await pumpPage(tester, [linkReply('noprices')]);
    expect(text('₹120'), findsNothing);
    expect(text('₹59.50'), findsNothing);
    expect(text('₹90'), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('link-total-amount'))).data, '₹179.50');
  });

  testWidgets('page_closed_state: Order complete with the Delivered markers', (tester) async {
    await pumpPage(tester, [linkReply('closed')]);
    expect(find.byKey(const Key('link-closed')), findsOneWidget);
    expect(text('Order complete'), findsOneWidget);
    expect(find.text('Delivered'), findsNWidgets(2));
    expect(find.text('Not delivered yet'), findsNothing);
    expect(refreshEnabled(tester), isTrue);
  });

  testWidgets('page_expired_state: expired, stopped and unknown look the same', (tester) async {
    final screens = <String>[];
    for (final code in [403, 404]) {
      await pumpPage(tester, [refusal(code)]);
      expect(find.byKey(const Key('link-ended')), findsOneWidget);
      expect(text('This link has ended. Ask at the counter if you need help.'), findsOneWidget);
      expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
      screens.add(allText(tester));
      await tester.pumpWidget(const SizedBox());
    }
    expect(screens.first, screens.last);
  });

  testWidgets('page_offline_state: a friendly retry that works, and a Bug Log', (tester) async {
    final client = await pumpPage(tester, [
      http.ClientException('Failed to fetch'),
      http.ClientException('Failed to fetch'),
      linkReply('valid'),
    ]);
    expect(find.byKey(const Key('link-offline')), findsOneWidget);
    expect(logs.single['source'], 'OrderLink.page');
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(text('#105'), findsOneWidget);
    expect(client.requests, hasLength(3));
    await coolDown(tester);
  });

  testWidgets('page_errors_logged_masked: an unexpected answer is a friendly screen and an ERROR', (tester) async {
    await pumpPage(tester, [refusal(500, 'INTERNAL', 'boom at orderLinks/$kLinkId')]);
    expect(find.byKey(const Key('link-error')), findsOneWidget);
    expect(logs.single['type'], 'ERROR');
    expect(logText(logs.single), isNot(contains(kLinkId)));
  });

  testWidgets('page_refresh_single_read: one read per open or Refresh; no polling', (tester) async {
    final client = await pumpPage(tester, [linkReply('valid')]);
    expect(client.requests, hasLength(1));

    await tester.pump(const Duration(minutes: 10));
    expect(client.requests, hasLength(1), reason: 'no timer, no listener');

    await tester.tap(refreshButton);
    await tester.tap(refreshButton, warnIfMissed: false); // double tap
    await settle(tester);
    expect(client.requests, hasLength(2));
    expect(refreshEnabled(tester), isFalse, reason: 'disabled for 3 s');
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(refreshButton, warnIfMissed: false);
    await settle(tester);
    expect(client.requests, hasLength(2));

    await coolDown(tester);
    expect(refreshEnabled(tester), isTrue);
    await tester.tap(refreshButton);
    await settle(tester);
    expect(client.requests, hasLength(3));
    await coolDown(tester);
    await tester.pump(const Duration(minutes: 10));
    expect(client.requests, hasLength(3));
  });

  testWidgets('two refresh calls in the same instant make one read', (tester) async {
    final client = await pumpPage(tester, [linkReply('valid')]);
    final container = ProviderScope.containerOf(tester.element(find.byType(OrderLinkPage)));
    final controller = container.read(orderLinkProvider(kLinkId).notifier);
    final a = controller.refresh();
    final b = controller.refresh();
    await settle(tester);
    await Future.wait([a, b]);
    expect(client.requests, hasLength(2));
    await coolDown(tester);
  });

  testWidgets('leaving while a Refresh is running leaves nothing behind', (tester) async {
    await pumpPage(tester, [
      linkReply('valid'),
      Future<http.Response>.delayed(const Duration(seconds: 1), () => linkReply('valid')),
    ]);
    await tester.tap(refreshButton);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('page_shows_new_table_after_refresh', (tester) async {
    await pumpPage(tester, [linkReply('valid'), changed('valid', {'tableNumber': {'stringValue': '12'}})]);
    expect(text('Table 5'), findsOneWidget);
    await tester.tap(refreshButton);
    await settle(tester);
    expect(text('Table 12'), findsOneWidget);
    expect(text('Table 5'), findsNothing);
    await coolDown(tester);
  });

  testWidgets('page_after_reopen_shows_new_items: complete, then open again with a balance', (tester) async {
    await pumpPage(tester, [linkReply('closed'), linkReply('balance')]);
    expect(find.byKey(const Key('link-closed')), findsOneWidget);
    await tester.tap(refreshButton);
    await settle(tester);
    expect(find.byKey(const Key('link-closed')), findsNothing);
    expect(text('Cold Coffee'), findsOneWidget);
    expect(find.text('Not delivered yet'), findsOneWidget);
    expect(find.byKey(const Key('link-balance')), findsOneWidget);
    await coolDown(tester);
  });

  testWidgets('a Refresh without internet keeps the order on screen and says so', (tester) async {
    await pumpPage(tester, [linkReply('valid'), http.ClientException('x'), http.ClientException('x'), linkReply('valid')]);
    await tester.tap(refreshButton);
    await settle(tester);
    expect(text('#105'), findsOneWidget);
    expect(find.byKey(const Key('link-refresh-failed')), findsOneWidget);
    await coolDown(tester);
    await tester.tap(refreshButton);
    await settle(tester);
    expect(find.byKey(const Key('link-refresh-failed')), findsNothing);
    await coolDown(tester);
  });

  testWidgets('a link stopped while open shows the ended screen on Refresh and is forgotten', (tester) async {
    await pumpPage(tester, [linkReply('valid'), refusal(403)]);
    expect(store.read(recentOrderLinkKey), contains(kLinkId));
    await tester.tap(refreshButton);
    await settle(tester);
    expect(find.byKey(const Key('link-ended')), findsOneWidget);
    expect(text('#105'), findsNothing);
    expect(store.read(recentOrderLinkKey), isNull);
    await coolDown(tester);
  });

  testWidgets('a link that never opened is not remembered, and does not erase a good one', (tester) async {
    const other = '{"id":"ZZZZZZZZZZZZZZZZZZZZZZZZ","at":1}';
    store.write(recentOrderLinkKey, other);
    await pumpPage(tester, [refusal(403)]);
    expect(store.read(recentOrderLinkKey), other);
  });

  // Owner, 2026-12-05: Hindi only where the customer waits or must act on an add-on; the order page is English.
  testWidgets('page_english: no screen of the order page carries Hindi', (tester) async {
    final devanagari = RegExp(r'[ऀ-ॿ]');
    final expected = <Object, List<String>>{
      linkReply('valid'): ['Your order', 'Order number', 'Table 5', 'Total', 'Last updated', 'Ends at', 'Refresh', 'Cancelled'],
      linkReply('unpaid'): ['Takeaway', 'Not paid yet'],
      linkReply('discount'): ['Discount'],
      linkReply('closed'): ['Order complete'],
      refusal(403): ['This link has ended'],
      refusal(500): ["We can't show your order right now", 'Try again'],
    };
    for (final entry in expected.entries) {
      await pumpPage(tester, [entry.key]);
      final all = allText(tester);
      expect(all, isNot(matches(devanagari)));
      for (final s in entry.value) {
        expect(all, contains(s));
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('exactly the waiting and act-now add-on messages are also in Hindi', () {
    for (final s in [kAddStatusUnsent, kAddStatusWaiting, kAddStatusClaimed, kAddStatusClaimedLong, kAddStatusNotAdded,
        kAddStatusExpired, kAddOffline]) {
      expect(s.both, isTrue, reason: s.en);
    }
    for (final s in [kLinkTitle, kLinkRefresh, kLinkEndedText, kLinkCafeClosed, kLinkAddItems, kAddSend, kAddFailed,
        kAddStatusSeeIt, addStatusAdded(105), addStatusCode('AB23'), linkBalance('1')]) {
      expect(s.both, isFalse, reason: s.en);
    }
  });

  testWidgets('narrow phone with very large text: no screen overflows', (tester) async {
    for (final reply in <Object>[
      linkReply('valid'),
      linkReply('balance'),
      linkReply('unpaid'),
      linkReply('closed'),
      linkReply('discount'),
      changed('valid', {
        'tableNumber': {'stringValue': 'Garden table 20 xx'},
        'firstName': {'stringValue': 'Venkatanarasimharajuvaripeta'},
        'totalPaise': {'integerValue': '99999999'},
      }),
      refusal(403),
      refusal(500),
    ]) {
      await pumpPage(tester, [reply], size: const Size(320, 640), textScale: 2.0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
