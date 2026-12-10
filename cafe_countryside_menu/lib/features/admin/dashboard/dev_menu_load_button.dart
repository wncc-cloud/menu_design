/// DEV project only (see `kMenuDev`): "Load menu backup" on the admin dashboard.
library;

import 'dart:html' as html;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/client_log.dart';
import '../sections/sections_provider.dart';
import 'dev_menu_backup.dart';

class DevMenuLoadButton extends ConsumerStatefulWidget {
  const DevMenuLoadButton({super.key});

  @override
  ConsumerState<DevMenuLoadButton> createState() => _DevMenuLoadButtonState();
}

class _DevMenuLoadButtonState extends ConsumerState<DevMenuLoadButton> {
  bool _busy = false;

  void _pick() {
    final input = html.FileUploadInputElement()..accept = '.json';
    input.onChange.first.then((_) {
      final file = input.files?.firstOrNull;
      if (file == null) return;
      final reader = html.FileReader();
      reader.onLoad.first.then((_) => _load(reader.result as String));
      reader.readAsText(file);
    });
    input.click();
  }

  Future<void> _load(String text) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final uid = FirebaseAuth.instance.currentUser!.uid;
      final draft = draftFromMenuBackup(text, adminUid: uid, now: DateTime.now());
      final repo = ref.read(draftRepositoryProvider);
      await repo.saveDraft(draft);
      await repo.publishMenu(draft: draft, publishedBy: uid);
      messenger.showSnackBar(
          SnackBar(content: Text('Loaded ${draft.sections.length} sections and ${draft.items.length} items.')));
    } catch (e, st) {
      logClientError('Admin.devMenuLoad', e, stackTrace: st);
      messenger.showSnackBar(SnackBar(content: Text('Could not load the backup: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: _busy ? null : _pick,
        icon: const Icon(Icons.upload_outlined),
        label: Text(_busy ? 'Loading…' : 'DEV: load menu backup (replaces this menu)'),
      );
}
