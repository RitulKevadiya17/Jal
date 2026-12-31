import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/links.dart';
import '../../core/map.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/api.dart';
import '../../data/json.dart';
import '../../data/session.dart';
import '../common/upload.dart';
import 'home.dart' show AdCarousel;

IconData bizIcon(String code) => switch (code) {
      'salon' => Icons.content_cut_rounded,
      'food' => Icons.restaurant_rounded,
      'grocery' => Icons.local_grocery_store_outlined,
      'medical' => Icons.local_hospital_outlined,
      'home' => Icons.handyman_outlined,
      'auto' => Icons.directions_car_outlined,
      'education' => Icons.school_outlined,
      _ => Icons.storefront_outlined,
    };
Color hexColor(String s, [Color or = C.navy]) {
  final v = int.tryParse(s.replaceFirst('#', ''), radix: 16);
  return v == null ? or : Color(0xFF000000 | v);
}

/// Business Contact: local shops and services, listed free by JalLink users and checked by JalLink.
class BusinessTab extends StatefulWidget {
  const BusinessTab({super.key});
  @override
  State<BusinessTab> createState() => _BusinessTabState();
}

class _BusinessTabState extends State<BusinessTab> {
  bool _introShown = false;
  @override
  Widget build(BuildContext context) => Loader(
        load: () => api.get('/biz/home'),
        builder: (context, h, reload) {
          if (h.b('showIntro') && !_introShown) {
            _introShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) => _intro(context, h.s('video')));
          }
          final cats = h.l('categories');
          return Screen(
            title: 'Business Contact',
            sub: 'Shops and services near you',
            back: false,
            onRefresh: reload,
            trailing: h.sOrNull('video') == null ? null : IconButton(tooltip: tr('How it works'), icon: const Icon(Icons.play_circle_outline_rounded, color: C.navy), onPressed: () => openWeb(h.s('video'))),
            children: [
              if (h.l('banners').isNotEmpty) AdCarousel(items: h.l('banners'), ad: false),
              Box(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                onTap: () => push(context, BizList(title: 'Search', home: h, search: true)),
                child: const Row(children: [Icon(Icons.search_rounded, color: C.muted), SizedBox(width: 10), Expanded(child: Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Tr('Search a shop, service or area', style: Tx.bodyMuted)))]),
              ),
              Row(children: [
                Expanded(child: Btn('Near me', kind: BtnKind.ghost, icon: Icons.my_location_rounded, height: 46, onTap: () async => push(context, BizList(title: 'Near me', home: h, near: true)))),
                const SizedBox(width: 10),
                Expanded(child: Btn('By area', kind: BtnKind.ghost, icon: Icons.map_outlined, height: 46, onTap: () async => push(context, BizList(title: 'By area', home: h, byArea: true)))),
              ]),
              const Label('Categories'),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 8,
                childAspectRatio: 0.82,
                children: [
                  for (final c in cats)
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => push(context, BizList(title: c.s('name'), home: h, category: c.s('code'))),
                      child: Column(children: [
                        Container(width: 56, height: 56, decoration: BoxDecoration(color: hexColor(c.s('color')).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(18)), child: Icon(bizIcon(c.s('code')), color: hexColor(c.s('color')), size: 28)),
                        const SizedBox(height: 5),
                        Tr(c.s('name'), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.2)),
                      ]),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Box(
                color: C.marigoldTint,
                border: false,
                child: Row(children: [
                  const Icon(Icons.storefront_rounded, color: C.orange, size: 30),
                  const SizedBox(width: 12),
                  const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Tr('List your business free', style: Tx.strong), Tr('JalLink checks it, then people near you can call you.', style: Tx.small)])),
                  LinkBtn('Add', color: C.orange, onTap: () => push(context, const BizForm())),
                ]),
              ),
              RowTile(icon: Icons.store_mall_directory_outlined, title: 'My business listings', divider: false, onTap: () => push(context, const MyListings())),
            ],
          );
        },
      );

  Future<void> _intro(BuildContext context, String video) async {
    api.post('/biz/intro-seen').ignore();
    await sheet<void>(
      context,
      (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tr('Welcome to Business Contact', style: Tx.d(24)),
        const SizedBox(height: 8),
        const Tr('Find salons, food, grocery, doctors and more near you. Call or WhatsApp them straight away. You can list your own business free.', style: Tx.body),
        const SizedBox(height: 14),
        Btn('Watch the short video', icon: Icons.play_arrow_rounded, onTap: () async {
          Navigator.pop(ctx);
          await openWeb(video);
        }),
        LinkBtn('Not now', onTap: () => Navigator.pop(ctx)),
      ]),
    );
  }
}

