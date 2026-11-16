/// Phase 1 (L5): customers read 12-hour times ("5 PM", "5:30 PM"). Stored
/// values stay 24-hour `HH:MM`; admin pickers stay 24-hour. Anything that does
/// not parse is returned unchanged.
String format12h(String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return hhmm;
  final h = int.parse(m.group(1)!);
  final min = m.group(2)!;
  if (h > 23 || int.parse(min) > 59) return hhmm;
  final suffix = h >= 12 ? 'PM' : 'AM';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return min == '00' ? '$h12 $suffix' : '$h12:$min $suffix';
}

// ── Phase 1b: India time (UTC+05:30, no daylight saving) ────────────────────
// Used by the Activity history and the recovery points, so every owner sees
// the same clock whatever their device timezone is.

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// [t] moved to India wall-clock time (the returned value's fields are the IST
/// date and time; it is a UTC-flagged DateTime used only for reading fields).
DateTime toIst(DateTime t) => t.toUtc().add(const Duration(hours: 5, minutes: 30));

/// "3:42 pm", "12:05 am".
String formatIstTime(DateTime t) {
  final i = toIst(t);
  final h12 = i.hour % 12 == 0 ? 12 : i.hour % 12;
  final mm = i.minute.toString().padLeft(2, '0');
  return '$h12:$mm ${i.hour >= 12 ? 'pm' : 'am'}';
}

/// "16 Nov, 3:42 pm".
String formatIstDateTime(DateTime t) {
  final i = toIst(t);
  return '${i.day} ${_months[i.month - 1]}, ${formatIstTime(t)}';
}

/// The India calendar day as `YYYY-MM-DD` (the `day` of a recovery point).
String istDay(DateTime t) {
  final i = toIst(t);
  return '${i.year.toString().padLeft(4, '0')}-${i.month.toString().padLeft(2, '0')}-${i.day.toString().padLeft(2, '0')}';
}

/// "Today", "Yesterday", else "Sun 15 Nov" (and the year when not [now]'s year).
String istDayHeader(DateTime t, DateTime now) {
  final day = istDay(t);
  if (day == istDay(now)) return 'Today';
  if (day == istDay(now.subtract(const Duration(days: 1)))) return 'Yesterday';
  final i = toIst(t);
  final base = '${_weekdays[i.weekday - 1]} ${i.day} ${_months[i.month - 1]}';
  return i.year == toIst(now).year ? base : '$base ${i.year}';
}

/// Label for a stored `YYYY-MM-DD` day string ("Today", "Yesterday", "Sun 15 Nov").
String istDayLabel(String day, DateTime now) {
  final p = day.split('-');
  if (p.length != 3) return day;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]);
  if (y == null || m == null || d == null || m < 1 || m > 12) return day;
  // Noon IST of that day, expressed in UTC (06:30), is safely inside the day.
  return istDayHeader(DateTime.utc(y, m, d, 6, 30), now);
}
