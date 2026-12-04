/// phase25-pre C step 5 — the order link this browser opened last, so the menu
/// can offer a way back ("My order"). A convenience only: nothing is read from
/// the network for it, and a blocked or broken storage just means no chip.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/client_log.dart';
import '../../../core/services/storage_providers.dart';
import '../data/order_link_log_sources.dart';
import '../models/order_link_view.dart';

const recentOrderLinkKey = 'order_link_id';
const recentOrderLinkMaxAge = Duration(hours: 6);

final recentLinkClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class RecentOrderLink {
  final String linkId;
  final DateTime openedAt;
  const RecentOrderLink(this.linkId, this.openedAt);

  bool isFreshAt(DateTime now) {
    final age = now.difference(openedAt);
    // A little tolerance for a phone clock that was moved back.
    return age < recentOrderLinkMaxAge && age > const Duration(hours: -1);
  }
}

class RecentOrderLinkNotifier extends Notifier<RecentOrderLink?> {
  /// What storage holds now (another tab may have written it). Throws when it
  /// cannot be read.
  RecentOrderLink? _saved() {
    final raw = ref.read(localStoreProvider).read(recentOrderLinkKey);
    if (raw == null) return null;
    final d = jsonDecode(raw);
    if (d is! Map || d['id'] is! String || d['at'] is! int || !isUsableLinkId(d['id'] as String)) {
      throw const FormatException('saved order link: wrong shape');
    }
    return RecentOrderLink(d['id'] as String, DateTime.fromMillisecondsSinceEpoch(d['at'] as int));
  }

  @override
  RecentOrderLink? build() {
    try {
      return _saved();
    } catch (e, st) {
      // The saved text holds the id: log the kind of failure only.
      logClientWarn(orderLinkPageSource, 'saved order link unreadable', stackTrace: st, message: 'saved order link unreadable [step=storage ${e.runtimeType}]');
      forget();
      return null;
    }
  }

  void remember(String linkId) {
    final next = RecentOrderLink(linkId, ref.read(recentLinkClockProvider)());
    state = next;
    try {
      ref.read(localStoreProvider).write(
          recentOrderLinkKey, jsonEncode({'id': linkId, 'at': next.openedAt.millisecondsSinceEpoch}));
    } catch (e, st) {
      logClientWarn(orderLinkPageSource, 'order link not saved', stackTrace: st, message: 'order link not saved [step=storage ${e.runtimeType}]');
    }
  }

  /// Forgets the saved link; with [onlyId], never a different link, including
  /// a newer one that another tab saved.
  void forget({String? onlyId}) {
    if (onlyId != null) {
      RecentOrderLink? saved;
      try {
        saved = _saved();
      } catch (e, st) {
        logClientWarn(orderLinkPageSource, 'saved order link unreadable', stackTrace: st, message: 'saved order link unreadable [step=forget ${e.runtimeType}]');
        saved = state;
      }
      if (saved != null && saved.linkId != onlyId) {
        state = saved;
        return;
      }
      state = null;
    }
    try {
      ref.read(localStoreProvider).remove(recentOrderLinkKey);
    } catch (e, st) {
      logClientWarn(orderLinkPageSource, 'order link not forgotten', stackTrace: st, message: 'order link not forgotten [step=storage ${e.runtimeType}]');
    }
  }
}

final recentOrderLinkProvider = NotifierProvider<RecentOrderLinkNotifier, RecentOrderLink?>(RecentOrderLinkNotifier.new);
