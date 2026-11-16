import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/logging/client_log.dart' show DeleteResult;
import '../models/team_models.dart';

class ActivityBatch {
  final List<ActivityEntry> entries;
  final DocumentSnapshot<Map<String, dynamic>>? last;
  final bool hasMore;
  const ActivityBatch(this.entries, this.last, this.hasMore);
}

/// Reads and cleans the Activity history (plan/phase1b.md). Every query is on
/// the single field `at`, so no composite index is needed.
class ActivityRepository {
  final FirebaseFirestore? _injected;
  final DateTime Function() _now;
  ActivityRepository([this._injected, DateTime Function()? now]) : _now = now ?? DateTime.now;
  FirebaseFirestore get _fs => _injected ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _col => _fs.collection(AppConstants.adminActivityCollection);

  /// Newest first; pass the previous page's [after] for the next one.
  Future<ActivityBatch> fetchPage({DocumentSnapshot<Map<String, dynamic>>? after, int limit = 100}) async {
    var q = _col.orderBy('at', descending: true).limit(limit);
    if (after != null) q = q.startAfterDocument(after);
    final snap = await q.get();
    return ActivityBatch(
      [for (final d in snap.docs) ActivityEntry.fromMap(d.id, d.data())],
      snap.docs.isEmpty ? null : snap.docs.last,
      snap.docs.length == limit,
    );
  }

  /// Walks the rows older than 7 days (oldest first) and hands the ones that
  /// are really past THEIR retention (7, or 90 for access rows) to [visit].
  /// Stops after [cap] eligible rows. Returns true when the cap stopped it.
  Future<bool> _scan(int cap, Future<void> Function(List<DocumentReference<Map<String, dynamic>>> refs) visit) async {
    final now = _now();
    final cutoff = Timestamp.fromDate(now.subtract(const Duration(days: 7)));
    const page = 500;
    DocumentSnapshot<Map<String, dynamic>>? after;
    var taken = 0;
    while (true) {
      var q = _col.where('at', isLessThanOrEqualTo: cutoff).orderBy('at').limit(page);
      if (after != null) q = q.startAfterDocument(after);
      final snap = await q.get();
      if (snap.docs.isEmpty) return false;
      final eligible = <DocumentReference<Map<String, dynamic>>>[];
      for (final d in snap.docs) {
        if (taken + eligible.length >= cap) break;
        if (ActivityEntry.fromMap(d.id, d.data()).isPastRetention(now)) eligible.add(d.reference);
      }
      if (eligible.isNotEmpty) await visit(eligible);
      taken += eligible.length;
      if (taken >= cap) return true;
      if (snap.docs.length < page) return false;
      after = snap.docs.last;
    }
  }

  /// How many rows can be deleted now (counted up to [cap]).
  Future<({int count, bool capped})> countDeletable({int cap = 2000}) async {
    var n = 0;
    final capped = await _scan(cap, (refs) async => n += refs.length);
    return (count: n, capped: capped);
  }

  /// Deletes rows past their retention, in batches of 500, up to [maxDeletes].
  /// The rules enforce the age on SERVER time: if this device's clock is ahead,
  /// a batch may be refused with `permission-denied` (the caller explains).
  Future<DeleteResult> deleteOld({int maxDeletes = 2000}) async {
    var deleted = 0;
    final capped = await _scan(maxDeletes, (refs) async {
      final batch = _fs.batch();
      for (final r in refs) {
        batch.delete(r);
      }
      await batch.commit();
      deleted += refs.length;
    });
    return DeleteResult(deleted, capped);
  }
}
