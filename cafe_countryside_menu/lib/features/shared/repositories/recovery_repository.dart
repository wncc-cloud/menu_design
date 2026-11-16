import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/activity/activity_core.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/logging/client_log.dart' show DeleteResult;
import '../../../core/logging/user_agent.dart';
import '../../../core/time_format.dart';
import '../models/draft_data.dart';
import '../models/recovery_core.dart';
import '../models/team_models.dart';
import 'draft_repository.dart' show draftUpdateFields;

enum RestoreStatus { done, noDraft, failed }

/// Menu recovery points (plan/phase1b.md part R). A point is saved after every
/// successful Publish; restoring one puts it into the DRAFT, never straight onto
/// the live menu: the owner reviews it and presses Publish.
class RecoveryRepository {
  final FirebaseFirestore? _injected;

  /// Resolved lazily so merely building the repository never touches Firebase
  /// (unit and widget tests have none).
  RecoveryRepository([this._injected]);
  FirebaseFirestore get _fs => _injected ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _col => _fs.collection(AppConstants.menuRecoveryCollection);
  DocumentReference<Map<String, dynamic>> get _draftRef =>
      _fs.collection(AppConstants.menuDraftCollection).doc(AppConstants.menuDraftDocId);

  DocumentReference<Map<String, dynamic>> get _snapshotRef =>
      _fs.collection(AppConstants.menuCollection).doc(AppConstants.lastPublishedDraftDocId);

  /// Called right after a successful Publish: copies menu/lastPublishedDraft
  /// (the draft exactly as published, written by the Publish transaction) into a
  /// new immutable recovery point. Returns false when there was nothing to copy.
  /// Throws on a write failure so the caller can log it; it must never be
  /// allowed to fail the Publish itself.
  Future<bool> savePointFromPublished(ActivityActor actor, {DateTime? now}) async {
    final snap = await _snapshotRef.get(const GetOptions(source: Source.server));
    final data = snap.data();
    if (!snap.exists || data == null || data['items'] is! List || data['sections'] is! List) return false;
    final sections = (data['sections'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final items = (data['items'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    await _col.doc().set({
      'at': FieldValue.serverTimestamp(),
      'day': istDay(now ?? DateTime.now()),
      'publishedBy': actor.uid,
      'publishedByName': capText(actor.display, 100),
      'sections': sections,
      'items': items,
      'sectionCount': sections.length,
      'itemCount': items.length,
      'schemaVersion': 1,
    });
    return true;
  }

  /// Newest first. Every stored point is read (each is one read): there are few,
  /// because the only way to remove them is the owner's own "Delete older" button.
  Future<List<RecoveryPoint>> fetchPoints({int limit = 400}) async {
    final snap = await _col.orderBy('at', descending: true).limit(limit).get();
    return [for (final d in snap.docs) RecoveryPoint.fromMap(d.id, d.data())];
  }

  /// Deletes every point older than the last [keep] change days. Only the one
  /// named account is allowed by the rules; anyone else gets `permission-denied`.
  Future<DeleteResult> deleteOlder({int keep = kRecoveryKeepDays, ActivityActor? actor}) async {
    final points = await fetchPoints();
    final doomed = pointsToDelete(points, keep: keep);
    var deleted = 0;
    for (var i = 0; i < doomed.length; i += 400) {
      final chunk = doomed.skip(i).take(400).toList();
      final batch = _fs.batch();
      for (final p in chunk) {
        batch.delete(_col.doc(p.id));
      }
      if (actor != null && i + 400 >= doomed.length) {
        batch.set(_fs.collection(AppConstants.adminActivityCollection).doc(), {
          ...activityData(
            event: ActivityEvent(
              action: 'menu.recovery.delete',
              area: 'menu',
              summary: 'Deleted ${doomed.length} old recovery point${doomed.length == 1 ? '' : 's'} (kept the last $keep change days)',
            ),
            actor: actor,
            device: deviceLabel(currentUserAgent()),
            build: '',
          ),
          'at': FieldValue.serverTimestamp(),
          'clientAt': Timestamp.now(),
        });
      }
      await batch.commit();
      deleted += chunk.length;
    }
    return DeleteResult(deleted, false);
  }

  /// Puts [point] into the DRAFT in one transaction (on the freshest draft) and
  /// writes the history row in the same transaction.
  ///
  /// [only] = null restores EVERYTHING (the whole point). A set of change keys
  /// (see RestoreChange.key) restores just those changes and leaves the rest of
  /// the draft exactly as it is.
  Future<RestoreStatus> restoreToDraft(RecoveryPoint point, ActivityActor actor, {DateTime Function()? now, Set<String>? only}) async {
    var status = RestoreStatus.done;
    final activityRef = _fs.collection(AppConstants.adminActivityCollection).doc();
    final clock = now ?? DateTime.now;
    await _fs.runTransaction((tx) async {
      status = RestoreStatus.done; // reset: this callback can run more than once
      final snap = await tx.get(_draftRef);
      final data = snap.data();
      if (!snap.exists || data == null) {
        status = RestoreStatus.noDraft;
        return;
      }
      final current = DraftData.fromJson(data);
      final next = only == null
          ? restoreDraftFrom(current, point, now: clock(), adminUid: actor.uid)
          : applySelectedChanges(current, point, only, now: clock(), adminUid: actor.uid).draft;
      tx.update(_draftRef, draftUpdateFields(next, adminUid: actor.uid, now: clock()));
      final when = point.at == null ? '' : ' (${formatIstDateTime(point.at!)})';
      tx.set(activityRef, {
        ...activityData(
          event: ActivityEvent(
            action: 'menu.restore',
            area: 'menu',
            summary: only == null
                ? 'Restored the menu draft from a recovery point$when — not live until Published'
                : 'Restored ${only.length} selected change${only.length == 1 ? '' : 's'} from a recovery point$when — not live until Published',
          ),
          actor: actor,
          device: deviceLabel(currentUserAgent()),
          build: '',
        ),
        'at': FieldValue.serverTimestamp(),
        'clientAt': Timestamp.now(),
      });
    });
    return status;
  }
}
