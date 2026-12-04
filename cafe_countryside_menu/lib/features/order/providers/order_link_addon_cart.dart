/// phase25-pre D2 (T6) — the items being added from ONE order link. Its own
/// list and its own storage key: the menu cart (`cartProvider`) is never read
/// or written from here. Kept for this tab, so a reload while sending can send
/// the same request again (P47).
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/client_log.dart';
import '../../../core/services/storage_providers.dart';
import '../../menu/models/item_model.dart';
import '../data/order_link_log_sources.dart';
import '../models/cart_line.dart';
import '../models/order_link_view.dart';

/// The most of one item in a request.
const addOnMaxQuantity = 99;

String addOnCartKey(String linkId) => 'order_link_addon_cart:$linkId';

class OrderLinkAddOnCart extends Notifier<List<OrderCartLine>> {
  OrderLinkAddOnCart(this.linkId);

  final String linkId;

  @override
  List<OrderCartLine> build() {
    try {
      final raw = ref.read(sessionStoreProvider).read(addOnCartKey(linkId));
      if (raw == null) return const [];
      return [
        for (final l in jsonDecode(raw) as List)
          OrderCartLine.tryFromStorageMap(l) ?? (throw const FormatException('line')),
      ];
    } catch (e, st) {
      _warn('saved add-on items unreadable', e, st);
      return const [];
    }
  }

  void _set(List<OrderCartLine> lines) {
    state = List.unmodifiable(lines);
    try {
      final store = ref.read(sessionStoreProvider);
      if (lines.isEmpty) {
        store.remove(addOnCartKey(linkId));
      } else {
        store.write(addOnCartKey(linkId), jsonEncode([for (final l in lines) l.toWireMap()]));
      }
    } catch (e, st) {
      _warn('add-on items not saved', e, st);
    }
  }

  void _warn(String what, Object e, StackTrace st) => logClientWarn(orderLinkAddOnCreateSource, what,
      stackTrace: st, message: maskLinkIdsIn('$what [link=${maskLinkId(linkId)} step=cart ${e.runtimeType}]', linkId));

  /// One more of [item]. A new item beyond [maxLines] different ones is refused.
  bool add(ItemModel item, {required int maxLines}) {
    final existing = state.where((l) => l.menuItemId == item.id).firstOrNull;
    if (existing == null) {
      if (state.length >= maxLines) return false;
      _set([...state, OrderCartLine.fromItem(item)]);
      return true;
    }
    if (existing.quantity >= addOnMaxQuantity) return false;
    setQuantity(item.id, existing.quantity + 1);
    return true;
  }

  void setQuantity(String menuItemId, int quantity) => _set([
        for (final l in state)
          if (l.menuItemId != menuItemId) l else if (quantity > 0) l.copyWith(quantity: quantity),
      ]);

  void replaceAll(List<OrderCartLine> lines) => _set(lines);

  void clear() => _set(const []);
}

final orderLinkAddOnCartProvider =
    NotifierProvider.family<OrderLinkAddOnCart, List<OrderCartLine>, String>(OrderLinkAddOnCart.new);
