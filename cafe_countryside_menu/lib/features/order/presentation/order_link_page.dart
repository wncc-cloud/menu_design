/// phase25-pre C step 3 — `/o/<linkId>`: the customer's own view of one order.
/// View only: number, table, items, Delivered markers, money still owing and a
/// Refresh button. No kitchen status (P4), nothing to pay or add here.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/time_format.dart';
import '../models/order_link_view.dart';
import '../providers/order_link_provider.dart';
import 'order_link_addon_status_card.dart';
import 'order_link_strings.dart';

const _green = Color(0xFF2E7D32);
const _darkGreen = Color(0xFF1B5E20);
const _paleGreen = Color(0xFFE8F5E9);
const _amberFill = Color(0xFFFFF8E1);
const _amberLine = Color(0xFFFFE082);
const _amberText = Color(0xFF6D4C00);

const orderLinkPath = '/o/:linkId';

String orderLinkLocation(String linkId) => '/o/$linkId';

const orderLinkAddPath = '/o/:linkId/add';

String orderLinkAddLocation(String linkId) => '/o/$linkId/add';

/// A public route of its own: no sign-in, no admin guard.
final orderLinkRoute = GoRoute(
  path: orderLinkPath,
  builder: (_, state) => OrderLinkPage(linkId: state.pathParameters['linkId']!),
);

class OrderLinkPage extends ConsumerWidget {
  final String linkId;

