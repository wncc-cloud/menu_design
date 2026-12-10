// DEV only: a menu backup file becomes a draft without losing what billing reads.
import 'package:cafe_countryside_menu/features/admin/dashboard/dev_menu_backup.dart';
import 'package:flutter_test/flutter_test.dart';

const backup = '''
{"exportedAt":"2026-12-10T20:09:20","sections":[{"id":"s1","name":"Snacks","icon":"","sortOrder":0}],
 "items":[{"id":"i1","sectionId":"s1","name":"Water","price":20,"requiresKitchen":false,"chefOnly":false,
           "noteAllowed":false,"available":false,"sortOrder":3}]}
''';

void main() {
  test('keeps sections, items, price, the Kitchen flag and availability', () {
    final d = draftFromMenuBackup(backup, adminUid: 'u1', now: DateTime(2026));
    expect(d.sections.single.name, 'Snacks');
    final item = d.items.single;
    expect([item.name, item.price, item.sortOrder], ['Water', 20, 3]);
    expect(item.requiresKitchen, isFalse);
    expect(item.noteAllowed, isFalse);
    expect(item.available, isFalse);
    expect(item.active, isTrue);
    expect(d.updatedBy, 'u1');
  });

  test('refuses a file that is not a backup, or an empty one', () {
    for (final bad in ['[]', '{}', '{"sections":[],"items":[]}', 'not json']) {
      expect(() => draftFromMenuBackup(bad, adminUid: 'u', now: DateTime(2026)), throwsFormatException,
          reason: bad);
    }
  });
}
