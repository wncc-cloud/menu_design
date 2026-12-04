// phase25-pre C step 4 (03 C7, N2, N3, M9): the link is a secret. Its route is
// not indexed, sends no referrer, and its id never reaches a Bug Log.
import 'dart:convert';
import 'dart:io';

import 'package:cafe_countryside_menu/core/logging/client_log.dart';
import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

void main() {
  final logs = captureBugLogs();

  test('url_masks_link_id: /o/<id> becomes /o/:id, whatever its length', () {
    expect(sanitiseAppUrl(Uri.parse('https://x.web.app/o/$kLinkId')), '/o/:id');
    expect(sanitiseAppUrl(Uri.parse('https://x.web.app/o/abc123')), '/o/:id');
    expect(sanitiseAppUrl(Uri.parse('https://x.web.app/o/$kLinkId?x=1#y')), '/o/:id');
    expect(sanitiseAppUrl(Uri.parse('https://x.web.app/offers/today')), '/offers/today');
  });

  test('link_id_masked_in_logs: a link path inside any logged text is masked', () async {
    logClientError('FlutterError', 'x',
        message: 'failed on https://x.web.app/o/$kLinkId and businesses/b/orderLinks/$kLinkId',
        stackTrace: StackTrace.fromString('at /o/$kLinkId'));
    await Future<void>.delayed(Duration.zero);
    expect(logText(logs.single), isNot(contains(kLinkId)));
    expect(logs.single['message'], contains('/o/AbCd…'));
    expect(logs.single['message'], contains('orderLinks/AbCd…'));
    expect(logs.single['breadcrumbs'] ?? '', isNot(contains(kLinkId)));
  });

  test('link_route_headers_configured: firebase.json sets noindex and no-referrer on /o/**', () {
    final hosting = (jsonDecode(File('firebase.json').readAsStringSync()) as Map)['hosting'] as Map;
    final entry = (hosting['headers'] as List).cast<Map>().singleWhere((h) => h['source'] == '/o/**');
    final headers = {for (final h in (entry['headers'] as List).cast<Map>()) h['key']: h['value']};
    expect(headers['X-Robots-Tag'], 'noindex');
    expect(headers['Referrer-Policy'], 'no-referrer');
    expect(headers['Cache-Control'], 'no-cache');
    // The page itself is served by the catch-all rewrite.
    expect((hosting['rewrites'] as List).cast<Map>().any((r) => r['source'] == '**'), isTrue);
  });

  test('page_meta_headers: index.html adds the same two metas on /o/ only, before anything is fetched', () {
    final html = File('web/index.html').readAsStringSync();
    final script = html.indexOf("location.pathname.indexOf('/o/') === 0");
    expect(script, greaterThan(0));
    expect(html, contains("['robots', 'noindex']"));
    expect(html, contains("['referrer', 'no-referrer']"));
    expect(script, lessThan(html.indexOf('<script src=')));
    expect(script, lessThan(html.indexOf('<link ')));
    expect(html, isNot(contains('<meta name="robots"')), reason: 'the menu itself stays indexable');
  });

  test('the app router has the link route, outside the admin guard', () {
    final router = File('lib/router.dart').readAsStringSync();
    expect(router, contains('orderLinkRoute,'));
    expect(orderLinkPath, '/o/:linkId');
    expect(orderLinkPath.startsWith('/admin'), isFalse);
    expect(orderLinkLocation(kLinkId), '/o/$kLinkId');
  });

  testWidgets('a deep link opens the page for that id', (tester) async {
    final client = ScriptedClient([linkReply('valid')]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        orderLinkRepositoryProvider.overrideWithValue(linkRepo(client)),
        cafeOverride(),
        localStoreProvider.overrideWithValue(MemoryStore()),
      ],
      child: MaterialApp.router(
          routerConfig: GoRouter(initialLocation: orderLinkLocation(kLinkId), routes: [orderLinkRoute])),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(client.requests.single.url.path, endsWith('/orderLinks/$kLinkId'));
    expect(find.text('#105'), findsOneWidget);
  });
}
