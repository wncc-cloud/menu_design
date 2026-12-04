// Shared by the "add items from the link" tests (phase25-pre D2): a stand-in
// for the counter project that behaves like its rules where the app depends on
// them (document ids are create-once, expiresAt within 30 min of SERVER time).
import 'dart:convert';

import 'package:cafe_countryside_menu/features/order/data/order_link_addon_repository.dart';
import 'package:cafe_countryside_menu/features/order/data/order_link_repository.dart';
import 'package:cafe_countryside_menu/features/order/data/order_request_repository.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_addon_repository_provider.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:http/http.dart' as http;

import 'order_link_fixtures.dart';

class FakeCounter extends http.BaseClient {
  FakeCounter({this.cafeOpen = true, this.link = 'valid'});

  /// Null = `public/cafeStatus` is not published.
  bool? cafeOpen;

  /// Fixture name of the link; null = the link is refused (ended).
  String? link;

  /// Top-level link fields replaced (typed Firestore values).
  Map<String, Object> linkChanges = {};

  /// Request documents by id: decoded field maps.
  final Map<String, Map<String, dynamic>> requests = {};

  /// True = every create is refused (add-ons switched off in billing).
  bool refuseCreates = false;

  /// Every create answers with this status (a server fault).
  int? createError;

  /// Server clock minus phone clock.
  Duration serverAhead = Duration.zero;
  DateTime Function() phoneNow = DateTime.now;

  /// Network faults, consumed one per matching call.
  int dropCreatesBeforeSaving = 0;
  int dropCreatesAfterSaving = 0;
  int dropRequestReads = 0;
  bool offline = false;

  /// Set to hold creates back until completed.
  Future<void>? createGate;

  /// Holds a request read's ANSWER back: it still says what was true when asked.
  Future<void>? readGate;

  final List<String> calls = [];
  List<String> get creates => [for (final c in calls) if (c.startsWith('POST ')) c.substring(5)];
  int count(String prefix) => calls.where((c) => c.startsWith(prefix)).length;

  DateTime get serverNow => phoneNow().toUtc().add(serverAhead);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final r = await _answer(request as http.Request);
    return http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode, headers: r.headers);
  }

  Map<String, String> get _headers => {'content-type': 'application/json; charset=utf-8', 'date': httpDate(serverNow)};

  http.Response _json(Object body, [int code = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: _headers);

  http.Response _refuse(int code, [String status = 'PERMISSION_DENIED']) => _json({
        'error': {'code': code, 'status': status, 'message': 'Missing or insufficient permissions.'}
      }, code);

  Future<http.Response> _answer(http.Request request) async {
    final path = request.url.path;
    final name = path.split('/').last;
    final what = path.contains('/orderLinks/')
        ? 'link'
        : path.endsWith('/cafeStatus')
            ? 'cafe'
            : 'request';
    if (request.method == 'POST') {
      final id = request.url.queryParameters['documentId']!;
      calls.add('POST $id');
      if (createGate != null) await createGate;
      if (offline) throw http.ClientException('Failed to fetch');
      if (dropCreatesBeforeSaving > 0) {
        dropCreatesBeforeSaving--;
        throw http.ClientException('Failed to fetch');
      }
      if (createError != null) return _refuse(createError!, 'INTERNAL');
      if (requests.containsKey(id)) return _refuse(409, 'ALREADY_EXISTS');
      final fields = (jsonDecode(request.body) as Map<String, dynamic>)['fields'] as Map<String, dynamic>;
      final data = {for (final e in fields.entries) e.key: decodeFirestoreValue(e.value as Map<String, dynamic>)};
      final expires = data['expiresAt'] as DateTime;
      if (refuseCreates || expires.isBefore(serverNow) || expires.isAfter(serverNow.add(const Duration(minutes: 30)))) {
        return _refuse(403);
      }
      requests[id] = data;
      if (dropCreatesAfterSaving > 0) {
        dropCreatesAfterSaving--;
        throw http.ClientException('Failed to fetch');
      }
      return _json({'name': 'projects/p/databases/(default)/documents/businesses/why-not-cafe/customerOrderRequests/$id'});
    }
    calls.add('GET $what $name');
    if (offline) throw http.ClientException('Failed to fetch');
    if (what == 'cafe') {
      return cafeOpen == null
          ? _refuse(404, 'NOT_FOUND')
          : _json({
              'fields': {
                'open': {'booleanValue': cafeOpen}
              }
            });
    }
    if (what == 'link') {
      if (link == null) return _refuse(403);
      final doc = jsonDecode(linkFixture(link!)) as Map<String, dynamic>;
      (doc['fields'] as Map<String, dynamic>).addAll(linkChanges);
      return _json(doc);
    }
    if (dropRequestReads > 0) {
      dropRequestReads--;
      throw http.ClientException('Failed to fetch');
    }
    final data = requests[name];
    if (readGate != null) await readGate;
    if (data == null) return _refuse(404, 'NOT_FOUND');
    return _json({'fields': {for (final e in data.entries) e.key: encodeFirestoreValue(e.value)}});
  }
}

/// `Mon, 09 Nov 2026 11:10:37 GMT`.
String httpDate(DateTime t) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final u = t.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${days[u.weekday - 1]}, ${two(u.day)} ${months[u.month - 1]} ${u.year} '
      '${two(u.hour)}:${two(u.minute)}:${two(u.second)} GMT';
}

OrderLinkAddOnRepository addOnRepo(http.Client client, {DateTime Function()? now}) => OrderLinkAddOnRepository(
      posProjectId: 'pos-project',
      posWebApiKey: 'pos-key',
      businessId: 'why-not-cafe',
      client: client,
      appCheckStarted: () => false,
      retryDelay: Duration.zero,
      timeout: const Duration(seconds: 8),
      now: now,
    );

/// For tests of the link page that are not about adding items: the café status
/// is answered here, apart from the client whose link reads they count.
Override cafeOverride([bool open = true]) =>
    orderLinkAddOnRepositoryProvider.overrideWithValue(addOnRepo(FakeCounter(cafeOpen: open)));

/// The link repository over the same fake counter.
OrderLinkRepository linkRepoFor(http.Client client) => OrderLinkRepository(
      posProjectId: 'pos-project',
      posWebApiKey: 'pos-key',
      businessId: 'why-not-cafe',
      client: client,
      appCheckStarted: () => false,
      retryDelay: Duration.zero,
    );
