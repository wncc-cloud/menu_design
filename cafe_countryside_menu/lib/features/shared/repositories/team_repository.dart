import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/activity/activity_core.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/logging/user_agent.dart';
import '../models/team_models.dart';

/// What happened to a role / active change.
enum TeamChange {
  done,

  /// The person's role or on/off state is not what the screen showed (another
  /// owner changed it first): nothing was written, reload.
  changedMeanwhile,

  /// The admin document no longer exists.
  notFound,
}

/// Phase 1b: access requests and the Team list (plan/phase1b.md). Every write
/// that changes who has access carries its Activity row in the SAME batch or
/// transaction, so "who made Rahul a Manager" can never be missing.
class TeamRepository {
  final FirebaseFirestore? _injected;

  /// Resolved lazily so merely building the repository never touches Firebase
  /// (unit and widget tests have none).
  TeamRepository([this._injected]);
  FirebaseFirestore get _fs => _injected ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _admins => _fs.collection(AppConstants.adminsCollection);
  CollectionReference<Map<String, dynamic>> get _requests => _fs.collection(AppConstants.adminRequestsCollection);
  CollectionReference<Map<String, dynamic>> get _activity => _fs.collection(AppConstants.adminActivityCollection);

  Stream<List<TeamMember>> watchTeam() => _admins.snapshots().map((s) => [
        for (final d in s.docs) TeamMember.fromMap(d.id, d.data()),
      ]..sort(_byRoleThenName));

  Stream<List<AccessRequest>> watchRequests() =>
      _requests.orderBy('lastAt', descending: true).snapshots().map((s) => [
            for (final d in s.docs) AccessRequest.fromMap(d.id, d.data()),
          ]);

  /// The signed-in person's OWN admin doc, live (allowed by the rules). Used to
  /// notice "you were turned off / your role changed" while the page is open.
  Stream<TeamMember?> watchSelf(String uid) =>
      _admins.doc(uid).snapshots().map((d) => d.exists ? TeamMember.fromMap(d.id, d.data()!) : null);

  static int _byRoleThenName(TeamMember a, TeamMember b) {
    int rank(TeamMember m) => switch (m.rawRole) { 'owner' => 0, 'manager' => 1, 'staff' => 2, _ => 3 };
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.display.toLowerCase().compareTo(b.display.toLowerCase());
  }

  Map<String, Object?> _row(ActivityActor actor, ActivityEvent e) => {
        ...activityData(event: e, actor: actor, device: deviceLabel(currentUserAgent()), build: ''),
        'at': FieldValue.serverTimestamp(),
        'clientAt': Timestamp.now(),
      };

  /// Gives [request]'s account access with [role]: creates `admins/{uid}`,
  /// deletes the request and writes the history row, all or nothing.
  Future<void> link(AccessRequest request, String role, ActivityActor actor) {
    final batch = _fs.batch();
    batch.set(_admins.doc(request.uid), {
      'uid': request.uid,
      'email': request.email,
      'name': request.suggestedName,
      'role': role,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'linkedBy': actor.uid,
      'linkedAt': FieldValue.serverTimestamp(),
    });
    batch.delete(_requests.doc(request.uid));
    batch.set(
      _activity.doc(),
      _row(
        actor,
        ActivityEvent(
          action: 'access.link',
          area: 'access',
          summary: 'Gave ${request.email} access as ${roleTitle(role)}',
          targetId: request.uid,
          targetName: request.suggestedName,
        ),
      ),
    );
    return batch.commit();
  }

  Future<TeamChange> changeRole(TeamMember m, String role, ActivityActor actor) => _change(
        m,
        {'role': role},
        ActivityEvent(
          action: 'access.role',
          area: 'access',
          summary: '${m.display}: ${roleTitle(m.rawRole)} → ${roleTitle(role)}',
          targetId: m.uid,
          targetName: m.display,
        ),
        actor,
      );

  Future<TeamChange> setActive(TeamMember m, bool active, ActivityActor actor) => _change(
        m,
        {'active': active},
        ActivityEvent(
          action: active ? 'access.on' : 'access.off',
          area: 'access',
          summary: active ? 'Turned access ON for ${m.display}' : 'Turned access OFF for ${m.display}',
          targetId: m.uid,
          targetName: m.display,
        ),
        actor,
      );

  Future<TeamChange> _change(
    TeamMember shown,
    Map<String, Object?> fields,
    ActivityEvent event,
    ActivityActor actor,
  ) async {
    final ref = _admins.doc(shown.uid);
    final activityRef = _activity.doc();
    var result = TeamChange.done;
    await _fs.runTransaction((tx) async {
      result = TeamChange.done; // reset: Firestore may run this callback again
      final snap = await tx.get(ref);
      final data = snap.data();
      if (!snap.exists || data == null) {
        result = TeamChange.notFound;
        return;
      }
      final now = TeamMember.fromMap(snap.id, data);
      if (now.rawRole != shown.rawRole || now.active != shown.active) {
        result = TeamChange.changedMeanwhile;
        return;
      }
      tx.update(ref, {...fields, 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': actor.uid});
      tx.set(activityRef, _row(actor, event));
    });
    return result;
  }

  Future<void> dismiss(AccessRequest r, ActivityActor actor) {
    final batch = _fs.batch();
    batch.delete(_requests.doc(r.uid));
    batch.set(
      _activity.doc(),
      _row(
        actor,
        ActivityEvent(
          action: 'access.dismiss',
          area: 'access',
          summary: 'Dismissed the request from ${r.email}',
          targetId: r.uid,
          targetName: r.suggestedName,
        ),
      ),
    );
    return batch.commit();
  }

  /// Removes every waiting request (spam clean-up), up to 400 per call.
  Future<int> clearRequests(List<AccessRequest> requests, ActivityActor actor) async {
    final list = requests.take(400).toList();
    if (list.isEmpty) return 0;
    final batch = _fs.batch();
    for (final r in list) {
      batch.delete(_requests.doc(r.uid));
    }
    batch.set(
      _activity.doc(),
      _row(
        actor,
        ActivityEvent(
          action: 'access.clear',
          area: 'access',
          summary: 'Cleared ${list.length} access request${list.length == 1 ? '' : 's'}',
        ),
      ),
    );
    await batch.commit();
    return list.length;
  }

  /// Called by the signed-in person who has no access, to leave (or refresh) a
  /// note for the owner. Best effort: the caller ignores failures.
  ///
  /// The rules let a stranger CREATE their own request but not read it, so we
  /// cannot ask "does it exist?". First try to create it; if that is refused
  /// because it already exists, add one to `attempts` instead.
  Future<void> recordAccessAttempt({
    required String uid,
    required String email,
    String? displayName,
  }) async {
    final ref = _requests.doc(uid);
    final name = (displayName ?? '').trim();
    try {
      await ref.set({
        'uid': uid,
        'email': email,
        if (name.isNotEmpty) 'displayName': name.length > 100 ? name.substring(0, 100) : name,
        'firstAt': FieldValue.serverTimestamp(),
        'lastAt': FieldValue.serverTimestamp(),
        'attempts': 1,
      });
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      await ref.update({
        'lastAt': FieldValue.serverTimestamp(),
        'attempts': FieldValue.increment(1),
        if (name.isNotEmpty) 'displayName': name.length > 100 ? name.substring(0, 100) : name,
      });
    }
  }
}
