import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/api.dart';
import '../../data/remote.dart';

const _icons = <String, IconData>{
  'bolt': Icons.bolt_rounded,
  'basket': Icons.shopping_basket_rounded,
  'needle': Icons.draw_rounded,
  'machine': Icons.precision_manufacturing_rounded,
  'diamond': Icons.diamond_rounded,
  'shirt': Icons.checkroom_rounded,
  'mobile': Icons.smartphone_rounded,
  'sofa': Icons.weekend_rounded,
  'wrench': Icons.handyman_rounded,
  'car': Icons.directions_car_rounded,
  'scissors': Icons.content_cut_rounded,
  'cap': Icons.school_rounded,
  'balloon': Icons.celebration_rounded,
  'home': Icons.home_work_rounded,
  'plane': Icons.flight_rounded,
  'dots': Icons.more_horiz_rounded,
};

/// Icon key and colour for a category, from the server's category list.
(String, String, int) _catOf(WidgetRef ref, String name) {
  final cats = ref.watch(businessCategoriesProvider).valueOrNull ?? const [];
  final c = cats.where((c) => c.$1.toLowerCase() == name.toLowerCase()).firstOrNull;
  return c == null ? (name, 'dots', 0xFF475569) : (c.$1, c.$2, c.$3);
}

const _whatsGreen = Color(0xFF25D366);
const _callGreen = Color(0xFF15803D);

// =====================================================================
// 38 Marketing & Contact Benefits (Business tab)
// =====================================================================
class BusinessDirectoryScreen extends ConsumerStatefulWidget {
  const BusinessDirectoryScreen({super.key});
  @override
  ConsumerState<BusinessDirectoryScreen> createState() => _BusinessDirectoryScreenState();
}

class _BusinessDirectoryScreenState extends ConsumerState<BusinessDirectoryScreen> {
  final _q = TextEditingController();
  bool _all = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final allCats = ref.watch(businessCategoriesProvider).valueOrNull?.map((c) => (c.$1, c.$2, c.$3)).toList() ?? const <(String, String, int)>[];
    final cats = allCats.where((c) => q.isEmpty || c.$1.toLowerCase().contains(q)).toList();
    final shown = q.isEmpty && !_all ? cats.take(15).toList() : cats;
    final hits = q.isEmpty ? const <Business>[] : (ref.watch(businessListProvider('q:$q')).valueOrNull ?? const <Business>[]);

    return AppPage(
      title: 'Marketing & Contact Benefits',
      showBack: false,
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: fieldDecoration(context, hint: 'Search business name or category...', prefix: Icon(Icons.search_rounded, color: c.text)),
            ),
            for (final b in hits) _BizCard(b),
            SectionTitle('Business Categories', action: _all ? 'Less' : 'See All', onAction: () => setState(() => _all = !_all)),
            GridView.count(
          padding: EdgeInsets.zero,
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.0,
              children: [for (final cat in shown) _CategoryTile(cat)],
            ),
            const Gap(14),
            Material(
              color: const Color(0xFFFFF6DA),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFF7E3A1))),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => context.push('/c/profile?tab=business'),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    const Icon(Icons.storefront_rounded, color: Color(0xFFE11D48), size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('List Your Business', style: sora(16, color: c.text)),
                        Text('Add your business details and get marketing & contact benefits from other JalLink customers.',
                            style: TextStyle(fontSize: 12.5, color: c.text, height: 1.3)),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.primary),
                  ]),
                ),
              ),
            ),
          ]);
        }),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile(this.cat);
  final (String, String, int) cat;
  @override
  Widget build(BuildContext context) {
    final col = Color(cat.$3);
    return Material(
      color: Color.lerp(col, Colors.white, 0.9),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Color.lerp(col, Colors.white, 0.75)!)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push('/c/biz/list/${Uri.encodeComponent(cat.$1)}'),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconSquare(_icons[cat.$2] ?? Icons.storefront_rounded, color: col, size: 44, circle: true),
            const Gap(8),
            Text(cat.$1,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: Color(0xFF0D2440), height: 1.15)),
          ]),
        ),
      ),
    );
  }
}

