// phase25-pre D2 step 12 (03 D1-D4, X5, Y4, Z5, G9, G12, G13, A2, M9): sending an
// add-on request. One request per intention, whatever the network does.
import 'dart:async';

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/data/order_link_addon_repository.dart';
import 'package:cafe_countryside_menu/features/order/models/cart_line.dart';
import 'package:cafe_countryside_menu/features/order/models/order_link_addon.dart';
import 'package:cafe_countryside_menu/features/order/models/order_link_view.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_repository_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_sender.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

const chai = OrderCartLine(menuItemId: 'tea', name: 'Masala Chai', unitPricePaise: 7000, quantity: 2);
const water = OrderCartLine(menuItemId: 'water', name: 'Water', unitPricePaise: 2000, quantity: 1, requiresKitchen: false);

String id(int n) => '${kLinkId}_$n';

late FakeCounter counter;
late MemoryStore store;
late DateTime phone;

AddOnRecordStore records() => AddOnRecordStore(store, kLinkId, now: () => phone);

/// One phone: its own storage, the shared café.
class Phone {
  Phone([MemoryStore? own]) : storage = own ?? store {
    repo = addOnRepo(counter, now: () => phone);
    container = ProviderContainer(overrides: [
      localStoreProvider.overrideWithValue(storage),
      orderLinkRepositoryProvider.overrideWithValue(linkRepoFor(counter)),
      orderLinkAddOnRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
  }
  final MemoryStore storage;
  late final OrderLinkAddOnRepository repo;
  late final ProviderContainer container;

  Future<AddOnProblem?> send([List<OrderCartLine> lines = const [chai, water]]) async {
    final view = await linkRepoFor(FakeCounter()..linkChanges = counter.linkChanges).fetchOrderLink(kLinkId);
    return sendWith(view, lines);
  }

  Future<AddOnProblem?> sendWith(OrderLinkView view, List<OrderCartLine> lines) =>
      container.read(orderLinkAddOnSenderProvider).send(kLinkId, view, lines);

  List<AddOnRecord> get saved => AddOnRecordStore(storage, kLinkId, now: () => phone).read();
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  final logs = captureBugLogs();
  setUp(() {
    phone = DateTime.utc(2026, 12, 4, 10);
    counter = FakeCounter()..phoneNow = () => phone;
    store = MemoryStore();
  });

  List<Map<String, dynamic>> createLogs() => [for (final l in logs) if (l['source'] == 'OrderLink.addOn.create') l];

  void expectNoSecrets() {
    for (final l in logs) {
      expect(logText(l), isNot(contains(kLinkId)));
      expect(logText(l), isNot(contains('pos-key')));
      expect(logText(l), isNot(contains('Ravi')));
    }
  }

  test('addon_request_created: <linkId>_1, no phone, the page\'s name and table, pending for the wait', () async {
    final a = Phone();
    expect(await a.send(), isNull);
    expect(counter.creates, [id(1)]);
    final d = counter.requests[id(1)]!;
    expect(d.keys.toSet(), {
      'shortCode', 'customerName', 'customerPhone', 'tableNumber', 'lines', 'status', 'createdAt', 'expiresAt',
      'claimedAt', 'claimedBy', 'linkedOrderId', 'linkedOrderNumber', 'orderNotes', 'addOnLinkId',
    });
    expect(d['addOnLinkId'], kLinkId);
    expect(d['customerPhone'], '');
    expect(d['customerName'], 'Ravi');
    expect(d['tableNumber'], '5');
    expect(d['status'], 'PENDING');
    expect(d['shortCode'], matches(r'^[A-Z0-9]{4}$'));
    expect((d['expiresAt'] as DateTime).difference(d['createdAt'] as DateTime), const Duration(minutes: 10));
    expect((d['lines'] as List).map((l) => '${l['menuItemId']}x${l['quantity']}@${l['unitPricePaise']}'),
        ['teax2@7000', 'waterx1@2000']);
    expect(a.saved.single.status, AddOnStatus.waiting);
    expect(a.saved.single.summary, 'Masala Chai × 2, Water × 1');
    expect(logs, isEmpty);
  });

  test('addon_request_on_closed_paid_order: a closed paid order that still allows it gets a request', () async {
    counter.link = 'closed';
    final a = Phone();
    final view = await linkRepoFor(counter).fetchOrderLink(kLinkId);
    expect(view.closed, isTrue);
    expect(await a.sendWith(view, const [water]), isNull);
    expect(counter.requests, hasLength(1));
  });

  test('a page without a first name sends "Guest"', () async {
    counter.linkChanges = {'firstName': {'stringValue': ''}};
    await Phone().send();
    expect(counter.requests[id(1)]!['customerName'], 'Guest');
  });

  test('addon_double_tap_idempotent: two sends at once make one request', () async {
    final gate = Completer<void>();
    counter.createGate = gate.future;
    final a = Phone();
    final view = await linkRepoFor(counter).fetchOrderLink(kLinkId);
    final first = a.sendWith(view, const [chai]);
    final second = a.sendWith(view, const [chai]);
    await _settle();
    gate.complete();
    expect(await Future.wait([first, second]), [null, null]);
    expect(counter.requests.keys, [id(1)]);
    expect(a.saved, hasLength(1));
  });

  test('the same items again, after they arrived, are a new request', () async {
    final a = Phone();
    await a.send();
    await a.send();
    expect(counter.requests.keys, [id(1), id(2)]);
    expect(a.saved, hasLength(2));
  });

  test('addon_retry_after_drop_same_id: dropped before saving, retried once, one request', () async {
    counter.dropCreatesBeforeSaving = 1;
    expect(await Phone().send(), isNull);
    expect(counter.creates, [id(1), id(1)]);
    expect(counter.requests.keys, [id(1)]);
  });

  // The first send landed, the phone never heard, and nobody claimed it in time.
  Future<Phone> expiredUnconfirmed() async {
    final a = Phone();
    final view = await linkRepoFor(counter).fetchOrderLink(kLinkId);
    final now = phone;
    final expires = now.add(const Duration(minutes: 10));
    records().put(AddOnRecord(
        requestId: id(1),
        shortCode: 'AB23',
        contentHash: addOnContentHash(const [chai]),
        orderNumber: view.orderNumber,
        summary: 'Masala Chai × 2',
        status: AddOnStatus.unsent,
        expiresAt: expires,
        savedAt: now));
    counter.requests[id(1)] = {
        'shortCode': 'AB23',
        'addOnLinkId': kLinkId,
        'status': 'PENDING',
        'expiresAt': expires,
        'linkedOrderNumber': null,
      };
    phone = phone.add(const Duration(minutes: 20));
    return a;
  }

  test('addon_request_expired: sending again after the first one ran out sends a NEW request', () async {
    final a = await expiredUnconfirmed();
    expect(await a.send(const [chai]), isNull);
    expect(counter.requests.keys, [id(1), id(2)]);
    final fresh = counter.requests[id(2)]!;
    expect((fresh['expiresAt'] as DateTime).isAfter(counter.serverNow), isTrue);
    expect(fresh['shortCode'], isNot('AB23'));
    expect({for (final r in a.saved) r.number: r.status}, {1: AddOnStatus.expired, 2: AddOnStatus.waiting});
  });

  test('addon_request_expired: no answer at all for the re-send is not "sent" because of the old one', () async {
    final a = await expiredUnconfirmed();
    final view = await linkRepoFor(counter).fetchOrderLink(kLinkId);
    counter.dropCreatesBeforeSaving = 4;
    expect(await a.sendWith(view, const [chai]), AddOnProblem.offline);
    expect(counter.requests.keys, [id(1)]);
  });

  test('addon_request_expired: other items after the first one ran out are sent, with no "it did arrive"', () async {
    final a = await expiredUnconfirmed();
    expect(await a.send(const [water]), isNull);
    expect(counter.requests.keys, [id(1), id(2)]);
  });

  test('addon_retry_after_drop_same_id: saved but the answer lost -> found again, one request', () async {
    counter.dropCreatesAfterSaving = 1;
    final a = Phone();
    expect(await a.send(), isNull);
    expect(counter.requests.keys, [id(1)]);
    expect(a.saved.single.status, AddOnStatus.waiting);
  });

  test('addon_retry_after_drop_same_id: offline, then Send again later (a reload between) reuses the id', () async {
    counter.offline = true;
    final a = Phone();
    expect(await a.send(), AddOnProblem.offline);
    expect(a.saved.single.status, AddOnStatus.unsent);
    final code = a.saved.single.shortCode;
    counter.offline = false;
    expect(await Phone().send(), isNull); // a new page, the same storage
    expect(counter.requests.keys, [id(1)]);
    expect(counter.requests[id(1)]!['shortCode'], code);
  });

  test('saved, no answer, offline: pressing again finds our own request, never a second one', () async {
    counter.dropCreatesAfterSaving = 1;
    counter.dropCreatesBeforeSaving = 0;
    counter.dropRequestReads = 1;
    final a = Phone();
    // first POST saves then drops; the retry is refused (exists) and the read drops
    expect(await a.send(), AddOnProblem.offline);
    expect(await a.send(), isNull);
    expect(counter.requests.keys, [id(1)]);
    expect(a.saved.single.status, AddOnStatus.waiting);
  });

  test('changed items while an earlier send is unconfirmed: if it arrived, nothing more is sent yet', () async {
    counter.dropCreatesAfterSaving = 1;
    counter.dropRequestReads = 1;
    final a = Phone();
    expect(await a.send(const [chai]), AddOnProblem.offline);
    expect(await a.send(const [water]), AddOnProblem.earlierLanded);
    expect(counter.requests.keys, [id(1)]);
    expect(a.saved.single.status, AddOnStatus.waiting);
    expect(await a.send(const [water]), isNull);
    expect(counter.requests.keys, [id(1), id(2)]);
  });

  test('changed items while an earlier send never arrived: only the new ones go', () async {
    counter.offline = true;
    final a = Phone();
    await a.send(const [chai]);
    expect(await a.send(const [water]), AddOnProblem.offline, reason: 'the old one cannot be checked');
    counter.offline = false;
    expect(await a.send(const [water]), isNull);
    expect(counter.requests, hasLength(1));
    expect((counter.requests.values.single['lines'] as List).single['menuItemId'], 'water');
    expect(a.saved, hasLength(1));
  });

  test('addon_friend_took_number: a second phone gets the next number and never takes ours', () async {
    final a = Phone(), b = Phone(MemoryStore());
    await a.send(const [chai]);
    expect(await b.send(const [chai]), isNull);
    expect(counter.requests.keys, [id(1), id(2)]);
    expect(b.saved.single.requestId, id(2));
    expect(b.saved.single.shortCode, counter.requests[id(2)]!['shortCode']);
    expect(a.saved.single.requestId, id(1));
  });

  test('addon_friend_took_number: also after our own send was unsure', () async {
    counter.offline = true;
    final a = Phone();
    await a.send(const [chai]);
    counter.offline = false;
    await Phone(MemoryStore()).send(const [water]); // the friend takes _1
    expect(await a.send(const [chai]), isNull);
    expect(counter.requests.keys, [id(1), id(2)]);
    expect(a.saved.single.requestId, id(2));
  });

  test('addon_cap_reached_message: every number taken -> the cap answer, one WARN', () async {
    counter.linkChanges = {'maxAddOns': {'integerValue': '2'}};
    await Phone(MemoryStore()).send();
    await Phone(MemoryStore()).send();
    logs.clear();
    final c = Phone(MemoryStore());
    expect(await c.send(), AddOnProblem.capReached);
    await _settle();
    expect(counter.requests, hasLength(2));
    expect(c.saved, isEmpty);
    expect(createLogs().single['type'], 'WARN');
    expectNoSecrets();
  });

  test('numbers this phone already holds are not tried again', () async {
    final a = Phone();
    await a.send(const [chai]);
    counter.calls.clear();
    await a.send(const [water]);
    expect(counter.creates, [id(2)]);
  });

  test('a number freed by a dismiss is used again', () async {
    final a = Phone();
    await a.send(const [chai]);
    counter.requests.remove(id(1));
    records().put(a.saved.single.copyWith(status: AddOnStatus.notAdded));
    await a.send(const [water]);
    expect(counter.requests.keys, [id(1)]);
  });

  test('addon_switched_off_message: refused while the link still allows it', () async {
    counter.refuseCreates = true;
    final a = Phone();
    expect(await a.send(), AddOnProblem.notAvailable);
    await _settle();
    expect(counter.creates, [id(1)], reason: 'a real refusal is not tried on other numbers');
    expect(a.saved, isEmpty);
    expect(createLogs().single['type'], 'WARN');
    expectNoSecrets();
  });

  test('refused because the link meanwhile ended, or stopped taking items', () async {
    final a = Phone();
    final view = await linkRepoFor(counter).fetchOrderLink(kLinkId);
    counter.refuseCreates = true;
    counter.linkChanges = {'addOnsAllowed': {'booleanValue': false}};
    expect(await a.sendWith(view, const [chai]), AddOnProblem.notAvailable);
    counter.link = null;
    expect(await a.sendWith(view, const [chai]), AddOnProblem.ended);
    counter.link = 'valid';
    counter.linkChanges = {'addOnMaxLines': {'integerValue': '1'}};
    expect(await a.sendWith(view, const [chai, water]), AddOnProblem.tooManyLines);
    expect(counter.requests, isEmpty);
  });

  // [minutes]: how far the PHONE clock is ahead of the server's.
  for (final minutes in [-40, -12, -3, 4, 12, 40]) {
    for (final learned in [false, true]) {
      test('addon_clock_skew_safe: phone ${minutes}m ahead, wait 25 min, clock ${learned ? 'learned' : 'unknown'} before',
          () async {
        counter.linkChanges = {'addOnWaitMinutes': {'integerValue': '25'}};
        counter.serverAhead = Duration(minutes: -minutes);
        final a = Phone();
        // The add page always reads the café status just before sending.
        if (learned) await a.repo.fetchCafeOpen(kLinkId);
        expect(await a.send(), isNull);
        expect(counter.requests, hasLength(1));
        final expires = counter.requests[id(1)]!['expiresAt'] as DateTime;
        expect(expires.isAfter(counter.serverNow), isTrue);
        expect(expires.difference(counter.serverNow), lessThanOrEqualTo(const Duration(minutes: 30)));
        if (learned) {
          expect(expires.difference(counter.serverNow).inMinutes, closeTo(25, 1));
          expect(a.saved.single.expiresAt.difference(counter.serverNow).inMinutes, closeTo(25, 1));
          expect(counter.creates, [id(1)], reason: 'accepted at the first try');
        }
      });
    }
  }

  test('addon_clock_skew_safe: a clock already learned from the café read is applied to the first try', () async {
    counter.serverAhead = const Duration(minutes: 12);
    final a = Phone();
    await a.repo.fetchCafeOpen(kLinkId);
    expect(await a.send(), isNull);
    expect(counter.creates, [id(1)]);
  });

  test('addon_create_failure_logged: offline is one WARN, a server error one ERROR; never the id', () async {
    counter.offline = true;
    expect(await Phone().send(), AddOnProblem.offline);
    await _settle();
    expect(createLogs().single['type'], 'WARN');
    expect(createLogs().single['message'], contains('AbCd…'));
    expectNoSecrets();

    logs.clear();
    counter = FakeCounter()
      ..phoneNow = (() => phone)
      ..createError = 500;
    final b = Phone(MemoryStore());
    expect(await b.send(), AddOnProblem.failed);
    await _settle();
    expect(createLogs().single['type'], 'ERROR');
    expect(b.saved, isEmpty);
    expectNoSecrets();
  });
}
