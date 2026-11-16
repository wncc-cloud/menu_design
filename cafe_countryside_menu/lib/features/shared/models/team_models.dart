import 'package:cloud_firestore/cloud_firestore.dart';

// Phase 1b models (plan/phase1b.md). Defensive on every field: one malformed
// document must never take down a whole screen.

String? _s(Object? v) => v is String ? v : null;
DateTime? _t(Object? v) => v is Timestamp ? v.toDate() : null;

/// Roles the rules accept.
const kRoles = <String>['owner', 'manager', 'staff'];

String roleTitle(String role) => switch (role) {
      'owner' => 'Owner',
      'manager' => 'Manager',
      'staff' => 'Staff',
      _ => role,
    };

/// A Google account that tried the admin panel and has no access.
class AccessRequest {
  final String uid;
  final String email;
  final String? displayName;
  final DateTime? firstAt;
  final DateTime? lastAt;
  final int attempts;

  const AccessRequest({
    required this.uid,
    required this.email,
    this.displayName,
    this.firstAt,
    this.lastAt,
    this.attempts = 1,
  });

  factory AccessRequest.fromMap(String id, Map<String, dynamic> d) => AccessRequest(
        uid: _s(d['uid']) ?? id,
        email: _s(d['email']) ?? '',
        displayName: _s(d['displayName']),
        firstAt: _t(d['firstAt']),
        lastAt: _t(d['lastAt']),
        attempts: d['attempts'] is int ? d['attempts'] as int : 1,
      );

  /// The name written into `admins/{uid}.name` when linked.
  String get suggestedName {
    final n = displayName?.trim() ?? '';
    if (n.isNotEmpty) return n;
    final at = email.indexOf('@');
    return at > 0 ? email.substring(0, at) : email;
  }
}

/// One `admins/{uid}` document as the Team screen sees it. Reads the RAW role
/// string so an odd value ("Owner", a typo) is shown, not silently turned into
/// Staff like `AdminModel` does.
class TeamMember {
  final String uid;
  final String email;
  final String name;
  final String rawRole;
  final bool active;
  final DateTime? createdAt; // null when the old doc has none
  final String? linkedBy;

  const TeamMember({
    required this.uid,
    required this.email,
    required this.name,
    required this.rawRole,
    required this.active,
    this.createdAt,
    this.linkedBy,
  });

  factory TeamMember.fromMap(String id, Map<String, dynamic> d) => TeamMember(
        uid: id,
        email: _s(d['email']) ?? '',
        name: _s(d['name']) ?? '',
        rawRole: _s(d['role']) ?? '',
        active: d['active'] == true,
        createdAt: _t(d['createdAt']),
        linkedBy: _s(d['linkedBy']),
      );

  bool get roleIsKnown => kRoles.contains(rawRole);

  /// What the app actually treats this person as (`AdminModel` falls back to staff).
  String get effectiveRole => roleIsKnown ? rawRole : 'staff';

  String get display => name.isNotEmpty ? name : (email.isNotEmpty ? email : uid);
}

/// One row of the Activity history.
class ActivityEntry {
  final String id;
  final DateTime? at;
  final DateTime? clientAt;
  final String actorUid;
  final String actorName;
  final String actorEmail;
  final String actorRole;
  final String action;
  final String area;
  final String summary;
  final String? targetName;
  final String device;
  final int retainDays;

  const ActivityEntry({
    required this.id,
    this.at,
    this.clientAt,
    this.actorUid = '',
    this.actorName = '',
    this.actorEmail = '',
    this.actorRole = '',
    this.action = '',
    this.area = '',
    this.summary = '',
    this.targetName,
    this.device = '',
    this.retainDays = 7,
  });

  factory ActivityEntry.fromMap(String id, Map<String, dynamic> d) => ActivityEntry(
        id: id,
        at: _t(d['at']),
        clientAt: _t(d['clientAt']),
        actorUid: _s(d['actorUid']) ?? '',
        actorName: _s(d['actorName']) ?? '',
        actorEmail: _s(d['actorEmail']) ?? '',
        actorRole: _s(d['actorRole']) ?? '',
        action: _s(d['action']) ?? '',
        area: _s(d['area']) ?? '',
        summary: _s(d['summary']) ?? '',
        targetName: _s(d['targetName']),
        device: _s(d['device']) ?? '',
        retainDays: d['retainDays'] is int ? d['retainDays'] as int : 7,
      );

  /// True when the entry is older than its retention (can be deleted).
  bool isPastRetention(DateTime now) {
    final t = at;
    return t != null && !t.isAfter(now.subtract(Duration(days: retainDays)));
  }

  /// True when the device clock differs from the server time by > 5 minutes
  /// (offline tablet): the History shows the device time in small text.
  bool get clientTimeDiffers {
    final a = at, c = clientAt;
    return a != null && c != null && a.difference(c).abs() > const Duration(minutes: 5);
  }
}

/// One saved copy of the published menu.
class RecoveryPoint {
  final String id;
  final DateTime? at; // server time of the Publish
  final String publishedByName;
  final int menuVersion;
  final int sectionCount;
  final int itemCount;
  final List<Map<String, dynamic>> sections;
  final List<Map<String, dynamic>> items;

  const RecoveryPoint({
    required this.id,
    this.at,
    this.publishedByName = '',
    this.menuVersion = 0,
    this.sectionCount = 0,
    this.itemCount = 0,
    this.sections = const [],
    this.items = const [],
  });

  factory RecoveryPoint.fromMap(String id, Map<String, dynamic> d) {
    List<Map<String, dynamic>> maps(Object? v) =>
        v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const [];
    final sections = maps(d['sections']);
    final items = maps(d['items']);
    return RecoveryPoint(
      id: id,
      at: _t(d['at']),
      publishedByName: _s(d['publishedByName']) ?? '',
      menuVersion: d['menuVersion'] is int ? d['menuVersion'] as int : 0,
      sectionCount: d['sectionCount'] is int ? d['sectionCount'] as int : sections.length,
      itemCount: d['itemCount'] is int ? d['itemCount'] as int : items.length,
      sections: sections,
      items: items,
    );
  }
}
