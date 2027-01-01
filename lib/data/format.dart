/// Number and time formatting for Indonesian text: decimal comma, "14.05"
/// clock style, short relative ages.
library;

String _pad(int v) => v.toString().padLeft(2, '0');

/// "14.05" in the device's local time.
String formatClock(DateTime t) {
  final l = t.toLocal();
  return '${_pad(l.hour)}.${_pad(l.minute)}';
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', //
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

/// "24 Des 2026" in the device's local time.
String formatDate(DateTime t) {
  final l = t.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year}';
}

const _weekdays = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];

/// "Sel 30 Des" in the device's local time.
String formatDay(DateTime t) {
  final l = t.toLocal();
  return '${_weekdays[l.weekday - 1]} ${l.day} ${_months[l.month - 1]}';
}

/// "baru saja", "5 mnt lalu", "3 jam lalu", "2 hari lalu".
String formatAgo(DateTime t, DateTime now) {
  final m = now.difference(t).inMinutes;
  if (m < 1) return 'baru saja';
  if (m < 60) return '$m mnt lalu';
  if (m < 1440) return '${m ~/ 60} jam lalu';
  return '${m ~/ 1440} hari lalu';
}

/// Whole percent, "48%". Null reads as "–".
String formatPercent(double? v) => v == null ? '–' : '${v.round()}%';

/// One decimal when needed, "99,9%" or "100%".
String formatPercentFine(double? v) {
  if (v == null) return '–';
  final r = (v * 10).round() / 10;
  final s = r == r.roundToDouble()
      ? r.toStringAsFixed(0)
      : r.toStringAsFixed(1).replaceAll('.', ',');
  return '$s%';
}

/// "https://data.example.com/" → "data.example.com".
String hostOf(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return url;
  return u.hasPort ? '${u.host}:${u.port}' : u.host;
}

/// Decimal comma, "1,40".
String formatDecimal(double? v, {int digits = 2}) =>
    v == null ? '–' : v.toStringAsFixed(digits).replaceAll('.', ',');

/// Whole number with a dot between thousands, "15.234".
String formatCount(int? v) {
  if (v == null) return '–';
  final s = v.abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

/// Bytes per second as "812 kB/s" or "1,2 MB/s".
String formatRate(double? bytesPerSec) {
  final v = bytesPerSec;
  if (v == null) return '–';
  if (v >= 1e6) return '${formatDecimal(v / 1e6, digits: 1)} MB/s';
  if (v >= 1e3) return '${(v / 1e3).round()} kB/s';
  return '${v.round()} B/s';
}

/// "14.05, 3 jam lalu": clock plus relative age.
String formatWhen(DateTime t, DateTime now) =>
    '${formatClock(t)}, ${formatAgo(t, now)}';
