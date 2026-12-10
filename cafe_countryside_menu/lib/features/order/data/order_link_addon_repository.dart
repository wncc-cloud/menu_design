/// phase25-pre D2 — everything "Add items" says to the counter project, over the
/// same plain-http REST pattern as the other order calls. No SDK, no listener.
///
/// App Check is fail-open and is never started from an order link (P48): a
/// token is attached only when this tab already has App Check running.
///
/// Every failure is logged, with ids masked.
library;

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../../core/logging/client_log.dart';
import '../../../core/services/pos_app_check_service.dart';
import '../models/cart_line.dart';
import '../models/order_link_addon.dart';
import '../models/order_link_view.dart';
import 'order_link_log_sources.dart';
import 'order_link_repository.dart' show LinkEnded, LinkFailure;
import 'order_request_repository.dart'
    show OrderRequestRepository, decodeFirestoreValue, describeRestFailure, encodeFirestoreValue, serverOffsetOf;

/// What one read of a request document found; [data] null = no such document.
class AddOnLookup {
  final Map<String, dynamic>? data;
  const AddOnLookup(this.data);

  /// Whether the stored request is the one [record] describes.
  bool isOurs(String linkId, AddOnRecord record) =>
      data != null && data!['shortCode'] == record.shortCode && data!['addOnLinkId'] == linkId;
}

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

  /// One read of a request document. Null = could not find out (logged, unless
  /// [quiet] because the caller has already logged this failure).
  Future<AddOnLookup?> lookup(String linkId, String requestId,
      {String source = orderLinkAddOnCreateSource, bool quiet = false}) async {
    final headers = await _headers(linkId);
    try {
      final r = await _get(_uri('customerOrderRequests/$requestId'), headers);
      if (r.statusCode == 404) return const AddOnLookup(null);
      if (r.statusCode != 200) {
        if (!quiet) _warn(source, linkId, 'request read refused', 'read', describeRestFailure(r));
        return null;
      }
      final fields = (jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>)['fields'] as Map<String, dynamic>;
      return AddOnLookup({
        for (final e in fields.entries) e.key: decodeFirestoreValue(e.value as Map<String, dynamic>),
      });
    } catch (e, st) {
      if (!quiet) _warn(source, linkId, 'request read failed', 'read', _why(e), st);
      return null;
    }
  }

  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String newShortCode([Random? random]) {
    final r = random ?? Random.secure();
    return List.generate(4, (_) => _codeAlphabet[r.nextInt(_codeAlphabet.length)]).join();
  }

  /// Sends [lines] as ONE add-on request (`<linkId>_<n>`, P10, P47). Null = the
  /// café has it. Safe to call again after any failure, from this page, a
  /// reloaded one or a second tab: the same items reuse the same unsent id and
  /// code, so they can only ever be one request.
  Future<AddOnProblem?> createAddOnRequest({
    required String linkId,
    required OrderLinkView view,
    required List<OrderCartLine> lines,
    required AddOnRecordStore records,
    required Future<OrderLinkView> Function() rereadLink,
  }) async {
    if (lines.isEmpty || lines.length > view.addOnMaxLines) return AddOnProblem.tooManyLines;
    final hash = addOnContentHash(lines);

    // Different items while an earlier send is unconfirmed: find out first, or
    // the customer could end up with both without knowing.
    for (final old in records.read().where((r) => !r.confirmed && r.contentHash != hash)) {
      final found = await lookup(linkId, old.requestId);
      if (found == null) return AddOnProblem.offline;
      if (!found.isOurs(linkId, old)) {
        records.remove(old);
      } else if (_rememberStored(records, old, found)) {
        return AddOnProblem.earlierLanded;
      }
    }

    final saved = records.read();
    final unsent = saved.where((r) => !r.confirmed && r.contentHash == hash).firstOrNull;
    // Numbers this phone knows are in use (a dismissed one is free again).
    final held = {for (final r in saved) if (r.confirmed && r.status != AddOnStatus.notAdded) r.number};
    final numbers = [
      ?unsent?.number,
      for (var n = 1; n <= view.maxAddOns; n++)
        if (n != unsent?.number && !held.contains(n)) n,
    ];

    for (final n in numbers) {
      final requestId = '${linkId}_$n';
      final created = serverNow();
      var record = AddOnRecord(
        requestId: requestId,
        shortCode: n == unsent?.number ? unsent!.shortCode : newShortCode(),
        contentHash: hash,
        orderNumber: view.orderNumber,
        summary: addOnSummary(lines),
        status: AddOnStatus.unsent,
        expiresAt: created.toUtc().add(Duration(minutes: view.addOnWaitMinutes)),
        savedAt: now().toUtc(),
      );
      // Stored BEFORE the try (P47): a reload in the middle can still ask.
      records.put(record);
      final sent = await _post(linkId, record, view, lines);
      record = record.copyWith(expiresAt: sent.expiresAt);
      void arrived() => records.put(record.copyWith(status: AddOnStatus.waiting));

      final status = sent.status;
      if (status == 200) {
        arrived();
        return null;
      }
      if (status == null) {
        // Both tries dropped (logged). One of them might still have landed.
        final found = await lookup(linkId, requestId, quiet: true);
        if (found != null && found.isOurs(linkId, record)) {
          if (_rememberStored(records, record, found)) return null;
          continue; // an earlier send that ran out: this one needs a new number
        }
        records.put(record);
        return AddOnProblem.offline;
      }
      if (status == 403 || status == 409) {
        final found = await lookup(linkId, requestId);
        if (found == null) {
          records.put(record);
          return AddOnProblem.offline;
        }
        if (found.isOurs(linkId, record)) {
          if (_rememberStored(records, record, found)) return null; // an earlier try of ours had landed
          continue; // it landed, but ran out unclaimed: send again under a new number
        }
        records.remove(record);
        if (found.data != null) continue; // somebody else has this number (G13)
        return _whyRefused(linkId, view, lines, sent.story, rereadLink);
      }
      _error(linkId, 'add-on request rejected', 'send', sent.story);
      final found = await lookup(linkId, requestId, quiet: true);
      if (found == null) {
        records.put(record);
      } else if (found.isOurs(linkId, record)) {
        if (_rememberStored(records, record, found)) return null;
      } else {
        records.remove(record);
      }
      return AddOnProblem.failed;
    }
    _warn(orderLinkAddOnCreateSource, linkId, 'no free request number', 'cap', 'max=${view.maxAddOns}');
    return AddOnProblem.capReached;
  }

  /// Remembers what [found], our own stored request, is by now. False: it ran
  /// out with nobody claiming it, so the café has nothing to act on.
  bool _rememberStored(AddOnRecordStore records, AddOnRecord record, AddOnLookup found) {
    final stored = followAddOn(record, found.data, serverNow())!;
    records.put(stored);
    return stored.status != AddOnStatus.expired;
  }

  /// One create, with one retry after a network drop or a wrong phone clock.
  /// [status] null = never answered.
  Future<({int? status, String story, DateTime expiresAt})> _post(
      String linkId, AddOnRecord record, OrderLinkView view, List<OrderCartLine> lines) async {
    final headers = {...await _headers(linkId), 'Content-Type': 'application/json'};
    final uri = _uri('customerOrderRequests', {'documentId': record.requestId});
    final story = <String>[];
    // The rule needs `expiresAt` within 30 minutes of SERVER time, so a phone
    // clock that is clearly wrong is corrected by what the replies told us.
    Duration correction() => serverOffset.abs() >= OrderRequestRepository.clockSkewThreshold ? serverOffset : Duration.zero;
    var applied = correction();
    var expiresAt = record.expiresAt;

    for (var attempt = 1;; attempt++) {
      final created = now().toUtc().add(applied);
      expiresAt = created.add(Duration(minutes: view.addOnWaitMinutes));
      final body = jsonEncode({
        'fields': {
          for (final e in _requestData(linkId, record.shortCode, view, lines, created, expiresAt).entries)
            e.key: encodeFirestoreValue(e.value),
        },
      });
      final http.Response r;
      try {
        r = await (client != null ? client!.post(uri, headers: headers, body: body) : http.post(uri, headers: headers, body: body))
            .timeout(timeout);
      } catch (e, st) {
        story.add('attempt$attempt: ${_why(e)}');
        if (attempt == 1) {
          await Future<void>.delayed(retryDelay);
          continue;
        }
        _warn(orderLinkAddOnCreateSource, linkId, 'no answer to the add-on request', 'send', story.join(' | '), st);
        return (status: null, story: story.join(' | '), expiresAt: expiresAt);
      }
      _noteServerClock(r);
      if (r.statusCode == 200) {
        if (story.isNotEmpty) {
          _warn(orderLinkAddOnCreateSource, linkId, 'add-on request sent after a retry', 'send', story.join(' | '));
        }
        return (status: 200, story: story.join(' | '), expiresAt: expiresAt);
      }
      story.add('attempt$attempt: ${describeRestFailure(r)}');
      if (attempt == 1 && r.statusCode == 403 && (correction() - applied).abs() >= OrderRequestRepository.clockSkewThreshold) {
        applied = correction();
        continue;
      }
      return (status: r.statusCode, story: story.join(' | '), expiresAt: expiresAt);
    }
  }

  /// A new request document, exactly the keys the counter's rule allows. No
  /// phone number: the cashier takes it from the order (P15).
  static Map<String, dynamic> _requestData(String linkId, String shortCode, OrderLinkView view,
          List<OrderCartLine> lines, DateTime createdAt, DateTime expiresAt) =>
      {
        'shortCode': shortCode,
        'customerName': view.firstName.isEmpty ? 'Guest' : view.firstName,
        'customerPhone': '',
        'tableNumber': view.tableNumber,
        'lines': [for (final l in lines) l.toWireMap()],
        'orderNotes': '',
        'status': 'PENDING',
        'createdAt': createdAt,
        'expiresAt': expiresAt,
        'claimedAt': null,
        'claimedBy': null,
        'linkedOrderId': null,
        'linkedOrderNumber': null,
        'addOnLinkId': linkId,
      };

  /// Refused although the number was free: read the link again and say why.
  Future<AddOnProblem> _whyRefused(String linkId, OrderLinkView view, List<OrderCartLine> lines, String story,
      Future<OrderLinkView> Function() rereadLink) async {
    AddOnProblem problem;
    try {
      final latest = await rereadLink();
      problem = latest.canAddItems && lines.length > latest.addOnMaxLines
          ? AddOnProblem.tooManyLines
          // Either the link says no, or add-ons were just switched off (P46).
          : AddOnProblem.notAvailable;
    } on LinkEnded {
      problem = AddOnProblem.ended;
    } on LinkFailure {
      problem = AddOnProblem.failed;
    }
    _warn(orderLinkAddOnCreateSource, linkId, 'add-on request refused', 'refused', 'answer=${problem.name} $story');
    return problem;
  }

  void _error(String linkId, String what, String step, String detail) => logClientError(orderLinkAddOnCreateSource, what,
      stackTrace: StackTrace.current,
      message: maskLinkIdsIn('$what [link=${maskLinkId(linkId)} step=$step $detail]', linkId));

  /// Only the reason: a raw exception prints the URL (key and ids).
  String _why(Object e) => e is http.ClientException ? e.message : '${e.runtimeType}';

  void _warn(String source, String linkId, String what, String step, String detail, [StackTrace? stack]) {
    logClientWarn(source, what,
        stackTrace: stack,
        message: maskLinkIdsIn('$what [link=${maskLinkId(linkId)} step=$step $detail]', linkId));
  }
}
