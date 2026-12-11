// Fix plan step 9: the database refuses a name over 60 characters, a table over 20, or more than 30
// different items, and the customer used to see only "check your connection". The form now stops these first.
// Overrides businessProvider so no Firebase init is needed (see widget_test.dart).
import 'package:cafe_countryside_menu/features/menu/models/item_model.dart';
import 'package:cafe_countryside_menu/features/menu/presentation/menu_provider.dart';
import 'package:cafe_countryside_menu/features/order/models/cart_line.dart';
import 'package:cafe_countryside_menu/features/order/presentation/checkout_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/cart_provider.dart';
import 'package:cafe_countryside_menu/features/shared/models/business_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<ProviderContainer> _open(WidgetTester tester, {int lines = 1}) async {
  final container = ProviderContainer(
    overrides: [
      businessProvider.overrideWith(
        (ref) async => const BusinessModel(
          businessId: 'b1',
          cafeName: 'Test Cafe',
          logoUrl: '',
          logoCloudinaryId: '',
          themeColor: '#2E7D32',
          phone: '',
          instagram: '',
          mapsUrl: '',
          openingHours: '',
          selfOrderEnabled: true,
          tableNumberEnabled: true,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final cart = container.read(cartProvider.notifier);
  for (var i = 0; i < lines; i++) {
    cart.addItem(ItemModel(id: 'm$i', sectionId: 's1', name: 'Item $i', price: 100.0));
  }
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const CheckoutPage())]);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(routerConfig: router)));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('the name box takes at most 60 characters and the table box at most 20', (tester) async {
    await _open(tester);
    final name = find.widgetWithText(TextFormField, 'Your name');
    final table = find.widgetWithText(TextFormField, 'Table number (optional)');
    await tester.enterText(name, 'N' * 80);
    await tester.enterText(table, 'T' * 30);
    await tester.pump();
    expect(tester.widget<EditableText>(find.descendant(of: name, matching: find.byType(EditableText))).controller.text,
        hasLength(kMaxCustomerNameLength));
    expect(tester.widget<EditableText>(find.descendant(of: table, matching: find.byType(EditableText))).controller.text,
        hasLength(kMaxTableLength));
    expect(kMaxCustomerNameLength, 60);
    expect(kMaxTableLength, 20);
  });

  testWidgets('a cart over 30 different items is not sent: the customer is told what to do', (tester) async {
    final container = await _open(tester);
    // A cart restored from earlier can be over the limit (it was saved by an older version).
    container.read(cartProvider.notifier).replaceAll([
      for (var i = 0; i < 31; i++)
        OrderCartLine(menuItemId: 'z$i', name: 'Item $i', unitPricePaise: 10000, quantity: 1),
    ]);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Your name'), 'Asha');
    await tester.enterText(find.widgetWithText(TextFormField, kCheckoutPhoneLabel), '9876543210');
    final place = find.widgetWithText(FilledButton, 'Place Order');
    await tester.ensureVisible(place);
    await tester.tap(place);
    await tester.pumpAndSettle();
    expect(find.textContaining(kCartFullMessage), findsWidgets);
    expect(container.read(cartProvider), hasLength(31), reason: 'nothing was sent, the cart stays');
  });
}
