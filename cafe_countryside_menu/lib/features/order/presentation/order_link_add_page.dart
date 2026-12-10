/// phase25-pre D2 step 11 — `/o/<linkId>/add`: more items for an order that
/// already exists. Its own list of chosen items; nothing here is paid.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../menu/models/item_model.dart';
import '../../menu/models/menu_snapshot_model.dart';
import '../cart_revalidation.dart';
import '../models/cart_line.dart';
import '../models/order_link_view.dart';
import '../providers/order_link_add_page_provider.dart';
import '../providers/order_link_addon_cart.dart';
import '../providers/order_link_addon_repository_provider.dart';
import '../providers/order_link_addon_sender.dart';
import '../providers/order_link_addon_status.dart';
import 'order_link_page.dart';
import 'order_link_strings.dart';

const _green = Color(0xFF2E7D32);
const _darkGreen = Color(0xFF1B5E20);

final orderLinkAddRoute = GoRoute(
  path: orderLinkAddPath,
  builder: (_, state) => OrderLinkAddPage(linkId: state.pathParameters['linkId']!),
);

LinkText addOnProblemText(AddOnProblem problem, int maxLines) => switch (problem) {
      AddOnProblem.offline => kAddOffline,
      AddOnProblem.ended => kLinkEndedText,
      AddOnProblem.notAvailable => kAddNotAvailable,
      AddOnProblem.capReached => kAddCapReached,
      AddOnProblem.earlierLanded => kAddEarlierLanded,
      AddOnProblem.tooManyLines => addLineCap(maxLines),
      AddOnProblem.failed => kAddFailed,
    };

class OrderLinkAddPage extends ConsumerStatefulWidget {
  final String linkId;

  const OrderLinkAddPage({super.key, required this.linkId});

  @override
  ConsumerState<OrderLinkAddPage> createState() => _OrderLinkAddPageState();
}

class _OrderLinkAddPageState extends ConsumerState<OrderLinkAddPage> {
  String _search = '';
  AddOnProblem? _problem;
  bool _nothingLeft = false;

  /// A dialog is open, or Send is running.
  bool _asking = false;

  String get linkId => widget.linkId;

  void _back() => context.go(orderLinkLocation(linkId));

  Future<void> _send() async {
    if (_asking) return;
    _asking = true;
    // Held from the press until the answer, dialogs included. Leaving the page
    // closes an open dialog, so this always ends.
    final release = ref.read(addOnSendHoldProvider(linkId)).hold();
    ref.read(addOnArrivedProvider(linkId).notifier).set(false);
    try {
      setState(() {
        _problem = null;
        _nothingLeft = false;
      });
      if (await _confirm() != true || !mounted) return;
      var result = await ref.read(orderLinkAddPageProvider(linkId).notifier).submit();
      // The menu changed: show what changed and ask before sending that.
      while (result is AddSubmitChanged && mounted) {
        if (result.changes.lines.isEmpty) {
          setState(() => _nothingLeft = true);
          return;
        }
        if (await _confirm(changes: result.changes) != true || !mounted) return;
        result = await ref.read(orderLinkAddPageProvider(linkId).notifier).submit();
      }
      if (!mounted) return;
      if (result is AddSubmitSent) return _back();
      if (result case AddSubmitProblem(:final problem)) setState(() => _problem = problem);
    } finally {
      release();
      _asking = false;
    }
  }

