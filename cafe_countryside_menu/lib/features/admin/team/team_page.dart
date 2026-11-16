import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/activity/activity_core.dart';
import '../../../core/logging/client_log.dart';
import '../../../core/time_format.dart';
import '../../shared/models/admin_model.dart';
import '../../shared/models/team_models.dart';
import '../../shared/permissions/permission_service.dart';
import '../../shared/repositories/team_repository.dart';
import '../auth/auth_provider.dart';
import 'team_providers.dart';

const _green = Color(0xFF2E7D32);

/// Admin > Team & access (owner only, plan/phase1b.md): who is waiting for
/// access, who has it, and what each role can do.
class TeamPage extends ConsumerWidget {
  const TeamPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(currentAdminProvider).asData?.value;
    final allowed = admin != null && PermissionService(admin).canManageAdmins;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('Team & access', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: !allowed
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Only the owner can open this page.', key: Key('team-owner-only'), textAlign: TextAlign.center),
              ),
            )
          : _TeamBody(me: admin),
    );
  }
}

class _TeamBody extends ConsumerWidget {
  final AdminModel me;
  const _TeamBody({required this.me});

  ActivityActor get _actor => actorFromAdmin(me)!;

  void _say(BuildContext context, String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _guarded(BuildContext context, String source, Future<void> Function() work) async {
    try {
      await work();
    } catch (e, st) {
      logClientError(source, e, stackTrace: st);
      if (context.mounted) _say(context, 'Could not save: $e');
    }
  }

  Future<void> _link(BuildContext context, WidgetRef ref, AccessRequest r) async {
    final role = await showDialog<String>(context: context, builder: (_) => LinkDialog(request: r));
    if (role == null || !context.mounted) return;
    await _guarded(context, 'Team.link', () async {
      await ref.read(teamRepositoryProvider).link(r, role, _actor);
      ref.invalidate(waitingRequestsCountProvider);
      if (context.mounted) _say(context, '${r.email} can now sign in as ${roleTitle(role)}.');
    });
  }

  Future<void> _changeRole(BuildContext context, WidgetRef ref, TeamMember m, String role) async {
    if (role == m.rawRole) return;
    final ok = await _confirm(
      context,
      'Make ${m.display} ${roleTitle(role)}?',
      m.rawRole == 'owner'
          ? '${m.display} will no longer be an owner.'
          : role == 'owner'
              ? '${m.display} will get FULL access, including this page.'
              : 'Their abilities change straight away.',
    );
    if (ok != true || !context.mounted) return;
    await _guarded(context, 'Team.role', () async {
      final r = await ref.read(teamRepositoryProvider).changeRole(m, role, _actor);
      if (context.mounted) _say(context, _changeText(r, '${m.display} is now ${roleTitle(role)}.'));
    });
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref, TeamMember m, bool active) async {
    if (!active) {
      final ok = await _confirm(context, 'Turn off ${m.display}?', 'They will not be able to open the admin panel until you turn them on again.');
      if (ok != true || !context.mounted) return;
    }
    await _guarded(context, 'Team.active', () async {
      final r = await ref.read(teamRepositoryProvider).setActive(m, active, _actor);
      if (context.mounted) _say(context, _changeText(r, active ? '${m.display} can sign in again.' : '${m.display} is turned off.'));
    });
  }

  static String _changeText(TeamChange r, String done) => switch (r) {
        TeamChange.done => done,
        TeamChange.changedMeanwhile => 'Someone else changed this person first. The list was reloaded — check and try again.',
        TeamChange.notFound => 'That person no longer exists.',
      };

  Future<bool?> _confirm(BuildContext context, String title, String body) => showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Yes')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(accessRequestsProvider);
    final team = ref.watch(teamProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _section('Waiting for access'),
        requests.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('Could not load requests: $e'),
          data: (list) {
            if (list.isEmpty) {
              return const Card(
                child: ListTile(
                  key: Key('no-requests'),
                  leading: Icon(Icons.inbox_outlined),
                  title: Text('No one is waiting'),
                  subtitle: Text('When someone signs in with Google and has no access, they appear here.'),
                ),
              );
            }
            return Column(
              children: [
                for (final r in list) _RequestTile(request: r, onLink: () => _link(context, ref, r), onDismiss: () => _guarded(context, 'Team.dismiss', () async {
                      await ref.read(teamRepositoryProvider).dismiss(r, _actor);
                      ref.invalidate(waitingRequestsCountProvider);
                    })),
                if (list.length > 1)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _guarded(context, 'Team.clear', () async {
                        final ok = await _confirm(context, 'Clear all ${list.length} requests?', 'Nobody is given access. People can ask again by signing in.');
                        if (ok != true) return;
                        await ref.read(teamRepositoryProvider).clearRequests(list, _actor);
                        ref.invalidate(waitingRequestsCountProvider);
                      }),
                      child: const Text('Clear all requests'),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        team.when(
          loading: () => const SizedBox.shrink(),
          error: (e, _) => Text('Could not load the team: $e'),
          data: (list) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _section('Team (${list.length})'),
              for (final m in list) _MemberTile(member: m, isMe: m.uid == me.uid, onRole: (r) => _changeRole(context, ref, m, r), onActive: (a) => _toggle(context, ref, m, a)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _section('What each role can do'),
        const RoleTable(),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: _green)),
      );
}

class _RequestTile extends StatelessWidget {
  final AccessRequest request;
  final VoidCallback onLink;
  final VoidCallback onDismiss;
  const _RequestTile({required this.request, required this.onLink, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final r = request;
    final last = r.lastAt == null ? 'just now' : formatIstDateTime(r.lastAt!);
    return Card(
      child: ListTile(
        key: Key('request-${r.uid}'),
        leading: const Icon(Icons.person_add_alt_1, color: Colors.orange),
        title: Text(r.email, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${r.displayName ?? 'No name shared'} · tried ${r.attempts}× · last: $last'),
        trailing: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(onPressed: onDismiss, child: const Text('Dismiss')),
            FilledButton(key: Key('link-${r.uid}'), onPressed: onLink, child: const Text('Link')),
          ],
        ),
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final TeamMember member;
  final bool isMe;
  final ValueChanged<String> onRole;
  final ValueChanged<bool> onActive;
  const _MemberTile({required this.member, required this.isMe, required this.onRole, required this.onActive});

  @override
  Widget build(BuildContext context) {
    final m = member;
    final since = m.createdAt == null ? 'Added: unknown' : 'Added ${formatIstDateTime(m.createdAt!)}';
    return Card(
      child: ListTile(
        key: Key('member-${m.uid}'),
        leading: Icon(m.active ? Icons.verified_user_outlined : Icons.block, color: m.active ? _green : Colors.red),
        title: Text(isMe ? '${m.display} (you)' : m.display, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [
            if (m.email.isNotEmpty) m.email,
            since,
            if (!m.active) 'turned off',
            if (!m.roleIsKnown) 'unknown role "${m.rawRole}" — treated as Staff',
          ].join(' · '),
          style: TextStyle(color: m.roleIsKnown ? null : Colors.red.shade700),
        ),
        trailing: isMe
            ? Chip(label: Text(roleTitle(m.effectiveRole)))
            : Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<String>(
                    key: Key('role-${m.uid}'),
                    value: m.roleIsKnown ? m.rawRole : null,
                    hint: Text(m.rawRole.isEmpty ? 'no role' : m.rawRole),
                    items: [for (final r in kRoles) DropdownMenuItem(value: r, child: Text(roleTitle(r)))],
                    onChanged: (r) => r == null ? null : onRole(r),
                  ),
                  Switch(key: Key('active-${m.uid}'), value: m.active, onChanged: onActive),
                ],
              ),
      ),
    );
  }
}

/// The three roles' abilities, read from [PermissionService] (never a second
/// copy that could drift).
List<({String label, bool owner, bool manager, bool staff})> roleAbilityRows() {
  PermissionService p(AdminRole r) =>
      PermissionService(AdminModel(uid: 'x', email: '', name: '', role: r, active: true, createdAt: DateTime(2000)));
  final o = p(AdminRole.owner), m = p(AdminRole.manager), s = p(AdminRole.staff);
  ({String label, bool owner, bool manager, bool staff}) row(String label, bool Function(PermissionService) f) =>
      (label: label, owner: f(o), manager: f(m), staff: f(s));
  return [
    row('Sold-out switch', (x) => x.canToggleAvailability),
    row('Edit items, prices & sections', (x) => x.canManageItems),
    row('Publish the menu', (x) => x.canPublish),
    row('Promotions & pop-up', (x) => x.canManagePromotions),
    row('Delete bug logs', (x) => x.canDeleteBugLogs),
    row('Settings', (x) => x.canManageBusinessSettings),
    row('Team, history, restore menu', (x) => x.canManageAdmins && x.canViewActivity && x.canRestoreMenu),
  ];
}

class RoleTable extends StatelessWidget {
  const RoleTable({super.key});

  @override
  Widget build(BuildContext context) {
    Widget mark(bool b) => Icon(b ? Icons.check : Icons.remove, size: 18, color: b ? _green : Colors.grey);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Table(
          columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(1)},
          children: [
            const TableRow(children: [
              SizedBox.shrink(),
              Center(child: Text('Owner', style: TextStyle(fontWeight: FontWeight.bold))),
              Center(child: Text('Manager', style: TextStyle(fontWeight: FontWeight.bold))),
              Center(child: Text('Staff', style: TextStyle(fontWeight: FontWeight.bold))),
            ]),
            for (final r in roleAbilityRows())
              TableRow(children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(r.label)),
                Center(child: mark(r.owner)),
                Center(child: mark(r.manager)),
                Center(child: mark(r.staff)),
              ]),
          ],
        ),
      ),
    );
  }
}

