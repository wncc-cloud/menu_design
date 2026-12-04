/// phase25-pre C — plain-http read of the counter project's
/// `businesses/{businessId}/orderLinks/{linkId}`, the same REST pattern as
/// `order_request_repository.dart`. One GET per call: no SDK, no listener.
///
/// App Check is fail-open here (P36): the page never waits long for a token and
/// never asks for one on an `/o/` start, where App Check is not started at all.
///
/// Every failure writes exactly one Bug Log, with the link id masked.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/logging/client_log.dart';
import '../../../core/services/pos_app_check_service.dart';
import '../models/order_link_view.dart';
import 'order_link_log_sources.dart';
import 'order_request_repository.dart' show decodeFirestoreValue, describeRestFailure;

sealed class LinkFailure implements Exception {
  const LinkFailure();
}

/// Expired, stopped, cancelled or unknown: deliberately one answer (C4).
class LinkEnded extends LinkFailure {
  const LinkEnded();
}

/// No network, or no answer in time.
class LinkOffline extends LinkFailure {
  const LinkOffline();
}

/// Anything else: a server error or a reply this app cannot read.
class LinkUnexpected extends LinkFailure {
  const LinkUnexpected();
}

class OrderLinkRepository {
  final String posProjectId;
  final String posWebApiKey;
  final String businessId;

  /// Local testing only, see [OrderRequestRepository].
  final bool useLocalEmulator;
  final bool skipAppCheck;

  /// Tests inject these; real builds leave them null.
  final http.Client? client;
  final bool Function()? appCheckStarted;
  final Future<String?> Function()? token;

  /// The longest the read waits for an App Check token before going without.
  final Duration readTokenWait;
  final Duration timeout;

  /// Wait before the single retry after a network drop.
  final Duration retryDelay;

  const OrderLinkRepository({
    required this.posProjectId,
    required this.posWebApiKey,
    required this.businessId,
    this.useLocalEmulator = false,
    this.skipAppCheck = false,
    this.client,
    this.appCheckStarted,
    this.token,
    this.readTokenWait = const Duration(seconds: 1),
    this.timeout = const Duration(seconds: 8),
    this.retryDelay = const Duration(milliseconds: 1500),
  });

  Uri _uri(String linkId) => Uri.parse(
        useLocalEmulator
            ? 'http://127.0.0.1:8080/v1/projects/demo-why-not-cafe/databases/(default)/documents/'
                'businesses/$businessId/orderLinks/$linkId'
            : 'https://firestore.googleapis.com/v1/projects/$posProjectId/databases/(default)/'
                'documents/businesses/$businessId/orderLinks/$linkId?key=$posWebApiKey',
      );

  /// One read of the link. Throws a [LinkFailure] and nothing else.
  Future<OrderLinkView> fetchOrderLink(String linkId) async {
    if (!isUsableLinkId(linkId)) {
      _warn(linkId, 'not a link id', 'check', 'length=${linkId.length}', source: orderLinkEndedSource);
      throw const LinkEnded();
    }
    final headers = await _headers(linkId);

    var dropped = '';
    for (var attempt = 1; attempt <= 2; attempt++) {
      final http.Response response;
      try {
        response = await _get(_uri(linkId), headers).timeout(timeout);
      } on TimeoutException catch (e, st) {
        // Already waited the whole allowance: the customer gets Retry instead.
        _warn(linkId, 'no answer', 'read', 'timeout after ${timeout.inMilliseconds} ms', error: e, stack: st);
        throw const LinkOffline();
      } on http.ClientException catch (e, st) {
        // e.message only: the whole exception prints the URL (key and link id).
        dropped = e.message;
        if (attempt == 1) {
          await Future<void>.delayed(retryDelay);
          continue;
        }
        _warn(linkId, 'network error', 'read', dropped, stack: st);
        throw const LinkOffline();
      } catch (e, st) {
        _error(linkId, 'read failed', 'read', '${e.runtimeType}: $e', st);
        throw const LinkUnexpected();
      }

      if (response.statusCode == 200) {
        final view = _parse(linkId, response);
        if (attempt == 2) _warn(linkId, 'recovered by retry', 'read', 'first try: $dropped', orderNumber: view.orderNumber);
        return view;
      }
      if (response.statusCode == 403 || response.statusCode == 404) {
        // Expected for an expired or stopped link. The status and message stay
        // in the log so a refusing rule or App Check can still be seen.
        _warn(linkId, 'link ended', 'read', describeRestFailure(response), source: orderLinkEndedSource);
        throw const LinkEnded();
      }
      _error(linkId, 'HTTP ${response.statusCode}', 'read', describeRestFailure(response), StackTrace.current);
      throw const LinkUnexpected();
    }
    throw const LinkOffline(); // not reached: the second drop throws above
  }

  OrderLinkView _parse(String linkId, http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final fields = (json['fields'] as Map<String, dynamic>).map(
        (key, value) => MapEntry(key, decodeFirestoreValue(value as Map<String, dynamic>)),
      );
      return OrderLinkView.fromFields(fields, fetchedAt: DateTime.now());
    } catch (e, st) {
      // Our own FormatException names a field; anything else may quote the body
      // (names, items), so only its type is kept.
      final why = e is FormatException && e.message.startsWith('order link') ? e.message : '${e.runtimeType}';
      _error(linkId, 'unreadable reply', 'parse', why, st);
      throw const LinkUnexpected();
    }
  }

  Future<Map<String, String>> _headers(String linkId) async {
    if (skipAppCheck || useLocalEmulator) return const {};
    // Nothing started (an /o/ start): there is no token to wait for.
    if (!(appCheckStarted ?? () => PosAppCheckService.hasStarted)()) return const {};
    try {
      // Re-typed on purpose: an injected future may be of a non-null type, and
      // then `onTimeout: () => null` would throw.
      Future<String?> ask() async => await (token ?? PosAppCheckService.getToken)();
      final value = await ask().timeout(readTokenWait, onTimeout: () => null);
      return value == null || value.isEmpty ? const {} : {'X-Firebase-AppCheck': value};
    } catch (e, st) {
      _warn(linkId, 'no App Check token', 'token', '${e.runtimeType}: $e', stack: st);
      return const {};
    }
  }

  Future<http.Response> _get(Uri uri, Map<String, String> headers) =>
      client != null ? client!.get(uri, headers: headers) : http.get(uri, headers: headers);

  String _context(String linkId, String step, String detail, int? orderNumber) => maskLinkIdsIn(
        'link=${maskLinkId(linkId)} step=$step${orderNumber == null ? '' : ' orderNumber=$orderNumber'} $detail',
        linkId,
      );

  void _warn(String linkId, String what, String step, String detail,
      {Object? error, StackTrace? stack, int? orderNumber, String source = orderLinkPageSource}) {
    // `what` is a fixed phrase: the raw exception never reaches the log.
    logClientWarn(source, what, stackTrace: stack, message: '$what [${_context(linkId, step, detail, orderNumber)}]');
  }

  void _error(String linkId, String what, String step, String detail, StackTrace stack) {
    logClientError(orderLinkPageSource, what, stackTrace: stack, message: '$what [${_context(linkId, step, detail, null)}]');
  }
}
