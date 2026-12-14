import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'app_state.dart';
import 'models.dart';

/// Read-only lists loaded from the server.

/// Partners who deliver to the customer's pincode: (served, partners).
final partnersNearbyProvider = FutureProvider.autoDispose<(bool, List<Partner>)>((ref) async {
  final s = ref.watch(appProvider);
  final j = await Api.instance.get('/partners?pincode=${s.address?.pincode ?? ''}') as Map<String, dynamic>;
  return (j['served'] == true, [for (final p in (j['partners'] as List)) AppController.partnerFromJson(p as Map<String, dynamic>)]);
});

/// One partner with their plan prices.
final partnerDetailProvider = FutureProvider.autoDispose.family<(Partner, Map<Tier, List<PlanOption>>), String>((ref, id) async {
  final j = await Api.instance.get('/partners/$id') as Map<String, dynamic>;
  return (AppController.partnerFromJson(j['partner'] as Map<String, dynamic>), AppController.plansFromJson(j['plans'] as Map<String, dynamic>));
});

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
        rows[i]['id'] as int,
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
  final rows = await Api.instance.get(path) as List;
  return [
    for (final b in rows)
      Business(id: '${b['id']}', name: '${b['name']}', category: _title('${b['category']}'), rating: (b['rating'] as num).toDouble(),
          ratingCount: b['ratingCount'] as int, km: (b['km'] as num).toDouble()),
  ];
});

/// Business details: (business, description, address, hours lines, phone).
final businessDetailProvider = FutureProvider.autoDispose.family<(Business, String, String, String, String), String>((ref, id) async {
  final j = await Api.instance.get('/business/$id') as Map<String, dynamic>;
  final hours = [for (final h in (j['hours'] as List)) '${h['days']}: ${h['open']} - ${h['close']}'].join('\n');
  return (
    Business(id: '${j['id']}', name: '${j['name']}', category: _title('${j['category']}'), rating: (j['rating'] as num? ?? 0).toDouble(), ratingCount: j['ratingCount'] as int? ?? 0, km: 0),
    '${j['description'] ?? ''}',
    '${j['address'] ?? ''}',
    hours,
    '${j['phone'] ?? ''}'.replaceFirst('+91', ''),
  );
});

/// Notifications list.
final notificationsProvider = FutureProvider.autoDispose<List<(String, String, String)>>((ref) async {
  final rows = await Api.instance.get('/notifications') as List;
  return [for (final n in rows) ('${n['title']}', '${n['body']}', '${n['sent_at']}'.substring(0, 10))];
});

/// An area where at least one delivery partner delivers (added by partners).
class ServedArea {
  const ServedArea(this.name, this.city, this.pincode, this.partners);
  final String name, city, pincode;
  final int partners;
}

final servedAreasProvider = FutureProvider.autoDispose<List<ServedArea>>((ref) async {
  final rows = await Api.instance.get('/areas', quiet: true) as List;
  return [for (final r in rows) ServedArea('${r['name']}', '${r['city']}', '${r['pincode']}', r['partners'] as int)];
});

/// Today's / next delivery handover: (4-digit code, QR text), or null when nothing is scheduled.
final deliveryCodeProvider = FutureProvider.autoDispose<(String, String)?>((ref) async {
  final j = await Api.instance.get('/me/delivery-code', quiet: true) as Map<String, dynamic>;
  return j['code'] == null ? null : ('${j['code']}', '${j['qr']}');
});