/// Listings: by category, search, near me, or by area.
class BizList extends StatefulWidget {
  const BizList({super.key, required this.title, required this.home, this.category, this.search = false, this.near = false, this.byArea = false});
  final String title;
  final Json home;
  final String? category;
  final bool search, near, byArea;
  @override
  State<BizList> createState() => _BizListState();
}

class _BizListState extends State<BizList> {
  final q = TextEditingController();
  late String? category = widget.category;
  late String? area = widget.byArea ? widget.home.sOrNull('myArea') : null;
  LatLng? here;
  List<Json>? items;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (widget.near) here = await currentLocation();
    if (widget.near && here == null) {
      final a = session.me?.m('address');
      if (a?.dOrNull('lat') != null) here = LatLng(a!.dOrNull('lat')!, a.dOrNull('lng')!);
    }
    await _load();
  }

  Future<void> _load() async {
    final p = <String, String>{
      if (category != null) 'category': category!,
      if (area != null) 'area': area!,
      if (q.text.trim().isNotEmpty) 'q': q.text.trim(),
      if (here != null) 'lat': '${here!.latitude}',
      if (here != null) 'lng': '${here!.longitude}',
      if (widget.near) 'near': '1',
    };
    final r = await run(() => api.get('/biz?${Uri(queryParameters: p).query}'));
    if (mounted) setState(() => items = r?.l('items') ?? const []);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = widget.home.l('categories');
    final areas = widget.home.l('areas');
    return Screen(
      title: widget.title,
      onRefresh: _load,
      children: [
        if (widget.search || widget.category != null)
          TextField(
            controller: q,
            autofocus: widget.search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('Name, service or area')),
            onChanged: (_) {
              _t?.cancel();
              _t = Timer(const Duration(milliseconds: 400), _load);
            },
          ),
        if (widget.byArea && areas.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final a in areas)
                Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text('${a.s('area')} (${a.i('n')})'), selected: area == a.s('area'), onSelected: (_) => setState(() { area = a.s('area'); _load(); }))),
            ]),
          ),
        if (widget.category == null)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Tr('All'), selected: category == null, onSelected: (_) => setState(() { category = null; _load(); }))),
              for (final c in cats)
                Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Tr(c.s('name')), selected: category == c.s('code'), onSelected: (_) => setState(() { category = c.s('code'); _load(); }))),
            ]),
          ),
        if (items == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
        if (items != null && items!.isEmpty) Empty(text: widget.near ? 'Nothing listed near you yet.' : 'Nothing found.', icon: Icons.storefront_outlined),
        for (final b in items ?? const <Json>[]) BizCard(b: b, onChanged: _load),
      ],
    );
  }
}

