import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/client_log.dart';
import '../team/team_providers.dart';
import 'auth_provider.dart';

/// Why the guard shows this page (plan 1b section 2.3).
enum AccessReason {
  /// No admin document for this account: they are asked to wait for the owner,
  /// and a request is left in the owner's Team screen.
  notSetUp,

  /// The admin document exists but `active` is false.
  turnedOff,

  /// The check itself failed (offline, quota): NOT a stranger, no request.
  checkFailed,
}

class AccessDeniedPage extends ConsumerStatefulWidget {
  final AccessReason reason;
  const AccessDeniedPage({super.key, this.reason = AccessReason.notSetUp});

  @override
  ConsumerState<AccessDeniedPage> createState() => _AccessDeniedPageState();
}

class _AccessDeniedPageState extends ConsumerState<AccessDeniedPage> {
  @override
  void initState() {
    super.initState();
    if (widget.reason == AccessReason.notSetUp) {
      // Best effort: the page works the same if this fails.
      Future.microtask(_leaveRequest);
    }
  }

  Future<void> _leaveRequest() async {
    try {
      final user = ref.read(authStateChangesProvider).asData?.value;
      final email = user?.email;
      if (user == null || email == null || email.isEmpty) return; // signed out: nothing to record
      // One try per account per app load: pressing "Check again" is not a new try.
      if (!ref.read(accessRequestedProvider).add(user.uid)) return;
      await ref.read(teamRepositoryProvider).recordAccessAttempt(
            uid: user.uid,
            email: email,
            displayName: user.displayName,
          );
    } catch (e, st) {
      logClientWarn('AccessDenied.request', e, stackTrace: st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateChangesProvider).asData?.value;
    final reason = widget.reason;
    final (icon, color, title, body) = switch (reason) {
      AccessReason.notSetUp => (
          Icons.hourglass_top,
          Colors.orange,
          'Access requested',
          'Your account is not set up for this panel yet.\n'
              'The cafe owner can now see your request and give you access.',
        ),
      AccessReason.turnedOff => (
          Icons.block,
          Colors.red,
          'Access turned off',
          'Your access to this panel was turned off.\nContact the cafe owner.',
        ),
      AccessReason.checkFailed => (
          Icons.wifi_off,
          Colors.grey,
          'Could not check your access',
          'We could not reach the server. Check your connection and try again.',
        ),
    };

    return Scaffold(
      backgroundColor: const Color(0xFFF1F8E9),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 72, color: color),
                const SizedBox(height: 24),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Text(body, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey[700])),
                if (user?.email != null) ...[
                  const SizedBox(height: 16),
                  Text('Signed in as ${user!.email}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 24),
                if (reason != AccessReason.turnedOff)
                  FilledButton.icon(
                    // Re-reads the admin document: opens the panel once the owner has linked you.
                    onPressed: () => ref.invalidate(currentAdminProvider),
                    icon: const Icon(Icons.refresh),
                    label: Text(reason == AccessReason.notSetUp ? 'Check again' : 'Try again'),
                  ),
                if (reason == AccessReason.notSetUp && user?.email != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '${user!.uid} (signed in as ${user.email})'));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied. Send it to the owner.')));
                      }
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy my sign-in note'),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  // Sign out — router redirect handles navigation back to /admin.
                  onPressed: () => ref.read(authServiceProvider).signOut(),
                  icon: const Icon(Icons.logout, color: Colors.red),
                  label: const Text('Sign out / use another account', style: TextStyle(color: Colors.red)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    side: const BorderSide(color: Colors.red),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
