// Shared by the order link tests (phase25-pre C).
import 'dart:convert';
import 'dart:io';

import 'package:cafe_countryside_menu/core/logging/client_log.dart';
import 'package:cafe_countryside_menu/core/logging/app_log.dart' as app_log;
import 'package:cafe_countryside_menu/features/order/data/order_link_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// 24 characters, the length billing gives a link id.
const kLinkId = 'AbCdEf1234567890GhIjKl12';

String linkFixture(String name) => File('test/fixtures/order_link_$name.json').readAsStringSync();

http.Response linkReply(String name) => http.Response(linkFixture(name), 200, headers: {'content-type': 'application/json'});

http.Response refusal(int code, [String status = 'PERMISSION_DENIED', String? message]) => http.Response(
    jsonEncode({
      'error': {'code': code, 'status': status, 'message': message ?? 'Missing or insufficient permissions.'}
    }),
    code);

/// A client that answers from a script: each entry is a Response or an error to
/// throw; the last entry repeats.
class ScriptedClient extends http.BaseClient {
  ScriptedClient(this.script);
  List<Object> script;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final next = script[(requests.length - 1).clamp(0, script.length - 1)];
    if (next is Future<http.Response>) {
      final r = await next;
      return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: r.headers);
    }
    if (next is! http.Response) throw next;
    return http.StreamedResponse(Stream.value(next.bodyBytes), next.statusCode, headers: next.headers);
  }
}

OrderLinkRepository linkRepo(
  ScriptedClient client, {
  bool appCheckStarted = false,
  Future<String?> Function()? token,
  Duration timeout = const Duration(seconds: 8),
}) =>
    OrderLinkRepository(
      posProjectId: 'pos-project',
      posWebApiKey: 'pos-key',
      businessId: 'why-not-cafe',
      client: client,
      appCheckStarted: () => appCheckStarted,
      token: token ?? () async => 'tok',
      retryDelay: Duration.zero,
      readTokenWait: const Duration(milliseconds: 20),
      timeout: timeout,
    );

/// Collects every Bug Log written while a test runs.
List<Map<String, dynamic>> captureBugLogs() {
  final logs = <Map<String, dynamic>>[];
  setUp(() {
    logs.clear();
    app_log.Breadcrumbs.clear();
    debugClientLogs = ClientLogRepository(
      gate: LogGate(),
      currentUser: () => null,
      setDoc: (id, data) async => logs.add(data),
    );
  });
  tearDown(() => debugClientLogs = null);
  return logs;
}

/// Everything a log carries as text.
String logText(Map<String, dynamic> log) => log.values.whereType<String>().join('\n');

List<int> utf8Bytes(String s) => utf8.encode(s);
