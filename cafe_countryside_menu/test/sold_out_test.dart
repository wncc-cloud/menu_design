// Fix plan step 12: the live sold-out list (menu/availability) merged into the published menu.
import 'package:cafe_countryside_menu/features/menu/models/menu_snapshot_model.dart';
import 'package:cafe_countryside_menu/features/menu/models/sold_out.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _menu() => {
      'sections': [
        {'id': 's1', 'name': 'Coffee', 'sortOrder': 0, 'active': true},
      ],
      'items': [
        {'id': 'a', 'sectionId': 's1', 'name': 'Latte', 'price': 120, 'available': true, 'sortOrder': 0},
        {'id': 'b', 'sectionId': 's1', 'name': 'Mocha', 'price': 150, 'available': true, 'sortOrder': 1},
        {'id': 'c', 'sectionId': 's1', 'name': 'Tea', 'price': 60, 'available': false, 'sortOrder': 2},
      ],
    };

void main() {
  test('soldOutIdsFrom: missing doc, wrong type and junk entries mean nothing', () {
    expect(soldOutIdsFrom(null), isEmpty);
    expect(soldOutIdsFrom({'soldOut': 'a'}), isEmpty);
    expect(soldOutIdsFrom({'soldOut': ['a', 3, null, '', 'b']}), {'a', 'b'});
  });

  test('withSoldOut marks listed items not available and keeps price and the rest', () {
    final menu = _menu();
    final merged = MenuSnapshotModel.fromJson(withSoldOut(menu, {'b', 'gone'}));
    final byId = {for (final i in merged.items) i.id: i};
    expect(byId['a']!.available, isTrue);
    expect(byId['b']!.available, isFalse);
    expect(byId['b']!.price, 150);
    expect(byId['c']!.available, isFalse, reason: 'off in the menu itself stays off');
    expect((menu['items'] as List)[1]['available'], isTrue, reason: 'the input is not changed');
  });

  test('withSoldOut with an empty list returns the menu as it is', () {
    final menu = _menu();
    expect(identical(withSoldOut(menu, const {}), menu), isTrue);
  });

  test('nextSoldOut adds and removes, sorted and without duplicates', () {
    expect(nextSoldOut({'b'}, 'a', soldOut: true), ['a', 'b']);
    expect(nextSoldOut({'a', 'b'}, 'a', soldOut: true), ['a', 'b']);
    expect(nextSoldOut({'a', 'b'}, 'a', soldOut: false), ['b']);
    expect(nextSoldOut(const {}, 'z', soldOut: false), isEmpty);
  });
}
