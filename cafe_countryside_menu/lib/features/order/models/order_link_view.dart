/// phase25-pre C — what the customer's order link page shows: one read of the
/// counter's public `orderLinks/{linkId}` mirror (billing-cafe
/// `phase_plan/phase25_pre_order_link/01` section 3.1). Pure: no Firebase, no
/// network. The mirror holds no phone number and no kitchen status.
///
/// The link id is a secret (anyone who has it can read the order): use
/// [maskLinkId] / [maskLinkIdsIn] before it can reach a log.
library;

/// The ids billing makes: 20 to 40 letters and digits. Anything else never
/// reaches the network (a `/` in it would name another document).
bool isUsableLinkId(String id) => RegExp(r'^[A-Za-z0-9]{20,40}$').hasMatch(id);

/// The first 4 characters: enough to find a link in Bug Logs, useless to open
/// one (P17).
String maskLinkId(String id) {
  if (id.isEmpty) return '';
  return id.length <= 4 ? '…' : '${id.substring(0, 4)}…';
}

/// Masks [linkId], and any other run that could be a link or request id, inside
/// free text such as an error that names the document path.
String maskLinkIdsIn(String text, [String? linkId]) {
  final cleaned = linkId == null || linkId.length <= 4 ? text : text.replaceAll(linkId, maskLinkId(linkId));
  return cleaned.replaceAllMapped(
    RegExp(r'[A-Za-z0-9]{20,}(?:_[0-9]{1,2})?'),
    (m) => _knownLongWords.contains(m[0]) ? m[0]! : maskLinkId(m[0]!),
  );
}

const _knownLongWords = {'customerOrderRequests', 'FirebaseFirestoreException', 'LateInitializationError'};

/// "₹120", "₹59.50": never rounded.
String formatPaise(int paise) {
  final whole = paise ~/ 100;
  final rest = paise % 100;
  return rest == 0 ? '₹$whole' : '₹$whole.${rest.toString().padLeft(2, '0')}';
}

class OrderLinkLineView {
  final String name;
  final int qty;
  final int unitPricePaise;
  final bool cancelled;
  final bool delivered;
  final int seq;

  const OrderLinkLineView({
    required this.name,
    required this.qty,
    required this.unitPricePaise,
    required this.cancelled,
    required this.delivered,
    required this.seq,
  });

  int get linePaise => unitPricePaise * qty;
}

class OrderLinkView {
  final int orderNumber;

  /// '' = takeaway.
  final String tableNumber;

  /// '' when the café does not publish names.
  final String firstName;

  /// Every line of this order, in the order they were added, cancelled ones
  /// included.
  final List<OrderLinkLineView> lines;
  final int discountPaise;
  final int totalPaise;
  final int balanceDuePaise;
  final bool paid;
  final bool closed;
  final bool cancelled;
  final DateTime expiresAt;

  /// The café still takes more items from this link (and the order can).
  final bool addOnsAllowed;

  /// Limits copied onto the link when the order was made; 0 = not published,
  /// which means nothing can be added.
  final int maxAddOns;
  final int addOnMaxLines;
  final int addOnWaitMinutes;
  final bool showPrices;
  final DateTime fetchedAt;

  const OrderLinkView({
    required this.orderNumber,
    required this.tableNumber,
    required this.firstName,
    required this.lines,
    required this.discountPaise,
    required this.totalPaise,
    required this.balanceDuePaise,
    required this.paid,
    required this.closed,
    required this.cancelled,
    required this.expiresAt,
    required this.addOnsAllowed,
    this.maxAddOns = 0,
    this.addOnMaxLines = 0,
    this.addOnWaitMinutes = 0,
    required this.showPrices,
    required this.fetchedAt,
  });

  /// Whether "Add items" may be offered (the café must also be open).
  bool get canAddItems => addOnsAllowed && !cancelled && maxAddOns > 0 && addOnMaxLines > 0 && addOnWaitMinutes > 0;

  /// "Not paid yet": the whole order is owing. 0 when it is paid.
  int get unpaidPaise => paid ? 0 : totalPaise;

  /// A paid order with items added since: only the added money is owing. An
  /// unpaid order shows [unpaidPaise] alone, so the customer never sees two
  /// amounts for the same money.
  int get balancePaise => paid ? balanceDuePaise : 0;

  /// Throws [FormatException] when something the page would show is missing:
  /// money is never invented and a line is never dropped. The message carries
  /// no id and no customer text.
  static OrderLinkView fromFields(Map<String, dynamic> fields, {required DateTime fetchedAt}) {
    T need<T>(Map<Object?, Object?> map, String key) {
      final value = map[key];
      if (value is T) return value;
      throw FormatException('order link: "$key" is missing or has the wrong type');
    }

    int money(Map<Object?, Object?> map, String key) {
      final value = need<int>(map, key);
      if (value >= 0) return value;
      throw FormatException('order link: "$key" is negative');
    }

    final lines = <(String, OrderLinkLineView)>[];
    for (final entry in need<Map<Object?, Object?>>(fields, 'lines').entries) {
      final value = entry.value;
      if (value is! Map) throw const FormatException('order link: a line is not a map');
      lines.add((
        '${entry.key}',
        OrderLinkLineView(
          name: need<String>(value, 'name'),
          qty: money(value, 'qty'),
          unitPricePaise: money(value, 'unitPricePaise'),
          cancelled: need<String>(value, 'state') == 'CANCELLED',
          delivered: value['delivered'] == true,
          seq: need<int>(value, 'seq'),
        ),
      ));
    }
    lines.sort((a, b) {
      final bySeq = a.$2.seq.compareTo(b.$2.seq);
      return bySeq != 0 ? bySeq : a.$1.compareTo(b.$1);
    });

    String text(String key) => fields[key] is String ? (fields[key] as String).trim() : '';

    int limit(String key) => fields[key] is int && (fields[key] as int) > 0 ? fields[key] as int : 0;

    return OrderLinkView(
      maxAddOns: limit('maxAddOns'),
      addOnMaxLines: limit('addOnMaxLines'),
      addOnWaitMinutes: limit('addOnWaitMinutes'),
      orderNumber: need<int>(fields, 'orderNumber'),
      tableNumber: text('tableNumber'),
      firstName: text('firstName'),
      lines: [for (final l in lines) l.$2],
      discountPaise: money(fields, 'discountPaise'),
      totalPaise: money(fields, 'totalPaise'),
      balanceDuePaise: money(fields, 'balanceDuePaise'),
      paid: need<bool>(fields, 'paid'),
      closed: need<bool>(fields, 'closed'),
      cancelled: fields['cancelled'] == true,
      expiresAt: need<DateTime>(fields, 'expiresAt'),
      addOnsAllowed: fields['addOnsAllowed'] == true,
      showPrices: need<bool>(fields, 'showPrices'),
      fetchedAt: fetchedAt,
    );
  }
}
