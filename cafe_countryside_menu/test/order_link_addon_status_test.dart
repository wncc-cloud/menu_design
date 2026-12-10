// phase25-pre D2 step 13 (03 D11, D16, G13, G14): what the customer is told
// about a request after sending it, also after a reload.
import 'dart:async';

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_strings.dart';
import 'package:cafe_countryside_menu/features/order/models/order_link_addon.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_cart.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_repository_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

final start = DateTime.utc(2026, 12, 4, 10);
late DateTime phone;
late FakeCounter counter;
late MemoryStore local, session;
late ProviderContainer app;
const id = '${kLinkId}_1';

AddOnRecordStore records() => AddOnRecordStore(local, kLinkId, now: () => phone);

AddOnRecord record({AddOnStatus status = AddOnStatus.waiting, String code = 'AB23', String hash = 'tea*2'}) =>
    AddOnRecord(
      requestId: id,
      shortCode: code,
      contentHash: hash,
      orderNumber: 105,
      summary: 'Masala Chai × 2',
      status: status,
      expiresAt: start.add(const Duration(minutes: 10)),
      savedAt: start,
    );

Map<String, dynamic> doc({String code = 'AB23', String status = 'PENDING', int? addedTo}) => {
      'shortCode': code,
      'addOnLinkId': kLinkId,
      'status': status,
      'expiresAt': start.add(const Duration(minutes: 10)),
      'linkedOrderNumber': addedTo,
      'linkedOrderId': addedTo == null ? null : 'o$addedTo',
    };

/// Sent from this phone, and with the café.
void sent({AddOnStatus status = AddOnStatus.waiting}) {
  records().put(record(status: status));
  counter.requests[id] = doc();
}

Future<ProviderContainer> open(WidgetTester tester, {Size size = const Size(480, 2400), double scale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final c = app = ProviderContainer(overrides: [
    orderLinkRepositoryProvider.overrideWithValue(linkRepoFor(counter)),
    orderLinkAddOnRepositoryProvider.overrideWithValue(addOnRepo(counter, now: () => phone)),
    localStoreProvider.overrideWithValue(local),
    sessionStoreProvider.overrideWithValue(session),
  ]);
  addTearDown(c.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: const OrderLinkPage(linkId: kLinkId),
    ),
  ));
  await settle(tester);
  return c;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

Future<void> wait(WidgetTester tester, Duration d) async {
  phone = phone.add(d);
  await tester.pump(d);
  await settle(tester);
}

/// The page goes, the app stays: its poll timer must go with it (the test fails
/// on a timer left behind).
Future<void> leave(WidgetTester tester) async {
  await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const SizedBox()));
  await tester.pump(const Duration(minutes: 2));
}

Finder says(String s) => find.textContaining(s);
int reads() => counter.count('GET request');