  const OrderLinkPage({super.key, required this.linkId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(orderLinkProvider(linkId));
    void refresh() => ref.read(orderLinkProvider(linkId).notifier).refresh();

    final Widget body = switch (state.phase) {
      LinkPhase.loading => const _Message(spinner: true, text: kLinkLoading),
      LinkPhase.loaded => _OrderBody(
          state: state, onRefresh: refresh),
      LinkPhase.ended => const _Message(key: Key('link-ended'), icon: Icons.link_off, text: kLinkEndedText),
      LinkPhase.offline => _Message(
          key: const Key('link-offline'),
          icon: Icons.wifi_off,
          text: kLinkOfflineText,
          onRetry: state.canRefresh ? refresh : null,
          showRetry: true,
        ),
      LinkPhase.error => _Message(
          key: const Key('link-error'),
          icon: Icons.error_outline,
          text: kLinkErrorText,
          onRetry: state.canRefresh ? refresh : null,
          showRetry: true,
        ),
    };

    return Scaffold(
      backgroundColor: const Color(0xFFF1F8E9),
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(kLinkTitle.en, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Outside the scrolling part: a customer sees at once that they can order from here.
            if (state.phase == LinkPhase.loaded && state.showAddItems)
              _AddItemsBar(onAddItems: () => context.go(orderLinkAddLocation(linkId))),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OrderLinkAddOnStatusBlock(
                          linkId: linkId,
                          onRefreshOrder: state.phase == LinkPhase.loaded && state.canRefresh ? refresh : null,
                        ),
                        body,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// English; for a text marked [LinkText.both], Hindi with the English under it.
class LinkBoth extends StatelessWidget {
  final LinkText text;
  final TextStyle style;
  final TextAlign align;

  const LinkBoth(this.text, {super.key, this.style = const TextStyle(fontSize: 15), this.align = TextAlign.start});

  @override
  Widget build(BuildContext context) {
    if (!text.both) return Text(text.en, textAlign: align, style: style);
    final size = style.fontSize ?? 15;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: switch (align) {
        TextAlign.center => CrossAxisAlignment.center,
        TextAlign.end => CrossAxisAlignment.end,
        _ => CrossAxisAlignment.start,
      },
      children: [
        Text(text.hi, textAlign: align, style: style),
        Text(text.en,
            textAlign: align,
            style: style.copyWith(fontSize: size > 12 ? size - 2 : size, fontWeight: FontWeight.w400)),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  final bool spinner;
  final IconData? icon;
  final LinkText text;
  final bool showRetry;
  final VoidCallback? onRetry;

  const _Message({super.key, this.spinner = false, this.icon, required this.text, this.showRetry = false, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 8),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            if (spinner) const CircularProgressIndicator() else Icon(icon, size: 56, color: Colors.grey[600]),
            const SizedBox(height: 16),
            LinkBoth(text, align: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            if (showRetry) ...[
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                    backgroundColor: _green, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12)),
                child: const LinkBoth(kLinkTryAgain,
                    align: TextAlign.center, style: TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "You can order from here", with its button. Pinned under the title.
class _AddItemsBar extends StatelessWidget {
  final VoidCallback onAddItems;
  const _AddItemsBar({required this.onAddItems});

  @override
  Widget build(BuildContext context) => Material(
        key: const Key('link-add-bar'),
        color: Colors.white,
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LinkBoth(kLinkAddPrompt,
                      align: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: _darkGreen, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const Key('link-add-items'),
                    onPressed: onAddItems,
                    style: FilledButton.styleFrom(
                        backgroundColor: _darkGreen, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
                    icon: const Icon(Icons.add_circle_outline),
                    label: const LinkBoth(kLinkAddItems,
                        align: TextAlign.center,
                        style: TextStyle(fontSize: 17, color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _OrderBody extends StatelessWidget {
  final OrderLinkState state;
  final VoidCallback onRefresh;

  const _OrderBody({required this.state, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final v = state.view!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.refreshFailed) ...[
          _Note(
            key: const Key('link-refresh-failed'),
            icon: Icons.wifi_off,
            text: linkRefreshFailed(formatIstTime(v.fetchedAt)),
          ),
          const SizedBox(height: 12),
        ],
        _Header(v),
        const SizedBox(height: 12),
        if (v.closed) ...[
          Container(
            key: const Key('link-closed'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(10)),
            child: const LinkBoth(kLinkOrderComplete,
                align: TextAlign.center, style: TextStyle(fontSize: 18, color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 12),
        ],
        if (state.showCafeClosed) ...[
          const _Note(key: Key('link-cafe-closed'), icon: Icons.storefront_outlined, text: kLinkCafeClosed),
          const SizedBox(height: 12),
        ],
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final line in v.lines) _Line(line, showPrice: v.showPrices),
              const Divider(height: 16),
              if (v.discountPaise > 0)
                _Amount(key: const Key('link-discount'), label: kLinkDiscount, amount: '−${formatPaise(v.discountPaise)}'),
              _Amount(label: kLinkTotal, amount: formatPaise(v.totalPaise), amountKey: const Key('link-total-amount'), big: true),
            ],
          ),
        ),
        if (v.unpaidPaise > 0) ...[
          const SizedBox(height: 12),
          _Note(key: const Key('link-unpaid'), icon: Icons.point_of_sale_outlined, text: linkUnpaid(formatPaise(v.unpaidPaise))),
        ],
        if (v.balancePaise > 0) ...[
          const SizedBox(height: 12),
          _Note(key: const Key('link-balance'), icon: Icons.point_of_sale_outlined, text: linkBalance(formatPaise(v.balancePaise))),
        ],
        const SizedBox(height: 16),
        LinkBoth(linkUpdated(formatIstTime(v.fetchedAt)), align: TextAlign.center, style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 8),
        Center(
          child: FilledButton(
            key: const Key('link-refresh'),
            onPressed: state.canRefresh ? onRefresh : null,
            style: FilledButton.styleFrom(
                backgroundColor: _green, padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.busy)
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                else
                  const Icon(Icons.refresh, size: 20),
                const SizedBox(width: 10),
                const Flexible(child: LinkBoth(kLinkRefresh, align: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        LinkBoth(linkEndsAt(formatIstTime(v.expiresAt)),
            align: TextAlign.center, style: TextStyle(fontSize: 13, color: Colors.grey[800])),
        const SizedBox(height: 8),
        LinkBoth(kLinkAnyone, align: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey[700])),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final OrderLinkView v;
  const _Header(this.v);

  @override
  Widget build(BuildContext context) {
    const white = TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
      decoration: BoxDecoration(color: _darkGreen, borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: [
          const LinkBoth(kLinkOrderNumber, align: TextAlign.center, style: white),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('#${v.orderNumber}',
                key: const Key('link-order-number'),
                style: const TextStyle(color: Colors.white, fontSize: 52, fontWeight: FontWeight.w900, height: 1.15)),
          ),
          LinkBoth(v.tableNumber.isEmpty ? kLinkTakeaway : linkTable(v.tableNumber), align: TextAlign.center, style: white),
          if (v.firstName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(v.firstName, textAlign: TextAlign.center, style: white),
          ],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: child,
      );
}

class _Line extends StatelessWidget {
  final OrderLinkLineView line;
  final bool showPrice;
  const _Line(this.line, {required this.showPrice});

  @override
  Widget build(BuildContext context) {
    final struck = line.cancelled
        ? TextStyle(fontSize: 15, color: Colors.grey[600], decoration: TextDecoration.lineThrough)
        : const TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    final (LinkText label, Color fill, Color ink) = line.cancelled
        ? (kLinkCancelled, Colors.grey.shade200, Colors.grey.shade800)
        : line.delivered
            ? (kLinkDelivered, _paleGreen, _darkGreen)
            : (kLinkNotDelivered, _amberFill, _amberText);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text('${line.name} × ${line.qty}', style: struck)),
              if (showPrice) ...[
                const SizedBox(width: 8),
                _Money(formatPaise(line.linePaise), style: struck),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(8)),
            child: LinkBoth(label, style: TextStyle(fontSize: 13, color: ink, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  final LinkText label;
  final String amount;
  final Key? amountKey;
  final bool big;
  const _Amount({super.key, required this.label, required this.amount, this.amountKey, this.big = false});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: big ? 18 : 15, fontWeight: big ? FontWeight.w800 : FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: LinkBoth(label, style: style)),
          const SizedBox(width: 8),
          _Money(amount, textKey: amountKey, style: style),
        ],
      ),
    );
  }
}

/// An amount at the right edge: its own width, shrunk rather than wrapped when
/// the text is very large.
class _Money extends StatelessWidget {
  final String amount;
  final Key? textKey;
  final TextStyle style;
  const _Money(this.amount, {this.textKey, required this.style});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 130),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(amount, key: textKey, style: style),
        ),
      );
}

class _Note extends StatelessWidget {
  final IconData icon;
  final LinkText text;
  const _Note({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _amberFill,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _amberLine, width: 2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: const Color(0xFFF57F17)),
            const SizedBox(width: 10),
            Expanded(child: LinkBoth(text, style: const TextStyle(fontSize: 16, color: _amberText, fontWeight: FontWeight.w800))),
          ],
        ),
      );
}