/// Photo slot: tinted gradient with the category icon until real photos are uploaded.
class _BizPhoto extends ConsumerWidget {
  const _BizPhoto({required this.category, this.width, this.height = 90, this.radius = 10});
  final String category;
  final double? width;
  final double height, radius;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = _catOf(ref, category);
    final col = Color(cat.$3);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [const Color(0xFF3B2F2A), Color.lerp(col, Colors.black, 0.35)!]),
      ),
      child: Icon(_icons[cat.$2] ?? Icons.storefront_rounded, color: Color.lerp(col, Colors.white, 0.45), size: height * 0.42),
    );
  }
}

class _ContactButtons extends StatelessWidget {
  const _ContactButtons({required this.b});
  final Business b;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        InkResponse(
          onTap: () => callPhone(b.phone),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFE8F7EE), border: Border.all(color: const Color(0xFFBFE8CF))),
            child: const Icon(Icons.call_rounded, color: _callGreen, size: 20),
          ),
        ),
        const SizedBox(width: 8),
        InkResponse(
          onTap: () => openWhatsApp(b.whatsapp.isEmpty ? b.phone : b.whatsapp, 'Hi, I found ${b.name} on JalLink.'),
          child: const CircleAvatar(radius: 20, backgroundColor: _whatsGreen, child: Icon(Icons.chat_rounded, color: Colors.white, size: 20)),
        ),
      ]);
}

// =====================================================================
// 39 Category list
// =====================================================================
class BusinessListScreen extends ConsumerStatefulWidget {
  const BusinessListScreen({super.key, required this.category});
  final String category;
  @override
  ConsumerState<BusinessListScreen> createState() => _BusinessListScreenState();
}

class _BusinessListScreenState extends ConsumerState<BusinessListScreen> {
  int _sort = 0;
  @override
  Widget build(BuildContext context) {
    final async = ref.watch(businessListProvider(widget.category));
    if (!async.hasValue) {
      return AppPage(title: widget.category, children: [
        const Gap(60),
        if (async.hasError) Muted('${async.error}', align: TextAlign.center, size: 15) else const Center(child: CircularProgressIndicator()),
      ]);
    }
    final list = [...async.requireValue];
    if (_sort == 1) list.sort((a, b) => (a.km ?? 9999).compareTo(b.km ?? 9999));
    if (_sort == 2) list.sort((a, b) => b.rating.compareTo(a.rating));
    return AppPage(
      title: widget.category,
      children: [
        Builder(builder: (context) {
          final c = context.c;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
              child: Row(children: [
                for (final (v, label) in const [(0, 'All'), (1, 'Nearby'), (2, 'Top Rated')])
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _sort = v),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: _sort == v ? c.primary : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                        child: Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: _sort == v ? Colors.white : c.text)),
                      ),
                    ),
                  ),
              ]),
            ),
            if (list.isEmpty) ...[
              const Gap(40),
              Icon(Icons.storefront_outlined, size: 44, color: c.muted),
              const Gap(10),
              const Muted('No businesses here yet.', align: TextAlign.center, size: 15),
              const Gap(12),
              OutlinedButton(onPressed: () => context.push('/c/profile?tab=business'), child: const Text('List your business')),
            ],
            for (final b in list) _BizCard(b),
          ]);
        }),
      ],
    );
  }
}

