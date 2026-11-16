import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/permissions/permission_service.dart';
import '../auth/auth_provider.dart';
import 'team_providers.dart';

const _green = Color(0xFF2E7D32);

/// Dashboard cards for the owner-only tools of Phase 1b: Team & access (with the
/// number of people waiting), Activity history and Menu recovery. Nothing is
/// shown to managers or staff. Own file with no `dart:html` so it can be tested.
class OwnerToolsCards extends ConsumerWidget {
  const OwnerToolsCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(currentAdminProvider).asData?.value;
    if (admin == null || !PermissionService(admin).canManageAdmins) return const SizedBox.shrink();
    final waiting = ref.watch(waitingRequestsCountProvider).asData?.value ?? 0;
    return Column(
      children: [
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            key: const Key('team-card'),
            leading: Badge(
              isLabelVisible: waiting > 0,
              label: Text('$waiting'),
              child: const Icon(Icons.group_outlined, color: _green),
            ),
            title: const Text('Team & access', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              waiting > 0 ? '$waiting waiting for access' : 'Who can sign in, their roles, requests',
              key: const Key('team-card-subtitle'),
              style: const TextStyle(fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/admin/team'),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            key: const Key('activity-card'),
            leading: const Icon(Icons.history_toggle_off, color: _green),
            title: const Text('Activity history', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Who did what, where and when', style: TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/admin/activity'),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            key: const Key('recovery-card'),
            leading: const Icon(Icons.restore, color: _green),
            title: const Text('Menu recovery', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Go back to the menu of one of the last 5 change days', style: TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/admin/recovery'),
          ),
        ),
      ],
    );
  }
}