class BizCard extends StatelessWidget {
  const BizCard({super.key, required this.b, this.onChanged});
  final Json b;
  final Future<void> Function()? onChanged;
  @override
  Widget build(BuildContext context) {
    final open = b['open'];
    return Box(
      padding: const EdgeInsets.all(12),
      onTap: () => push(context, BizDetail(id: b.s('id'))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        NetPic(b.sOrNull('photo'), height: 74, width: 74, radius: 14),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tr(b.s('name'), style: Tx.strong, maxLines: 2, overflow: TextOverflow.ellipsis),
            Tr([b.s('area'), if (b.dOrNull('distanceKm') != null) '${b.dOrNull('distanceKm')} km'].join(' · '), style: Tx.small),
            const SizedBox(height: 4),
            Row(children: [
              if (b.dOrNull('rating') != null) ...[const Icon(Icons.star_rounded, size: 16, color: C.marigold), Tr(' ${b.dOrNull('rating')} (${b.i('ratings')})  ', style: const TextStyle(fontSize: 13))],
              if (open == true) const Tr('Open now', style: TextStyle(fontSize: 13, color: C.leafText, fontWeight: FontWeight.w600)),
              if (open == false) const Tr('Closed', style: TextStyle(fontSize: 13, color: C.redText, fontWeight: FontWeight.w600)),
            ]),
          ]),
        ),
        Column(children: [
          RoundBtn(Icons.call_rounded, label: 'Call', size: 40, filled: true, onTap: () => callPhone(b.s('phone'))),
          if (b.sOrNull('whatsapp') != null) ...[const SizedBox(height: 6), RoundBtn(Icons.chat_outlined, label: 'WhatsApp', size: 40, onTap: () => whatsApp(b.s('whatsapp'), 'Hello, I found you on JalLink Business Contact.'))],
        ]),
      ]),
    );
  }
}

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class BizDetail extends StatelessWidget {
  const BizDetail({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context) => Loader(
        title: 'Business',
        load: () => api.get('/biz/$id'),
        builder: (context, b, reload) {
          final hours = b.m('hours') ?? {};
          final lat = b.dOrNull('lat'), lng = b.dOrNull('lng');
          return Screen(
            title: b.s('name'),
            sub: '${b.s('area')}, ${b.s('city')}',
            onRefresh: reload,
            children: [
              if (b.sOrNull('photo') != null) NetPic(b.s('photo'), height: 180),
              Row(children: [
                Expanded(child: Btn('Call', icon: Icons.call_rounded, height: 50, onTap: () => callPhone(b.s('phone')))),
                if (b.sOrNull('whatsapp') != null) ...[const SizedBox(width: 10), Expanded(child: Btn('WhatsApp', kind: BtnKind.ghost, icon: Icons.chat_outlined, height: 50, onTap: () => whatsApp(b.s('whatsapp'), 'Hello, I found you on JalLink Business Contact.')))],
              ]),
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  KV('Address', b.s('address')),
                  KV('Phone', showPhone(b.s('phone'))),
                  if (b.dOrNull('rating') != null) KV('Rating', '★ ${b.dOrNull('rating')} (${b.i('ratings')})'),
                  const SizedBox(height: 6),
                  const Tr('Hours', style: Tx.label),
                  for (var d = 1; d <= 7; d++)
                    if (hours.containsKey('$d')) KV(_dayNames[d - 1], hours['$d'] is List ? '${(hours['$d'] as List)[0]} – ${(hours['$d'] as List)[1]}' : tr('Closed')),
                ]),
              ),
              if (lat != null && lng != null) Btn('Directions', kind: BtnKind.ghost, icon: Icons.directions_rounded, height: 48, onTap: () => openMaps(lat, lng)),
              if (!b.b('mine')) ...[
                const Label('Your rating'),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var s = 1; s <= 5; s++)
                    IconButton(
                      tooltip: tr('$s stars'),
                      iconSize: 36,
                      icon: Icon((b.iOrNull('myStars') ?? 0) >= s ? Icons.star_rounded : Icons.star_border_rounded, color: C.marigold),
                      onPressed: () async {
                        if (await run(() => api.post('/biz/$id/rate', {'stars': s}), done: 'Thanks for rating.') != null) await reload();
                      },
                    ),
                ]),
                LinkBtn('Report wrong number or closed', color: C.redText, icon: Icons.flag_outlined, onTap: () async {
                  final why = await sheet<String>(context, (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Tr('What is wrong?', style: Tx.d(22)),
                        const SizedBox(height: 8),
                        RowTile(icon: Icons.phone_disabled_outlined, title: 'Wrong phone number', onTap: () => Navigator.pop(ctx, 'wrong_number')),
                        RowTile(icon: Icons.door_front_door_outlined, title: 'Closed down', divider: false, onTap: () => Navigator.pop(ctx, 'closed')),
                      ]));
                  if (why != null) await run(() => api.post('/biz/$id/report', {'reason': why}), done: 'Thanks. JalLink will check it.');
                }),
              ],
            ],
          );
        },
      );
}

