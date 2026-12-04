/// phase25-pre C step 2 — one read when the order link page opens, one more per
/// Refresh. No stream and no polling; the only timer re-enables Refresh.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/client_log.dart';
import '../data/order_link_log_sources.dart';
import '../data/order_link_repository.dart';
import '../models/order_link_view.dart';
import 'order_link_addon_repository_provider.dart';
import 'order_request_provider.dart';
import 'recent_order_link.dart';

/// Same project, key and local-testing switches as the order requests, so the
/// two can never point at different counters.
final orderLinkRepositoryProvider = Provider<OrderLinkRepository>((ref) {
  final orders = ref.watch(orderRequestRepositoryProvider);
  return OrderLinkRepository(
    posProjectId: orders.posProjectId,
    posWebApiKey: orders.posWebApiKey,
    businessId: orders.businessId,
    useLocalEmulator: orders.useLocalEmulator,
    skipAppCheck: orders.skipAppCheck,
    readTokenWait: orders.readTokenWait,
  );
});

/// How long Refresh stays disabled after a press.
const orderLinkRefreshCooldown = Duration(seconds: 3);

enum LinkPhase { loading, loaded, ended, offline, error }

class OrderLinkState {
  final LinkPhase phase;

  /// Set when [phase] is [LinkPhase.loaded].
  final OrderLinkView? view;

  /// A read is on its way.
  final bool busy;

  /// Refresh was pressed a moment ago.
  final bool cooling;

  /// The last Refresh failed; [view] is the older answer.
  final bool refreshFailed;

  /// Is the café taking orders? Read only when the link allows adding items:
  /// [cafeChecked] false = not asked or no answer yet; null = unknown, which
  /// counts as open.
  final bool cafeChecked;
  final bool? cafeOpen;

  const OrderLinkState(this.phase,
      {this.view,
      this.busy = false,
      this.cooling = false,
      this.refreshFailed = false,
      this.cafeChecked = false,
      this.cafeOpen});

  bool get showAddItems => (view?.canAddItems ?? false) && cafeChecked && cafeOpen != false;
  bool get showCafeClosed => (view?.canAddItems ?? false) && cafeChecked && cafeOpen == false;

  bool get canRefresh => !busy && !cooling;

  OrderLinkState withCafe(bool? open) => OrderLinkState(phase,
      view: view, busy: busy, cooling: cooling, refreshFailed: refreshFailed, cafeChecked: true, cafeOpen: open);

  OrderLinkState copyWith({bool? busy, bool? cooling, bool? refreshFailed}) => OrderLinkState(
        phase,
        view: view,
        busy: busy ?? this.busy,
        cooling: cooling ?? this.cooling,
        refreshFailed: refreshFailed ?? this.refreshFailed,
        cafeChecked: cafeChecked,
        cafeOpen: cafeOpen,
      );
}

class OrderLinkController extends Notifier<OrderLinkState> {
  OrderLinkController(this.linkId);

  final String linkId;
  Timer? _cooldown;

  @override
  OrderLinkState build() {
    ref.onDispose(() => _cooldown?.cancel());
    unawaited(Future<void>.microtask(_read));
    return const OrderLinkState(LinkPhase.loading, busy: true);
  }

  /// Refresh, or Try again. Ignored while a read is running or just after one
  /// was asked for, so hammering the button costs one read.
  Future<void> refresh() async {
    if (!state.canRefresh) return;
    state = state.view != null
        ? state.copyWith(busy: true, cooling: true)
        : const OrderLinkState(LinkPhase.loading, busy: true, cooling: true);
    _cooldown?.cancel();
    _cooldown = Timer(orderLinkRefreshCooldown, () => state = state.copyWith(cooling: false));
    await _read();
  }

  Future<void> _read() async {
    if (!ref.mounted) return;
    try {
      final view = await ref.read(orderLinkRepositoryProvider).fetchOrderLink(linkId);
      if (!ref.mounted) return;
      // The last café answer stays on screen while the new one is on its way.
      state = OrderLinkState(LinkPhase.loaded,
          view: view, cooling: state.cooling, cafeChecked: state.cafeChecked, cafeOpen: state.cafeOpen);
      ref.read(recentOrderLinkProvider.notifier).remember(linkId);
      if (view.canAddItems) {
        // Never throws: an unknown answer counts as open.
        final open = await ref.read(orderLinkAddOnRepositoryProvider).fetchCafeOpen(linkId);
        if (!ref.mounted || !identical(state.view, view)) return;
        state = state.withCafe(open);
      }
    } on LinkEnded {
      // Already logged by the repository, like the two below.
      if (!ref.mounted) return;
      state = OrderLinkState(LinkPhase.ended, cooling: state.cooling);
      ref.read(recentOrderLinkProvider.notifier).forget(onlyId: linkId);
    } on LinkOffline {
      _failed(LinkPhase.offline);
    } on LinkUnexpected {
      _failed(LinkPhase.error);
    } catch (e, st) {
      logClientError(orderLinkPageSource, 'page load failed',
          stackTrace: st,
          message: maskLinkIdsIn('page load failed [link=${maskLinkId(linkId)} step=page ${e.runtimeType}]', linkId));
      _failed(LinkPhase.error);
    }
  }

  /// A failed Refresh keeps what the customer was already looking at.
  void _failed(LinkPhase phase) {
    if (!ref.mounted) return;
    state = state.view != null
        ? state.copyWith(busy: false, refreshFailed: true)
        : OrderLinkState(phase, cooling: state.cooling);
  }
}

final orderLinkProvider =
    NotifierProvider.autoDispose.family<OrderLinkController, OrderLinkState, String>(OrderLinkController.new);
