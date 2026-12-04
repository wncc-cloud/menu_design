import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/recent_order_link.dart';
import '../order_link_page.dart' show orderLinkLocation;
import '../order_link_strings.dart';

/// phase25-pre C step 5 — on the menu, a way back to the order link this phone
/// opened in the last 6 hours. Reads nothing from the network.
class MyOrderChip extends ConsumerWidget {
  const MyOrderChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(recentOrderLinkProvider);
    if (saved == null || !saved.isFreshAt(ref.read(recentLinkClockProvider)())) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Align(
        alignment: Alignment.centerRight,
        child: ActionChip(
          key: const Key('my-order-chip'),
          avatar: const Icon(Icons.receipt_long_outlined, size: 18, color: Color(0xFF1B5E20)),
          label: Text('${kLinkMyOrder.hi} · ${kLinkMyOrder.en}', overflow: TextOverflow.ellipsis),
          labelStyle: const TextStyle(color: Color(0xFF1B5E20), fontWeight: FontWeight.bold, fontSize: 13),
          backgroundColor: const Color(0xFFE8F5E9),
          side: const BorderSide(color: Color(0xFFA5D6A7)),
          onPressed: () => context.push(orderLinkLocation(saved.linkId)),
        ),
      ),
    );
  }
}