class MyListings extends StatelessWidget {
  const MyListings({super.key});
  @override
  Widget build(BuildContext context) => Loader(
        title: 'My business listings',
        load: () => api.get('/biz/mine'),
        builder: (context, d, reload) => Screen(
          title: 'My business listings',
          sub: 'Free. Up to 3 businesses.',
          onRefresh: reload,
          children: [
            if (d.l('items').isEmpty) const Empty(text: 'You have not listed a business yet.', icon: Icons.storefront_outlined),
            for (final b in d.l('items'))
              Box(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Tr(b.s('name'), style: Tx.title)),
                    Tag(switch (b.s('status')) { 'approved' => 'Live', 'pending' => 'JalLink is checking', 'rejected' => 'Not approved', 'suspended' => 'Paused', _ => b.s('status') },
                        tone: switch (b.s('status')) { 'approved' => Tone.leaf, 'pending' => Tone.marigold, _ => Tone.red }),
                  ]),
                  Tr('${b.s('area')} · ${showPhone(b.s('phone'))}', style: Tx.small),
                  if (b.sOrNull('reason') != null) Padding(padding: const EdgeInsets.only(top: 6), child: Note(b.s('reason'), tone: Tone.red)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: Btn('Edit', kind: BtnKind.ghost, height: 44, onTap: () async {
                      if (await push<bool>(context, BizForm(edit: b)) == true) await reload();
                    })),
                    const SizedBox(width: 10),
                    Expanded(child: Btn('Remove', kind: BtnKind.danger, height: 44, onTap: () async {
                      if (!await confirm(context, title: 'Remove this listing?', text: 'It stops showing in Business Contact.', ok: 'Remove', danger: true)) return;
                      if (await run(() => api.delete('/biz/${b.s('id')}'), done: 'Removed.') != null) await reload();
                    })),
                  ]),
                ]),
              ),
          ],
          bottom: Btn('List a business', icon: Icons.add_rounded, onTap: () async {
            if (await push<bool>(context, const BizForm()) == true) await reload();
          }),
        ),
      );
}

/// Add or edit a listing. Edits go back to JalLink for a check.
class BizForm extends StatefulWidget {
  const BizForm({super.key, this.edit});
  final Json? edit;
  @override
  State<BizForm> createState() => _BizFormState();
}

class _BizFormState extends State<BizForm> {
  late final e = widget.edit ?? {};
  late final name = TextEditingController(text: e.s('name'));
  late final address = TextEditingController(text: e.s('address'));
  late final area = TextEditingController(text: e.sOrNull('area') ?? session.me?.m('address')?.s('area') ?? '');
  late final phone = TextEditingController(text: e.sOrNull('phone') == null ? '' : showPhone(e.s('phone')).replaceAll(' ', ''));
  late final wa = TextEditingController(text: e.sOrNull('whatsapp') == null ? '' : showPhone(e.s('whatsapp')).replaceAll(' ', ''));
  late String category = e.s('category', 'other');
  String? photoId;
  String? photoUrl;
  late LatLng pin = e.dOrNull('lat') != null
      ? LatLng(e.dOrNull('lat')!, e.dOrNull('lng')!)
      : (session.me?.m('address')?.dOrNull('lat') != null ? LatLng(session.me!.m('address')!.dOrNull('lat')!, session.me!.m('address')!.dOrNull('lng')!) : suratCenter);
  final map = MapController();
  bool consent = false;
  String open = '10:00', close = '20:00';
  final closedDays = <int>{7};
  List<Json> cats = const [];

