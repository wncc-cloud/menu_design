import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/activity/activity_log.dart';
import '../../shared/models/admin_model.dart';
import '../team/team_providers.dart';
import 'access_denied_page.dart';
import 'auth_provider.dart';

/// Wraps every protected admin page.
/// Shows a spinner while the admins collection check is in-flight, then:
///  * the page when the person is an active admin;
///  * "turned off" when their admin doc exists but is inactive;
///  * "access requested" when the doc is MISSING (and leaves a note for the owner);
///  * "could not check" with Retry on a READ ERROR (offline, quota): this case
///    NEVER leaves a request, or every flaky connection would look like a stranger.
class AdminGuard extends ConsumerWidget {
  final Widget child;
  const AdminGuard({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adminAsync = ref.watch(currentAdminProvider);

    // Notice "you were turned off / your role changed" while the page is open
    // (plan 1b, G9). The type of currentAdminProvider is unchanged.
    final uid = ref.watch(authStateChangesProvider).asData?.value?.uid;
    if (uid != null) {
      ref.listen(ownAdminProvider(uid), (_, next) {
        if (!next.hasValue) return;
        final live = next.value;
        final cur = ref.read(currentAdminProvider).asData?.value;
        final differs = live == null
            ? cur != null
            : cur == null || cur.active != live.active || cur.role.name != live.effectiveRole;
        if (differs) ref.invalidate(currentAdminProvider);
      });
    }

    return adminAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => const AccessDeniedPage(reason: AccessReason.checkFailed),
      data: (admin) {
        if (admin == null) return const AccessDeniedPage(reason: AccessReason.notSetUp);
        if (!admin.active) return const AccessDeniedPage(reason: AccessReason.turnedOff);
        return _SessionStart(admin: admin, child: child);
      },
    );
  }
}

/// Records "signed in" once per app load, then shows [child].
class _SessionStart extends ConsumerStatefulWidget {
  final AdminModel admin;
  final Widget child;
  const _SessionStart({required this.admin, required this.child});

  @override
  ConsumerState<_SessionStart> createState() => _SessionStartState();
}

class _SessionStartState extends ConsumerState<_SessionStart> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        final once = ref.read(sessionStartOnceProvider);
        if (once.done) return;
        once.done = true;
        String? email;
        try {
          email = FirebaseAuth.instance.currentUser?.email;
        } catch (_) {}
        activityLog.record(
          actorFromAdmin(widget.admin, fallbackEmail: email),
          const ActivityEvent(action: 'session.start', area: 'session', summary: 'Opened the admin panel'),
        );
      } catch (_) {
        // Never let logging touch the page.
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
