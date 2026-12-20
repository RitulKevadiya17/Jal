import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
// OFF import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'json.dart';

/// Read-only lists loaded from the server.

// ---------------------------------------------------------------- suppliers
/// Suppliers whose zone covers the customer's map pin.
final suppliersProvider = FutureProvider.autoDispose<Json>((ref) async {
  return (await Api.instance.get('/partners') as Map).cast<String, dynamic>();
});

/// One supplier with prices, offers, slots and pack sizes.
final supplierProvider = FutureProvider.autoDispose.family<Json, String>((ref, id) async {
  return (await Api.instance.get('/partners/$id') as Map).cast<String, dynamic>();
});

/// Orders, deliveries (with photo flag) and refunds.
final historyProvider = FutureProvider.autoDispose<Json>((ref) async {
  return (await Api.instance.get('/me/history') as Map).cast<String, dynamic>();
});

/// Leave-at-door photo (data URL).
final deliveryPhotoProvider = FutureProvider.autoDispose.family<String, String>((ref, id) async {
  final j = await Api.instance.get('/me/deliveries/$id/photo') as Map;
  return '${j['photo']}';
});

/// Today's / next delivery handover: (4-digit code, QR text, date), or null when nothing is scheduled.
final deliveryCodeProvider = FutureProvider.autoDispose<(String, String, String)?>((ref) async {
  final j = await Api.instance.get('/me/delivery-code', quiet: true) as Map<String, dynamic>;
  return j['code'] == null ? null : ('${j['code']}', '${j['qr']}', '${j['date'] ?? ''}');
});

/// Notifications: (title, body, date).
final notificationsProvider = FutureProvider.autoDispose<List<(String, String, String)>>((ref) async {
  final rows = await Api.instance.get('/notifications') as List;
  return [for (final n in rows) ('${n['title']}', '${n['body']}', '${n['sent_at']}'.length >= 10 ? '${n['sent_at']}'.substring(0, 10) : '')];
});

// ---------------------------------------------------------------- business directory
class Business {
  const Business({required this.id, required this.name, required this.category, required this.rating, required this.ratingCount, this.km, this.phone = '', this.whatsapp = ''});
  final String id, name, category, phone, whatsapp;
  final double rating;
  final double? km;
  final int ratingCount;
}

/// Business categories: (name, iconKey, colour, id).
const _catColors = [0xFFF97316, 0xFF16A34A, 0xFFE11D48, 0xFF0EA5E9, 0xFF8B5CF6, 0xFF7C3AED, 0xFF2563EB, 0xFFF97316, 0xFF16A34A, 0xFFDC2626, 0xFFDB2777, 0xFF2563EB, 0xFF9333EA, 0xFF7C3AED, 0xFF0EA5E9, 0xFF4F46E5];
const _iconMap = {'sew': 'machine', 'spark': 'balloon'};

final businessCategoriesProvider = FutureProvider<List<(String, String, int, int)>>((ref) async {
  final rows = await Api.instance.get('/business/categories') as List;
  return [
    for (var i = 0; i < rows.length; i++)
      (
        _title('${rows[i]['name']}'),
        _iconMap['${rows[i]['icon']}'] ?? '${rows[i]['icon']}',
        _catColors[i % _catColors.length],
        (rows[i]['id'] as num).toInt(),
      ),
  ];
});

String _title(String s) => s.split(' ').map((w) => w == '&' || w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

/// Businesses in a category (by name), or matching a search text when [query] starts with "q:".
final businessListProvider = FutureProvider.autoDispose.family<List<Business>, String>((ref, query) async {
  final search = query.startsWith('q:') ? query.substring(2).toLowerCase() : null;
  String path;
  if (search != null) {
    path = '/business?q=${Uri.encodeQueryComponent(search)}';
  } else {
    final cats = await ref.watch(businessCategoriesProvider.future);
    final cat = cats.where((c) => c.$1.toLowerCase() == query.toLowerCase()).firstOrNull;
    path = '/business?category=${cat?.$4 ?? 0}';
  }
  final rows = (await Api.instance.get(path) as List).cast<Map>();
  return [
    for (final r in rows)
      () {
        final b = r.cast<String, dynamic>();
        return Business(
            id: b.s('id'), name: b.s('name'), category: _title(b.s('category')), rating: b.d('rating'), ratingCount: b.i('ratingCount'),
            km: b.dOrNull('km'), phone: b.s('phone'), whatsapp: b.s('whatsapp'));
      }(),
  ];
});

/// Business details: (business, description, address, hours lines, phone).
final businessDetailProvider = FutureProvider.autoDispose.family<(Business, String, String, String, String), String>((ref, id) async {
  final j = (await Api.instance.get('/business/$id') as Map).cast<String, dynamic>();
  final hours = [for (final h in j.l('hours')) '${h['days']}: ${h['open']} - ${h['close']}'].join('\n');
  final phone = j.s('phone').replaceFirst('+91', '');
  return (
    Business(id: j.s('id'), name: j.s('name'), category: _title(j.s('category')), rating: j.d('rating'), ratingCount: j.i('ratingCount'), phone: phone,
        whatsapp: j.s('whatsapp', phone).replaceFirst('+91', '')),
    j.s('description'),
    j.s('address'),
    hours,
    phone,
  );
});

// ---------------------------------------------------------------- links
Future<void> openUrl(String url) async {
  // TEST build: the link plugin is switched off, so the link is copied instead.
  await Clipboard.setData(ClipboardData(text: url));
  showAppMessage('Copied: $url');
}

Future<void> callPhone(String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.isEmpty) return showAppMessage('No phone number');
  await openUrl('tel:${digits.startsWith('+') ? digits : '+91$digits'}');
}

Future<void> openWhatsApp(String phone, [String text = '']) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty && text.isEmpty) return showAppMessage('No WhatsApp number');
  if (digits.isEmpty) return openUrl('https://wa.me/?text=${Uri.encodeComponent(text)}');
  await openUrl('https://wa.me/${digits.length == 10 ? '91$digits' : digits}${text.isEmpty ? '' : '?text=${Uri.encodeComponent(text)}'}');
}

/// Privacy policy, terms and the account-deletion page live on the server (also linked from the Play listing).
String webPage(String path) => '$apiUrl$path';