  @override
  void initState() {
    super.initState();
    photoUrl = e.sOrNull('photo');
    final h = e.m('hours');
    if (h != null) {
      closedDays.clear();
      for (var d = 1; d <= 7; d++) {
        final v = h['$d'];
        if (v is List && v.length == 2) {
          open = '${v[0]}';
          close = '${v[1]}';
        } else {
          closedDays.add(d);
        }
      }
    }
    api.get('/biz/home').then((r) { if (mounted) setState(() => cats = r.l('categories')); }).catchError((_) {});
  }

  Future<void> _time(bool start) async {
    final cur = (start ? open : close).split(':');
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(cur[0]), minute: int.parse(cur[1])));
    if (t == null) return;
    final v = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    setState(() => start ? open = v : close = v);
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: widget.edit == null ? 'List your business' : 'Edit listing',
        sub: 'Free. JalLink checks it before it shows.',
        children: [
          InkWell(
            onTap: () async {
              final f = await pickAndUpload(context, 'business');
              if (f != null) setState(() { photoId = f.s('id'); photoUrl = f.s('url'); });
            },
            child: Stack(children: [
              NetPic(photoUrl, height: 150),
              const Positioned(right: 10, bottom: 10, child: Tag('Add photo', icon: Icons.photo_camera_outlined)),
            ]),
          ),
          Field(label: 'Business name', controller: name, required: true, caps: TextCapitalization.words),
          const Label('Category'),
          Pills<String>(options: [for (final c in cats) (c.s('code'), c.s('name'))], selected: {category}, onTap: (v) => setState(() => category = v)),
          PhoneField(controller: phone, label: 'Phone for customers'),
          PhoneField(controller: wa, label: 'WhatsApp (optional)'),
          Field(label: 'Area', controller: area, required: true, caps: TextCapitalization.words, hint: 'Adajan'),
          Field(label: 'Full address', controller: address, required: true, lines: 2, caps: TextCapitalization.sentences),
          const Label('Move the map so the pin is on the shop'),
          SizedBox(height: 220, child: ClipRRect(borderRadius: BorderRadius.circular(18), child: PinMap(controller: map, initial: pin, onMoved: (p) => pin = p, zoom: 17))),
          const Label('Opening hours'),
          Row(children: [
            Expanded(child: Btn('Opens $open', kind: BtnKind.ghost, height: 44, onTap: () => _time(true))),
            const SizedBox(width: 10),
            Expanded(child: Btn('Closes $close', kind: BtnKind.ghost, height: 44, onTap: () => _time(false))),
          ]),
          const Tr('Closed on (tap to change)', style: Tx.small),
          Wrap(spacing: 6, children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(label: Tr(_dayNames[d - 1]), selected: closedDays.contains(d), onSelected: (v) => setState(() => v ? closedDays.add(d) : closedDays.remove(d))),
          ]),
          CheckRow(value: consent, onChanged: (v) => setState(() => consent = v), child: const Tr('These details are correct, and JalLink may show them to JalLink users.', style: Tx.body)),
        ],
        bottom: Btn(widget.edit == null ? 'Send to JalLink' : 'Save and send for check', onTap: () async {
          if (!consent) return toast('Tick the box to confirm.');
          final body = {
            'name': name.text.trim(), 'category': category, 'area': area.text.trim(), 'address': address.text.trim(), 'city': session.me?.m('address')?.s('city', 'Surat') ?? 'Surat',
            'lat': pin.latitude, 'lng': pin.longitude, 'phone': phone.text.trim(), if (wa.text.trim().isNotEmpty) 'whatsapp': wa.text.trim(),
            'hours': {for (var d = 1; d <= 7; d++) '$d': closedDays.contains(d) ? null : [open, close]},
            if (photoId != null) 'photoId': photoId, 'consent': true,
          };
          final r = await run(() => widget.edit == null ? api.post('/biz', body) : api.put('/biz/${e.s('id')}', body));
          if (r == null || !context.mounted) return;
          toast(widget.edit == null ? 'Sent. It shows after JalLink checks it.' : 'Saved. JalLink checks the changes.');
          Navigator.pop(context, true);
        }),
      );
}
