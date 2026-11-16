// Phase 1b (plan/phase1b.md): pure logic. Activity core, India time, models,
// recovery points (grouping, "last 5 change days", restore), and a check that
// the Dart constants equal the Firestore rules.
import 'dart:io';

import 'package:cafe_countryside_menu/core/activity/activity_core.dart';
import 'package:cafe_countryside_menu/core/constants/app_constants.dart';
import 'package:cafe_countryside_menu/core/time_format.dart';
import 'package:cafe_countryside_menu/features/admin/team/team_page.dart' show roleAbilityRows;
import 'package:cafe_countryside_menu/features/admin/settings/settings_provider.dart' show changedSettingNames;
import 'package:cafe_countryside_menu/features/shared/models/admin_model.dart';
import 'package:cafe_countryside_menu/features/shared/models/recovery_core.dart';
import 'package:cafe_countryside_menu/features/shared/models/team_models.dart';
import 'package:cafe_countryside_menu/features/shared/permissions/permission_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/draft_fixtures.dart';

RecoveryPoint pointOf(String id, DateTime? at, {List<dynamic>? items, List<dynamic>? sections}) {
  final d = tDraft(
    [tSec('s1', 'Tea'), tSec('s2', 'Snacks', sort: 1)],
    [tItem('i1', 's1', name: 'Chai', price: 40), tItem('i2', 's2', name: 'Samosa', price: 20)],
  );
  return RecoveryPoint(
    id: id,
    at: at,
    sections: [for (final s in d.sections) s.toJson()],
    items: [for (final i in d.items) i.toJson()],
  );
}

