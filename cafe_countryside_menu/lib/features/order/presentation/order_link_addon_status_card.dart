/// phase25-pre D2 step 13 — "what happened to the items I asked for", on the
/// order link page.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/order_link_addon.dart';
import '../providers/order_link_addon_repository_provider.dart';
import '../providers/order_link_addon_status.dart';
import 'order_link_page.dart' show LinkBoth;
import 'order_link_strings.dart';

class OrderLinkAddOnStatusBlock extends ConsumerWidget {
  final String linkId;

  /// Reads the order again; null while that is not possible.
  final VoidCallback? onRefreshOrder;

  const OrderLinkAddOnStatusBlock({super.key, required this.linkId, this.onRefreshOrder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(orderLinkAddOnStatusProvider(linkId));
    if (records.isEmpty) return const SizedBox.shrink();
    final now = ref.read(orderLinkAddOnRepositoryProvider).serverNow();
    final newestFirst = [...records]..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in newestFirst) _Request(r, now: now, onRefreshOrder: onRefreshOrder),
      ],
    );
  }
}

class _Request extends StatelessWidget {
  final AddOnRecord record;
  final DateTime now;
  final VoidCallback? onRefreshOrder;

  const _Request(this.record, {required this.now, this.onRefreshOrder});

  @override
  Widget build(BuildContext context) {
    final late = now.isAfter(record.expiresAt.add(addOnClaimGrace));
    final (LinkText text, IconData icon, Color fill, Color ink) = switch (record.status) {
      AddOnStatus.unsent => (kAddStatusUnsent, Icons.help_outline, _amberFill, _amberText),
      AddOnStatus.waiting => (kAddStatusWaiting, Icons.hourglass_top, _amberFill, _amberText),
      AddOnStatus.claimed => (
          late ? kAddStatusClaimedLong : kAddStatusClaimed,
          Icons.person_outline,
          const Color(0xFFE3F2FD),
          const Color(0xFF0D47A1)
        ),
      AddOnStatus.added => (
          record.addedOrderNumber == record.orderNumber
              ? addStatusAdded(record.addedOrderNumber!)
              : addStatusNewOrder(record.addedOrderNumber!),
          Icons.check_circle,
          const Color(0xFFE8F5E9),
          const Color(0xFF1B5E20)
        ),
      AddOnStatus.notAdded => (kAddStatusNotAdded, Icons.cancel_outlined, const Color(0xFFFFEBEE), const Color(0xFFB71C1C)),
      AddOnStatus.expired => (kAddStatusExpired, Icons.timer_off_outlined, const Color(0xFFFFEBEE), const Color(0xFFB71C1C)),
    };
    return Container(
      key: Key('addon-status-${record.number}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(10), border: Border.all(color: ink)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: ink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinkBoth(text, style: TextStyle(fontSize: 16, color: ink, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                if (record.status == AddOnStatus.added)
                  LinkBoth(addStatusAsked(record.summary), style: TextStyle(fontSize: 13, color: ink))
                else
                  Text(record.summary, style: TextStyle(fontSize: 13, color: ink)),
                if (record.status == AddOnStatus.waiting || record.status == AddOnStatus.claimed) ...[
                  const SizedBox(height: 2),
                  LinkBoth(addStatusCode(record.shortCode),
                      style: TextStyle(fontSize: 13, color: ink, fontWeight: FontWeight.w700)),
                ],
                if (record.status == AddOnStatus.added && onRefreshOrder != null) ...[
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    key: Key('addon-status-refresh-${record.number}'),
                    onPressed: onRefreshOrder,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const LinkBoth(kAddStatusSeeIt, style: TextStyle(fontSize: 14)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _amberFill = Color(0xFFFFF8E1);
const _amberText = Color(0xFF6D4C00);
