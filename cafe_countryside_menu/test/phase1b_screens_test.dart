// Phase 1b screens against fake repositories (no Firebase): AdminGuard reasons
// (a read ERROR must never leave a request), Team & access, Activity history,
// Menu recovery, and the Dashboard cards.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show DocumentSnapshot;

import 'package:cafe_countryside_menu/core/activity/activity_log.dart';
import 'package:cafe_countryside_menu/core/logging/client_log.dart' show DeleteResult;
import 'package:cafe_countryside_menu/features/admin/activity/activity_page.dart';
import 'package:cafe_countryside_menu/features/admin/auth/admin_guard.dart';
import 'package:cafe_countryside_menu/features/admin/auth/auth_provider.dart';
import 'package:cafe_countryside_menu/features/admin/recovery/recovery_page.dart';
import 'package:cafe_countryside_menu/features/admin/sections/sections_provider.dart';
import 'package:cafe_countryside_menu/features/admin/team/owner_tools_cards.dart';
import 'package:cafe_countryside_menu/features/admin/team/team_page.dart';
import 'package:cafe_countryside_menu/features/admin/team/team_providers.dart';
import 'package:cafe_countryside_menu/features/shared/models/admin_model.dart';
import 'package:cafe_countryside_menu/features/shared/models/draft_data.dart';
import 'package:cafe_countryside_menu/features/shared/models/team_models.dart';
import 'package:cafe_countryside_menu/features/shared/repositories/activity_repository.dart';
import 'package:cafe_countryside_menu/features/shared/repositories/recovery_repository.dart';
import 'package:cafe_countryside_menu/features/shared/repositories/team_repository.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/draft_fixtures.dart';

// ── fakes ────────────────────────────────────────────────────────────────────

class FakeUser implements User {
  @override
  final String uid;
  @override
  final String? email;
  @override
  final String? displayName;
  FakeUser(this.uid, this.email, [this.displayName]);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeTeam extends TeamRepository {
  List<TeamMember> team = [];
  List<AccessRequest> requests = [];
  final attempts = <String>[];
  final calls = <String>[];
  TeamChange nextChange = TeamChange.done;

  @override
  Stream<List<TeamMember>> watchTeam() => Stream.value(team);
  @override
  Stream<List<AccessRequest>> watchRequests() => Stream.value(requests);
  @override
  Stream<TeamMember?> watchSelf(String uid) => Stream.value(null);
  @override
  Future<void> recordAccessAttempt({required String uid, required String email, String? displayName}) async {
    attempts.add('$uid|$email|$displayName');
  }

  @override
  Future<void> link(AccessRequest request, String role, ActivityActor actor) async => calls.add('link ${request.uid} $role by ${actor.uid}');
  @override
  Future<TeamChange> changeRole(TeamMember m, String role, ActivityActor actor) async {
    calls.add('role ${m.uid} $role');
    return nextChange;
  }

  @override
  Future<TeamChange> setActive(TeamMember m, bool active, ActivityActor actor) async {
    calls.add('active ${m.uid} $active');
    return nextChange;
  }

  @override
  Future<void> dismiss(AccessRequest r, ActivityActor actor) async => calls.add('dismiss ${r.uid}');
  @override
  Future<int> clearRequests(List<AccessRequest> requests, ActivityActor actor) async {
    calls.add('clear ${requests.length}');
    return requests.length;
  }
}

class FakeActivityRepo extends ActivityRepository {
  List<ActivityEntry> entries = [];
  bool hasMore = false;
  List<ActivityEntry> more = [];
  int deletable = 0;
  Object? deleteError;
  int deleteCalls = 0;
  int fetches = 0;

  @override
  Future<ActivityBatch> fetchPage({DocumentSnapshot<Map<String, dynamic>>? after, int limit = 100}) async {
    fetches++;
    if (fetches > 1) return ActivityBatch(more, null, false); // the "next page"
    return ActivityBatch(entries, null, hasMore);
  }

  @override
  Future<({int count, bool capped})> countDeletable({int cap = 2000}) async => (count: deletable, capped: false);
  @override
  Future<DeleteResult> deleteOld({int maxDeletes = 2000}) async {
    deleteCalls++;
    if (deleteError != null) throw deleteError!;
    final n = deletable;
    deletable = 0;
    return DeleteResult(n, false);
  }
}

class FakeRecoveryRepo extends RecoveryRepository {
  List<RecoveryPoint> points = [];
  final restored = <String>[];
  int deleteCalls = 0;
  Object? deleteError;
  RestoreStatus status = RestoreStatus.done;

