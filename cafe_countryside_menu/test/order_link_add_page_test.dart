// phase25-pre D2 step 11 (03 C3, A1, A6, D6, D7, T6, T7, Y3): the "Add items"
// button and page. The menu cart is never touched.
import 'dart:async';

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/pos_app_check_service.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/menu/models/item_model.dart';
import 'package:cafe_countryside_menu/features/menu/models/menu_snapshot_model.dart';
import 'package:cafe_countryside_menu/features/menu/models/section_model.dart';
import 'package:cafe_countryside_menu/features/order/models/cart_line.dart';
import 'package:cafe_countryside_menu/features/order/models/order_link_addon.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_add_page.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/cart_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_add_page_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_cart.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_repository_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_sender.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

const tea = ItemModel(id: 'tea', sectionId: 's1', name: 'Masala Chai', price: 70);
const water = ItemModel(id: 'water', sectionId: 's1', name: 'Water', price: 20, requiresKitchen: false);
const soup = ItemModel(id: 'soup', sectionId: 's1', name: 'Soup', price: 90, available: false);
const fries = ItemModel(id: 'fries', sectionId: 's1', name: 'Fries', price: 150);

MenuSnapshotModel menuOf(List<ItemModel> items) => MenuSnapshotModel(
    sections: const [SectionModel(id: 's1', name: 'Snacks', sortOrder: 0)], items: items);

class RecordingSender implements OrderLinkAddOnSender {
  final List<List<OrderCartLine>> sent = [];
  AddOnProblem? answer;

  @override
  Future<AddOnProblem?> send(String linkId, view, List<OrderCartLine> lines) async {
    sent.add(lines);
    return answer;
  }
}

late FakeCounter counter;
late MemoryStore local, session;
late RecordingSender sender;
late List<ItemModel> menu;
late GoRouter router;
late ProviderContainer app;

/// Set to hold the fresh menu read back (a weak signal).
Completer<void>? menuGate;

Future<ProviderContainer> pump(WidgetTester tester,
    {String? at, Size size = const Size(480, 1800), double scale = 1, bool realSender = false}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  router = GoRouter(initialLocation: at ?? orderLinkAddLocation(kLinkId), routes: [orderLinkRoute, orderLinkAddRoute]);
  final c = app = ProviderContainer(overrides: [
    orderLinkRepositoryProvider.overrideWithValue(linkRepoFor(counter)),
    orderLinkAddOnRepositoryProvider.overrideWithValue(addOnRepo(counter)),
    localStoreProvider.overrideWithValue(local),
    sessionStoreProvider.overrideWithValue(session),
    if (!realSender) orderLinkAddOnSenderProvider.overrideWithValue(sender),
    addOnMenuFetchProvider.overrideWithValue(() async {
      await menuGate?.future;
      return menuOf(menu);
    }),
  ]);
  addTearDown(c.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    ),
  ));
  await settle(tester);
  return c;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await settle(tester);
}

bool enabled(WidgetTester tester, String key) {
  final w = tester.widget(find.byKey(Key(key)));
  return w is IconButton ? w.onPressed != null : (w as ButtonStyleButton).onPressed != null;
}

/// Leaves the page, the app stays: no cooldown or poll timer may outlive it.
Future<void> leave(WidgetTester tester) async {
  await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const SizedBox()));
  await tester.pump(const Duration(seconds: 5));
}

Map<String, Object> boolField(bool v) => {'booleanValue': v};
Map<String, Object> intField(int v) => {'integerValue': '$v'};

