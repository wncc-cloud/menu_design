// phase25-pre C step 6 (03 C9, G16): "See my order" on the status page of a
// menu order, only once the link can really be read.

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/data/order_request_repository.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_status_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_request_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

class _Orders extends OrderRequestRepository {
  _Orders(this.replies) : super(posProjectId: 't', posWebApiKey: 't', businessId: 't');
  final List<Map<String, dynamic>> replies;
  int polls = 0;
  @override
  Future<Map<String, dynamic>?> getRequest(String requestId) async => replies[(polls++).clamp(0, replies.length - 1)];
}

Map<String, dynamic> _request({int? number, Object? linkId}) => {
      'shortCode': 'B449',
      'expiresAt': DateTime.now().add(const Duration(minutes: 3)),
      'linkedOrderNumber': number,
      'orderLinkId': ?linkId,
    };

Future<ScriptedClient> _pump(WidgetTester tester, _Orders orders, List<Object> linkScript) async {
  final client = ScriptedClient(linkScript);
  tester.view.physicalSize = const Size(500, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      orderRequestRepositoryProvider.overrideWithValue(orders),
      orderLinkRepositoryProvider.overrideWithValue(linkRepo(client)),
      cafeOverride(),
      localStoreProvider.overrideWithValue(MemoryStore()),
    ],
    child: MaterialApp.router(
      routerConfig: GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const OrderStatusPage(requestId: 'req1')),
        GoRoute(path: '/o/:id', builder: (_, s) => Text('LINK ${s.pathParameters['id']}')),
      ]),
    ),
  ));
  await _settle(tester);
  return client;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Disposes the page so its countdown timer ends with the test.
Future<void> _close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

final _button = find.byKey(const Key('see-my-order'));

void main() {
  captureBugLogs();

  testWidgets('status_page_link_button: confirmed with a readable link -> one read, button opens it', (tester) async {
    final client = await _pump(tester, _Orders([_request(number: 105, linkId: kLinkId)]), [linkReply('valid')]);
    expect(client.requests, hasLength(1));
    expect(client.requests.single.url.path, endsWith('/orderLinks/$kLinkId'));
    expect(find.text('मेरा ऑर्डर देखें · See my order'), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    expect(client.requests, hasLength(1));
    await tester.tap(_button);
    await _settle(tester);
    expect(find.text('LINK $kLinkId'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('the link is looked for only after the order number appears', (tester) async {
    final orders = _Orders([_request(linkId: kLinkId), _request(number: 105, linkId: kLinkId)]);
    final client = await _pump(tester, orders, [linkReply('valid')]);
    expect(client.requests, isEmpty);
    await tester.pump(const Duration(seconds: 31));
    await _settle(tester);
    expect(client.requests, hasLength(1));
    expect(_button, findsOneWidget);
    await _close(tester);
  });

  testWidgets('status_page_link_retry: not there yet -> one retry after 5 s -> button', (tester) async {
    final client = await _pump(tester, _Orders([_request(number: 105, linkId: kLinkId)]), [refusal(403), linkReply('valid')]);
    expect(client.requests, hasLength(1));
    expect(_button, findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(client.requests, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    expect(client.requests, hasLength(2));
    expect(_button, findsOneWidget);
    await _close(tester);
  });

  testWidgets('status_page_link_retry: still not there -> nothing shown, no third try', (tester) async {
    final client = await _pump(tester, _Orders([_request(number: 105, linkId: kLinkId)]), [refusal(403)]);
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
    await tester.pump(const Duration(minutes: 5));
    expect(client.requests, hasLength(2));
    expect(_button, findsNothing);
    expect(find.text('Order confirmed!'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('leaving before the retry cancels it', (tester) async {
    final client = await _pump(tester, _Orders([_request(number: 105, linkId: kLinkId)]), [refusal(403)]);
    await _close(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(client.requests, hasLength(1));
  });

  testWidgets('no link id on the request (links off, old order): no read, no button', (tester) async {
    for (final id in <Object?>[null, '', 42]) {
      final client = await _pump(tester, _Orders([_request(number: 105, linkId: id)]), [linkReply('valid')]);
      expect(client.requests, isEmpty, reason: '$id');
      expect(_button, findsNothing);
      expect(find.text('Order confirmed!'), findsOneWidget);
      await _close(tester);
    }
  });
}
