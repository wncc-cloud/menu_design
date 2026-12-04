// phase25-pre C: found in the real browser (360 px) — money must sit at the
// right edge of the card, and opening the link must change the address bar.
import 'dart:io';

import 'package:cafe_countryside_menu/core/services/browser_storage.dart';
import 'package:cafe_countryside_menu/core/services/storage_providers.dart';
import 'package:cafe_countryside_menu/features/order/presentation/order_link_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_link_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/order_link_addon_fixtures.dart';
import 'support/order_link_fixtures.dart';

void main() {
  captureBugLogs();

  testWidgets('line prices and the total end at the same right edge', (tester) async {
    tester.view.physicalSize = const Size(480, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        orderLinkRepositoryProvider.overrideWithValue(linkRepo(ScriptedClient([linkReply('discount')]))),
        cafeOverride(),
        localStoreProvider.overrideWithValue(MemoryStore()),
      ],
      child: const MaterialApp(home: OrderLinkPage(linkId: kLinkId)),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    double right(Finder f) => tester.getTopRight(f).dx;
    final total = right(find.byKey(const Key('link-total-amount')));
    for (final amount in ['₹120', '₹59.50', '₹90', '−₹17.95']) {
      expect(right(find.text(amount)), moreOrLessEquals(total, epsilon: 1), reason: amount);
    }
    // The card's own right padding is all that is left beside it.
    expect(480 - total, lessThan(45));
  });

  test('"See my order" and the menu chip navigate with go, so the address is /o/<id>', () {
    for (final path in [
      'lib/features/order/presentation/order_status_page.dart',
      'lib/features/order/presentation/widgets/my_order_chip.dart',
    ]) {
      final code = File(path).readAsStringSync();
      expect(code, contains('context.go(orderLinkLocation('), reason: path);
      expect(code, isNot(contains('context.push(orderLinkLocation(')), reason: path);
    }
  });
}