class _BizCard extends StatelessWidget {
  const _BizCard(this.b);
  final Business b;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AppCard(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      onTap: () => context.push('/c/biz/detail/${b.id}'),
      child: Row(children: [
        _BizPhoto(category: b.category, width: 84, height: 96),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.name, style: TextStyle(fontWeight: FontWeight.w700, color: c.text, fontSize: 15)),
            const Gap(4),
            Row(children: [
              const Icon(Icons.star_rounded, color: Color(0xFFF5A524), size: 18),
              Text(' ${b.rating} (${b.ratingCount})', style: TextStyle(color: c.text, fontSize: 13)),
            ]),
            if (b.km != null)
              Row(children: [
                Icon(Icons.location_on_rounded, color: c.muted, size: 15),
                Text(' ${b.km} km away', style: TextStyle(color: c.muted, fontSize: 13)),
              ]),
            const Gap(6),
            Row(children: [
              Flexible(child: Pill(b.category, tone: Tone.gold)),
              const Spacer(),
              _ContactButtons(b: b),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================
// 40 Business details (also "View my listing")
// =====================================================================
class BusinessDetailScreen extends ConsumerWidget {
  const BusinessDetailScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = id == 'mine';
    final async = ref.watch(businessDetailProvider(id));
    if (!async.hasValue) {
      return AppPage(title: mine ? 'My Listing' : 'Business Details', children: [
        const Gap(60),
        if (async.hasError) Muted('${async.error}', align: TextAlign.center, size: 15) else const Center(child: CircularProgressIndicator()),
      ]);
    }
    final (b, about, address, hours, phone) = async.requireValue;
    return AppPage(
      title: mine ? 'My Listing' : 'Business Details',
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
      children: [
        _BizPhoto(category: b.category, height: 180, radius: 0),
        Builder(builder: (context) {
          final c = context.c;
          Widget info(IconData icon, String title, String body, {Widget? trailing}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon, color: c.primary, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: c.text, fontSize: 14.5)),
                      const SizedBox(height: 2),
                      Text(body, style: TextStyle(color: c.text, fontSize: 13.5, height: 1.4)),
                    ]),
                  ),
                  if (trailing != null) trailing,
                ]),
              );
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(b.name, style: sora(22, color: c.text)),
              const Gap(4),
              Row(children: [
                const Icon(Icons.star_rounded, color: Color(0xFFF5A524), size: 19),
                Text(' ${b.rating} (${b.ratingCount} reviews)', style: TextStyle(color: c.text, fontSize: 13.5)),
              ]),
              const Gap(8),
              Pill(b.category, tone: Tone.gold),
              const Gap(14),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _callGreen, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
                    onPressed: () => callPhone(phone),
                    icon: const Icon(Icons.call_rounded),
                    label: const Text('Call'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _whatsGreen, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
                    onPressed: () => openWhatsApp(b.whatsapp.isEmpty ? phone : b.whatsapp, 'Hi, I found ${b.name} on JalLink.'),
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ]),
              const Gap(8),
              if (address.isNotEmpty) info(Icons.location_on_rounded, 'Address', address),
              Divider(color: c.line, height: 1),
              if (about.isNotEmpty) info(Icons.description_rounded, 'About', about),
              if (hours.isNotEmpty) info(Icons.schedule_rounded, 'Business Hours', hours),
              const Gap(6),
              InfoBox('Businesses are listed by JalLink customers. JalLink does not check or guarantee them.', tone: Tone.muted),
              if (!mine)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  TextButton(onPressed: () => _rate(context, b.id), child: const Text('Rate this business')),
                  TextButton(style: TextButton.styleFrom(foregroundColor: c.danger), onPressed: () => _report(context, b.id), child: const Text('Report listing')),
                ]),
            ]),
          );
        }),
      ],
    );
  }
}

Future<void> _rate(BuildContext context, String id) async {
  final stars = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => Theme(
      data: AppTheme.light,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Rate this business', style: sora(18, color: ctx.c.text)),
            const Gap(14),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 1; i <= 5; i++)
                IconButton(iconSize: 38, onPressed: () => Navigator.pop(ctx, i), icon: const Icon(Icons.star_rounded, color: Color(0xFFF5A524))),
            ]),
            const Muted('Tap the number of stars.'),
          ]),
        ),
      ),
    ),
  );
  if (stars == null) return;
  try {
    await Api.instance.post('/business/$id/rate', {'stars': stars});
    showAppMessage('Thanks, your rating is saved');
  } on ApiException catch (e) {
    showAppMessage(e.message);
  }
}

Future<void> _report(BuildContext context, String id) async {
  const reasons = [('wrong_details', 'Wrong phone or details'), ('fake_or_spam', 'Fake or spam'), ('offensive', 'Offensive content'), ('closed', 'Business closed'), ('other', 'Something else')];
  final r = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (ctx) => Theme(
      data: AppTheme.light,
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Why are you reporting this?', style: sora(17, color: ctx.c.text)),
          for (final (k, label) in reasons) ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, k)),
        ]),
      ),
    ),
  );
  if (r == null) return;
  try {
    await Api.instance.post('/business/$id/report', {'reason': r});
    showAppMessage('Thanks. JalLink will check this listing.');
  } on ApiException catch (e) {
    showAppMessage(e.message);
  }
}
