import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/order_link_addon_repository.dart';
import 'order_request_provider.dart';

/// Same project, key and local-testing switches as the order requests.
final orderLinkAddOnRepositoryProvider = Provider<OrderLinkAddOnRepository>((ref) {
  final orders = ref.watch(orderRequestRepositoryProvider);
  return OrderLinkAddOnRepository(
    posProjectId: orders.posProjectId,
    posWebApiKey: orders.posWebApiKey,
    businessId: orders.businessId,
    useLocalEmulator: orders.useLocalEmulator,
    skipAppCheck: orders.skipAppCheck,
    tokenWait: orders.tokenWait,
  );
});