  @override
  Future<List<RecoveryPoint>> fetchPoints({int limit = 400}) async => points;
  @override
  Future<RestoreStatus> restoreToDraft(RecoveryPoint point, ActivityActor actor, {DateTime Function()? now, Set<String>? only}) async {
    restored.add(point.id);
    return status;
  }

  @override
  Future<DeleteResult> deleteOlder({int keep = 5, ActivityActor? actor}) async {
    deleteCalls++;
    if (deleteError != null) throw deleteError!;
    final doomed = points.length;
    points = const [];
    return DeleteResult(doomed, false);
  }
}

// ── helpers ──────────────────────────────────────────────────────────────────

List<Map<String, Object?>> rows = [];

Future<void> pumpApp(WidgetTester tester, Widget home, List<Override> overrides, {Size size = const Size(1000, 1600)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => home),
    GoRoute(path: '/admin/dashboard', builder: (_, _) => const Scaffold(body: Text('DASHBOARD'))),
    GoRoute(path: '/admin/team', builder: (_, _) => const Scaffold(body: Text('TEAM PAGE'))),
    GoRoute(path: '/admin/activity', builder: (_, _) => const Scaffold(body: Text('ACTIVITY PAGE'))),
    GoRoute(path: '/admin/recovery', builder: (_, _) => const Scaffold(body: Text('RECOVERY PAGE'))),
  ]);
  await tester.pumpWidget(ProviderScope(overrides: overrides, child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
}

Override adminAs(AdminRole r, {String uid = 'owner1'}) => currentAdminProvider.overrideWith((ref) async => tAdmin(r, uid: uid));

TeamMember member(String uid, String role, {bool active = true, String? name, String? email}) =>
    TeamMember(uid: uid, email: email ?? '$uid@example.com', name: name ?? uid, rawRole: role, active: active, createdAt: DateTime.utc(2026, 11, 1));

void main() {
  setUp(() {
    rows = [];
    debugActivityLog = ActivityLog(send: (d) async => rows.add(d), userAgent: () => '', gate: ActivityGate(cap: 1000));
  });
  tearDown(() => debugActivityLog = null);

  // ══ AdminGuard ═════════════════════════════════════════════════════════════
  group('AdminGuard: who is allowed in, and WHEN a request is left', () {
    late FakeTeam team;
    setUp(() => team = FakeTeam());

    List<Override> guardOverrides({
      required Future<AdminModel?> Function() admin,
      User? user,
      Stream<TeamMember?> Function(String uid)? own,
    }) =>
        [
          teamRepositoryProvider.overrideWithValue(team),
          authStateChangesProvider.overrideWith((ref) => Stream<User?>.value(user)),
          currentAdminProvider.overrideWith((ref) => admin()),
          ownAdminProvider.overrideWith((ref, uid) => own?.call(uid) ?? Stream<TeamMember?>.value(null)),
        ];

    testWidgets('active admin: the page opens, "signed in" is recorded ONCE', (tester) async {
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(
        admin: () async => tAdmin(AdminRole.staff, uid: 's1'),
        user: FakeUser('s1', 's1@example.com'),
        own: (_) => Stream.value(member('s1', 'staff')),
      ));
      expect(find.text('SECRET PAGE'), findsOneWidget);
      expect(team.attempts, isEmpty);
      await tester.pumpAndSettle();
      expect(rows.where((r) => r['action'] == 'session.start'), hasLength(1));
      expect(rows.single['actorRole'], 'staff');
    });

    testWidgets('a second guard in the same app load does not record "signed in" again', (tester) async {
      final container = ProviderContainer(overrides: guardOverrides(
        admin: () async => tAdmin(AdminRole.staff, uid: 's1'),
        user: FakeUser('s1', 's1@example.com'),
        own: (_) => Stream.value(member('s1', 'staff')),
      ));
      addTearDown(container.dispose);
      Future<void> mount(String t) async {
        await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp(home: AdminGuard(child: Text(t)))));
        await tester.pumpAndSettle();
      }

      await mount('PAGE 1');
      await mount('PAGE 2'); // new widget tree = navigating to another admin page
      expect(find.text('PAGE 2'), findsOneWidget);
      expect(rows.where((r) => r['action'] == 'session.start'), hasLength(1));
    });

    testWidgets('NO admin document (server-confirmed): "Access requested" and ONE request is left', (tester) async {
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(
        admin: () async => null,
        user: FakeUser('stranger', 'ravi@gmail.com', 'Ravi K'),
      ));
      expect(find.text('SECRET PAGE'), findsNothing);
      expect(find.text('Access requested'), findsOneWidget);
      expect(find.textContaining('ravi@gmail.com'), findsWidgets);
      expect(team.attempts, ['stranger|ravi@gmail.com|Ravi K']);
    });

    testWidgets('READ ERROR (offline / quota): "Could not check", and NO request is left', (tester) async {
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(
        admin: () async => throw Exception('unavailable'),
        user: FakeUser('s1', 's1@example.com'),
      ));
      expect(find.text('Could not check your access'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(team.attempts, isEmpty, reason: 'a flaky connection must never look like a stranger');
      expect(find.text('SECRET PAGE'), findsNothing);
    });

    testWidgets('turned-off admin: "Access turned off", no request, no page', (tester) async {
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(
        admin: () async => AdminModel(uid: 'x', email: 'x@example.com', name: 'x', role: AdminRole.manager, active: false, createdAt: DateTime(2026)),
        user: FakeUser('x', 'x@example.com'),
        own: (_) => Stream.value(member('x', 'manager', active: false)),
      ));
      expect(find.text('Access turned off'), findsOneWidget);
      expect(team.attempts, isEmpty);
      expect(find.text('SECRET PAGE'), findsNothing);
      expect(find.text('Check again'), findsNothing);
    });

    testWidgets('signed out (no user): nothing is recorded', (tester) async {
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(admin: () async => null, user: null));
      expect(team.attempts, isEmpty);
    });

    testWidgets('a user with no e-mail cannot leave a request', (tester) async {
      await pumpApp(tester, const AdminGuard(child: Text('P')), guardOverrides(admin: () async => null, user: FakeUser('u', null)));
      expect(team.attempts, isEmpty);
    });

    testWidgets('a failing request write never shows an error', (tester) async {
      team = _FailingTeam();
      await pumpApp(tester, const AdminGuard(child: Text('P')), guardOverrides(admin: () async => null, user: FakeUser('u', 'u@example.com')));
      expect(find.text('Access requested'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Check again" re-reads the admin document and opens the page once linked', (tester) async {
      var linked = false;
      var reads = 0;
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(
        admin: () async {
          reads++;
          return linked ? tAdmin(AdminRole.staff, uid: 'u') : null;
        },
        user: FakeUser('u', 'u@example.com'),
        own: (_) => Stream.value(null),
      ));
      expect(find.text('Access requested'), findsOneWidget);
      linked = true;
      await tester.tap(find.text('Check again'));
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('SECRET PAGE'), findsOneWidget);
    });

    testWidgets('turned off while the page is open: the screen flips within moments (G9)', (tester) async {
      final own = StreamController<TeamMember?>();
      addTearDown(own.close);
      var active = true;
      await pumpApp(tester, const AdminGuard(child: Text('SECRET PAGE')), guardOverrides(
        admin: () async => AdminModel(uid: 's1', email: 's1@example.com', name: 's1', role: AdminRole.staff, active: active, createdAt: DateTime(2026)),
        user: FakeUser('s1', 's1@example.com'),
        own: (_) => own.stream,
      ));
      own.add(member('s1', 'staff'));
      await tester.pumpAndSettle();
      expect(find.text('SECRET PAGE'), findsOneWidget);
      active = false;
      own.add(member('s1', 'staff', active: false));
      await tester.pumpAndSettle();
      expect(find.text('Access turned off'), findsOneWidget);
      expect(find.text('SECRET PAGE'), findsNothing);
    });

    testWidgets('role changed while open: permissions are re-read', (tester) async {
      final own = StreamController<TeamMember?>();
      addTearDown(own.close);
      var role = AdminRole.staff;
      var reads = 0;
      await pumpApp(tester, const AdminGuard(child: Text('PAGE')), guardOverrides(
        admin: () async {
          reads++;
          return tAdmin(role, uid: 's1');
        },
        user: FakeUser('s1', 's1@example.com'),
        own: (_) => own.stream,
      ));
      own.add(member('s1', 'staff'));
      await tester.pumpAndSettle();
      final before = reads;
      role = AdminRole.manager;
      own.add(member('s1', 'manager'));
      await tester.pumpAndSettle();
      expect(reads, before + 1);
      own.add(member('s1', 'manager')); // same again: no extra read
      await tester.pumpAndSettle();
      expect(reads, before + 1);
    });
  });

  // ══ Team & access ══════════════════════════════════════════════════════════
  group('Team & access', () {
    late FakeTeam team;
    setUp(() {
      team = FakeTeam()
        ..team = [member('owner1', 'owner', name: 'Jitendra'), member('mgr1', 'manager', name: 'Anita'), member('st1', 'staff', name: 'Rahul'), member('off1', 'staff', active: false, name: 'Old Tablet')]
        ..requests = [AccessRequest(uid: 'new1', email: 'ravi@gmail.com', displayName: 'Ravi K', attempts: 3, lastAt: DateTime.utc(2026, 11, 16, 10, 12))];
    });
    List<Override> ov([AdminRole role = AdminRole.owner]) => [teamRepositoryProvider.overrideWithValue(team), adminAs(role)];

    testWidgets('a manager and a staff member are told it is owner-only', (tester) async {
      for (final r in [AdminRole.manager, AdminRole.staff]) {
        await pumpApp(tester, const TeamPage(), ov(r));
        expect(find.byKey(const Key('team-owner-only')), findsOneWidget);
        expect(find.byKey(const Key('request-new1')), findsNothing);
      }
    });

    testWidgets('owner sees the waiting person (tries, last time in India time) and the team', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      expect(find.text('Waiting for access'), findsOneWidget);
      expect(find.text('ravi@gmail.com'), findsOneWidget);
      expect(find.textContaining('tried 3×'), findsOneWidget);
      expect(find.textContaining('3:42 pm'), findsOneWidget);
      expect(find.text('Team (4)'), findsOneWidget);
      expect(find.text('Jitendra (you)'), findsOneWidget);
      expect(find.textContaining('turned off'), findsOneWidget);
    });

    testWidgets('your own row has no role dropdown and no switch', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      expect(find.byKey(const Key('role-owner1')), findsNothing);
      expect(find.byKey(const Key('active-owner1')), findsNothing);
      expect(find.byKey(const Key('role-mgr1')), findsOneWidget);
      expect(find.byKey(const Key('active-mgr1')), findsOneWidget);
    });

    testWidgets('Link: role defaults to the LEAST power (Staff) and is confirmed in words', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.byKey(const Key('link-new1')));
      await tester.pumpAndSettle();
      expect(find.text('Give access as Staff'), findsOneWidget);
      await tester.tap(find.byKey(const Key('link-confirm')));
      await tester.pumpAndSettle();
      expect(team.calls, ['link new1 staff by owner1']);
      expect(find.textContaining('ravi@gmail.com can now sign in as Staff'), findsOneWidget);
    });

    testWidgets('Link as Manager, and as Owner, pass the chosen role', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.byKey(const Key('link-new1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('role-option-manager')));
      await tester.pumpAndSettle();
      expect(find.text('Give access as Manager'), findsOneWidget);
      await tester.tap(find.byKey(const Key('role-option-owner')));
      await tester.pumpAndSettle();
      expect(find.text('Give access as Owner'), findsOneWidget);
      expect(find.textContaining('FULL access'), findsOneWidget);
      await tester.tap(find.byKey(const Key('link-confirm')));
      await tester.pumpAndSettle();
      expect(team.calls, ['link new1 owner by owner1']);
    });

    testWidgets('Cancel in the Link dialog gives nobody access', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.byKey(const Key('link-new1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(team.calls, isEmpty);
    });

    testWidgets('Dismiss removes the request without giving access', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(team.calls, ['dismiss new1']);
    });

    testWidgets('change a role: asks first, then writes', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.byKey(const Key('role-st1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manager').last);
      await tester.pumpAndSettle();
      expect(find.text('Make Rahul Manager?'), findsOneWidget);
      expect(team.calls, isEmpty, reason: 'nothing before the confirmation');
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(team.calls, ['role st1 manager']);
    });

    testWidgets('turning someone OFF asks first; turning ON does not', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.byKey(const Key('active-st1')));
      await tester.pumpAndSettle();
      expect(find.text('Turn off Rahul?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(team.calls, isEmpty);
      await tester.tap(find.byKey(const Key('active-off1')));
      await tester.pumpAndSettle();
      expect(team.calls, ['active off1 true']);
    });

    testWidgets('"changed meanwhile" tells the owner nothing was written', (tester) async {
      team.nextChange = TeamChange.changedMeanwhile;
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.byKey(const Key('active-off1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Someone else changed this person first'), findsOneWidget);
    });

    testWidgets('an odd role in an old document is shown in words, not hidden', (tester) async {
      team.team = [member('owner1', 'owner'), member('odd', 'Owner', name: 'Odd One')];
      await pumpApp(tester, const TeamPage(), ov());
      expect(find.textContaining('unknown role "Owner" — treated as Staff'), findsOneWidget);
    });

    testWidgets('an old document without createdAt says "Added: unknown", not "today"', (tester) async {
      team.team = [member('owner1', 'owner'), const TeamMember(uid: 'old', email: 'o@x.com', name: 'Old', rawRole: 'staff', active: true)];
      await pumpApp(tester, const TeamPage(), ov());
      expect(find.textContaining('Added: unknown'), findsOneWidget);
    });

    testWidgets('nobody waiting: friendly empty state', (tester) async {
      team.requests = [];
      await pumpApp(tester, const TeamPage(), ov());
      expect(find.byKey(const Key('no-requests')), findsOneWidget);
    });

    testWidgets('Clear all is not offered for a single request', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      expect(find.text('Clear all requests'), findsNothing);
    });

    testWidgets('Clear all (spam) asks first, then clears', (tester) async {
      team.requests = [for (var i = 0; i < 3; i++) AccessRequest(uid: 'n$i', email: 'n$i@x.com')];
      await pumpApp(tester, const TeamPage(), ov());
      await tester.tap(find.text('Clear all requests'));
      await tester.pumpAndSettle();
      expect(find.text('Clear all 3 requests?'), findsOneWidget);
      await tester.tap(find.text('Yes'));
      await tester.pumpAndSettle();
      expect(team.calls, ['clear 3']);
    });

    testWidgets('the role table shows the three roles from PermissionService', (tester) async {
      await pumpApp(tester, const TeamPage(), ov());
      await tester.scrollUntilVisible(find.text('Settings'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('What each role can do'), findsOneWidget);
      expect(find.text('Sold-out switch'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });
  });

  // ══ Activity history ═══════════════════════════════════════════════════════
  group('Activity history', () {
    late FakeActivityRepo act;
    late FakeTeam team;
    final base = DateTime.now().toUtc();
    ActivityEntry e(String id, String who, String role, String area, String summary, DateTime at, {int retain = 7}) =>
        ActivityEntry(id: id, at: at, actorUid: who, actorName: who, actorRole: role, area: area, action: 'x', summary: summary, device: 'Chrome / Windows', retainDays: retain);
    setUp(() {
      team = FakeTeam()..team = [member('owner1', 'owner', name: 'Jitendra'), member('rahul', 'staff', name: 'Rahul K')];
      act = FakeActivityRepo()
        ..entries = [
          e('1', 'rahul', 'staff', 'items', 'Sold out: Masala Chai — LIVE', base.subtract(const Duration(minutes: 5))),
          e('2', 'owner1', 'owner', 'menu', 'Published the menu (7 changes) — LIVE', base.subtract(const Duration(minutes: 30))),
          e('3', 'rahul', 'staff', 'items', 'Changed price of "Chai" ₹40 → ₹45 (draft)', base.subtract(const Duration(days: 9))),
        ];
    });
    List<Override> ov([AdminRole role = AdminRole.owner]) => [activityRepositoryProvider.overrideWithValue(act), teamRepositoryProvider.overrideWithValue(team), adminAs(role)];

    testWidgets('only the owner can open it', (tester) async {
      await pumpApp(tester, const ActivityPage(), ov(AdminRole.manager));
      expect(find.byKey(const Key('activity-owner-only')), findsOneWidget);
      expect(act.fetches, 0, reason: 'a manager triggers no reads');
    });

    testWidgets('shows who, what, where and when (India time), grouped by day, live name wins', (tester) async {
      await pumpApp(tester, const ActivityPage(), ov());
      expect(find.text('Sold out: Masala Chai — LIVE'), findsOneWidget);
      expect(find.textContaining('Rahul K (Staff)'), findsWidgets, reason: 'live name from the Team list');
      expect(find.textContaining('Items'), findsWidgets);
      expect(find.textContaining('Chrome / Windows'), findsWidgets);
      expect(find.text('Today'), findsOneWidget);
    });

    testWidgets('an entry past its retention is greyed and says so', (tester) async {
      await pumpApp(tester, const ActivityPage(), ov());
      expect(find.textContaining('· older than 7 days'), findsOneWidget);
    });

    testWidgets('filter by person', (tester) async {
      await pumpApp(tester, const ActivityPage(), ov());
      await tester.tap(find.byKey(const Key('filter-person')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jitendra').last);
      await tester.pumpAndSettle();
      expect(find.text('Published the menu (7 changes) — LIVE'), findsOneWidget);
      expect(find.text('Sold out: Masala Chai — LIVE'), findsNothing);
    });

    testWidgets('filter by area', (tester) async {
      await pumpApp(tester, const ActivityPage(), ov());
      await tester.tap(find.byKey(const Key('filter-area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish / restore').last);
      await tester.pumpAndSettle();
      expect(find.text('Published the menu (7 changes) — LIVE'), findsOneWidget);
      expect(find.text('Sold out: Masala Chai — LIVE'), findsNothing);
    });

    testWidgets('a filter with no match says so (and offers more when more exist)', (tester) async {
      act.hasMore = true;
      await pumpApp(tester, const ActivityPage(), ov());
      await tester.tap(find.byKey(const Key('filter-area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('activity-empty')), findsOneWidget);
      expect(find.textContaining('load more'), findsOneWidget);
    });

    testWidgets('Load older entries appends the next page', (tester) async {
      act.hasMore = true;
      act.more = [e('9', 'rahul', 'staff', 'items', 'Older thing', base.subtract(const Duration(days: 12)))];
      await pumpApp(tester, const ActivityPage(), ov());
      await tester.tap(find.byKey(const Key('activity-load-more')));
      await tester.pumpAndSettle();
      expect(find.text('Older thing'), findsOneWidget);
      expect(find.byKey(const Key('activity-load-more')), findsNothing);
    });

    testWidgets('empty history', (tester) async {
      act.entries = [];
      await pumpApp(tester, const ActivityPage(), ov());
      expect(find.text('Nothing recorded yet.'), findsOneWidget);
    });

    testWidgets('delete button is disabled when there is nothing to delete', (tester) async {
      act.deletable = 0;
      await pumpApp(tester, const ActivityPage(), ov());
      final b = tester.widget<FilledButton>(find.byKey(const Key('delete-old-button')));
      expect(b.onPressed, isNull);
      expect(find.text('Nothing to delete right now.'), findsOneWidget);
    });

    testWidgets('delete: asks with the count, deletes, reloads, and records the clean-up', (tester) async {
      act.deletable = 12;
      await pumpApp(tester, const ActivityPage(), ov());
      expect(find.textContaining('12 old entries can be deleted'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-old-button')));
      await tester.pumpAndSettle();
      expect(find.text('Delete old history?'), findsOneWidget);
      expect(find.textContaining('12 entries'), findsOneWidget);
      expect(act.deleteCalls, 0);
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(act.deleteCalls, 1);
      expect(find.textContaining('Deleted 12 old entries'), findsOneWidget);
      expect(find.text('Nothing to delete right now.'), findsOneWidget);
      expect(rows.where((r) => r['action'] == 'logs.activity.delete'), hasLength(1));
    });

    testWidgets('Cancel deletes nothing', (tester) async {
      act.deletable = 3;
      await pumpApp(tester, const ActivityPage(), ov());
      await tester.tap(find.byKey(const Key('delete-old-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(act.deleteCalls, 0);
    });

    testWidgets('server refuses (wrong device clock): explained, nothing claimed deleted', (tester) async {
      act.deletable = 3;
      act.deleteError = Exception('[cloud_firestore/permission-denied] denied');
      await pumpApp(tester, const ActivityPage(), ov());
      await tester.tap(find.byKey(const Key('delete-old-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
      expect(find.textContaining("device's clock may be wrong"), findsOneWidget);
      expect(rows.where((r) => r['action'] == 'logs.activity.delete'), isEmpty);
    });

    testWidgets('load failure shows the error', (tester) async {
      final bad = _FailingActivity();
      await pumpApp(tester, const ActivityPage(), [activityRepositoryProvider.overrideWithValue(bad), teamRepositoryProvider.overrideWithValue(team), adminAs(AdminRole.owner)]);
      expect(find.textContaining('Could not load history'), findsOneWidget);
    });
  });

  // ══ Menu recovery ══════════════════════════════════════════════════════════
  group('Menu recovery', () {
    late FakeRecoveryRepo rec;
    final draft = tDraft(
      [tSec('s1', 'Tea')],
      [tItem('i1', 's1', name: 'Chai', price: 55), tItem('i9', 's1', name: 'Added later', price: 10, sort: 1)],
    );
    RecoveryPoint pt(String id, DateTime at, {double chai = 40}) {
      final d = tDraft([tSec('s1', 'Tea')], [tItem('i1', 's1', name: 'Chai', price: chai), tItem('i2', 's1', name: 'Samosa', price: 20, sort: 1)]);
      return RecoveryPoint(id: id, at: at, publishedByName: 'Anita', sections: [for (final s in d.sections) s.toJson()], items: [for (final i in d.items) i.toJson()]);
    }

    // 7 change days, one point each: 10..16 Nov 2026 (noon IST).
    List<RecoveryPoint> sevenDays() => [for (var d = 16; d >= 10; d--) pt('p$d', DateTime.utc(2026, 11, d, 6, 30))];

    setUp(() => rec = FakeRecoveryRepo()..points = sevenDays());

    List<Override> ov({AdminRole role = AdminRole.owner, String? email = 'singh.jitendra1620@gmail.com', int pending = 0, bool withDraft = true}) => [
          recoveryRepositoryProvider.overrideWithValue(rec),
          adminAs(role),
          signedInEmailProvider.overrideWithValue(email),
          if (withDraft) draftStreamProvider.overrideWith((ref) => Stream.value(draft)),
          pendingChangesProvider.overrideWithValue(PendingChanges(any: pending > 0, count: pending, canDiscard: true)),
        ];

    testWidgets('only the owner can open it', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov(role: AdminRole.manager));
      expect(find.byKey(const Key('recovery-owner-only')), findsOneWidget);
    });

    testWidgets('lists the LAST 5 change days, each restorable; the other 2 are "older"', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov());
      for (final d in [16, 15, 14, 13, 12]) {
        expect(find.byKey(Key('restore-p$d')), findsOneWidget, reason: 'day $d');
      }
      expect(find.byKey(const Key('restore-p11')), findsNothing);
      expect(find.byKey(const Key('restore-p10')), findsNothing);
      expect(find.textContaining('2 older recovery points'), findsOneWidget);
      expect(find.textContaining('cannot be restored'), findsOneWidget);
    });

    testWidgets('only the named owner sees the Delete button; another owner is told who can', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov());
      expect(find.byKey(const Key('recovery-delete')), findsOneWidget);
      await pumpApp(tester, const RecoveryPage(), ov(email: 'someone.else@gmail.com'));
      expect(find.byKey(const Key('recovery-delete')), findsNothing);
      expect(find.textContaining('Only the main owner account can delete them'), findsOneWidget);
      await pumpApp(tester, const RecoveryPage(), ov(email: null));
      expect(find.byKey(const Key('recovery-delete')), findsNothing);
    });

    testWidgets('exactly 5 change days: nothing older, no Delete card', (tester) async {
      rec.points = sevenDays().take(5).toList();
      await pumpApp(tester, const RecoveryPage(), ov());
      expect(find.byKey(const Key('older-points')), findsNothing);
    });

    testWidgets('no points yet: friendly empty state', (tester) async {
      rec.points = [];
      await pumpApp(tester, const RecoveryPage(), ov());
      expect(find.byKey(const Key('recovery-empty')), findsOneWidget);
    });

    testWidgets('Restore: shows what will change, writes only after Confirm, then goes to the Dashboard', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov());
      await tester.tap(find.byKey(const Key('restore-p14')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('restore-dialog')), findsOneWidget);
      expect(find.textContaining('DRAFT'), findsOneWidget);
      expect(find.textContaining('1 item(s) come back'), findsOneWidget); // Samosa
      expect(find.textContaining('1 item(s) added since will be removed'), findsOneWidget);
      expect(find.textContaining('1 price(s) change'), findsOneWidget); // 55 -> 40
      expect(find.textContaining('Sold-out switches keep their CURRENT state'), findsOneWidget);
      expect(rec.restored, isEmpty, reason: 'nothing before Confirm');
      await tester.tap(find.byKey(const Key('restore-confirm')));
      await tester.pumpAndSettle();
      expect(rec.restored, ['p14']);
      expect(find.text('DASHBOARD'), findsOneWidget);
    });

    testWidgets('Cancel restores nothing', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov());
      await tester.tap(find.byKey(const Key('restore-p14')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(rec.restored, isEmpty);
      expect(find.text('DASHBOARD'), findsNothing);
    });

    testWidgets('unpublished changes in the draft are called out before they are replaced', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov(pending: 4));
      await tester.tap(find.byKey(const Key('restore-p14')));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 unpublished change(s)'), findsOneWidget);
      expect(find.textContaining('"Discard" on the Publish bar'), findsOneWidget);
    });

    testWidgets('no draft yet: asks the owner to open Items first, writes nothing', (tester) async {
      await pumpApp(tester, const RecoveryPage(), [...ov(withDraft: false), draftStreamProvider.overrideWith((ref) => Stream<DraftData?>.value(null))]);
      await tester.tap(find.byKey(const Key('restore-p14')));
      await tester.pumpAndSettle();
      expect(find.textContaining('draft is not ready'), findsOneWidget);
      expect(rec.restored, isEmpty);
    });

    testWidgets('a failed restore stays on the page and does not claim success', (tester) async {
      rec.status = RestoreStatus.noDraft;
      await pumpApp(tester, const RecoveryPage(), ov());
      await tester.tap(find.byKey(const Key('restore-p14')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('restore-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('DASHBOARD'), findsNothing);
      expect(find.textContaining('There is no draft yet'), findsOneWidget);
    });

    testWidgets('Delete older: confirm says how many; only points older than the last 5 days go', (tester) async {
      await pumpApp(tester, const RecoveryPage(), ov());
      await tester.tap(find.byKey(const Key('recovery-delete')));
      await tester.pumpAndSettle();
      expect(find.textContaining('permanently deletes 2 recovery points'), findsOneWidget);
      expect(rec.deleteCalls, 0);
      await tester.tap(find.byKey(const Key('recovery-delete-confirm')));
      await tester.pumpAndSettle();
      expect(rec.deleteCalls, 1);
    });

    testWidgets('server refusal (not the named account) is explained', (tester) async {
      rec.deleteError = Exception('[cloud_firestore/permission-denied] x');
      await pumpApp(tester, const RecoveryPage(), ov());
      await tester.tap(find.byKey(const Key('recovery-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recovery-delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Only the main owner account can delete recovery points.'), findsOneWidget);
    });
  });

  // ══ Dashboard cards ════════════════════════════════════════════════════════
  group('Dashboard cards', () {
    List<Override> ov(AdminRole role, {int waiting = 0}) => [adminAs(role), waitingRequestsCountProvider.overrideWith((ref) async => waiting)];

    testWidgets('owner sees Team, Activity and Recovery; Team shows the waiting count', (tester) async {
      await pumpApp(tester, const Scaffold(body: OwnerToolsCards()), ov(AdminRole.owner, waiting: 2));
      expect(find.byKey(const Key('team-card')), findsOneWidget);
      expect(find.byKey(const Key('activity-card')), findsOneWidget);
      expect(find.byKey(const Key('recovery-card')), findsOneWidget);
      expect(find.text('2 waiting for access'), findsOneWidget);
    });

    testWidgets('no one waiting: calm wording, no count', (tester) async {
      await pumpApp(tester, const Scaffold(body: OwnerToolsCards()), ov(AdminRole.owner));
      expect(find.text('Who can sign in, their roles, requests'), findsOneWidget);
    });

    testWidgets('manager and staff see none of them', (tester) async {
      for (final r in [AdminRole.manager, AdminRole.staff]) {
        await pumpApp(tester, const Scaffold(body: OwnerToolsCards()), ov(r, waiting: 5));
        expect(find.byKey(const Key('team-card')), findsNothing);
        expect(find.byKey(const Key('activity-card')), findsNothing);
        expect(find.byKey(const Key('recovery-card')), findsNothing);
      }
    });

    testWidgets('the cards open their pages', (tester) async {
      await pumpApp(tester, const Scaffold(body: OwnerToolsCards()), ov(AdminRole.owner));
      await tester.tap(find.byKey(const Key('activity-card')));
      await tester.pumpAndSettle();
      expect(find.text('ACTIVITY PAGE'), findsOneWidget);
    });
  });
}

class _FailingTeam extends FakeTeam {
  @override
  Future<void> recordAccessAttempt({required String uid, required String email, String? displayName}) async =>
      throw Exception('permission-denied');
}

class _FailingActivity extends FakeActivityRepo {
  @override
  Future<ActivityBatch> fetchPage({DocumentSnapshot<Map<String, dynamic>>? after, int limit = 100}) async => throw Exception('unavailable');
}
