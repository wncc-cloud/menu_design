// SKIP_APP_CHECK (local testing against dev only): no token, no header; a normal
// build still sends the header. Fake http client, no Firebase.
import 'dart:convert';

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

void main() {
  test('skipAppCheck: the order is created with NO X-Firebase-AppCheck header', () async {
    final seen = <http.Request>[];
    final repo = OrderRequestRepository(
      posProjectId: 'why-not-cafe-dev',
      posWebApiKey: 'k',
      businessId: 'why-not-cafe',
      skipAppCheck: true,
      client: MockClient((req) async {
        seen.add(req);
        return http.Response(jsonEncode({'name': 'projects/p/databases/(default)/documents/businesses/b/customerOrderRequests/abc'}), 200);
      }),
      retryDelay: Duration.zero,
    );
    final id = await repo.createRequest(payload());
    expect(id, isNotEmpty);
    expect(seen, hasLength(1));
    expect(seen.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
    expect(seen.single.url.host, 'firestore.googleapis.com', reason: 'still the real dev project');
    expect(seen.single.url.path, contains('/projects/why-not-cafe-dev/'));
  });

  test('skipAppCheck: reading the cafe status also sends no header', () async {
    final seen = <http.Request>[];
    final repo = OrderRequestRepository(
      posProjectId: 'why-not-cafe-dev',
      posWebApiKey: 'k',
      businessId: 'why-not-cafe',
      skipAppCheck: true,
      client: MockClient((req) async {
        seen.add(req);
        return http.Response(jsonEncode({'fields': {'open': {'booleanValue': true}}}), 200);
      }),
    );
    expect(await repo.fetchCafeOpen(), isTrue);
    expect(seen.single.headers.containsKey('X-Firebase-AppCheck'), isFalse);
  });

  test('local emulator mode still sends its own test token (unchanged)', () async {
    final seen = <http.Request>[];
    final repo = OrderRequestRepository(
      posProjectId: 'p',
      posWebApiKey: 'k',
      businessId: 'b',
      useLocalEmulator: true,
      client: MockClient((req) async {
        seen.add(req);
        return http.Response(jsonEncode({'name': 'x/customerOrderRequests/abc'}), 200);
      }),
      retryDelay: Duration.zero,
    );
    await repo.createRequest(payload());
    expect(seen.single.headers['X-Firebase-AppCheck'], 'local-emulator-test-token');
  });
}
