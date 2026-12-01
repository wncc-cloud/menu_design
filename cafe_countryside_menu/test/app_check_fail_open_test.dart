// Spark-only rule (plan/phase1c.md N.5, owner decision 2026-11-17): a missing App
// Check token must never stop an order while the server does not enforce App
// Check. These tests run with NO Firebase, so PosAppCheckService.getToken()
// returns null, exactly like a phone whose reCAPTCHA check failed or whose free
// monthly allowance ran out (HTTP 429).
import 'dart:convert';

import 'package:cafe_countryside_menu/core/services/pos_app_check_service.dart';
import 'package:cafe_countryside_menu/features/order/data/order_request_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> payload() {
  final n = DateTime.now();
  return {
    'shortCode': '1234',
    'customerName': 'Rahul',
    'customerPhone': '9876543210',
    'tableNumber': '',
    'orderNotes': '',
    'lines': [
      {'menuItemId': 'm1', 'name': 'Pizza', 'unitPricePaise': 30000, 'quantity': 1}
    ],
    'status': 'PENDING',
    'createdAt': n,
    'expiresAt': n.add(const Duration(minutes: 3)),
    'claimedAt': null,
    'claimedBy': null,
    'linkedOrderId': null,
    'linkedOrderNumber': null,
  };
}

OrderRequestRepository repo(
  List<http.Request> seen,
  http.Response Function(http.Request) reply, {
  bool appCheckRequired = false,
  Duration tokenWait = const Duration(seconds: 3),
  Duration readTokenWait = const Duration(seconds: 1),
}) =>
    OrderRequestRepository(
      posProjectId: 'why-not-cafe-prod',
      posWebApiKey: 'k',
      businessId: 'why-not-cafe',
      appCheckRequired: appCheckRequired,
      tokenWait: tokenWait,
      readTokenWait: readTokenWait,
      client: MockClient((req) async {
        seen.add(req);
        return reply(req);
      }),
      retryDelay: Duration.zero,
    );

http.Response created() => http.Response(
    jsonEncode({'name': 'projects/p/databases/(default)/documents/businesses/b/customerOrderRequests/abc'}), 200);

void main() {
  test('no token + not enforced: the order is still created, without the App Check header', () async {
    final seen = <http.Request>[];
    final id = await repo(seen, (_) => created()).createRequest(payload());
    expect(id, isNotEmpty);
    expect(seen, hasLength(1), reason: 'one POST, no extra tries');
    expect(seen.single.method, 'POST');
    expect(seen.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
    expect(seen.single.url.path, contains('/projects/why-not-cafe-prod/'));
  });

  test('no token + not enforced: the cafe status is still read', () async {
    final seen = <http.Request>[];
    final open = await repo(seen, (_) => http.Response(jsonEncode({'fields': {'open': {'booleanValue': false}}}), 200))
        .fetchCafeOpen();
    expect(open, isFalse, reason: 'the closed strip keeps working');
    expect(seen.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
  });

  test('no token + not enforced: the order status can still be polled', () async {
    final seen = <http.Request>[];
    final fields = await repo(
      seen,
      (_) => http.Response(
          jsonEncode({'fields': {'status': {'stringValue': 'CLAIMED'}, 'linkedOrderNumber': {'integerValue': '42'}}}), 200),
    ).getRequest('abc');
    expect(fields, isNotNull);
    expect(fields!['status'], 'CLAIMED');
    expect(seen.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
  });

  test('no token + not enforced, and the server later refuses (403): a clean, retry-able error, not a hang', () async {
    final seen = <http.Request>[];
    await expectLater(
      repo(seen, (_) => http.Response('{"error":{"status":"PERMISSION_DENIED"}}', 403)).createRequest(payload()),
      throwsA(isA<OrderRequestException>()),
    );
    expect(seen, hasLength(1), reason: 'a plain 403 without a clock skew is not retried');
  });

  test('enforced build (APP_CHECK_ENFORCED): the old fail-closed rule is back, and nothing is sent', () async {
    final seen = <http.Request>[];
    await expectLater(
      repo(seen, (_) => created(), appCheckRequired: true).createRequest(payload()),
      throwsA(isA<AppCheckTokenException>()),
    );
    expect(seen, isEmpty, reason: 'no request goes out without a token when enforced');
  });

  test('enforced build: the status poll and the cafe status also need the token (cafe status stays "unknown")', () async {
    final seen = <http.Request>[];
    final r = repo(seen, (_) => created(), appCheckRequired: true);
    expect(await r.fetchCafeOpen(), isNull);
    await expectLater(r.getRequest('abc'), throwsA(isA<AppCheckTokenException>()));
    expect(seen, isEmpty);
  });

  group('token never arrives (activation stuck): the wait is short when not enforced', () {
    setUp(PosAppCheckService.debugMarkPending); // activation "pending" forever, like a stalled reCAPTCHA
    tearDown(PosAppCheckService.debugReset);

    test('the order goes out after tokenWait, not after the long App Check waits (5 s / 8 s)', () async {
      final seen = <http.Request>[];
      final sw = Stopwatch()..start();
      final id = await repo(seen, (_) => created(), tokenWait: const Duration(milliseconds: 50))
          .createRequest(payload())
          .timeout(const Duration(seconds: 2));
      expect(id, isNotEmpty);
      expect(seen.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('the cafe status read and the order status poll wait only readTokenWait', () async {
      final seen = <http.Request>[];
      final r = repo(
        seen,
        (_) => http.Response(jsonEncode({'fields': {'open': {'booleanValue': true}}}), 200),
        readTokenWait: const Duration(milliseconds: 50),
      );
      expect(await r.fetchCafeOpen().timeout(const Duration(seconds: 2)), isTrue);
      expect(await r.getRequest('abc').timeout(const Duration(seconds: 2)), isNotNull);
      expect(seen, hasLength(2));
    });
  });

  test('a token that exists is still sent (emulator test token path unchanged)', () async {
    final seen = <http.Request>[];
    final r = OrderRequestRepository(
      posProjectId: 'p',
      posWebApiKey: 'k',
      businessId: 'b',
      useLocalEmulator: true,
      client: MockClient((req) async {
        seen.add(req);
        return created();
      }),
      retryDelay: Duration.zero,
    );
    await r.createRequest(payload());
    expect(seen.single.headers['X-Firebase-AppCheck'], 'local-emulator-test-token');
  });
}
