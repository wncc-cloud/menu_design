/// phase25-pre D2 step 13 — follows the add-on requests this phone sent from a
/// link. One read per open request each time it asks; nothing is asked once a
/// request is added, dismissed or expired.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/storage_providers.dart';
import '../data/order_link_log_sources.dart';
import '../models/order_link_addon.dart';
import 'order_link_addon_cart.dart';
import 'order_link_addon_repository_provider.dart';

class OrderLinkAddOnStatusController extends Notifier<List<AddOnRecord>> {
  OrderLinkAddOnStatusController(this.linkId);

  final String linkId;
  Timer? _next;
  bool _asking = false;
  int _failures = 0;

  AddOnRecordStore get _store =>
      AddOnRecordStore(ref.read(localStoreProvider), linkId, now: ref.read(orderLinkAddOnRepositoryProvider).now);

  @override
  List<AddOnRecord> build() {
    ref.onDispose(() => _next?.cancel());
    // Opening the page (or reloading it) asks once about everything still open.
    unawaited(Future<void>.microtask(() => check(all: true)));
    return _store.read();
  }

  /// Asks about every open request ([all]: even those no longer polled).
  Future<void> check({bool all = false}) async {
    if (_asking || !ref.mounted) return;
    _asking = true;
    _next?.cancel();
    final repo = ref.read(orderLinkAddOnRepositoryProvider);
    var failed = false;
    try {
      final open = _store
          .read()
          .where((r) => all ? !r.isFinal : addOnNeedsPoll(r, repo.serverNow()))
          .toList();
      for (final asked in open) {
        final found = await repo.lookup(linkId, asked.requestId, source: orderLinkAddOnStatusSource);
        if (!ref.mounted) return;
        if (found == null) {
          failed = true; // logged by the repository; what we showed stays
          continue;
        }
        _apply(asked, found.isOurs(linkId, asked) ? found.data : null, repo.serverNow());
      }
    } finally {
      _asking = false;
    }
    if (!ref.mounted) return;
    _failures = failed ? _failures + 1 : 0;
    state = _store.read();
    final wait = nextAddOnPoll(state, repo.serverNow(), failures: _failures);
    if (wait != null) _next = Timer(wait, () => unawaited(check()));
  }

  void _apply(AddOnRecord asked, Map<String, dynamic>? data, DateTime serverNow) {
    final current = _store
        .read()
        .where((r) => r.requestId == asked.requestId && r.shortCode == asked.shortCode)
        .firstOrNull;
    // Changed while we were reading (a send just finished): the next look decides.
    if (current == null || current.status != asked.status) return;
    final updated = followAddOn(current, data, serverNow);
    if (updated == null) {
      _store.remove(current);
      return;
    }
    _store.put(updated);
    if (!current.confirmed && updated.confirmed) {
      // It had arrived after all: the same items are not offered again.
      final cart = ref.read(orderLinkAddOnCartProvider(linkId));
      if (addOnContentHash(cart) == updated.contentHash) {
        ref.read(orderLinkAddOnCartProvider(linkId).notifier).clear();
      }
    }
  }
}

final orderLinkAddOnStatusProvider = NotifierProvider.autoDispose
    .family<OrderLinkAddOnStatusController, List<AddOnRecord>, String>(OrderLinkAddOnStatusController.new);
