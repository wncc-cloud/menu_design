/// phase25-pre D2 — what this phone remembers about the add-on requests it sent
/// from an order link (P47). Pure Dart plus the key-value store: no network.
library;

import 'dart:convert';

import '../../../core/logging/client_log.dart';
import '../../../core/services/browser_storage.dart';
import '../data/order_link_log_sources.dart';
import '../validation.dart';
import 'cart_line.dart';
import 'order_link_view.dart';

/// Why a request was not (surely) sent.
enum AddOnProblem { offline, ended, notAvailable, capReached, earlierLanded, tooManyLines, failed }

/// [unsent]: stored before the first try, not yet known to have arrived.
enum AddOnStatus { unsent, waiting, claimed, added, notAdded, expired }

class AddOnRecord {
  /// `<linkId>_<n>`. Holds the link id: never log it unmasked.
  final String requestId;

  /// Ours alone: a request number is free again after a dismiss, so another
  /// phone can later use the same [requestId] (G13).
  final String shortCode;

  /// The same items again reuse the same unsent request (a retry, not a second).
  final String contentHash;

  /// The order the link showed when this was sent.
  final int orderNumber;

  /// "Masala Chai × 2, Water × 1", for the status block.
  final String summary;
  final AddOnStatus status;

  /// By the SERVER's clock.
  final DateTime expiresAt;
  final DateTime savedAt;

  /// Set when [status] is [AddOnStatus.added].
  final int? addedOrderNumber;

  const AddOnRecord({
    required this.requestId,
    required this.shortCode,
    required this.contentHash,
    required this.orderNumber,
    required this.summary,
    required this.status,
    required this.expiresAt,
    required this.savedAt,
    this.addedOrderNumber,
  });

  bool get confirmed => status != AddOnStatus.unsent;
  bool get isFinal =>
      status == AddOnStatus.added || status == AddOnStatus.notAdded || status == AddOnStatus.expired;
  int get number => int.parse(requestId.substring(requestId.lastIndexOf('_') + 1));

  AddOnRecord copyWith({AddOnStatus? status, DateTime? expiresAt, int? addedOrderNumber}) => AddOnRecord(
        requestId: requestId,
        shortCode: shortCode,
        contentHash: contentHash,
        orderNumber: orderNumber,
        summary: summary,
        status: status ?? this.status,
        expiresAt: expiresAt ?? this.expiresAt,
        savedAt: savedAt,
        addedOrderNumber: addedOrderNumber ?? this.addedOrderNumber,
      );

  Map<String, dynamic> toMap() => {
        'id': requestId,
        'code': shortCode,
        'hash': contentHash,
        'order': orderNumber,
        'summary': summary,
        'status': status.name,
        'expires': expiresAt.millisecondsSinceEpoch,
        'saved': savedAt.millisecondsSinceEpoch,
        'added': addedOrderNumber,
      };

  static AddOnRecord fromMap(Map<Object?, Object?> m) => AddOnRecord(
        requestId: m['id'] as String,
        shortCode: m['code'] as String,
        contentHash: m['hash'] as String,
        orderNumber: m['order'] as int,
        summary: m['summary'] as String,
        status: AddOnStatus.values.byName(m['status'] as String),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(m['expires'] as int, isUtc: true),
        savedAt: DateTime.fromMillisecondsSinceEpoch(m['saved'] as int, isUtc: true),
        addedOrderNumber: m['added'] as int?,
      );
}

/// A link lives at most 12 hours, so nothing older is worth keeping.
const addOnRecordMaxAge = Duration(hours: 12);

/// The records of ONE link. Every call reads storage again, so two tabs never
/// overwrite each other's requests.
class AddOnRecordStore {
  final KeyValueStore store;
  final String linkId;
  final DateTime Function() now;

  AddOnRecordStore(this.store, this.linkId, {DateTime Function()? now}) : now = now ?? DateTime.now;

  String get key => 'order_link_addon:$linkId';

  List<AddOnRecord> read() {
    try {
      final raw = store.read(key);
      if (raw == null) return [];
      final oldest = now().subtract(addOnRecordMaxAge);
      return [
        for (final m in jsonDecode(raw) as List)
          if (AddOnRecord.fromMap(m as Map<Object?, Object?>) case final r when r.savedAt.isAfter(oldest)) r,
      ];
    } catch (e, st) {
      _warn('saved add-on requests unreadable', e, st);
      return [];
    }
  }