void main() {
  final logs = captureBugLogs();
  setUp(() {
    counter = FakeCounter();
    local = MemoryStore();
    session = MemoryStore();
    sender = RecordingSender();
    menu = [tea, water, soup, fries];
    menuGate = null;
  });

  group('the button on the order page', () {
    testWidgets('page_closed_shows_add_items: a paid, delivered, closed order still offers it', (tester) async {
      counter.link = 'closed';
      await pump(tester, at: orderLinkLocation(kLinkId));
      expect(find.byKey(const Key('link-closed')), findsOneWidget);
      expect(find.byKey(const Key('link-add-items')), findsOneWidget);
      expect(counter.count('GET link'), 1);
      expect(counter.count('GET cafe'), 1);
      await tap(tester, 'link-add-items');
      expect(find.byKey(const Key('addon-menu')), findsOneWidget);
      expect(router.state.uri.path, '/o/$kLinkId/add');
      await leave(tester);
    });

    testWidgets('addon_hidden_when_cafe_closed: no button, "The café is closed"', (tester) async {
      counter.cafeOpen = false;
      await pump(tester, at: orderLinkLocation(kLinkId));
      expect(find.byKey(const Key('link-add-items')), findsNothing);
      expect(find.byKey(const Key('link-cafe-closed')), findsOneWidget);
      expect(find.textContaining('The café is closed'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('café status unknown counts as open', (tester) async {
      counter.cafeOpen = null;
      await pump(tester, at: orderLinkLocation(kLinkId));
      expect(find.byKey(const Key('link-add-items')), findsOneWidget);
      expect(logs, isEmpty);
      await leave(tester);
    });

    testWidgets('add-ons off for this order: no button and the café status is not read', (tester) async {
      counter.linkChanges = {'addOnsAllowed': boolField(false)};
      await pump(tester, at: orderLinkLocation(kLinkId));
      expect(find.byKey(const Key('link-add-items')), findsNothing);
      expect(find.byKey(const Key('link-cafe-closed')), findsNothing);
      expect(counter.count('GET cafe'), 0);
      await leave(tester);
    });

    testWidgets('Refresh reads the link and the café once more; a café that closed hides the button', (tester) async {
      await pump(tester, at: orderLinkLocation(kLinkId));
      counter.cafeOpen = false;
      await tester.ensureVisible(find.byKey(const Key('link-refresh')));
      await tap(tester, 'link-refresh');
      expect(counter.count('GET link'), 2);
      expect(counter.count('GET cafe'), 2);
      expect(find.byKey(const Key('link-add-items')), findsNothing);
      expect(find.byKey(const Key('link-cafe-closed')), findsOneWidget);
      await leave(tester);
    });
  });

  group('the add items page', () {
    testWidgets('says which order, how it is paid and who confirms prices', (tester) async {
      await pump(tester);
      expect(find.textContaining('Added to order #105, paid at the counter'), findsOneWidget);
      expect(find.textContaining('Prices are confirmed by the café'), findsOneWidget);
      expect(find.text('Masala Chai'), findsOneWidget);
      expect(counter.count('GET link'), 1);
      expect(counter.count('GET cafe'), 1);
      await leave(tester);
    });

    testWidgets('addon_hidden_when_cafe_closed: opened directly while closed, nothing can be chosen', (tester) async {
      counter.cafeOpen = false;
      await pump(tester);
      expect(find.byKey(const Key('addon-cafe-closed')), findsOneWidget);
      expect(find.byKey(const Key('addon-menu')), findsNothing);
      expect(find.byKey(const Key('addon-send')), findsNothing);
      await leave(tester);
    });

    testWidgets('add-ons off, link ended and no internet each have their own screen', (tester) async {
      counter.linkChanges = {'addOnsAllowed': boolField(false)};
      await pump(tester);
      expect(find.byKey(const Key('addon-not-available')), findsOneWidget);
      await leave(tester);
      counter = FakeCounter(link: null);
      await pump(tester);
      expect(find.byKey(const Key('addon-ended')), findsOneWidget);
      await leave(tester);
      counter = FakeCounter()..offline = true;
      await pump(tester);
      expect(find.byKey(const Key('addon-offline')), findsOneWidget);
      counter.offline = false;
      await tap(tester, 'addon-retry');
      expect(find.byKey(const Key('addon-menu')), findsOneWidget);
      await leave(tester);
    });

    testWidgets('addon_cart_isolated_from_menu_cart: both carts keep to themselves', (tester) async {
      session.write('cart', 'x');
      final c = await pump(tester);
      c.listen(cartProvider, (_, _) {});
      c.read(cartProvider.notifier).addItem(fries);
      final menuCart = session.read('cart');
      await tap(tester, 'addon-plus-tea');
      await tap(tester, 'addon-plus-tea');
      await tap(tester, 'addon-plus-water');
      expect(c.read(cartProvider).map((l) => '${l.menuItemId}x${l.quantity}'), ['friesx1']);
      expect(c.read(orderLinkAddOnCartProvider(kLinkId)).map((l) => '${l.menuItemId}x${l.quantity}'),
          ['teax2', 'waterx1']);
      expect(find.byKey(const Key('addon-qty-fries')), findsNothing);
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(sender.sent.single.map((l) => l.menuItemId), ['tea', 'water']);
      expect(c.read(orderLinkAddOnCartProvider(kLinkId)), isEmpty);
      expect(session.read('cart'), menuCart);
      await leave(tester);
    });

    testWidgets('the chosen items survive a reload of the tab', (tester) async {
      await pump(tester);
      await tap(tester, 'addon-plus-tea');
      await leave(tester);
      await pump(tester);
      expect(find.byKey(const Key('addon-qty-tea')), findsOneWidget);
      await leave(tester);
    });

    testWidgets('addon_unavailable_item: shown, never selectable', (tester) async {
      await pump(tester);
      expect(find.textContaining('Not available now'), findsOneWidget);
      expect(enabled(tester, 'addon-plus-soup'), isFalse);
      await leave(tester);
    });

    testWidgets('addon_line_cap: no more different items than the link allows; quantity still grows', (tester) async {
      counter.linkChanges = {'addOnMaxLines': intField(2)};
      final c = await pump(tester);
      await tap(tester, 'addon-plus-tea');
      await tap(tester, 'addon-plus-water');
      expect(enabled(tester, 'addon-plus-fries'), isFalse);
      expect(enabled(tester, 'addon-plus-tea'), isTrue);
      expect(find.textContaining('Up to 2 different items'), findsOneWidget);
      expect(c.read(orderLinkAddOnCartProvider(kLinkId).notifier).add(fries, maxLines: 2), isFalse);
      await leave(tester);
    });

    testWidgets('addon_line_cap: a longer saved list is refused at Send', (tester) async {
      counter.linkChanges = {'addOnMaxLines': intField(1)};
      final c = await pump(tester);
      c.read(orderLinkAddOnCartProvider(kLinkId).notifier).replaceAll(
          [OrderCartLine.fromItem(tea), OrderCartLine.fromItem(water)]);
      await settle(tester);
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(sender.sent, isEmpty);
      expect(find.byKey(const Key('addon-problem')), findsOneWidget);
      await leave(tester);
    });

    testWidgets('addon_revalidates_menu: a new price is shown and asked about before sending', (tester) async {
      await pump(tester);
      await tap(tester, 'addon-plus-tea');
      await tap(tester, 'addon-plus-fries');
      menu = [const ItemModel(id: 'tea', sectionId: 's1', name: 'Masala Chai', price: 80), water, soup,
        const ItemModel(id: 'fries', sectionId: 's1', name: 'Fries', price: 150, available: false)];
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(find.byKey(const Key('addon-changed')), findsOneWidget);
      expect(find.textContaining('Masala Chai is now ₹80 (was ₹70)'), findsOneWidget);
      expect(find.textContaining('Fries is no longer available'), findsOneWidget);
      expect(sender.sent, isEmpty);
      await tap(tester, 'addon-confirm-send');
      expect(sender.sent.single.map((l) => '${l.menuItemId}@${l.unitPricePaise}'), ['tea@8000']);
      await leave(tester);
    });

    testWidgets('addon_revalidates_menu: saying Back sends nothing; nothing left says so', (tester) async {
      await pump(tester);
      await tap(tester, 'addon-plus-tea');
      menu = [water];
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(find.textContaining('The items you chose are no longer available'), findsOneWidget);
      expect(sender.sent, isEmpty);
      await leave(tester);
    });

    testWidgets('café closed between opening and Send: nothing is sent', (tester) async {
      await pump(tester);
      await tap(tester, 'addon-plus-tea');
      counter.cafeOpen = false;
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(sender.sent, isEmpty);
      expect(find.byKey(const Key('addon-cafe-closed')), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a problem keeps the chosen items', (tester) async {
      sender.answer = AddOnProblem.offline;
      final c = await pump(tester);
      await tap(tester, 'addon-plus-tea');
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(find.textContaining('it will not be sent twice'), findsOneWidget);
      expect(c.read(orderLinkAddOnCartProvider(kLinkId)), hasLength(1));
      expect(router.state.uri.path, '/o/$kLinkId/add');
      await leave(tester);
    });

    testWidgets('narrow phone with large text: no overflow, with items and a problem shown', (tester) async {
      sender.answer = AddOnProblem.capReached;
      await pump(tester, size: const Size(320, 640), scale: 1.6);
      await tester.scrollUntilVisible(find.byKey(const Key('addon-plus-tea')), 80,
          scrollable: find.descendant(of: find.byKey(const Key('addon-menu')), matching: find.byType(Scrollable)).first);
      await tester.ensureVisible(find.byKey(const Key('addon-plus-tea')));
      await settle(tester);
      await tap(tester, 'addon-plus-tea');
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      expect(tester.takeException(), isNull);
      await leave(tester);
    });
  });

  group('sending from the page', () {
    Future<void> choose(WidgetTester tester) async {
      await pump(tester, realSender: true);
      await tap(tester, 'addon-plus-tea');
    }

    Future<void> send(WidgetTester tester) async {
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
    }

    testWidgets('addon_double_tap_idempotent: Send pressed twice, and again while sending: one request', (tester) async {
      final gate = Completer<void>();
      counter.createGate = gate.future;
      await choose(tester);
      await tester.tap(find.byKey(const Key('addon-send')));
      await tester.tap(find.byKey(const Key('addon-send')), warnIfMissed: false);
      await settle(tester);
      expect(find.byKey(const Key('addon-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const Key('addon-confirm-send')));
      await settle(tester);
      expect(enabled(tester, 'addon-send'), isFalse, reason: 'disabled while sending');
      expect(enabled(tester, 'addon-plus-tea'), isFalse, reason: 'the list cannot change under the send');
      await tester.tap(find.byKey(const Key('addon-send')), warnIfMissed: false);
      await settle(tester);
      expect(find.byKey(const Key('addon-confirm')), findsNothing);
      gate.complete();
      await settle(tester);
      expect(counter.requests.keys, ['${kLinkId}_1']);
      expect(router.state.uri.path, '/o/$kLinkId', reason: 'back to the order, where its status is shown');
      await leave(tester);
    });

    // Found in the real browser: the second tap closed the page under the
    // dialog too, which left a blank screen.
    for (final button in ['addon-confirm-send', 'addon-confirm-back']) {
      testWidgets('addon_double_tap_idempotent: two taps on $button close only the dialog', (tester) async {
        await choose(tester);
        await tap(tester, 'addon-send');
        // Called twice as a screen reader's activation does it: touches are
        // ignored while the dialog closes, this path is not.
        final pressed = tester.widget<ButtonStyleButton>(find.byKey(Key(button))).onPressed!;
        pressed();
        pressed();
        await settle(tester);
        await settle(tester);
        expect(tester.takeException(), isNull);
        final sends = button == 'addon-confirm-send';
        expect(router.state.uri.path, sends ? '/o/$kLinkId' : '/o/$kLinkId/add');
        expect(find.byKey(Key(sends ? 'link-refresh' : 'addon-menu')), findsOneWidget);
        expect(counter.creates, hasLength(sends ? 1 : 0));
        await leave(tester);
      });
    }

    testWidgets('addon_double_tap_idempotent: two submits in the same moment', (tester) async {
      final c = await pump(tester, realSender: true);
      await tap(tester, 'addon-plus-tea');
      final page = c.read(orderLinkAddPageProvider(kLinkId).notifier);
      final both = [page.submit(), page.submit()];
      await settle(tester);
      final results = await Future.wait(both);
      expect(results.whereType<AddSubmitSent>(), hasLength(1));
      expect(results.whereType<AddSubmitNothing>(), hasLength(1));
      expect(counter.creates, hasLength(1));
      await leave(tester);
    });

    testWidgets('leaving the page while it is sending still records the request', (tester) async {
      final gate = Completer<void>();
      counter.createGate = gate.future;
      await choose(tester);
      await send(tester);
      await tap(tester, 'addon-back');
      gate.complete();
      await settle(tester);
      expect(counter.requests, hasLength(1));
      expect(AddOnRecordStore(local, kLinkId).read().single.status, AddOnStatus.waiting);
      expect(session.read(addOnCartKey(kLinkId)), isNull, reason: 'sent items are not offered again');
      await leave(tester);
    });

    testWidgets('the whole trip: order page -> Add items -> Send -> back on the order, which shows it waiting',
        (tester) async {
      await pump(tester, at: orderLinkLocation(kLinkId), realSender: true);
      for (var n = 1; n <= 2; n++) {
        await tester.ensureVisible(find.byKey(const Key('link-add-items')));
        await tap(tester, 'link-add-items');
        await tap(tester, n == 1 ? 'addon-plus-tea' : 'addon-plus-water');
        await send(tester);
        expect(router.state.uri.path, '/o/$kLinkId');
        expect(find.byKey(Key('addon-status-$n')), findsOneWidget, reason: 'request $n');
      }
      expect(find.textContaining('Waiting for the cashier'), findsNWidgets(2));
      await leave(tester);
    });

    testWidgets('addon_switched_off_message', (tester) async {
      counter.refuseCreates = true;
      await choose(tester);
      await send(tester);
      expect(find.textContaining('Adding items is not available right now. Please ask at the counter.'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('addon_cap_reached_message: says to order at the counter, not that requests wait', (tester) async {
      counter.linkChanges = {'maxAddOns': intField(1)};
      counter.requests['${kLinkId}_1'] = {'shortCode': 'ZZZZ', 'addOnLinkId': kLinkId};
      await choose(tester);
      await send(tester);
      expect(find.textContaining("This link can't take more requests. Please order at the counter."), findsOneWidget);
      expect(find.textContaining('waiting'), findsNothing);
      await leave(tester);
    });
  });

  // A request that reached the café although the phone never heard so: the
  // background status check may find that out at any moment.
  group('addon_retry_after_drop_same_id: found out while Send is pressed again', () {
    const id = '${kLinkId}_1';
    const chosenTea = '[{"menuItemId":"tea","name":"Masala Chai","unitPricePaise":7000,"quantity":1}]';

    /// The add page after "we could not confirm it was sent": the first status
    /// look failed too, so the next one is due in 60 s; 56 of them have passed.
    Future<void> unconfirmed(WidgetTester tester, {String cart = chosenTea}) async {
      final now = DateTime.now().toUtc();
      final expires = now.add(const Duration(minutes: 10));
      AddOnRecordStore(local, kLinkId).put(AddOnRecord(
          requestId: id,
          shortCode: 'AB23',
          contentHash: 'tea*1',
          orderNumber: 105,
          summary: 'Masala Chai × 1',
          status: AddOnStatus.unsent,
          expiresAt: expires,
          savedAt: now));
      counter.requests[id] = {
        'shortCode': 'AB23',
        'addOnLinkId': kLinkId,
        'status': 'PENDING',
        'expiresAt': expires,
        'linkedOrderNumber': null,
      };
      session.write(addOnCartKey(kLinkId), cart);
      counter.dropRequestReads = 1;
      await pump(tester, realSender: true);
      await tester.pump(const Duration(seconds: 56));
      await settle(tester);
    }

    testWidgets('during the café and menu reads: still one request', (tester) async {
      await unconfirmed(tester);
      final gate = Completer<void>();
      menuGate = gate;
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      await tester.pump(const Duration(seconds: 6)); // the status look is due
      await settle(tester);
      gate.complete();
      await settle(tester);
      expect(counter.requests.keys, [id]);
      expect(router.state.uri.path, '/o/$kLinkId', reason: 'it is with the café');
      expect(session.read(addOnCartKey(kLinkId)), isNull);
      await leave(tester);
    });

    testWidgets('while the confirm dialog is open: Send still answers, with one request', (tester) async {
      await unconfirmed(tester);
      await tap(tester, 'addon-send');
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      await tap(tester, 'addon-confirm-send');
      expect(counter.requests.keys, [id]);
      expect(router.state.uri.path, '/o/$kLinkId');
      await leave(tester);
    });

    testWidgets('with other items chosen: the customer is told first, nothing more is sent', (tester) async {
      await unconfirmed(tester, cart: chosenTea.replaceFirst('"quantity":1', '"quantity":3'));
      final gate = Completer<void>();
      menuGate = gate;
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      gate.complete();
      await settle(tester);
      expect(counter.requests.keys, [id]);
      expect(find.textContaining('Your earlier request did reach the café'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('leaving the page during the reads: still one request', (tester) async {
      await unconfirmed(tester);
      final gate = Completer<void>();
      menuGate = gate;
      await tap(tester, 'addon-send');
      await tap(tester, 'addon-confirm-send');
      await tap(tester, 'addon-back');
      await tester.pump(const Duration(seconds: 1)); // the page is gone
      await settle(tester);
      expect(find.byKey(const Key('addon-menu')), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      gate.complete();
      await settle(tester);
      expect(counter.requests.keys, [id]);
      expect(AddOnRecordStore(local, kLinkId).read().single.status, AddOnStatus.waiting);
      await leave(tester);
    });

    testWidgets('leaving with the dialog open does not stop the status check', (tester) async {
      await unconfirmed(tester);
      await tap(tester, 'addon-send');
      router.go(orderLinkLocation(kLinkId));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.byKey(const Key('addon-menu')), findsNothing);
      expect(find.byKey(const Key('addon-confirm')), findsNothing);
      await tester.pump(const Duration(seconds: 61));
      await settle(tester);
      expect(AddOnRecordStore(local, kLinkId).read().single.status, AddOnStatus.waiting);
      await leave(tester);
    });

    testWidgets('found before Send is pressed: the page says why the items are gone', (tester) async {
      await unconfirmed(tester);
      await tester.pump(const Duration(seconds: 6));
      await settle(tester);
      expect(session.read(addOnCartKey(kLinkId)), isNull);
      expect(find.textContaining('Your request did reach the café'), findsOneWidget);
      await tap(tester, 'addon-plus-tea');
      expect(find.textContaining('Your request did reach the café'), findsNothing);
      await leave(tester);
    });
  });

  test('an /o/ tab never started App Check, so asking for a token is silent', () async {
    PosAppCheckService.debugReset();
    await PosAppCheckService.activateForStartUrl(Uri.parse('https://x/o/$kLinkId/add'));
    expect(PosAppCheckService.isOrderLinkUrl(Uri.parse('https://x/o/$kLinkId/add')), isTrue);
    expect(await PosAppCheckService.getToken(), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(logs, isEmpty);
    PosAppCheckService.debugReset();
  });

  group('layout on a small phone', () {
    for (final size in const [Size(320, 568), Size(360, 640), Size(390, 844)]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()}: "Add items" is on screen without scrolling', (tester) async {
        await pump(tester, at: orderLinkLocation(kLinkId), size: size);
        final button = find.byKey(const Key('link-add-items'));
        expect(find.text('Want something more? Order it from here'), findsOneWidget);
        final before = tester.getTopLeft(button).dy;
        expect(tester.getBottomLeft(button).dy, lessThan(size.height / 2), reason: 'in the top half');
        await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -400));
        await tester.pump();
        expect(tester.getTopLeft(button).dy, before, reason: 'pinned: scrolling does not move it');
        expect(tester.takeException(), isNull);
        await leave(tester);
      });

      testWidgets('${size.width.toInt()}x${size.height.toInt()}: the confirm box says the café decides, in both languages',
          (tester) async {
        await pump(tester, size: size);
        await tap(tester, 'addon-plus-tea');
        await tap(tester, 'addon-send');
        expect(find.text('The cashier checks it first. Your order is confirmed only after the cashier says yes.'), findsOneWidget);
        expect(find.text('पहले कैशियर देखेंगे। उनके हाँ कहने पर ही आपका ऑर्डर पक्का होगा।'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tap(tester, 'addon-confirm-back');
        await leave(tester);
      });
    }
  });

}
