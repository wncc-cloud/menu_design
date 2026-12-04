// phase25-pre C step 0 (03 U1, G15): opening a customer order link must not
// start reCAPTCHA; going on to checkout in the same tab starts it there.
import 'dart:io';

import 'package:cafe_countryside_menu/core/services/pos_app_check_service.dart';
import 'package:cafe_countryside_menu/features/order/data/order_request_repository.dart';
import 'package:cafe_countryside_menu/features/order/presentation/checkout_page.dart';
import 'package:cafe_countryside_menu/features/order/providers/order_request_provider.dart';
import 'package:cafe_countryside_menu/features/menu/presentation/menu_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Orders extends OrderRequestRepository {
  _Orders() : super(posProjectId: 't', posWebApiKey: 't', businessId: 't');
  @override
  Future<bool?> fetchCafeOpen({Duration timeout = const Duration(seconds: 6)}) async => true;
}

Future<void> _pumpCheckout(WidgetTester tester) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      businessProvider.overrideWith((ref) async => null),
      orderRequestRepositoryProvider.overrideWithValue(_Orders()),
    ],
    child: MaterialApp.router(routerConfig: GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const CheckoutPage())])),
  ));
  await tester.pump();
}

void main() {
  late int starts;

  setUp(() {
    PosAppCheckService.debugReset();
    starts = 0;
    PosAppCheckService.debugConnect = (_) async => starts++;
  });
  tearDown(PosAppCheckService.debugReset);

  test('link_route_skips_recaptcha: an /o/ start URL starts nothing', () async {
    await PosAppCheckService.activateForStartUrl(Uri.parse('https://x.web.app/o/AbCdEf1234567890AbCdEf12'));
    expect(starts, 0);
    expect(PosAppCheckService.hasStarted, isFalse);
    expect(PosAppCheckService.diagnostics, contains('activation=deferred'));
  });

  test('every other start URL starts App Check as before', () async {
    for (final path in ['/', '/checkout', '/order-status/abc', '/admin', '/offers', '/o']) {
      PosAppCheckService.debugReset();
      PosAppCheckService.debugConnect = (_) async => starts++;
      starts = 0;
      await PosAppCheckService.activateForStartUrl(Uri.parse('https://x.web.app$path'));
      expect(starts, 1, reason: path);
    }
  });

  test('main() starts App Check only through activateForStartUrl', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('PosAppCheckService.activateForStartUrl(Uri.base)'));
    expect(main, isNot(contains('PosAppCheckService.activate());')));
  });

  testWidgets('checkout_activates_app_check: from an /o/ start, checkout starts it once', (tester) async {
    await PosAppCheckService.activateForStartUrl(Uri.parse('https://x.web.app/o/AbCdEf1234567890AbCdEf12'));
    await _pumpCheckout(tester);
    expect(starts, 1);
    // Safe to call twice: leaving and coming back does not start it again.
    await tester.pumpWidget(const SizedBox());
    await _pumpCheckout(tester);
    expect(starts, 1);
  });

  testWidgets('checkout after a normal start starts nothing extra', (tester) async {
    await _pumpCheckout(tester);
    expect(starts, 0);
  });
}
