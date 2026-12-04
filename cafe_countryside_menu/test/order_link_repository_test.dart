// phase25-pre C steps 1-2: reading a customer's order link over REST
// (03 C4, C5, U2, Z4, M9, T11) and what the model makes of it (money first).
import 'dart:async';

import 'package:cafe_countryside_menu/core/logging/client_log.dart';
import 'package:cafe_countryside_menu/features/order/data/order_link_repository.dart';
import 'package:cafe_countryside_menu/features/order/models/order_link_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/order_link_fixtures.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final logs = captureBugLogs();

  group('reading', () {
    test('one GET of businesses/{b}/orderLinks/{id}', () async {
      final client = ScriptedClient([linkReply('valid')]);
      final view = await linkRepo(client).fetchOrderLink(kLinkId);
      expect(client.requests, hasLength(1));
      expect(client.requests.single.method, 'GET');
      expect(client.requests.single.url.toString(),
          'https://firestore.googleapis.com/v1/projects/pos-project/databases/(default)/documents/businesses/why-not-cafe/orderLinks/$kLinkId?key=pos-key');
      expect(view.orderNumber, 105);
      await _settle();
      expect(logs, isEmpty);
    });

    test('the App Check token is attached when App Check is running', () async {
      final client = ScriptedClient([linkReply('valid')]);
      await linkRepo(client, appCheckStarted: true).fetchOrderLink(kLinkId);
      expect(client.requests.single.headers['X-Firebase-AppCheck'], 'tok');
    });

    test('link_read_without_token: App Check never started -> no token asked, no header, no log', () async {
      var asked = 0;
      final client = ScriptedClient([linkReply('valid')]);
      await linkRepo(client, token: () async {
        asked++;
        return 'tok';
      }).fetchOrderLink(kLinkId);
      expect(asked, 0);
      expect(client.requests.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
      await _settle();
      expect(logs, isEmpty);
    });

    test('link_read_without_token: a token that is missing, late or broken never stops the read', () async {
      for (final token in <Future<String?> Function()>[
        () async => null,
        () => Completer<String?>().future,
        () async => throw StateError('recaptcha blocked'),
      ]) {
        final client = ScriptedClient([linkReply('valid')]);
        final view = await linkRepo(client, appCheckStarted: true, token: token).fetchOrderLink(kLinkId);
        expect(view.orderNumber, 105);
        expect(client.requests.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
      }
    });
  });

  group('failures (each writes exactly one Bug Log, id masked)', () {
    Future<void> fails<T extends LinkFailure>(List<Object> script,
        {required String type,
        required int requests,
        String id = kLinkId,
        Duration? timeout,
        String source = 'OrderLink.page'}) async {
      final client = ScriptedClient(script);
      await expectLater(
          linkRepo(client, timeout: timeout ?? const Duration(seconds: 8)).fetchOrderLink(id), throwsA(isA<T>()));
      await _settle();
      expect(client.requests, hasLength(requests));
      expect(logs, hasLength(1), reason: logs.map(logText).join('\n---\n'));
      expect(logs.single['source'], source);
      expect(logs.single['type'], type);
      expect(logText(logs.single), isNot(contains(id)));
      expect(logText(logs.single), isNot(contains('pos-key')));
    }

    test('403 (expired, stopped or unknown) -> LinkEnded, WARN, no retry', () async {
      await fails<LinkEnded>([refusal(403)], type: 'WARN', requests: 1, source: 'OrderLink.ended');
      expect(logs.single['message'], contains('AbCd…'));
    });

    test('404 -> LinkEnded too: expired is never told apart from unknown', () async {
      await fails<LinkEnded>([refusal(404, 'NOT_FOUND', 'Document ".../orderLinks/$kLinkId" not found.')],
          type: 'WARN', requests: 1, source: 'OrderLink.ended');
    });

    test('network down twice -> one retry, then LinkOffline, WARN', () async {
      final url = Uri.parse('https://x/orderLinks/$kLinkId?key=pos-key');
      await fails<LinkOffline>([http.ClientException('Failed to fetch', url)], type: 'WARN', requests: 2);
    });

    test('no answer in time -> LinkOffline, no second wait', () async {
      await fails<LinkOffline>([Completer<http.Response>().future],
          type: 'WARN', requests: 1, timeout: const Duration(milliseconds: 20));
    });

    test('any other status -> LinkUnexpected, ERROR, no retry', () async {
      await fails<LinkUnexpected>([refusal(500, 'INTERNAL', 'boom at orderLinks/$kLinkId')], type: 'ERROR', requests: 1);
    });

    test('a reply that cannot be read -> LinkUnexpected, ERROR', () async {
      await fails<LinkUnexpected>([http.Response('<html>nope</html>', 200)], type: 'ERROR', requests: 1);
    });

    test('a document missing its money fields is not shown with invented zeros', () async {
      final broken = linkFixture('valid').replaceFirst('"totalPaise"', '"somethingElse"');
      await fails<LinkUnexpected>([http.Response.bytes(utf8Bytes(broken), 200)], type: 'ERROR', requests: 1);
    });

    test('a line that cannot be read is not silently dropped', () async {
      final broken = linkFixture('valid').replaceFirst('"qty"', '"quantity"');
      await fails<LinkUnexpected>([http.Response.bytes(utf8Bytes(broken), 200)], type: 'ERROR', requests: 1);
    });

    test('an id that is not a link id never reaches the network', () async {
      await fails<LinkEnded>([linkReply('valid')],
          type: 'WARN', requests: 0, id: '../customerOrderRequests/AbCdEf1234567890GhIj', source: 'OrderLink.ended');
    });

    test('a link cut short in a message is still masked', () async {
      await fails<LinkEnded>([linkReply('valid')], type: 'WARN', requests: 0, id: 'AbCdEf123456789', source: 'OrderLink.ended');
    });

    // Review C finding 1: anonymous Bug Logs have 3 ids per source and half
    // hour, so routine "ended" reads must not share them with real errors.
    test('any number of ended links leave the error log ids free', () async {
      final ids = <String>[];
      debugClientLogs = ClientLogRepository(gate: LogGate(), currentUser: () => null, setDoc: (id, data) async => ids.add(id));
      for (var i = 10; i < 22; i++) {
        await expectLater(linkRepo(ScriptedClient([refusal(403)])).fetchOrderLink('Ab${i}1234567890GhIjKlMn'),
            throwsA(isA<LinkEnded>()));
      }
      await expectLater(
          linkRepo(ScriptedClient([refusal(500, 'INTERNAL', 'boom')])).fetchOrderLink(kLinkId), throwsA(isA<LinkUnexpected>()));
      await _settle();
      expect(ids.last, startsWith('OrderLink.page~'));
      expect(ids.take(ids.length - 1), everyElement(startsWith('OrderLink.ended~')));
    });

    test('a retry that works is shown and leaves one WARN', () async {
      final client = ScriptedClient([http.ClientException('Load failed'), linkReply('valid')]);
      expect((await linkRepo(client).fetchOrderLink(kLinkId)).orderNumber, 105);
      await _settle();
      expect(client.requests, hasLength(2));
      expect(logs.single['type'], 'WARN');
      expect(logs.single['message'], contains('recovered'));
      expect(logText(logs.single), isNot(contains(kLinkId)));
    });
  });

  group('model', () {
    Future<OrderLinkView> view(String name) => linkRepo(ScriptedClient([linkReply(name)])).fetchOrderLink(kLinkId);

    test('page_shows_all_lines_of_order: every line, by seq, cancelled kept and marked', () async {
      final v = await view('valid');
      expect(v.lines.map((l) => l.name), ['Veg Burger', 'French Fries', 'Cold Coffee']);
      expect(v.lines.map((l) => l.cancelled), [false, false, true]);
      expect(v.lines.map((l) => l.delivered), [true, false, false]);
      expect(v.lines.first.linePaise, 12000);
      expect(v.tableNumber, '5');
      expect(v.firstName, 'Ravi');
      expect(v.expiresAt.toUtc(), DateTime.utc(2026, 12, 4, 12));
    });

    test('paid with nothing owing: no amount to pay', () async {
      final v = await view('valid');
      expect(v.unpaidPaise, 0);
      expect(v.balancePaise, 0);
    });

    test('paid with an add-on balance: only the balance is owing', () async {
      final v = await view('balance');
      expect(v.balancePaise, 12000);
      expect(v.unpaidPaise, 0);
    });

    test('not paid yet: the whole total is owing, once', () async {
      final v = await view('unpaid');
      expect(v.unpaidPaise, 17950);
      expect(v.balancePaise, 0);
    });

    test('an unpaid order that also carries a balance still asks for one amount (the total)', () async {
      final v = OrderLinkView.fromFields({
        'orderNumber': 1, 'lines': <String, dynamic>{}, 'discountPaise': 0, 'totalPaise': 30000,
        'balanceDuePaise': 12000, 'paid': false, 'closed': false, 'showPrices': true,
        'expiresAt': DateTime.utc(2026, 12, 4),
      }, fetchedAt: DateTime.utc(2026, 12, 4));
      expect(v.unpaidPaise, 30000);
      expect(v.balancePaise, 0);
    });

    test('rupees are never rounded', () {
      expect(formatPaise(12000), '₹120');
      expect(formatPaise(5950), '₹59.50');
      expect(formatPaise(5), '₹0.05');
      expect(formatPaise(0), '₹0');
    });

    test('link_id_masked_in_logs: 4 characters at most', () {
      expect(maskLinkId(kLinkId), 'AbCd…');
      expect(maskLinkIdsIn('boom at orderLinks/$kLinkId: no', kLinkId), 'boom at orderLinks/AbCd…: no');
      expect(maskLinkIdsIn('another ZZZZZZZZZZ1111111111ab here', kLinkId), 'another ZZZZ… here');
    });
  });
}
