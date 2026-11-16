import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../constants/app_constants.dart';
import '../logging/app_log.dart' as app_log;
import '../logging/user_agent.dart';
import 'activity_core.dart';

export 'activity_core.dart';

const _buildId = String.fromEnvironment('BUILD_ID');

/// Writes "who did what" rows to `adminActivity` (plan/phase1b.md).
///
/// Never throws, never blocks, is never awaited by callers: a failure to log
/// must not become a failure to save the admin's real change. With no Firebase
/// (unit / widget tests) it quietly does nothing.
class ActivityLog {
  final ActivityGate gate;
  final DateTime Function() clock;
  final Future<void> Function(Map<String, Object?> data)? send;
  final String Function() _userAgent;
  final FirebaseFirestore? firestore;

  ActivityLog({
    this.firestore,
    ActivityGate? gate,
    DateTime Function()? clock,
    this.send,
    String Function()? userAgent,
  })  : gate = gate ?? ActivityGate(),
        clock = clock ?? DateTime.now,
        _userAgent = userAgent ?? currentUserAgent;

  /// Fire-and-forget. Returns true when a write was started.
  /// [key] collapses repeats (default: action + target) inside [window].
  bool record(
    ActivityActor? actor,
    ActivityEvent event, {
    String? key,
    Duration window = const Duration(seconds: 10),
  }) {
    try {
      if (actor == null || actor.uid.isEmpty) return false;
      final k = key ?? '${event.action}|${event.targetId ?? event.summary}';
      if (!gate.allow(k, window: window)) return false;
      final data = <String, Object?>{
        ...activityData(
          event: event,
          actor: actor,
          device: deviceLabel(_userAgent()),
          build: _buildId.trim(),
        ),
        'at': FieldValue.serverTimestamp(),
        'clientAt': Timestamp.fromDate(clock()),
      };
      unawaited(_write(data));
      return true;
    } catch (e, st) {
      app_log.logError('ActivityLog.record', e, st);
      return false;
    }
  }

  Future<void> _write(Map<String, Object?> data) async {
    try {
      final send = this.send;
      if (send != null) {
        await send(data);
        return;
      }
      // No Firebase app (unit / widget tests): quietly nothing to write to.
      if (firestore == null && Firebase.apps.isEmpty) return;
      final fs = firestore ?? FirebaseFirestore.instance;
      await fs.collection(AppConstants.adminActivityCollection).doc().set(data);
    } catch (e, st) {
      // Console only: never loop back into logging.
      app_log.logError('ActivityLog.write', e, st);
    }
  }
}

ActivityLog? _log;

/// Lazily created so importing this file never touches Firebase.
ActivityLog get activityLog => _log ??= ActivityLog();

/// Test seam.
@visibleForTesting
set debugActivityLog(ActivityLog? l) => _log = l;
