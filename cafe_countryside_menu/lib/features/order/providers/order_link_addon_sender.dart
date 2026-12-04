import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/storage_providers.dart';
import '../models/cart_line.dart';
import '../models/order_link_addon.dart';
import '../models/order_link_view.dart';
import 'order_link_addon_repository_provider.dart';
import 'order_link_provider.dart';

export '../models/order_link_addon.dart' show AddOnProblem;

/// Sends the chosen items as one add-on request. Null = the café has it.
abstract class OrderLinkAddOnSender {
  Future<AddOnProblem?> send(String linkId, OrderLinkView view, List<OrderCartLine> lines);
}

class _Sender implements OrderLinkAddOnSender {
  _Sender(this.ref);
  final Ref ref;

  @override
  Future<AddOnProblem?> send(String linkId, OrderLinkView view, List<OrderCartLine> lines) {
    final repo = ref.read(orderLinkAddOnRepositoryProvider);
    final links = ref.read(orderLinkRepositoryProvider);
    return repo.createAddOnRequest(
      linkId: linkId,
      view: view,
      lines: lines,
      records: AddOnRecordStore(ref.read(localStoreProvider), linkId, now: repo.now),
      rereadLink: () => links.fetchOrderLink(linkId),
    );
  }
}

final orderLinkAddOnSenderProvider = Provider<OrderLinkAddOnSender>(_Sender.new);