  /// Adds [record], or replaces the one with its request id.
  void put(AddOnRecord record) {
    final all = read();
    final at = all.indexWhere((r) => r.requestId == record.requestId);
    at < 0 ? all.add(record) : all[at] = record;
    _write(all);
  }

  /// Removes the record with this id, but only if it is still the same request.
  void remove(AddOnRecord record) => _write(
      [for (final r in read()) if (r.requestId != record.requestId || r.shortCode != record.shortCode) r]);

  void _write(List<AddOnRecord> all) {
    try {
      all.isEmpty ? store.remove(key) : store.write(key, jsonEncode([for (final r in all) r.toMap()]));
    } catch (e, st) {
      _warn('add-on requests not saved', e, st);
    }
  }

  void _warn(String what, Object e, StackTrace st) => logClientWarn(orderLinkAddOnStatusSource, what,
      stackTrace: st, message: maskLinkIdsIn('$what [link=${maskLinkId(linkId)} step=storage ${e.runtimeType}]', linkId));
}

/// The same items in the same numbers.
String addOnContentHash(List<OrderCartLine> lines) =>
    ([for (final l in lines) '${l.menuItemId}*${l.quantity}']..sort()).join('|');

String addOnSummary(List<OrderCartLine> lines) => [for (final l in lines) '${l.name} × ${l.quantity}'].join(', ');

// ── Following a sent request (step 13) ──────────────────────────────────────

/// How long after its wait a request a cashier holds is still followed, and a
/// request that cannot be read is still asked about.
const addOnClaimGrace = Duration(minutes: 15);

/// What one read of [record]'s document means. [data] is that document when it
/// is still OURS, else null (gone, or the number now holds another phone's
/// request). Returns null when the record should be forgotten: it never arrived
/// and its time is over.
AddOnRecord? followAddOn(AddOnRecord record, Map<String, dynamic>? data, DateTime serverNow) {
  if (data != null) {
    final expires = data['expiresAt'] is DateTime ? data['expiresAt'] as DateTime : record.expiresAt;
    final added = data['linkedOrderNumber'];
    if (added is int) return record.copyWith(status: AddOnStatus.added, expiresAt: expires, addedOrderNumber: added);
    final status = data['status'] == 'CLAIMED'
        ? AddOnStatus.claimed
        : serverNow.isAfter(expires)
            ? AddOnStatus.expired
            : AddOnStatus.waiting;
    return record.copyWith(status: status, expiresAt: expires);
  }
  final over = serverNow.isAfter(record.expiresAt);
  return switch (record.status) {
    AddOnStatus.unsent => over ? null : record,
    // Dismissed (the only way a request goes away inside its time, P16).
    AddOnStatus.claimed => record.copyWith(status: AddOnStatus.notAdded),
    AddOnStatus.waiting => record.copyWith(status: over ? AddOnStatus.expired : AddOnStatus.notAdded),
    _ => record,
  };
}

/// Whether [record] is still worth asking about by itself.
bool addOnNeedsPoll(AddOnRecord record, DateTime serverNow) =>
    !record.isFinal && !serverNow.isAfter(record.expiresAt.add(addOnClaimGrace));

/// When to ask again; null = nothing left to ask. The status page's pace
/// (15 to 30 s), one look right after the wait ends, and slower after
/// [failures] reads in a row.
Duration? nextAddOnPoll(List<AddOnRecord> records, DateTime serverNow, {int failures = 0}) {
  int? soonest;
  for (final r in records.where((r) => addOnNeedsPoll(r, serverNow))) {
    final left = r.expiresAt.difference(serverNow).inSeconds;
    var seconds = 15;
    if (left > 0) {
      seconds = calculatePollIntervalSeconds(expiresAt: r.expiresAt, now: serverNow);
      if (left + 1 < seconds) seconds = left + 1;
    }
    if (soonest == null || seconds < soonest) soonest = seconds;
  }
  if (soonest == null) return null;
  final slowed = soonest * (1 << failures.clamp(0, 3));
  return Duration(seconds: failures > 0 && slowed > 60 ? 60 : slowed);
}
