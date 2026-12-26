import '../data/json.dart';
import 'i18n.dart';

/// Money is sent in paise. Shows ₹654 or ₹610.60.
String rupee(num paise) {
  final r = paise / 100;
  final whole = r.truncate();
  final rest = ((r - whole).abs() * 100).round();
  final w = _group(whole.abs());
  return '${paise < 0 ? '−' : ''}₹$w${rest == 0 ? '' : '.${rest.toString().padLeft(2, '0')}'}';
}

/// 1,23,456 (Indian grouping).
String _group(int n) {
  final s = '$n';
  if (s.length <= 3) return s;
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

String count(int n) => _group(n);

String plural(int n, String one, [String? many]) => tr('$n ${n == 1 ? one : (many ?? '${one}s')}');

/// Today in India as YYYY-MM-DD.
String todayIst() => ymd(nowIst());
DateTime nowIst() => DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));

String ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Parses YYYY-MM-DD as a plain date (no time zone).
DateTime parseYmd(String s) {
  final p = s.length >= 10 ? s.substring(0, 10).split('-') : const ['1970', '1', '1'];
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String addDaysYmd(String s, int n) => ymd(parseYmd(s).add(Duration(days: n)));

const _monthsEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _daysEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _daysLongEn = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _monthsGu = ['જાન્યુ', 'ફેબ્રુ', 'માર્ચ', 'એપ્રિલ', 'મે', 'જૂન', 'જુલાઈ', 'ઑગસ્ટ', 'સપ્ટે', 'ઑક્ટો', 'નવે', 'ડિસે'];
const _daysGu = ['સોમ', 'મંગળ', 'બુધ', 'ગુરુ', 'શુક્ર', 'શનિ', 'રવિ'];
const _daysLongGu = ['સોમવાર', 'મંગળવાર', 'બુધવાર', 'ગુરુવાર', 'શુક્રવાર', 'શનિવાર', 'રવિવાર'];
List<String> get _months => isGu ? _monthsGu : _monthsEn;
List<String> get _days => isGu ? _daysGu : _daysEn;
List<String> get _daysLong => isGu ? _daysLongGu : _daysLongEn;
List<String> get weekdayShort => _days;

/// "24 Dec"
String dayMonth(String ymdStr) {
  final d = parseYmd(ymdStr);
  return '${d.day} ${_months[d.month - 1]}';
}

/// "Thu, 24 Dec"
String dayShort(String ymdStr) {
  final d = parseYmd(ymdStr);
  return '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
}

/// "Thursday, 24 Dec"
String dayLong(String ymdStr) {
  final d = parseYmd(ymdStr);
  return '${_daysLong[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
}

String weekdayOf(String ymdStr) => _days[parseYmd(ymdStr).weekday - 1];
int dayOfMonth(String ymdStr) => parseYmd(ymdStr).day;

/// "Today", "Tomorrow", "Yesterday" or "Thu, 24 Dec".
String relDay(String ymdStr) {
  final t = todayIst();
  if (ymdStr == t) return tr('Today');
  if (ymdStr == addDaysYmd(t, 1)) return tr('Tomorrow');
  if (ymdStr == addDaysYmd(t, -1)) return tr('Yesterday');
  return dayShort(ymdStr);
}

/// "7:42 AM" from an India-time DateTime.
String clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "Today 7:42 AM" or "24 Dec, 7:42 AM".
String when(DateTime? t) {
  if (t == null) return '';
  final d = ymd(t);
  final today = todayIst();
  final near = d == today || d == addDaysYmd(today, 1) || d == addDaysYmd(today, -1);
  return near ? '${relDay(d)} ${clock(t)}' : '${dayMonth(d)}, ${clock(t)}';
}

/// "8 PM" from an hour.
String hourText(int h) => h == 12 ? '12 PM' : (h == 0 ? '12 AM' : (h < 12 ? '$h AM' : '${h - 12} PM'));

/// +919876543210 -> 98765 43210
String showPhone(String? p) {
  final d = (p ?? '').replaceAll(RegExp(r'\D'), '');
  final ten = d.length >= 10 ? d.substring(d.length - 10) : d;
  return ten.length == 10 ? '${ten.substring(0, 5)} ${ten.substring(5)}' : (p ?? '');
}

String initials(String? name) {
  final parts = (name ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final t = parts.take(2).map((p) => p[0].toUpperCase()).join();
  return t.isEmpty ? 'J' : t;
}

String firstName(String? name) {
  final t = (name ?? '').trim();
  return t.isEmpty ? '' : t.split(RegExp(r'\s+')).first;
}

String scheduleText(String? schedule, [List<String> weekdays = const []]) => switch (schedule) {
      'daily' => tr('Every day'),
      'alternate' => tr('Alternate days'),
      'weekdays' => weekdays.isEmpty ? tr('Chosen days') : weekdays.map((d) => _days[(int.tryParse(d) ?? 1) - 1]).join(', '),
      _ => '',
    };

String greeting() {
  final h = nowIst().hour;
  return tr(h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening'));
}

String addressLine(Json? a) {
  if (a == null) return '';
  return [a.sOrNull('flat'), a.sOrNull('society'), a.sOrNull('area')].whereType<String>().join(', ');
}
