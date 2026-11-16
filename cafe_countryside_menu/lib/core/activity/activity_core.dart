// Phase 1b (plan/phase1b.md): pure, Flutter-free and Firebase-free pieces of the
// Activity history, so they run on the plain Dart VM in tests.

/// Everything is deletable once it is 7 days old (the owner's rule)...
const kActivityRetainDays = 7;

/// ...except access events (who was linked / changed / turned off), which are
/// kept 90 days: rare, and the security trail. Plan 1b decision D1.
const kAccessRetainDays = 90;

/// Areas shown in the History filter, in display order.
const kActivityAreas = <String>[
  'session',
  'items',
  'sections',
  'menu',
  'promotions',
  'settings',
  'access',
  'logs',
];

String areaLabel(String area) => switch (area) {
      'session' => 'Sign-in',
      'items' => 'Items',
      'sections' => 'Sections',
      'menu' => 'Publish / restore',
      'promotions' => 'Promotions',
      'settings' => 'Settings',
      'access' => 'Team & access',
      'logs' => 'Logs',
      _ => area,
    };

int retainDaysFor(String area) => area == 'access' ? kAccessRetainDays : kActivityRetainDays;

/// Caps [s] at [max] UTF-16 units (the rules count characters, which is never
/// more), without cutting a surrogate pair in half.
String capText(String s, int max) {
  if (s.length <= max) return s;
  var end = max;
  if (end > 0 && s.codeUnitAt(end - 1) >= 0xD800 && s.codeUnitAt(end - 1) <= 0xDBFF) end--;
  return s.substring(0, end);
}

/// "Chrome / Windows" from a user-agent string. Order matters: Edge and Opera
/// also say "Chrome", Chrome on iPhone says "CriOS".
String deviceLabel(String ua) {
  final u = ua;
  final browser = u.contains('Edg/')
      ? 'Edge'
      : u.contains('OPR/')
          ? 'Opera'
          : u.contains('CriOS') || u.contains('Chrome/')
              ? 'Chrome'
              : u.contains('FxiOS') || u.contains('Firefox/')
                  ? 'Firefox'
                  : u.contains('Safari/')
                      ? 'Safari'
                      : 'Browser';
  final os = u.contains('Android')
      ? 'Android'
      : u.contains('iPhone') || u.contains('iPad') || u.contains('iPod')
          ? 'iOS'
          : u.contains('Windows')
              ? 'Windows'
              : u.contains('Mac OS X') || u.contains('Macintosh')
                  ? 'Mac'
                  : u.contains('Linux')
                      ? 'Linux'
                      : 'unknown';
  return '$browser / $os';
}

/// Decides whether an activity row may be written, so a repeating action (a
/// drag that saves ten times, a bug in a loop) cannot flood the free quota:
/// one app load writes at most [cap] rows, and the same [key] inside [window]
/// is written once.
class ActivityGate {
  final int cap;
  final DateTime Function() now;
  final Map<String, DateTime> _until = {};
  int _written = 0;

  ActivityGate({this.cap = 300, this.now = DateTime.now});

  int get written => _written;

  bool allow(String key, {Duration window = const Duration(seconds: 10)}) {
    if (_written >= cap) return false;
    final t = now();
    final until = _until[key];
    if (until != null && t.isBefore(until)) return false;
    _until[key] = t.add(window);
    _written++;
    return true;
  }
}

/// Who did it, captured as plain values BEFORE any await by the caller (the
/// DraftNotifier is auto-disposed and may not touch `ref` afterwards).
class ActivityActor {
  final String uid;
  final String name;
  final String email;
  final String role; // owner / manager / staff

  const ActivityActor({required this.uid, this.name = '', this.email = '', required this.role});

  /// What is shown when the stored name is empty.
  String get display => name.isNotEmpty ? name : (email.isNotEmpty ? email : uid);
}

/// One row to write. Immutable.
class ActivityEvent {
  final String action; // e.g. item.price
  final String area; // one of [kActivityAreas]
  final String summary;
  final String? targetId;
  final String? targetName;

  const ActivityEvent({
    required this.action,
    required this.area,
    required this.summary,
    this.targetId,
    this.targetName,
  });
}

/// The Firestore map for [event] (everything except `at`, which the caller sets
/// to the server time). Field names and caps equal the `adminActivity` rule.
Map<String, Object?> activityData({
  required ActivityEvent event,
  required ActivityActor actor,
  required String device,
  required String build,
}) {
  return {
    'actorUid': actor.uid,
    if (actor.name.isNotEmpty) 'actorName': capText(actor.name, 100),
    if (actor.email.isNotEmpty) 'actorEmail': capText(actor.email, 200),
    'actorRole': actor.role,
    'action': capText(event.action, 60),
    'area': capText(event.area, 30),
    'summary': capText(event.summary, 300),
    if (event.targetId != null && event.targetId!.isNotEmpty) 'targetId': capText(event.targetId!, 100),
    if (event.targetName != null && event.targetName!.isNotEmpty) 'targetName': capText(event.targetName!, 200),
    if (device.isNotEmpty) 'device': capText(device, 80),
    'retainDays': retainDaysFor(event.area),
    if (build.isNotEmpty) 'build': capText(build, 80),
    'schemaVersion': 1,
  };
}

// ── Summary builders (plain English, one sentence) ──────────────────────────

/// "Sold out ON" / "Sold out OFF".
String soldOutSummary(String itemName, bool available) =>
    available ? 'Back in stock: $itemName — LIVE' : 'Sold out: $itemName — LIVE';

String namesPreview(List<String> names, {int max = 3}) {
  if (names.isEmpty) return '';
  final shown = names.take(max).join(', ');
  final more = names.length - max;
  return more > 0 ? '$shown and $more more' : shown;
}

/// "₹40 → ₹45" (whole rupees without decimals, others to 2 places).
String priceChangeText(double from, double to) => '${_rs(from)} → ${_rs(to)}';

/// "₹40" or "₹49.50".
String rupeesText(double v) => _rs(v);

String _rs(double v) => '₹${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';

/// Names of the fields whose value differs, for "Changed: phone, hours".
String changedFieldsText(List<String> fields) =>
    fields.isEmpty ? 'Saved (no field changed)' : 'Changed: ${fields.join(', ')}';
