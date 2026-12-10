/// phase25-pre D2 step 11 — the "Add items" page: what it may show, and what
/// happens when Send is pressed. One read each of the link, the café status
/// and the menu when it opens; the café status and a fresh menu again on Send.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/client_log.dart';
import '../../menu/models/menu_snapshot_model.dart';
import '../../menu/presentation/menu_provider.dart' show menuRepositoryProvider;
import '../cart_revalidation.dart';
import '../data/order_link_log_sources.dart';
import '../data/order_link_repository.dart';
import '../models/cart_line.dart';
import '../models/order_link_view.dart';
import 'order_link_addon_cart.dart';
import 'order_link_addon_repository_provider.dart';
import 'order_link_addon_sender.dart';
import 'order_link_addon_status.dart';
import 'order_link_provider.dart';

/// A fresh read of the published menu (never the saved copy).
final addOnMenuFetchProvider = Provider<Future<MenuSnapshotModel?> Function()>(
  (ref) => () => ref.read(menuRepositoryProvider).fetchMenu(),
);

const addOnMenuTimeout = Duration(seconds: 8);

enum AddPagePhase { loading, ready, ended, offline, notAvailable, cafeClosed, menuFailed }

class AddPageState {
  final AddPagePhase phase;
  final OrderLinkView? view;
  final MenuSnapshotModel? menu;
  final bool sending;

  const AddPageState(this.phase, {this.view, this.menu, this.sending = false});

  AddPageState copyWith({AddPagePhase? phase, MenuSnapshotModel? menu, bool? sending}) =>
      AddPageState(phase ?? this.phase, view: view, menu: menu ?? this.menu, sending: sending ?? this.sending);
}

/// What a press on Send led to.
sealed class AddSubmit {
  const AddSubmit();
}

/// Nothing to say: ignored press, or the page itself changed state.
class AddSubmitNothing extends AddSubmit {
  const AddSubmitNothing();
}

/// The items no longer match the menu: they were updated, ask again.
class AddSubmitChanged extends AddSubmit {
  final CartRevalidation changes;
  const AddSubmitChanged(this.changes);
}

class AddSubmitSent extends AddSubmit {
  const AddSubmitSent();
}

class AddSubmitProblem extends AddSubmit {
  final AddOnProblem problem;
  const AddSubmitProblem(this.problem);
}

class OrderLinkAddPageController extends Notifier<AddPageState> {
  OrderLinkAddPageController(this.linkId);

  final String linkId;

  @override
  AddPageState build() {
    unawaited(Future<void>.microtask(load));
    return const AddPageState(AddPagePhase.loading);
  }

  Future<void> load() async {
    if (!ref.mounted) return;
    state = const AddPageState(AddPagePhase.loading);
    final OrderLinkView view;
    try {
      view = await ref.read(orderLinkRepositoryProvider).fetchOrderLink(linkId);
    } on LinkEnded {
      // Logged by the repository, like the two below.
      return _show(const AddPageState(AddPagePhase.ended));
    } on LinkFailure {
      return _show(const AddPageState(AddPagePhase.offline));
    }
    if (!ref.mounted) return;
    if (!view.canAddItems) return _show(AddPageState(AddPagePhase.notAvailable, view: view));
    final open = await ref.read(orderLinkAddOnRepositoryProvider).fetchCafeOpen(linkId);
    if (!ref.mounted) return;
    if (open == false) return _show(AddPageState(AddPagePhase.cafeClosed, view: view));
    final menu = await _freshMenu();
    _show(menu == null
        ? AddPageState(AddPagePhase.menuFailed, view: view)
        : AddPageState(AddPagePhase.ready, view: view, menu: menu));
  }

  void _show(AddPageState s) {
    if (ref.mounted) state = s;
  }

  /// Null when it cannot be had (logged).
  Future<MenuSnapshotModel?> _freshMenu() async {
    try {
      return await ref.read(addOnMenuFetchProvider)().timeout(addOnMenuTimeout);
    } catch (e, st) {
      logClientWarn(orderLinkAddOnCreateSource, 'menu read failed',
          stackTrace: st,
          message: maskLinkIdsIn('menu read failed [link=${maskLinkId(linkId)} step=menu ${e.runtimeType}]', linkId));
      return null;
    }
  }

  /// Send. A second press while one is running does nothing.
  Future<AddSubmit> submit() async {
    if (state.phase != AddPagePhase.ready || state.sending) return const AddSubmitNothing();
    final cart = ref.read(orderLinkAddOnCartProvider(linkId));
    if (cart.isEmpty) return const AddSubmitNothing();
    state = state.copyWith(sending: true);
    // Kept alive until the answer is in, even if the customer leaves the page.
    final alive = ref.keepAlive();
    final release = ref.read(addOnSendHoldProvider(linkId)).hold();
    try {
      return await _submit(cart);
    } finally {
      if (ref.mounted && state.sending) state = state.copyWith(sending: false);
      release();
      alive.close();
    }
  }

  Future<AddSubmit> _submit(List<OrderCartLine> cart) async {
    final view = state.view!;
    final open = await ref.read(orderLinkAddOnRepositoryProvider).fetchCafeOpen(linkId);
    if (!ref.mounted) return const AddSubmitNothing();
    if (open == false) {
      state = AddPageState(AddPagePhase.cafeClosed, view: view);
      return const AddSubmitNothing();
    }
    // P26/T7: compare with a fresh menu. Not being able to read it does not stop
    // the request (the cashier prices it from the live menu anyway).
    final menu = await _freshMenu();
    if (!ref.mounted) return const AddSubmitNothing();
    if (menu != null) {
      state = state.copyWith(menu: menu);
      final result = revalidateCart(cart, menu.items, now: ref.read(orderLinkAddOnRepositoryProvider).serverNow());
      if (result.hasChanges) {
        ref.read(orderLinkAddOnCartProvider(linkId).notifier).replaceAll(result.lines);
        return AddSubmitChanged(result);
      }
      cart = result.lines;
    }
    if (cart.length > view.addOnMaxLines) return const AddSubmitProblem(AddOnProblem.tooManyLines);
    final problem = await ref.read(orderLinkAddOnSenderProvider).send(linkId, view, cart);
    // The status block may already be on screen (or kept from the order page):
    // it has to see what this send saved.
    ref.invalidate(orderLinkAddOnStatusProvider(linkId));
    if (problem != null) {
      if (ref.mounted && problem == AddOnProblem.ended) state = AddPageState(AddPagePhase.ended, view: view);
      return AddSubmitProblem(problem);
    }
    ref.read(orderLinkAddOnCartProvider(linkId).notifier).clear();
    return const AddSubmitSent();
  }
}

final orderLinkAddPageProvider =
    NotifierProvider.autoDispose.family<OrderLinkAddPageController, AddPageState, String>(OrderLinkAddPageController.new);
