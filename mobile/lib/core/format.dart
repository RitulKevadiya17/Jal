import 'package:intl/intl.dart';

/// All money in the app is paise (int), like the database. ₹749 = 74900.
final _rupees = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _rupees2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

String rs(int paise) => _rupees.format(paise / 100);
String rs2(int paise) => _rupees2.format(paise / 100);

String dayShort(DateTime d) => DateFormat('EEE, d MMM').format(d);
String dayLong(DateTime d) => DateFormat('EEE, d MMM yyyy').format(d);
String dateOnly(DateTime d) => DateFormat('d MMM').format(d);
String clock(DateTime d) => DateFormat('h:mm a').format(d);
String dateFull(DateTime d) => DateFormat('dd MMM yyyy').format(d);
String monthYear(DateTime d) => DateFormat('MMMM yyyy').format(d);
