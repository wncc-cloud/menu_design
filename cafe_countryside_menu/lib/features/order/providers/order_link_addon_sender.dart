import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/cart_line.dart';
import '../models/order_link_view.dart';

/// Why a request was not (surely) sent.
enum AddOnProblem { offline, ended, notAvailable, capReached, earlierLanded, tooManyLines, failed }

/// Sends the chosen items as one add-on request. Null = the café has it.
abstract class OrderLinkAddOnSender {
  Future<AddOnProblem?> send(String linkId, OrderLinkView view, List<OrderCartLine> lines);
}

class _NotBuiltYet implements OrderLinkAddOnSender {
  @override
  Future<AddOnProblem?> send(String linkId, OrderLinkView view, List<OrderCartLine> lines) async => AddOnProblem.failed;
}

final orderLinkAddOnSenderProvider = Provider<OrderLinkAddOnSender>((ref) => _NotBuiltYet());
