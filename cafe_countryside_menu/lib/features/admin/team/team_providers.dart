import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/activity/activity_core.dart';
import '../../../core/constants/app_constants.dart';
import '../../shared/models/admin_model.dart';
import '../../shared/models/team_models.dart';
import '../../shared/repositories/activity_repository.dart';
import '../../shared/repositories/recovery_repository.dart';
import '../../shared/repositories/team_repository.dart';

// Phase 1b providers (plan/phase1b.md). Plain Riverpod providers (no code
// generation) so nothing in the generated files changes.

final teamRepositoryProvider = Provider<TeamRepository>((ref) => TeamRepository());
final activityRepositoryProvider =
    Provider<ActivityRepository>((ref) => ActivityRepository());
final recoveryRepositoryProvider =
    Provider<RecoveryRepository>((ref) => RecoveryRepository());

/// Everyone in `admins` (owner only: the rules refuse anyone else).
final teamProvider = StreamProvider.autoDispose<List<TeamMember>>((ref) => ref.watch(teamRepositoryProvider).watchTeam());

/// People waiting for access, newest try first (owner only).
final accessRequestsProvider =
    StreamProvider.autoDispose<List<AccessRequest>>((ref) => ref.watch(teamRepositoryProvider).watchRequests());

/// How many are waiting: ONE aggregate read each time the Dashboard opens, not a
/// live listener (the Dashboard badge does not need to be instant).
final waitingRequestsCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final agg = await FirebaseFirestore.instance.collection(AppConstants.adminRequestsCollection).count().get();
  return agg.count ?? 0;
});

/// The signed-in person's OWN admin doc, live, for the whole session: a role
/// change or "turned off" shows up within seconds instead of at the next sign-in.
final ownAdminProvider = StreamProvider.family<TeamMember?, String>(
  (ref, uid) => ref.watch(teamRepositoryProvider).watchSelf(uid),
);

/// The signed-in account's e-mail (null when unknown). A provider so tests can
/// set it; real code reads FirebaseAuth.
final signedInEmailProvider = Provider<String?>((ref) {
  try {
    return FirebaseAuth.instance.currentUser?.email;
  } catch (_) {
    return null;
  }
});

/// "session.start" is recorded once per app load.
class OncePerLoad {
  bool done = false;
}

final sessionStartOnceProvider = Provider<OncePerLoad>((ref) => OncePerLoad());

/// The accounts that already left an access request in this app load, so that
/// "Check again" (or the page being rebuilt) does not count as another try.
final accessRequestedProvider = Provider<Set<String>>((ref) => <String>{});

/// Plain-value snapshot of who is acting (null when unknown), captured BEFORE an
/// await by callers that may be auto-disposed.
ActivityActor? actorFromAdmin(AdminModel? a, {String? fallbackEmail}) {
  if (a == null || a.uid.isEmpty) return null;
  return ActivityActor(
    uid: a.uid,
    name: a.name,
    email: a.email.isNotEmpty ? a.email : (fallbackEmail ?? ''),
    role: a.role.name,
  );
}