void main() {
  final logs = captureBugLogs();
  setUp(() {
    phone = start;
    counter = FakeCounter()..phoneNow = (() => phone);
    local = MemoryStore();
    session = MemoryStore();
  });

  testWidgets('nothing sent: no block and no reads', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('addon-status-1')), findsNothing);
    expect(reads(), 0);
    await leave(tester);
  });

  testWidgets('waiting -> the cashier has it -> added, with Refresh; then nothing more is read', (tester) async {
    sent();
    await open(tester);
    expect(says('Waiting for the cashier'), findsOneWidget);
    expect(says(kAddStatusWaiting.hi), findsOneWidget);
    expect(says('Code AB23'), findsOneWidget);
    expect(says('Masala Chai × 2'), findsOneWidget);
    counter.requests[id] = doc(status: 'CLAIMED');
    await wait(tester, const Duration(seconds: 31));
    expect(says('The cashier has your request'), findsOneWidget);
    counter.requests[id] = doc(status: 'CLAIMED', addedTo: 105);
    await wait(tester, const Duration(seconds: 31));
    expect(says('Added to order #105'), findsOneWidget);
    expect(find.textContaining(RegExp(r'[ऀ-ॿ]')), findsNothing, reason: 'nothing left to wait for');
    final linkReads = counter.count('GET link');
    await tester.tap(find.byKey(const Key('addon-status-refresh-1')));
    await settle(tester);
    expect(counter.count('GET link'), linkReads + 1);
    final after = reads();
    await wait(tester, const Duration(minutes: 30));
    expect(reads(), after);
    await leave(tester);
  });

  testWidgets('added as a NEW order (the old one could not take it) is said as such', (tester) async {
    sent();
    counter.requests[id] = doc(status: 'CLAIMED', addedTo: 7);
    await open(tester);
    expect(says('The café placed these as new order #7'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('dismissed_addon_message: the request disappears inside its time', (tester) async {
    sent();
    await open(tester);
    counter.requests.remove(id);
    await wait(tester, const Duration(seconds: 31));
    expect(says('The café could not add these items'), findsOneWidget);
    expect(says(kAddStatusNotAdded.hi), findsOneWidget);
    final after = reads();
    await wait(tester, const Duration(minutes: 5));
    expect(reads(), after);
    await leave(tester);
  });

  testWidgets('dismissed after the cashier claimed it, even past the wait: not added', (tester) async {
    sent();
    counter.requests[id] = doc(status: 'CLAIMED');
    await open(tester);
    await wait(tester, const Duration(minutes: 11));
    counter.requests.remove(id);
    await wait(tester, const Duration(seconds: 16));
    expect(says('The café could not add these items'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('addon_request_expired: nobody claimed it', (tester) async {
    sent();
    await open(tester);
    for (var i = 0; i < 25; i++) {
      await wait(tester, const Duration(seconds: 31));
    }
    expect(says('The café did not get to this'), findsOneWidget);
    final after = reads();
    await wait(tester, const Duration(minutes: 10));
    expect(reads(), after);
    expect(after, lessThan(40), reason: 'a 10 minute wait is a few dozen reads at most');
    await leave(tester);
  });

  testWidgets('claimed for too long: ask at the counter, and polling stops', (tester) async {
    sent();
    counter.requests[id] = doc(status: 'CLAIMED');
    await open(tester);
    for (var i = 0; i < 110; i++) {
      await wait(tester, const Duration(seconds: 16));
    }
    expect(says('Still not added. Please ask at the counter.'), findsOneWidget);
    final after = reads();
    await wait(tester, const Duration(minutes: 10));
    expect(reads(), after);
    await leave(tester);
  });

  testWidgets('addon_status_after_reload: the block returns and finds out what happened meanwhile', (tester) async {
    sent();
    await open(tester);
    await leave(tester);
    counter.requests[id] = doc(status: 'CLAIMED', addedTo: 105);
    await open(tester);
    expect(says('Added to order #105'), findsOneWidget);
    await leave(tester);
    final after = reads();
    await open(tester);
    expect(says('Added to order #105'), findsOneWidget);
    expect(reads(), after, reason: 'a final answer is never read again');
    await leave(tester);
  });

  testWidgets('reload while sending: it had arrived -> waiting, and the same items are not offered again',
      (tester) async {
    records().put(record(status: AddOnStatus.unsent));
    counter.requests[id] = doc();
    session.write(addOnCartKey(kLinkId),
        '[{"menuItemId":"tea","name":"Masala Chai","unitPricePaise":7000,"quantity":2}]');
    await open(tester);
    expect(says('Waiting for the cashier'), findsOneWidget);
    expect(session.read(addOnCartKey(kLinkId)), isNull);
    await leave(tester);
  });

  testWidgets('reload while sending: it had arrived but ran out unclaimed -> says so and keeps the items',
      (tester) async {
    records().put(record(status: AddOnStatus.unsent));
    counter.requests[id] = doc();
    const saved = '[{"menuItemId":"tea","name":"Masala Chai","unitPricePaise":7000,"quantity":2}]';
    session.write(addOnCartKey(kLinkId), saved);
    phone = start.add(const Duration(minutes: 20));
    await open(tester);
    expect(says('The café did not get to this'), findsOneWidget);
    expect(session.read(addOnCartKey(kLinkId)), saved);
    await leave(tester);
  });

  testWidgets('added: what was ASKED for is named as such, and the order is to be checked', (tester) async {
    sent();
    counter.requests[id] = doc(status: 'CLAIMED', addedTo: 105);
    await open(tester);
    expect(says('Added to order #105. Refresh to check the items.'), findsOneWidget);
    expect(says('You asked for: Masala Chai × 2'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('reload while sending: it never arrived -> says so, keeps the items, forgets it in time',
      (tester) async {
    records().put(record(status: AddOnStatus.unsent));
    const saved = '[{"menuItemId":"tea","name":"Masala Chai","unitPricePaise":7000,"quantity":2}]';
    session.write(addOnCartKey(kLinkId), saved);
    await open(tester);
    expect(says('Not sure your request arrived'), findsOneWidget);
    expect(session.read(addOnCartKey(kLinkId)), saved);
    for (var i = 0; i < 25; i++) {
      await wait(tester, const Duration(seconds: 31));
    }
    expect(find.byKey(const Key('addon-status-1')), findsNothing);
    expect(records().read(), isEmpty);
    await leave(tester);
  });

  testWidgets('a slow read that began before the send finished never says "could not add"', (tester) async {
    records().put(record(status: AddOnStatus.unsent));
    final answer = Completer<void>();
    counter.readGate = answer.future;
    await open(tester); // the read is out, and found nothing
    sent(); // the send finishes meanwhile
    counter.readGate = null;
    answer.complete();
    await settle(tester);
    expect(says('could not add'), findsNothing);
    expect(records().read().single.status, AddOnStatus.waiting);
    await wait(tester, const Duration(seconds: 31));
    expect(says('Waiting for the cashier'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('addon_friend_took_number: another phone\'s request under our number is never shown as ours',
      (tester) async {
    records().put(record());
    counter.requests[id] = doc(code: 'ZZ99', status: 'CLAIMED', addedTo: 105);
    await open(tester);
    expect(says('Added to order'), findsNothing);
    expect(says('The café could not add these items'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('no internet while following: the last answer stays, reads slow down, then it catches up',
      (tester) async {
    sent();
    await open(tester);
    counter.offline = true;
    final before = reads();
    for (var i = 0; i < 12; i++) {
      await wait(tester, const Duration(seconds: 10));
    }
    expect(says('Waiting for the cashier'), findsOneWidget);
    expect(reads() - before, lessThanOrEqualTo(3));
    expect(logs.where((l) => l['source'] == 'OrderLink.addOn.status'), isNotEmpty);
    for (final l in logs) {
      expect(logText(l), isNot(contains(kLinkId)));
    }
    counter
      ..offline = false
      ..requests[id] = doc(status: 'CLAIMED', addedTo: 105);
    await wait(tester, const Duration(seconds: 61));
    expect(says('Added to order #105'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the status stays visible when the link has been ended meanwhile (E4)', (tester) async {
    sent();
    counter.link = null;
    await open(tester);
    expect(find.byKey(const Key('link-ended')), findsOneWidget);
    expect(says('Waiting for the cashier'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('narrow phone with large text: no overflow in any state', (tester) async {
    for (final status in AddOnStatus.values) {
      local = MemoryStore();
      counter = FakeCounter()..phoneNow = (() => phone);
      records().put(record(status: status).copyWith(addedOrderNumber: 105));
      if (status != AddOnStatus.unsent) {
        counter.requests[id] = doc(
            status: status == AddOnStatus.claimed ? 'CLAIMED' : 'PENDING',
            addedTo: status == AddOnStatus.added ? 105 : null);
      }
      await open(tester, size: const Size(320, 640), scale: 1.6);
      expect(tester.takeException(), isNull, reason: status.name);
      await leave(tester);
    }
  });

  test('a broken saved list is dropped and logged without its content', () {
    local.write('order_link_addon:$kLinkId', 'not json $kLinkId');
    expect(records().read(), isEmpty);
    expect(logs.single['source'], 'OrderLink.addOn.status');
    expect(logText(logs.single), isNot(contains(kLinkId)));
  });

  test('records older than any link are forgotten', () {
    records().put(record());
    phone = start.add(const Duration(hours: 13));
    expect(records().read(), isEmpty);
  });
}