  Future<bool?> _confirm({CartRevalidation? changes}) {
    final lines = ref.read(orderLinkAddOnCartProvider(linkId));
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: Key(changes == null ? 'addon-confirm' : 'addon-changed'),
        title: LinkBoth(changes == null ? kAddConfirmTitle : kAddChangedTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                key: const Key('addon-cafe-confirms'),
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF9A825), width: 2),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.hourglass_top, color: Color(0xFFF57F17)),
                    SizedBox(width: 8),
                    Expanded(
                      child: LinkBoth(kAddCafeConfirms,
                          style: TextStyle(fontSize: 16, color: Color(0xFF6D4C00), fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
              if (changes != null) ...[
                for (final c in changes.changes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: LinkBoth(
                        c.removed
                            ? addGone(c.name)
                            : addPriceNow(c.name, formatPaise(c.oldPaise), formatPaise(c.newPaise!)),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                const Divider(),
              ],
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('${l.name} × ${l.quantity} · ${formatPaise(l.lineTotalPaise)}'),
                ),
              const SizedBox(height: 8),
              Text(formatPaise(_total(lines)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const LinkBoth(kAddPrices, style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('addon-confirm-back'),
            onPressed: () => _closeDialog(context, false),
            child: const LinkBoth(kAddBack, align: TextAlign.center, style: TextStyle(fontSize: 14)),
          ),
          FilledButton(
            key: const Key('addon-confirm-send'),
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: () => _closeDialog(context, true),
            child: LinkBoth(changes == null ? kAddSendNow : kAddChangedKeep,
                align: TextAlign.center, style: const TextStyle(fontSize: 14, color: Colors.white)),
          ),
        ],
      ),
    );
  }

  /// Once: a second press while the dialog is closing would close the page
  /// under it too, and leave a blank screen.
  static void _closeDialog(BuildContext dialog, bool answer) {
    if (ModalRoute.of(dialog)?.isCurrent ?? false) Navigator.of(dialog).pop(answer);
  }

  static int _total(List<OrderCartLine> lines) => lines.fold(0, (sum, l) => sum + l.lineTotalPaise);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(orderLinkAddPageProvider(linkId));
    final cart = ref.watch(orderLinkAddOnCartProvider(linkId));
    // Opening this page after a reload in mid-send finds out whether it arrived
    // (and then stops offering the same items).
    ref.watch(orderLinkAddOnStatusProvider(linkId));
    final arrived = ref.watch(addOnArrivedProvider(linkId));
    final ready = state.phase == AddPagePhase.ready;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F8E9),
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        leading: IconButton(
          key: const Key('addon-back'),
          icon: const Icon(Icons.arrow_back),
          tooltip: kAddBack.en,
          onPressed: _back,
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(kAddTitle.en, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ),
      bottomNavigationBar: ready ? _bottomBar(state, cart, arrived) : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: switch (state.phase) {
              AddPagePhase.loading => const Center(child: CircularProgressIndicator()),
              AddPagePhase.ready => _menu(state, cart),
              AddPagePhase.ended => _message(const Key('addon-ended'), Icons.link_off, kLinkEndedText),
              AddPagePhase.offline => _message(const Key('addon-offline'), Icons.wifi_off, kLinkOfflineText, retry: true),
              AddPagePhase.notAvailable =>
                _message(const Key('addon-not-available'), Icons.block, kAddNotAvailable),
              AddPagePhase.cafeClosed =>
                _message(const Key('addon-cafe-closed'), Icons.storefront_outlined, kLinkCafeClosed),
              AddPagePhase.menuFailed =>
                _message(const Key('addon-menu-failed'), Icons.error_outline, kAddMenuFailed, retry: true),
            },
          ),
        ),
      ),
    );
  }

  Widget _message(Key key, IconData icon, LinkText text, {bool retry = false}) => SingleChildScrollView(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              Icon(icon, size: 56, color: Colors.grey[600]),
              const SizedBox(height: 16),
              LinkBoth(text, align: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 24),
              if (retry) ...[
                FilledButton(
                  key: const Key('addon-retry'),
                  style: FilledButton.styleFrom(backgroundColor: _green),
                  onPressed: () => ref.read(orderLinkAddPageProvider(linkId).notifier).load(),
                  child: const LinkBoth(kLinkTryAgain,
                      align: TextAlign.center, style: TextStyle(fontSize: 15, color: Colors.white)),
                ),
                const SizedBox(height: 12),
              ],
              OutlinedButton(
                key: const Key('addon-to-order'),
                onPressed: _back,
                child: const LinkBoth(kLinkSeeMyOrder, align: TextAlign.center, style: TextStyle(fontSize: 15)),
              ),
            ],
          ),
        ),
      );

  Widget _menu(AddPageState state, List<OrderCartLine> cart) {
    final view = state.view!;
    final menu = state.menu!;
    final now = ref.read(orderLinkAddOnRepositoryProvider).serverNow();
    final wanted = _search.trim();
    final groups = _groups(menu, wanted);
    final full = cart.length >= view.addOnMaxLines;
    final rows = <Widget>[
      Container(
        key: const Key('addon-intro'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _darkGreen, borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            LinkBoth(addIntro(view.orderNumber),
                align: TextAlign.center,
                style: const TextStyle(fontSize: 17, color: Colors.white, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const LinkBoth(kAddPrices, align: TextAlign.center, style: TextStyle(fontSize: 13, color: Colors.white)),
          ],
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('addon-search'),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: kAddSearch.en,
          filled: true,
          fillColor: Colors.white,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: (v) => setState(() => _search = v),
      ),
      for (final group in groups) ...[
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Text(group.$1, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _darkGreen)),
        ),
        for (final item in group.$2)
          _ItemRow(
            item: item,
            quantity: cart.where((l) => l.menuItemId == item.id).fold(0, (n, l) => n + l.quantity),
            available: item.isAvailableAt(now),
            full: full,
            enabled: !state.sending,
            onAdd: () {
              ref.read(addOnArrivedProvider(linkId).notifier).set(false);
              ref.read(orderLinkAddOnCartProvider(linkId).notifier).add(item, maxLines: view.addOnMaxLines);
            },
            onRemove: (q) => ref.read(orderLinkAddOnCartProvider(linkId).notifier).setQuantity(item.id, q - 1),
          ),
      ],
    ];
    return ListView(key: const Key('addon-menu'), padding: const EdgeInsets.all(12), children: rows);
  }

  /// Sections in menu order; items without a listed section are the ones that
  /// live only under Chef Special.
  static List<(String, List<ItemModel>)> _groups(MenuSnapshotModel menu, String search) {
    final items = [for (final i in menu.items) if (i.matchesSearch(search)) i];
    final known = {for (final s in menu.sections) s.id};
    return [
      for (final s in menu.sections)
        if (items.any((i) => i.sectionId == s.id)) (s.name, [for (final i in items) if (i.sectionId == s.id) i]),
      if (items.any((i) => !known.contains(i.sectionId)))
        ('Chef Special', [for (final i in items) if (!known.contains(i.sectionId)) i]),
    ];
  }

  Widget _bottomBar(AddPageState state, List<OrderCartLine> cart, bool arrived) {
    final view = state.view!;
    final count = cart.fold(0, (n, l) => n + l.quantity);
    // First: an older "press Send again" must not outlive the items it was about.
    final LinkText? problem = arrived && cart.isEmpty
        ? kAddArrived
        : _nothingLeft
        ? kAddNothingLeft
        : _problem != null
            ? addOnProblemText(_problem!, view.addOnMaxLines)
            : cart.length >= view.addOnMaxLines
                ? addLineCap(view.addOnMaxLines)
                : null;
    return Material(
      elevation: 8,
      color: Colors.white,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (problem != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.25),
                      child: SingleChildScrollView(
                        child: Padding(
                          key: const Key('addon-problem'),
                          padding: const EdgeInsets.only(bottom: 8),
                          child: LinkBoth(problem,
                              align: TextAlign.center,
                              style: const TextStyle(fontSize: 15, color: Color(0xFF6D4C00), fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                  FilledButton(
                    key: const Key('addon-send'),
                    onPressed: cart.isEmpty || state.sending ? null : _send,
                    style: FilledButton.styleFrom(backgroundColor: _green, padding: const EdgeInsets.all(12)),
                    child: LinkBoth(
                      state.sending
                          ? kAddSending
                          : cart.isEmpty
                              ? kAddSend
                              : _sendLabel(count, formatPaise(_total(cart))),
                      align: TextAlign.center,
                      style: TextStyle(
                          fontSize: 16, color: cart.isEmpty ? Colors.grey[700] : Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static LinkText _sendLabel(int count, String amount) {
    final what = addCount(count, amount);
    return LinkText('${kAddSend.hi}: ${what.hi}', '${kAddSend.en}: ${what.en}');
  }
}

class _ItemRow extends StatelessWidget {
  final ItemModel item;
  final int quantity;
  final bool available;

  /// No more DIFFERENT items fit in this request.
  final bool full;
  final bool enabled;
  final VoidCallback onAdd;
  final void Function(int quantity) onRemove;

  const _ItemRow({
    required this.item,
    required this.quantity,
    required this.available,
    required this.full,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final canAdd = enabled && available && (quantity > 0 ? quantity < addOnMaxQuantity : !full);
    return Card(
      key: Key('addon-item-${item.id}'),
      color: Colors.white,
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name,
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700, color: available ? null : Colors.grey[600])),
                  Text(item.formattedPrice, style: const TextStyle(fontSize: 14)),
                  if (!available)
                    LinkBoth(kAddUnavailable,
                        style: TextStyle(fontSize: 13, color: Colors.red[800], fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            if (quantity > 0) ...[
              IconButton(
                key: Key('addon-minus-${item.id}'),
                tooltip: 'Less',
                onPressed: enabled ? () => onRemove(quantity) : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text('$quantity', key: Key('addon-qty-${item.id}'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ],
            IconButton(
              key: Key('addon-plus-${item.id}'),
              tooltip: 'Add',
              onPressed: canAdd ? onAdd : null,
              icon: const Icon(Icons.add_circle),
              color: _green,
              iconSize: 30,
            ),
          ],
        ),
      ),
    );
  }
}