void main() {
  group('ActivityGate', () {
    test('the same key inside the window is written once; another key is independent', () {
      var now = DateTime(2026, 1, 1, 12);
      final g = ActivityGate(now: () => now);
      expect(g.allow('a'), isTrue);
      expect(g.allow('a'), isFalse);
      expect(g.allow('b'), isTrue);
      now = now.add(const Duration(seconds: 11));
      expect(g.allow('a'), isTrue, reason: 'window passed');
    });

    test('Duration.zero never collapses', () {
      final g = ActivityGate();
      expect(g.allow('a', window: Duration.zero), isTrue);
      expect(g.allow('a', window: Duration.zero), isTrue);
    });

    test('hard cap per app load', () {
      final g = ActivityGate(cap: 5);
      var ok = 0;
      for (var i = 0; i < 50; i++) {
        if (g.allow('k$i')) ok++;
      }
      expect(ok, 5);
      expect(g.written, 5);
    });
  });

  group('activityData matches the adminActivity rule', () {
    const actor = ActivityActor(uid: 'u1', name: 'Rahul', email: 'r@example.com', role: 'staff');

    test('keys are inside the rule allow-list and required keys are present', () {
      final d = activityData(
        event: const ActivityEvent(action: 'item.price', area: 'items', summary: 's', targetId: 'i1', targetName: 'Chai'),
        actor: actor,
        device: 'Chrome / Windows',
        build: 'abc',
      );
      final rules = File('firestore.rules').readAsStringSync();
      final block = rules.substring(rules.indexOf('match /adminActivity/'));
      final allow = RegExp(r"keys\(\)\.hasOnly\(\[([^\]]*)\]").firstMatch(block)!.group(1)!;
      final allowed = RegExp(r"'(\w+)'").allMatches(allow).map((m) => m.group(1)!).toSet();
      // at / clientAt are added by the writer (server time).
      for (final k in d.keys) {
        expect(allowed, contains(k), reason: 'key $k must be allowed by the rules');
      }
      for (final k in ['actorUid', 'actorRole', 'action', 'area', 'summary', 'retainDays', 'schemaVersion']) {
        expect(d.containsKey(k), isTrue, reason: 'required $k');
      }
      expect(d['actorUid'], 'u1');
      expect(d['schemaVersion'], 1);
    });

    test('only access events are kept 90 days; everything else 7', () {
      expect(retainDaysFor('access'), 90);
      for (final a in kActivityAreas.where((a) => a != 'access')) {
        expect(retainDaysFor(a), 7, reason: a);
      }
      expect(kActivityRetainDays, 7);
    });

    test('long text is capped to the rule limits', () {
      final d = activityData(
        event: ActivityEvent(action: 'a' * 100, area: 'x' * 100, summary: 's' * 999, targetName: 'n' * 999),
        actor: ActivityActor(uid: 'u', name: 'n' * 500, email: 'e' * 500, role: 'owner'),
        device: 'd' * 500,
        build: 'b' * 500,
      );
      expect((d['summary'] as String).length, 300);
      expect((d['action'] as String).length, 60);
      expect((d['area'] as String).length, 30);
      expect((d['targetName'] as String).length, 200);
      expect((d['actorName'] as String).length, 100);
      expect((d['actorEmail'] as String).length, 200);
      expect((d['device'] as String).length, 80);
      expect((d['build'] as String).length, 80);
    });

    test('capText never cuts a surrogate pair', () {
      final s = 'ab😀cd'; // the emoji is 2 UTF-16 units
      expect(capText(s, 3), 'ab');
      expect(capText(s, 4), 'ab😀');
      expect(capText('short', 10), 'short');
    });

    test('empty optional values are left out', () {
      final d = activityData(
        event: const ActivityEvent(action: 'x', area: 'items', summary: 's'),
        actor: const ActivityActor(uid: 'u', role: 'staff'),
        device: '',
        build: '',
      );
      for (final k in ['actorName', 'actorEmail', 'targetId', 'targetName', 'device', 'build']) {
        expect(d.containsKey(k), isFalse, reason: k);
      }
    });
  });

  group('summaries and device label', () {
    test('sold out / back in stock', () {
      expect(soldOutSummary('Chai', false), 'Sold out: Chai — LIVE');
      expect(soldOutSummary('Chai', true), 'Back in stock: Chai — LIVE');
    });
    test('price text', () {
      expect(priceChangeText(40, 45), '₹40 → ₹45');
      expect(priceChangeText(49.5, 54.45), '₹49.50 → ₹54.45');
      expect(rupeesText(120), '₹120');
    });
    test('names preview', () {
      expect(namesPreview([]), '');
      expect(namesPreview(['a', 'b']), 'a, b');
      expect(namesPreview(['a', 'b', 'c', 'd', 'e']), 'a, b, c and 2 more');
    });
    test('changed fields text names fields only', () {
      expect(changedFieldsText(['phone', 'openingHours']), 'Changed: phone, openingHours');
      expect(changedFieldsText([]), 'Saved (no field changed)');
    });
    test('changedSettingNames lists names, never values', () {
      expect(changedSettingNames({'phone': '1', 'cafeName': 'A'}, {'phone': '2', 'cafeName': 'A'}), ['phone']);
      expect(changedSettingNames(null, {'b': 1, 'a': 2}), ['a', 'b']);
      expect(changedSettingNames({'a': 1}, {'a': 1}), isEmpty);
    });
    test('device label', () {
      expect(deviceLabel('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36'), 'Chrome / Windows');
      expect(deviceLabel('Mozilla/5.0 (Windows NT 10.0) Chrome/120.0 Safari/537.36 Edg/120.0'), 'Edge / Windows');
      expect(deviceLabel('Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit Version/17.0 Mobile Safari/604.1'), 'Safari / iOS');
      expect(deviceLabel('Mozilla/5.0 (Linux; Android 14) Chrome/120.0 Mobile Safari/537.36'), 'Chrome / Android');
      expect(deviceLabel(''), 'Browser / unknown');
    });
  });

  group('India time', () {
    test('UTC 10:12 is 3:42 pm IST', () {
      final t = DateTime.utc(2026, 11, 16, 10, 12);
      expect(formatIstTime(t), '3:42 pm');
      expect(formatIstDateTime(t), '16 Nov, 3:42 pm');
    });
    test('midnight and noon', () {
      expect(formatIstTime(DateTime.utc(2026, 11, 16, 18, 30)), '12:00 am'); // 00:00 IST next day
      expect(formatIstTime(DateTime.utc(2026, 11, 16, 6, 30)), '12:00 pm');
      expect(formatIstTime(DateTime.utc(2026, 11, 16, 18, 35)), '12:05 am');
    });
    test('the India day rolls over at 18:30 UTC', () {
      expect(istDay(DateTime.utc(2026, 11, 16, 18, 29)), '2026-11-16');
      expect(istDay(DateTime.utc(2026, 11, 16, 18, 30)), '2026-11-17');
      expect(istDay(DateTime.utc(2026, 12, 31, 20)), '2027-01-01');
    });
    test('day headers', () {
      final now = DateTime.utc(2026, 11, 16, 10);
      expect(istDayHeader(now, now), 'Today');
      expect(istDayHeader(DateTime.utc(2026, 11, 15, 10), now), 'Yesterday');
      expect(istDayHeader(DateTime.utc(2026, 11, 13, 10), now), 'Fri 13 Nov');
      expect(istDayHeader(DateTime.utc(2025, 11, 13, 10), now), 'Thu 13 Nov 2025');
      expect(istDayLabel('2026-11-15', now), 'Yesterday');
      expect(istDayLabel('2026-11-12', now), 'Thu 12 Nov');
      expect(istDayLabel('garbage', now), 'garbage');
    });
  });

  group('models are defensive', () {
    test('AccessRequest suggestedName falls back to the email name', () {
      expect(const AccessRequest(uid: 'u', email: 'ravi.k@gmail.com').suggestedName, 'ravi.k');
      expect(const AccessRequest(uid: 'u', email: 'a@b.c', displayName: '  Ravi K ').suggestedName, 'Ravi K');
    });

    test('TeamMember shows an odd role and treats it as staff', () {
      final m = TeamMember.fromMap('u', {'role': 'Owner', 'active': true, 'email': 'o@x.com'});
      expect(m.roleIsKnown, isFalse);
      expect(m.effectiveRole, 'staff');
      expect(m.rawRole, 'Owner');
      expect(m.createdAt, isNull, reason: 'an old doc without createdAt is "unknown", not "today"');
      expect(m.display, 'o@x.com');
      expect(TeamMember.fromMap('u', {'role': 'owner', 'active': 'yes'}).active, isFalse);
    });

    test('ActivityEntry retention and device-time difference', () {
      final now = DateTime(2026, 11, 16, 12);
      final fresh = ActivityEntry(id: 'a', at: now.subtract(const Duration(days: 6)), retainDays: 7);
      final old = ActivityEntry(id: 'b', at: now.subtract(const Duration(days: 8)), retainDays: 7);
      final access = ActivityEntry(id: 'c', at: now.subtract(const Duration(days: 20)), retainDays: 90);
      expect(fresh.isPastRetention(now), isFalse);
      expect(old.isPastRetention(now), isTrue);
      expect(access.isPastRetention(now), isFalse);
      expect(ActivityEntry(id: 'd').isPastRetention(now), isFalse, reason: 'no time yet: never deletable');
      final skew = ActivityEntry(id: 'e', at: now, clientAt: now.subtract(const Duration(minutes: 6)));
      expect(skew.clientTimeDiffers, isTrue);
      expect(ActivityEntry(id: 'f', at: now, clientAt: now.subtract(const Duration(minutes: 4))).clientTimeDiffers, isFalse);
    });

    test('ActivityEntry.fromMap survives junk', () {
      final e = ActivityEntry.fromMap('x', {'summary': 5, 'retainDays': 'seven', 'at': 'yesterday'});
      expect(e.summary, '');
      expect(e.retainDays, 7);
      expect(e.at, isNull);
    });
  });

  group('recovery points: last 5 change days', () {
    // India days 10..17 Nov 2026, one point at noon IST (06:30 UTC) each.
    List<RecoveryPoint> week() => [
          for (var d = 10; d <= 17; d++) pointOf('p$d', DateTime.utc(2026, 11, d, 6, 30)),
        ];

    test('groups by India day, newest day first', () {
      final days = groupRecoveryDays(week());
      expect(days.map((d) => d.day), ['2026-11-17', '2026-11-16', '2026-11-15', '2026-11-14', '2026-11-13', '2026-11-12', '2026-11-11', '2026-11-10']);
    });

    test('several publishes on one day stay together, newest first', () {
      final pts = [
        pointOf('early', DateTime.utc(2026, 11, 16, 4, 0)),
        pointOf('late', DateTime.utc(2026, 11, 16, 9, 0)),
        pointOf('other', DateTime.utc(2026, 11, 15, 9, 0)),
      ];
      final days = groupRecoveryDays(pts);
      expect(days.length, 2);
      expect(days.first.points.map((p) => p.id), ['late', 'early']);
    });

    test('a point published at 11:30 pm IST belongs to that IST day, not the UTC day', () {
      final p = pointOf('night', DateTime.utc(2026, 11, 16, 18, 0)); // 23:30 IST on the 16th
      expect(groupRecoveryDays([p]).single.day, '2026-11-16');
      final q = pointOf('after', DateTime.utc(2026, 11, 16, 19, 0)); // 00:30 IST on the 17th
      expect(groupRecoveryDays([q]).single.day, '2026-11-17');
    });

    test('"last 5" counts days WITH a change, not calendar days (quiet days do not push points out)', () {
      final pts = [
        pointOf('a', DateTime.utc(2026, 11, 17, 6)),
        pointOf('b', DateTime.utc(2026, 11, 3, 6)), // two weeks earlier
        pointOf('c', DateTime.utc(2026, 10, 20, 6)),
        pointOf('d', DateTime.utc(2026, 10, 1, 6)),
        pointOf('e', DateTime.utc(2026, 9, 1, 6)),
        pointOf('f', DateTime.utc(2026, 8, 1, 6)),
      ];
      expect(keptDays(pts), hasLength(5));
      expect(pointsToDelete(pts).map((p) => p.id), ['f']);
    });

    test('exactly 5 change days: nothing to delete', () {
      final pts = week().where((p) => ['p13', 'p14', 'p15', 'p16', 'p17'].contains(p.id)).toList();
      expect(pointsToDelete(pts), isEmpty);
    });

    test('8 days: the 3 oldest are older than the last 5', () {
      expect(pointsToDelete(week()).map((p) => p.id).toSet(), {'p10', 'p11', 'p12'});
    });

    test('every point of a kept day is kept, even several on that day', () {
      final pts = [
        for (var d = 12; d <= 16; d++) ...[
          pointOf('m$d', DateTime.utc(2026, 11, d, 4)),
          pointOf('e$d', DateTime.utc(2026, 11, d, 10)),
        ],
        pointOf('old', DateTime.utc(2026, 11, 1, 4)),
      ];
      expect(pointsToDelete(pts).map((p) => p.id), ['old']);
    });

    test('a point whose server time is not known yet is never grouped or deleted', () {
      final pts = [...week(), pointOf('pending', null)];
      expect(groupRecoveryDays(pts).expand((d) => d.points).any((p) => p.id == 'pending'), isFalse);
      expect(pointsToDelete(pts).any((p) => p.id == 'pending'), isFalse);
    });

    test('empty list', () {
      expect(groupRecoveryDays(const []), isEmpty);
      expect(pointsToDelete(const []), isEmpty);
    });

    test('the number of kept days is the constant (5)', () {
      expect(kRecoveryKeepDays, 5);
    });
  });

  group('restore', () {
    final current = tDraft(
      [tSec('s1', 'Tea'), tSec('s3', 'New section', sort: 2)],
      [
        tItem('i1', 's1', name: 'Chai', price: 55, available: false), // price rose, sold out now
        tItem('i3', 's3', name: 'Brand new', price: 10),
      ],
    );
    final point = pointOf('p', DateTime.utc(2026, 11, 14, 6, 30));
    final now = DateTime(2026, 11, 16, 12);

    test('puts the point\'s sections and items in, with the given time and admin', () {
      final r = restoreDraftFrom(current, point, now: now, adminUid: 'owner1');
      expect(r.sections.map((s) => s.id).toSet(), {'s1', 's2'});
      expect(r.items.map((i) => i.id).toSet(), {'i1', 'i2'});
      expect(r.items.firstWhere((i) => i.id == 'i1').price, 40, reason: 'the old price comes back');
      expect(r.draftUpdatedAt, now);
      expect(r.updatedBy, 'owner1');
    });

    test('keeps the CURRENT sold-out state of items that still exist', () {
      final r = restoreDraftFrom(current, point, now: now, adminUid: 'o');
      expect(r.items.firstWhere((i) => i.id == 'i1').available, isFalse, reason: 'sold out now, stays sold out');
      expect(r.items.firstWhere((i) => i.id == 'i2').available, isTrue, reason: 'came back: keeps its saved value');
    });

    test('keeps lastPublishedAt of the current draft (a restore is not a publish)', () {
      final withPub = current.copyWith(lastPublishedAt: DateTime(2026, 11, 15));
      final r = restoreDraftFrom(withPub, point, now: now, adminUid: 'o');
      expect(r.lastPublishedAt, DateTime(2026, 11, 15));
    });

    test('summary counts what changes', () {
      final s = summariseRestore(current, point);
      expect(s.itemsAdded, 1); // Samosa comes back
      expect(s.itemsRemoved, 1); // Brand new goes
      expect(s.pricesChanged, 1); // Chai 55 -> 40
      expect(s.sectionsAdded, 1);
      expect(s.sectionsRemoved, 1);
      expect(s.isNoChange, isFalse);
    });

    test('restoring the point onto itself is a no-change', () {
      final same = restoreDraftFrom(current, point, now: now, adminUid: 'o');
      expect(summariseRestore(same, point).isNoChange, isTrue);
    });

    test('a sold-out difference alone is NOT counted as a change (it is never restored)', () {
      final soldOut = restoreDraftFrom(current, point, now: now, adminUid: 'o').copyWith(
        items: [for (final i in restoreDraftFrom(current, point, now: now, adminUid: 'o').items) i.copyWith(available: !i.available)],
      );
      expect(summariseRestore(soldOut, point).isNoChange, isTrue);
    });
  });

  group('roles and permissions', () {
    PermissionService p(AdminRole r) => PermissionService(tAdmin(r));
    test('Team, history and restore are owner-only', () {
      expect(p(AdminRole.owner).canViewActivity && p(AdminRole.owner).canRestoreMenu && p(AdminRole.owner).canManageAdmins, isTrue);
      for (final r in [AdminRole.manager, AdminRole.staff]) {
        expect(p(r).canViewActivity, isFalse);
        expect(p(r).canRestoreMenu, isFalse);
        expect(p(r).canManageAdmins, isFalse);
      }
    });

    test('only the named owner can delete recovery points', () {
      expect(p(AdminRole.owner).canDeleteRecoveryPoints('singh.jitendra1620@gmail.com'), isTrue);
      expect(p(AdminRole.owner).canDeleteRecoveryPoints('Singh.Jitendra1620@Gmail.com'), isTrue);
      expect(p(AdminRole.owner).canDeleteRecoveryPoints('other@example.com'), isFalse);
      expect(p(AdminRole.owner).canDeleteRecoveryPoints(null), isFalse);
      expect(p(AdminRole.manager).canDeleteRecoveryPoints('singh.jitendra1620@gmail.com'), isFalse);
      expect(p(AdminRole.staff).canDeleteRecoveryPoints('singh.jitendra1620@gmail.com'), isFalse);
    });

    test('the role table is built from PermissionService', () {
      final rows = roleAbilityRows();
      final sold = rows.firstWhere((r) => r.label == 'Sold-out switch');
      expect(sold.owner && sold.manager && sold.staff, isTrue);
      final settings = rows.firstWhere((r) => r.label == 'Settings');
      expect([settings.owner, settings.manager, settings.staff], [true, false, false]);
      final edit = rows.firstWhere((r) => r.label == 'Edit items, prices & sections');
      expect([edit.owner, edit.manager, edit.staff], [true, true, false]);
    });
  });

  group('Dart constants equal the rules', () {
    final rules = File('firestore.rules').readAsStringSync();
    test('the recovery deleter e-mail', () {
      final m = RegExp(r"email\.lower\(\) == '([^']+)'").firstMatch(rules);
      expect(m, isNotNull);
      expect(m!.group(1), kRecoveryDeleterEmail);
      expect(kRecoveryDeleterEmail, kRecoveryDeleterEmail.toLowerCase());
    });
    test('the e2e rules carry the same Phase 1b blocks', () {
      final e2e = File('firestore.e2e.rules').readAsStringSync();
      for (final marker in ['match /adminRequests/', 'match /adminActivity/', 'match /menuRecovery/', 'isRecoveryAdmin']) {
        expect(e2e, contains(marker));
      }
    });
    test('collection names', () {
      for (final c in [AppConstants.adminRequestsCollection, AppConstants.adminActivityCollection, AppConstants.menuRecoveryCollection]) {
        expect(rules, contains('match /$c/'));
      }
    });
    test('retention values the app writes are the ones the rules accept', () {
      expect(rules, contains('retainDays in [7, 90]'));
      expect({kActivityRetainDays, kAccessRetainDays}, {7, 90});
    });
  });
}
