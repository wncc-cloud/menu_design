// The DEV project is opt-in: a normal build and a bare `firebase deploy` stay on the live menu.
import 'dart:convert';
import 'dart:io';

import 'package:cafe_countryside_menu/firebase_options.dart';
import 'package:cafe_countryside_menu/firebase_options_dev.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the two projects are different, and MENU_DEV is off unless asked for', () {
    expect(kMenuDev, isFalse);
    expect(DefaultFirebaseOptions.web.projectId, 'cafe-countryside-menu');
    expect(kDevWebOptions.projectId, 'cafe-countryside-menu-dev');
  });

  test('.firebaserc: the default stays the live project, dev is an alias', () {
    final projects = (jsonDecode(File('.firebaserc').readAsStringSync()) as Map)['projects'] as Map;
    expect(projects['default'], 'cafe-countryside-menu');
    expect(projects['dev'], 'cafe-countryside-menu-dev');
  });

  test('every switch that points orders at DEV billing also follows MENU_DEV', () {
    for (final f in const [
      'lib/features/order/providers/order_request_provider.dart',
      'lib/core/services/pos_app_check_service.dart',
    ]) {
      expect(File(f).readAsStringSync(), contains("fromEnvironment('MENU_DEV')"), reason: f);
    }
  });

  test('DEV hosting serves its own build folder with the same headers as the live site', () {
    Map<String, dynamic> hosting(String f) => (jsonDecode(File(f).readAsStringSync()) as Map)['hosting'] as Map<String, dynamic>;
    final live = hosting('firebase.json'), dev = hosting('firebase.dev.json');
    expect(live['public'], 'build/web');
    expect(dev['public'], 'build/web-dev');
    expect(dev['headers'], live['headers']);
    expect(dev['rewrites'], live['rewrites']);
  });
}