/// Pick a role for [request]; pops the role, or null on cancel.
class LinkDialog extends StatefulWidget {
  final AccessRequest request;
  const LinkDialog({super.key, required this.request});

  @override
  State<LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<LinkDialog> {
  String _role = 'staff'; // least power by default

  static const _blurb = {
    'staff': 'Can only use the sold-out switch.',
    'manager': 'Can edit items, sections, prices, promotions and publish. Cannot change settings or the team.',
    'owner': 'FULL access, including settings, team, history and restoring the menu.',
  };

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return AlertDialog(
      title: const Text('Give access'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r.email, style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('${r.displayName ?? 'No name shared'} · tried ${r.attempts}×'),
            const SizedBox(height: 12),
            RadioGroup<String>(
              groupValue: _role,
              onChanged: (v) => setState(() => _role = v ?? _role),
              child: Column(
                children: [
                  for (final role in const ['staff', 'manager', 'owner'])
                    RadioListTile<String>(
                      key: Key('role-option-$role'),
                      value: role,
                      title: Text(roleTitle(role)),
                      subtitle: Text(_blurb[role]!, style: const TextStyle(fontSize: 12)),
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('link-confirm'),
          onPressed: () => Navigator.of(context).pop(_role),
          child: Text('Give access as ${roleTitle(_role)}'),
        ),
      ],
    );
  }
}
