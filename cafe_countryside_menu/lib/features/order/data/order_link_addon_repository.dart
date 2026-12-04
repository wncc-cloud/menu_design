/// phase25-pre D2 — everything "Add items" says to the counter project, over the
/// same plain-http REST pattern as the other order calls. No SDK, no listener.
///
/// App Check is fail-open and is never started from an order link (P48): a
/// token is attached only when this tab already has App Check running.
///
/// Every failure is logged, with ids masked.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/logging/client_log.dart';
import '../../../core/services/pos_app_check_service.dart';
import '../models/order_link_view.dart';
import 'order_link_log_sources.dart';
import 'order_request_repository.dart' show describeRestFailure, serverOffsetOf;

class OrderLinkAddOnRepository {
  final String posProjectId;
  final String posWebApiKey;
  final String businessId;

  /// Local testing only, see `OrderRequestRepository`.
  final bool useLocalEmulator;
  final bool skipAppCheck;

  /// Tests inject these; real builds leave them null.
  final http.Client? client;
  final bool Function()? appCheckStarted;
  final Future<String?> Function()? token;

  final Duration tokenWait;
  final Duration timeout;

  /// Wait before the single retry after a network drop.
  final Duration retryDelay;
  final DateTime Function() now;

  /// Server minus phone clock, from the newest reply seen.
  Duration serverOffset = Duration.zero;

  OrderLinkAddOnRepository({
    required this.posProjectId,
    required this.posWebApiKey,
    required this.businessId,
    this.useLocalEmulator = false,
    this.skipAppCheck = false,
    this.client,
    this.appCheckStarted,
    this.token,
    this.tokenWait = const Duration(seconds: 3),
    this.timeout = const Duration(seconds: 8),
    this.retryDelay = const Duration(milliseconds: 1500),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  /// The time by the server's clock, as far as it is known.
  DateTime serverNow() => now().add(serverOffset);

  Uri _uri(String path, [Map<String, String> query = const {}]) {
    final base = useLocalEmulator
        ? 'http://127.0.0.1:8080/v1/projects/demo-why-not-cafe/databases/(default)/documents/businesses/$businessId/$path'
        : 'https://firestore.googleapis.com/v1/projects/$posProjectId/databases/(default)/documents/businesses/$businessId/$path';
    final all = {...query, if (!useLocalEmulator) 'key': posWebApiKey};
    final uri = Uri.parse(base);
    return all.isEmpty ? uri : uri.replace(queryParameters: all);
  }

  Future<Map<String, String>> _headers(String linkId) async {
    if (skipAppCheck || useLocalEmulator) return const {};
    // Nothing started (an /o/ start): there is no token to wait for.
    if (!(appCheckStarted ?? () => PosAppCheckService.hasStarted)()) return const {};
    try {
      // Re-typed on purpose: an injected future may be of a non-null type.
      Future<String?> ask() async => await (token ?? PosAppCheckService.getToken)();
      final value = await ask().timeout(tokenWait, onTimeout: () => null);
      return value == null || value.isEmpty ? const {} : {'X-Firebase-AppCheck': value};
    } catch (e, st) {
      _warn(orderLinkAddOnCreateSource, linkId, 'no App Check token', 'token', '${e.runtimeType}', st);
      return const {};
    }
  }

  void _noteServerClock(http.Response r) {
    final offset = serverOffsetOf(r, deviceNow: now().toUtc());
    if (offset != null) serverOffset = offset;
  }

  Future<http.Response> _get(Uri uri, Map<String, String> headers) async {
    final r = await (client != null ? client!.get(uri, headers: headers) : http.get(uri, headers: headers))
        .timeout(timeout);
    _noteServerClock(r);
    return r;
  }

  /// The counter's `public/cafeStatus.open` (P24). Null = unknown (not
  /// published, or any failure), which callers treat as open: an outage of this
  /// one read must never block ordering, and the cashier decides anyway.
  Future<bool?> fetchCafeOpen(String linkId) async {
    final headers = await _headers(linkId);
    try {
      final r = await _get(_uri('public/cafeStatus'), headers);
      if (r.statusCode == 404) return null; // not published yet
      if (r.statusCode != 200) {
        _warn('OrderRequest.fetchCafeOpen', linkId, 'café status refused', 'cafe', describeRestFailure(r));
        return null;
      }
      final fields = (jsonDecode(r.body) as Map<String, dynamic>)['fields'];
      final open = fields is Map ? fields['open'] : null;
      final value = open is Map ? open['booleanValue'] : null;
      return value is bool ? value : null;
    } catch (e, st) {
      _warn('OrderRequest.fetchCafeOpen', linkId, 'café status unreadable', 'cafe', _why(e), st);
      return null;
    }
  }

  /// Only the reason: a raw exception prints the URL (key and ids).
  String _why(Object e) => e is http.ClientException ? e.message : '${e.runtimeType}';

  void _warn(String source, String linkId, String what, String step, String detail, [StackTrace? stack]) {
    logClientWarn(source, what,
        stackTrace: stack,
        message: maskLinkIdsIn('$what [link=${maskLinkId(linkId)} step=$step $detail]', linkId));
  }
}
