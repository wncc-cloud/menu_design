// Phase 1b: bugs and edge cases found in the end-to-end review.
import 'package:cafe_countryside_menu/features/admin/auth/admin_guard.dart';
import 'package:cafe_countryside_menu/features/admin/auth/auth_provider.dart';
import 'package:cafe_countryside_menu/features/admin/team/team_providers.dart';
import 'package:cafe_countryside_menu/features/shared/models/team_models.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'phase1b_screens_test.dart' as s;

void main() {
  testWidgets('a stranger who meets the access-denied page several times in one app load leaves ONE try, not many', (tester) async {
    final team = s.FakeTeam();
    final container = ProviderContainer(overrides: [
      teamRepositoryProvider.overrideWithValue(team),
      authStateChangesProvider.overrideWith((ref) => Stream<User?>.value(s.FakeUser('stranger', 'ravi@gmail.com', 'Ravi'))),
      currentAdminProvider.overrideWith((ref) async => null),
      ownAdminProvider.overrideWith((ref, uid) => Stream<TeamMember?>.value(null)),
    ]);
    addTearDown(container.dispose);

    Future<void> openAdminPage(String name) async {
      // A new AdminGuard = going to another admin page (or the page being rebuilt).
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp(home: AdminGuard(child: Text(name)))));
      await tester.pumpAndSettle();
    }

    await openAdminPage('PAGE 1');
    await openAdminPage('PAGE 2');
    await openAdminPage('PAGE 3');
    expect(find.text('Access requested'), findsOneWidget);
    expect(team.attempts, hasLength(1), reason: 'one try per account per app load');
  });

  testWidgets('a different account signing in later in the same app load still leaves its own request', (tester) async {
    final team = s.FakeTeam();
    final container = ProviderContainer(overrides: [
      teamRepositoryProvider.overrideWithValue(team),
      authStateChangesProvider.overrideWith((ref) => Stream<User?>.value(s.FakeUser('A', 'a@gmail.com'))),
      currentAdminProvider.overrideWith((ref) async => null),
      ownAdminProvider.overrideWith((ref, uid) => Stream<TeamMember?>.value(null)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: AdminGuard(child: Text('P')))));
    await tester.pumpAndSettle();
    // Another account's try is tracked separately.
    expect(container.read(accessRequestedProvider).add('B'), isTrue);
    expect(container.read(accessRequestedProvider).add('A'), isFalse);
    expect(team.attempts, hasLength(1));
  });
}
