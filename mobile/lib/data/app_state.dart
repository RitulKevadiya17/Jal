import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/format.dart';
import 'api.dart';
import 'connection.dart';
import 'models.dart';
import 'rules.dart';
import 'sample_data.dart';

/// Whole-app state for Phase 1 (runs on sample data, no server).
/// In Phase 6 each method here calls the API instead of changing memory;
/// screens keep calling the same methods.
class AppState {
  const AppState({
    this.role = AppRole.customer,
    this.phone = '',
    this.name = 'Aarav Patel',
    this.address,
    this.partnerId,
    this.tier = Tier.standard,
    this.planIndex = 2,
    this.mode = SaveMode.instant,
    this.useCredit = true,
    this.referrer,
    this.subscription,
    this.schedule,
    this.skipped = const {},
    this.creditAvailable = 0,
    this.creditPending = 0,
    this.credits = const [],
    this.giveSlots = const [],
    this.takeUsed = 0,
    this.inviters = const [],
    this.pendingInvite = true,
    this.businessListed = true,
    this.notif = const {'delivery': true, 'plan': true, 'referral': true, 'offers': false},
    this.jallinkBenefits = true,
    // partner side
    this.onDuty = true,
    this.isOwner = true,
    this.stops = const [],
    this.riders = const [],
    this.walletAvailable = 485000,
    this.walletProcessing = 132000,
    this.ledger = const [],
    // server-backed extras (offline: filled from Sample in build())
    this.partnerInfo,
    this.planCatalog,
    this.serverUpcoming,
    this.serverNext,
    this.pendingRequests = const [],
    this.levelsReceived = const [],
    this.todayCredited = 0,
    this.todayDeliveries = 0,
    this.allCustomers = 0,
    this.last7 = const [],
    this.withdrawals = const [],
    this.partnerReferrals = const [],
    this.partnerRequests = const [],
    this.starting = const [],
    this.memberName = 'Ramesh Patel',
    this.memberCode = 'JLDP0123',
    this.routeName = 'Route 12',
    this.vehicle = 'Tata Ace',
    this.vehicleNo = 'GJ-04 HJ 2210',
    this.bank = 'HDFC Bank|5678|Ramesh Patel|HDFC0001234',
    this.businessName,
    this.loading = false,
    this.invites = const [],
    this.areas = const [],
    this.serviceArea,
  });

  final AppRole role;
  final String phone, name;
  final Address? address;
  final String? partnerId;
  final Tier tier;
  final int planIndex;
  final SaveMode mode;
  final bool useCredit;
  final Inviter? referrer;
  final Subscription? subscription;
  final Schedule? schedule;
  final Set<DateTime> skipped;
  final int creditAvailable, creditPending;
  final List<CreditEntry> credits;
  final List<SlotUse> giveSlots;
  final int takeUsed;
  final List<Inviter> inviters;
  final bool pendingInvite, businessListed;
  final Map<String, bool> notif;
  /// Home "Choose Your Service": JalLink Benefits (referrals on) or Direct Delivery.
  final bool jallinkBenefits;
  final bool onDuty, isOwner;
  final List<Stop> stops;
  final List<Rider> riders;
  final int walletAvailable, walletProcessing;
  final List<LedgerEntry> ledger;

  final Partner? partnerInfo;
  final Map<Tier, List<PlanOption>>? planCatalog;
  final List<DateTime>? serverUpcoming;
  final DateTime? serverNext;
  /// Level requests waiting for me: (inviteId, giverName, level).
  final List<(String, String, int)> pendingRequests;
  /// Levels I received: (from, 'Level n', date, monthly paise).
  final List<(String, String, String, int)> levelsReceived;
  final int todayCredited, todayDeliveries, allCustomers;
  final List<(String, int)> last7;
  final List<(int, String, String)> withdrawals;
  final List<(String, String, int, String, String)> partnerReferrals;
  final List<PartnerRequest> partnerRequests;
  /// New customers starting soon: (customer, address, floor, rider, firstDelivery).
  final List<(String, String, int, String, String)> starting;
  final String memberName, memberCode, routeName, vehicle, vehicleNo, bank;
  final String? businessName;
  final bool loading;
  /// Riders the owner added who haven't logged in yet: (inviteId, name, phone).
  final List<(String, String, String)> invites;
  /// Partner delivery areas: (id, name, city, radiusKm).
  final List<(String, String, String, double)> areas;
  /// Partner's delivery area, e.g. 'Waghawadi Road · 3 km'.
  final String? serviceArea;

  Partner? get partner {
    if (partnerId == null) return null;
    if (partnerInfo != null && partnerInfo!.id == partnerId) return partnerInfo;
    return Sample.partners.where((p) => p.id == partnerId).firstOrNull ?? partnerInfo;
  }
  List<PlanOption> get plans => planCatalog?[tier] ?? Sample.plans[tier]!;
  PlanOption get plan => plans[planIndex];
  int get giveLeft => giveSlots.where((s) => s.status == 'open').length;

  AppState copyWith({
    AppRole? role,
    String? phone,
    String? name,
    Address? address,
    String? partnerId,
    bool clearPartner = false,
    Tier? tier,
    int? planIndex,
    SaveMode? mode,
    bool? useCredit,
    Inviter? referrer,
    bool clearReferrer = false,
    Subscription? subscription,
    bool clearSubscription = false,
    Schedule? schedule,
    Set<DateTime>? skipped,
    int? creditAvailable,
    int? creditPending,
    List<CreditEntry>? credits,
    List<SlotUse>? giveSlots,
    int? takeUsed,
    List<Inviter>? inviters,
    bool? pendingInvite,
    bool? businessListed,
    Map<String, bool>? notif,
    bool? jallinkBenefits,
    bool? onDuty,
    bool? isOwner,
    List<Stop>? stops,
    List<Rider>? riders,
    int? walletAvailable,
    int? walletProcessing,
    List<LedgerEntry>? ledger,
    Partner? partnerInfo,
    Map<Tier, List<PlanOption>>? planCatalog,
    List<DateTime>? serverUpcoming,
    DateTime? serverNext,
    bool clearServerNext = false,
    List<(String, String, int)>? pendingRequests,
    List<(String, String, String, int)>? levelsReceived,
    int? todayCredited,
    int? todayDeliveries,
    int? allCustomers,
    List<(String, int)>? last7,
    List<(int, String, String)>? withdrawals,
    List<(String, String, int, String, String)>? partnerReferrals,
    List<PartnerRequest>? partnerRequests,
    List<(String, String, int, String, String)>? starting,
    String? memberName,
    String? memberCode,
    String? routeName,
    String? vehicle,
    String? vehicleNo,
    String? bank,
    String? businessName,
    bool? loading,
    List<(String, String, String)>? invites,
    List<(String, String, String, double)>? areas,
    String? serviceArea,
  }) =>
      AppState(
        role: role ?? this.role,
        phone: phone ?? this.phone,
        name: name ?? this.name,
        address: address ?? this.address,
        partnerId: clearPartner ? null : (partnerId ?? this.partnerId),
        tier: tier ?? this.tier,
        planIndex: planIndex ?? this.planIndex,
        mode: mode ?? this.mode,
        useCredit: useCredit ?? this.useCredit,
        referrer: clearReferrer ? null : (referrer ?? this.referrer),
        subscription: clearSubscription ? null : (subscription ?? this.subscription),
        schedule: schedule ?? this.schedule,
        skipped: skipped ?? this.skipped,
        creditAvailable: creditAvailable ?? this.creditAvailable,
        creditPending: creditPending ?? this.creditPending,
        credits: credits ?? this.credits,
        giveSlots: giveSlots ?? this.giveSlots,
        takeUsed: takeUsed ?? this.takeUsed,
        inviters: inviters ?? this.inviters,
        pendingInvite: pendingInvite ?? this.pendingInvite,
        businessListed: businessListed ?? this.businessListed,
        notif: notif ?? this.notif,
        jallinkBenefits: jallinkBenefits ?? this.jallinkBenefits,
        onDuty: onDuty ?? this.onDuty,
        isOwner: isOwner ?? this.isOwner,
        stops: stops ?? this.stops,
        riders: riders ?? this.riders,
        walletAvailable: walletAvailable ?? this.walletAvailable,
        walletProcessing: walletProcessing ?? this.walletProcessing,
        ledger: ledger ?? this.ledger,
        partnerInfo: partnerInfo ?? this.partnerInfo,
        planCatalog: planCatalog ?? this.planCatalog,
        serverUpcoming: serverUpcoming ?? this.serverUpcoming,
        serverNext: clearServerNext ? null : (serverNext ?? this.serverNext),
        pendingRequests: pendingRequests ?? this.pendingRequests,
        levelsReceived: levelsReceived ?? this.levelsReceived,
        todayCredited: todayCredited ?? this.todayCredited,
        todayDeliveries: todayDeliveries ?? this.todayDeliveries,
        allCustomers: allCustomers ?? this.allCustomers,
        last7: last7 ?? this.last7,
        withdrawals: withdrawals ?? this.withdrawals,
        partnerReferrals: partnerReferrals ?? this.partnerReferrals,
        partnerRequests: partnerRequests ?? this.partnerRequests,
        starting: starting ?? this.starting,
        memberName: memberName ?? this.memberName,
        memberCode: memberCode ?? this.memberCode,
        routeName: routeName ?? this.routeName,
        vehicle: vehicle ?? this.vehicle,
        vehicleNo: vehicleNo ?? this.vehicleNo,
        bank: bank ?? this.bank,
        businessName: businessName ?? this.businessName,
        loading: loading ?? this.loading,
        invites: invites ?? this.invites,
        areas: areas ?? this.areas,
        serviceArea: serviceArea ?? this.serviceArea,
      );
}

DateTime dateOf(DateTime d) => DateTime(d.year, d.month, d.day);

final rulesProvider = Provider<Rules>((ref) => const Rules());

final appProvider = NotifierProvider<AppController, AppState>(AppController.new);

class AppController extends Notifier<AppState> {
  Rules get _rules => ref.read(rulesProvider);

  @override
  AppState build() => AppState(
        credits: Sample.credits,
        creditAvailable: 12500,
        giveSlots: Sample.giveSlots,
        takeUsed: 7,
        inviters: Sample.inviters,
        stops: Sample.stops,
        riders: Sample.riders,
        ledger: Sample.ledger,
        levelsReceived: Sample.levelsReceived,
        pendingRequests: const [('demo', 'Hardik Vaghasiya', 3)],
        todayCredited: Sample.todayCredited,
        todayDeliveries: Sample.todayDeliveries,
        allCustomers: Sample.allCustomers,
        last7: Sample.last7Days,
        withdrawals: Sample.withdrawals,
        partnerReferrals: Sample.partnerReferrals,
      );

  // =====================================================================
  // Server sync (online mode). Every call returns the full fresh state.
  // =====================================================================
  Api get _api => Api.instance;

  /// Runs a server call, applies the returned state, shows errors as a message.
  Future<bool> _call(Future<dynamic> Function() fn, {bool partner = false}) async {
    state = state.copyWith(loading: true);
    try {
      final j = await fn();
      if (j is Map<String, dynamic> && (j.containsKey('user') || j.containsKey('partner'))) {
        partner ? _applyPartner(j) : _applyMe(j);
      }
      return true;
    } on ApiException catch (e) {
      showAppMessage(e.message);
      return false;
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  Future<bool> refresh() async {
    if (!isOnline || !_api.hasSession) return false;
    final partner = _api.role == 'partner';
    if (partner && needsPartnerSetup) return true;
    return _call(() => _api.get(partner ? '/partner/me' : '/me'), partner: partner);
  }

  /// A new delivery-partner number that hasn't set up its business yet.
  bool needsPartnerSetup = false;

  /// Plans + suggested prices for the partner sign-up form.
  Future<Map<String, dynamic>?> partnerSetupForm() async {
    try {
      return await _api.get('/partner/setup') as Map<String, dynamic>;
    } on ApiException catch (e) {
      showAppMessage(e.message);
      return null;
    }
  }

  /// Creates the delivery business. On success the session becomes a full partner session.
  Future<bool> registerPartner(Map<String, dynamic> form) async {
    state = state.copyWith(loading: true);
    try {
      final j = await _api.post('/partner/register', form) as Map<String, dynamic>;
      await _api.saveSession('${j['token']}', 'partner');
      needsPartnerSetup = false;
      _applyPartner(j['state'] as Map<String, dynamic>);
      return true;
    } on ApiException catch (e) {
      showAppMessage(e.message);
      return false;
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  /// Fleet owner adds a delivery area (centre from the map).
  Future<bool> addArea(String name, String city, double lat, double lng, double radiusKm) =>
      _call(() => _api.post('/partner/areas', {'name': name, 'city': city, 'lat': lat, 'lng': lng, 'radiusKm': radiusKm}), partner: true);

  Future<bool> removeArea(String id) => _call(() => _api.post('/partner/areas/$id/remove'), partner: true);

  /// Fleet owner adds a rider by phone number.
  Future<bool> addRider(String name, String phone, {String? vehicleNo}) =>
      _call(() => _api.post('/partner/riders', {'name': name, 'phone': phone, if (vehicleNo != null && vehicleNo.isNotEmpty) 'vehicleNo': vehicleNo}), partner: true);

  Future<bool> cancelRiderInvite(String id) => _call(() => _api.post('/partner/riders/invites/$id/cancel'), partner: true);

  /// For pull-to-refresh.
  Future<void> refreshQuiet() async {
    await refresh();
  }

  static DateTime? _d(dynamic v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
  static Tier _tier(dynamic v) => v == 'premium' ? Tier.premium : Tier.standard;
  static Partner partnerFromJson(Map<String, dynamic> p) => Partner(
        id: '${p['id']}', name: '${p['name']}', initials: '${p['initials']}', rating: (p['rating'] as num).toDouble(),
        ratingCount: p['ratingCount'] as int, km: (p['km'] as num).toDouble(), area: '${p['area']}', slots: '${p['slots']}',
        since: '${p['since']}', tag: p['tag'] as String?, phone: '${p['phone']}', acceptingNew: p['acceptingNew'] == true);
  static PlanOption planFromJson(Map<String, dynamic> p) =>
      PlanOption(id: '${p['id']}', jars: p['jars'] as int, validityDays: p['validityDays'] as int, price: p['price'] as int);
  static Map<Tier, List<PlanOption>> plansFromJson(Map<String, dynamic> m) => {
        Tier.standard: [for (final x in (m['standard'] as List)) planFromJson(x as Map<String, dynamic>)],
        Tier.premium: [for (final x in (m['premium'] as List)) planFromJson(x as Map<String, dynamic>)],
      };

  void _applyMe(Map<String, dynamic> j) {
    final u = j['user'] as Map<String, dynamic>;
    final a = j['address'] as Map<String, dynamic>?;
    final p = j['partner'] as Map<String, dynamic>?;
    final sub = j['subscription'] as Map<String, dynamic>?;
    final sc = j['schedule'] as Map<String, dynamic>?;
    final cr = j['credit'] as Map<String, dynamic>;
    final rf = j['referral'] as Map<String, dynamic>;
    final given = (rf['given'] as List).cast<Map<String, dynamic>>();
    final slots = <SlotUse>[
      for (var n = 1; n <= 3; n++)
        () {
          final g = given.where((x) => x['slot'] == n).firstOrNull;
          return g == null
              ? const SlotUse(name: 'Open slot', initials: '+', detail: 'Available to Give', status: 'open', earned: 0)
              : SlotUse(name: '${g['name']}', initials: AppController._initials('${g['name']}'), detail: '${g['date']}', status: '${g['status']}', earned: 0);
        }(),
    ];
    final tier = _tier(j['tier']);
    var planIndex = state.planIndex;
    Subscription? subscription;
    if (sub != null) {
      final plan = planFromJson(sub['plan'] as Map<String, dynamic>);
      subscription = Subscription(
        partnerId: '${sub['partnerId']}', tier: _tier(sub['tier']), plan: plan, jarsUsed: sub['jarsUsed'] as int,
        startsOn: _d(sub['startsOn'])!, endsOn: _d(sub['endsOn'])!, pricePaid: sub['pricePaid'] as int, paused: sub['paused'] == true);
      final idx = [11, 18, 27].indexOf(plan.jars);
      if (idx >= 0) planIndex = idx;
    }
    final inviter = rf['inviter'] as Map<String, dynamic>?;
    state = state.copyWith(
      phone: '${u['phone']}', name: (u['name'] as String?)?.isNotEmpty == true ? '${u['name']}' : 'JalLink user',
      address: a == null ? null : Address(label: '${a['label']}', line1: '${a['line1']}', area: '${a['area']}', floor: a['floor'] as int,
          lat: (a['lat'] as num).toDouble(), lng: (a['lng'] as num).toDouble(), landmark: a['landmark'] as String?),
      partnerId: p == null ? null : '${p['id']}', clearPartner: p == null,
      partnerInfo: p == null ? null : partnerFromJson(p),
      tier: sub != null ? _tier(sub['tier']) : tier, planIndex: planIndex,
      subscription: subscription, clearSubscription: subscription == null,
      schedule: sc == null
          ? null
          : Schedule(
              frequency: Frequency.values.firstWhere((f) => f.name == sc['frequency'], orElse: () => Frequency.daily),
              weekdays: {for (final w in (sc['weekdays'] as List? ?? [])) w as int},
              jarsPerDelivery: sc['jarsPerDelivery'] as int, slot: '${sc['slot']}'),
      skipped: {for (final d in (j['skipped'] as List)) dateOf(DateTime.parse('$d'))},
      serverUpcoming: [for (final d in (j['upcoming'] as List)) dateOf(DateTime.parse('$d'))],
      serverNext: j['nextDelivery'] == null ? null : DateTime.parse('${j['nextDelivery']}'), clearServerNext: j['nextDelivery'] == null,
      creditAvailable: cr['available'] as int,
      credits: [for (final e in (cr['entries'] as List)) CreditEntry(title: '${e['title']}', detail: '${e['detail']}', amount: e['amount'] as int)],
      giveSlots: slots, takeUsed: rf['takeUsed'] as int,
      inviters: inviter == null ? const [] : [Inviter(name: '${inviter['name']}', initials: AppController._initials('${inviter['name']}'), code: '', linkedOn: '')],
      pendingRequests: [for (final x in (rf['pending'] as List)) ('${x['id']}', '${x['name']}', x['level'] as int)],
      pendingInvite: (rf['pending'] as List).isNotEmpty,
      levelsReceived: [for (final x in (rf['received'] as List)) ('${x['name']}', '${x['level']}', '${x['date']}', x['monthly'] as int)],
      businessListed: (j['business'] as Map?)?['listed'] == true,
      businessName: (j['business'] as Map?)?['name'] as String?,
    );
    ref.read(connectionProvider.notifier).fromServer(j['connection'] as Map<String, dynamic>?, state);
  }

  void _applyPartner(Map<String, dynamic> j) {
    final m = j['member'] as Map<String, dynamic>;
    final w = j['wallet'] as Map<String, dynamic>;
    StopStatus st(String v) => switch (v) {
          'processing' => StopStatus.processing,
          'done' => StopStatus.done,
          'issue' => StopStatus.issue,
          'skipped' => StopStatus.skipped,
          _ => StopStatus.pending,
        };
    final bank = w['bank'] as Map<String, dynamic>?;
    final stops = [
      for (final x in (j['stops'] as List).cast<Map<String, dynamic>>())
        Stop(id: '${x['id']}', no: x['no'] as int, customer: '${x['customer']}', initials: '${x['initials']}', address: '${x['address']}',
            tier: _tier(x['tier']), cans: x['cans'] as int, status: st('${x['status']}'), time: x['time'] as String?, note: x['note'] as String?,
            jarsLeft: x['jarsLeft'] as int, planJars: x['planJars'] as int, isNew: x['isNew'] == true),
    ];
    state = state.copyWith(
      name: '${m['name']}', phone: '${m['phone']}', memberName: '${m['name']}', memberCode: '${m['code']}',
      routeName: '${m['route'] ?? '—'}', vehicle: '${m['vehicle'] ?? '—'}', vehicleNo: '${m['vehicleNo'] ?? ''}',
      onDuty: m['onDuty'] == true, isOwner: j['isOwner'] == true, stops: stops,
      riders: [
        for (final r in (j['riders'] as List).cast<Map<String, dynamic>>())
          Rider(id: '${r['id']}', name: '${r['name']}', initials: '${r['initials']}', route: '${r['route']}', vehicle: '${r['vehicle']}',
              assigned: r['assigned'] as int, delivered: r['delivered'] as int, isYou: r['isYou'] == true, onDuty: r['onDuty'] == true),
      ],
      walletAvailable: w['available'] as int, walletProcessing: w['processing'] as int,
      todayCredited: w['todayCredited'] as int, todayDeliveries: stops.where((x) => x.status == StopStatus.done || x.status == StopStatus.processing).length,
      allCustomers: stops.length,
      last7: [for (final d in (w['last7'] as List)) (dateFull(DateTime.parse('${d['date']}')), d['amount'] as int)],
      withdrawals: [for (final x in (w['withdrawals'] as List)) (x['amount'] as int, '${x['date']}', '${x['status']}')],
      partnerReferrals: [
        for (final r in (j['referrals'] as List))
          ('${r['name']}', 'Joined: ${r['joined']}', r['days'] as int, '${r['status']}',
              r['status'] == 'Bonus Received' ? 'Credited' : (r['status'] == 'In Progress' ? '${(r['required'] as int) - (r['days'] as int)} days remaining' : 'Inactive')),
      ],
      partnerRequests: [
        for (final r in (j['requests'] as List).cast<Map<String, dynamic>>())
          PartnerRequest(id: '${r['id']}', customer: '${r['customer']}', address: '${r['address']}', floor: r['floor'] as int, tier: _tier(r['tier']),
              planJars: r['planJars'] as int, amountHeld: r['amountHeld'] as int, respondBy: _d(r['respondBy'])!, landmark: r['landmark'] as String?),
      ],
      starting: [
        for (final x in (j['starting'] as List))
          ('${x['customer']}', '${x['address']}', x['floor'] as int, '${x['rider'] ?? ''}', '${x['firstDelivery']}'),
      ],
      bank: bank == null ? '' : '${bank['name']}|${bank['last4']}|${bank['holder']}|${bank['ifsc']}',
      invites: [for (final x in ((j['invites'] as List?) ?? const [])) ('${x['id']}', '${x['name']}', '${x['phone']}')],
      serviceArea: j['area'] == null ? null : '${j['area']['name']} · ${_km(j['area']['radiusKm'])} km',
      areas: [for (final a in ((j['areas'] as List?) ?? const [])) ('${a['id']}', '${a['name']}', '${a['city'] ?? ''}', (a['radiusKm'] as num).toDouble())],
    );
  }

  static String _km(dynamic v) {
    final n = (v as num).toDouble();
    return n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);
  }

  // =====================================================================
  // auth
  // =====================================================================
  void login(AppRole role, String phone) => state = state.copyWith(role: role, phone: phone);

  Future<void> requestOtp(AppRole role, String phone) async {
    login(role, phone);
    if (!isOnline) return;
    try {
      await _api.post('/auth/otp', {'phone': phone, 'role': role.name});
    } on ApiException catch (e) {
      showAppMessage(e.message);
    }
  }

  /// Online: checks the code with the server. Returns null on success, else the error text.
  /// [isNew] tells the caller whether to ask for the address.
  Future<(String?, bool)> verifyOtp(String code) async {
    if (!isOnline) return (code == '1234' ? null : 'That code is not right. Check and try again.', true);
    try {
      final j = await _api.post('/auth/verify', {'phone': state.phone, 'code': code, 'role': state.role.name}) as Map<String, dynamic>;
      await _api.saveSession('${j['token']}', '${j['role']}');
      needsPartnerSetup = j['needsSetup'] == true;
      if (needsPartnerSetup) return (null, true);
      final ok = await refresh();
      return (ok ? null : 'Could not load your account. Try again.', j['isNew'] == true);
    } on ApiException catch (e) {
      return (e.message, false);
    }
  }

  /// App start: resume a saved session. Returns where to go, or null for login.
  Future<String?> resumeSession() async {
    if (!isOnline || !await _api.loadSession()) return null;
    final partner = _api.role == 'partner';
    state = state.copyWith(role: partner ? AppRole.partner : AppRole.customer);
    if (partner) {
      try {
        _applyPartner(await _api.get('/partner/me') as Map<String, dynamic>);
        return '/p/today';
      } on ApiException catch (e) {
        if (e.code == 'setup_required') {
          needsPartnerSetup = true;
          return '/p/setup';
        }
        return null;
      }
    }
    final ok = await refresh();
    if (!ok) return null;
    return state.address == null ? '/setup' : '/c/home';
  }

  /// Demo shortcut: a customer who already has a running plan.
  void loadReturningCustomer() {
    final plan = Sample.plans[Tier.standard]![2];
    final now = DateTime.now();
    state = state.copyWith(
      address: Sample.homeAddress,
      partnerId: 'p1',
      tier: Tier.standard,
      planIndex: 2,
      subscription: Subscription(
        partnerId: 'p1',
        tier: Tier.standard,
        plan: plan,
        jarsUsed: 18,
        startsOn: now.subtract(const Duration(days: 21)),
        endsOn: now.add(const Duration(days: 24)),
        pricePaid: plan.price,
      ),
      schedule: const Schedule(frequency: Frequency.alternate, weekdays: {}, jarsPerDelivery: 1, slot: '9–11 AM'),
      referrer: Sample.inviters.first,
      mode: SaveMode.instant,
    );
  }

  void logout() {
    if (isOnline) {
      _api.clearSession();
      ref.read(connectionProvider.notifier).clear();
    }
    // Offline demo keeps the partner request alive across logout so you can switch roles.
    state = build();
  }

  /// Bring back a customer's saved state (offline demo stand-in for the server).
  void restore(AppState s) => state = s;

  /// Partner declined or the customer cancelled before acceptance: start again with another partner.
  Future<void> dropPendingPlan() async {
    if (isOnline) {
      await _call(() => _api.post('/me/connection/clear'));
      return;
    }
    state = state.copyWith(clearSubscription: true, clearPartner: true);
  }

  Future<bool> saveAddress(Address a, {String? name}) async {
    if (isOnline) {
      return _call(() => _api.post('/me/address', {
            'name': name, 'line1': a.line1, 'area': a.area, 'landmark': a.landmark, 'floor': a.floor, 'lat': a.lat, 'lng': a.lng,
            'line2': a.area.split(',').first.trim(), if (a.city != null && a.city!.isNotEmpty) 'city': a.city, if (a.pincode != null) 'pincode': a.pincode,
          }));
    }
    state = state.copyWith(address: a, tier: _rules.tierForFloor(a.floor), name: name);
    return true;
  }

  Future<bool> saveProfile({String? name, String? email}) async {
    if (isOnline) return _call(() => _api.put('/me/profile', {'name': name, 'email': email}));
    state = state.copyWith(name: name);
    return true;
  }

  // =====================================================================
  // buying
  // =====================================================================
  void choosePartner(String id, {Partner? info, Map<Tier, List<PlanOption>>? plans}) =>
      state = state.copyWith(partnerId: id, partnerInfo: info, planCatalog: plans);
  void setTier(Tier t) => state = state.copyWith(tier: t);
  void setPlan(int i) => state = state.copyWith(planIndex: i);
  void setMode(SaveMode m) => state = state.copyWith(mode: m);
  void setUseCredit(bool v) => state = state.copyWith(useCredit: v);
  void setReferrer(Inviter i) => state = state.copyWith(referrer: i);

  Bill currentBill() => Bill.compute(
        rules: _rules,
        planPrice: state.plan.price,
        mode: state.mode,
        useCredit: state.useCredit,
        creditAvailable: state.creditAvailable,
      );

  /// Pay for the chosen plan. Online: the server holds the payment and sends the request to the partner.
  Future<bool> buyPlan() async {
    if (isOnline) {
      return _call(() => _api.post('/orders', {
            'partnerId': state.partnerId, 'planId': state.plan.id, 'tier': state.tier.name,
            'mode': state.mode == SaveMode.referral ? 'referral' : 'instant', 'useCredit': state.useCredit,
            'idempotencyKey': '${DateTime.now().microsecondsSinceEpoch}',
          }));
    }
    completePlanPurchase();
    return true;
  }

  /// Offline demo version of a purchase.
  void completePlanPurchase() {
    final bill = currentBill();
    final now = DateTime.now();
    final plan = state.plan;
    final existing = state.subscription;
    state = state.copyWith(
      partnerId: state.partnerId ?? 'p1',
      subscription: Subscription(
        partnerId: state.partnerId ?? 'p1',
        tier: state.tier,
        plan: plan,
        jarsUsed: 0,
        startsOn: existing?.endsOn ?? now,
        endsOn: (existing?.endsOn ?? now).add(Duration(days: plan.validityDays)),
        pricePaid: bill.total,
      ),
      creditAvailable: state.creditAvailable - bill.creditUsed,
      takeUsed: bill.mode == SaveMode.referral ? state.takeUsed + 1 : state.takeUsed,
      credits: bill.creditUsed > 0
          ? [CreditEntry(title: 'Used on ${plan.jars}-bottle plan', detail: 'Today', amount: -bill.creditUsed), ...state.credits]
          : state.credits,
    );
  }

  Future<void> cancelRequest() async {
    if (isOnline) {
      await _call(() => _api.post('/me/connection/cancel'));
      return;
    }
    ref.read(connectionProvider.notifier).cancel();
  }

  // =====================================================================
  // schedule
  // =====================================================================
  Future<bool> saveSchedule(Schedule s) async {
    if (isOnline) {
      return _call(() => _api.put('/me/schedule', {
            'frequency': s.frequency.name, 'weekdays': s.weekdays.toList()..sort(), 'jarsPerDelivery': s.jarsPerDelivery, 'slot': s.slot,
          }));
    }
    state = state.copyWith(schedule: s);
    return true;
  }

  Future<void> toggleSkip(DateTime d) async {
    final day = dateOf(d);
    if (isOnline) {
      await _call(() => _api.post('/me/skip', {'date': '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}'}));
      return;
    }
    final next = {...state.skipped};
    if (!next.remove(day)) next.add(day);
    state = state.copyWith(skipped: next);
  }

  bool canChange(DateTime d) {
    final now = DateTime.now();
    final day = dateOf(d);
    final today = dateOf(now);
    if (!day.isAfter(today)) return false;
    final tomorrow = today.add(const Duration(days: 1));
    if (day == tomorrow && now.hour >= _rules.cutoffHour) return false;
    return true;
  }

  /// Delivery days in the next [days] days, following the schedule.
  List<DateTime> upcomingDeliveryDays({int days = 14}) {
    final today = dateOf(DateTime.now());
    if (state.serverUpcoming != null) {
      return state.serverUpcoming!.where((d) => d.isAfter(today) && d.isBefore(today.add(Duration(days: days + 1)))).toList();
    }
    final s = state.schedule;
    final start = today.add(const Duration(days: 1));
    final out = <DateTime>[];
    for (var i = 0; i < days; i++) {
      final d = start.add(Duration(days: i));
      final ok = switch (s?.frequency ?? Frequency.alternate) {
        Frequency.daily => true,
        Frequency.alternate => i.isEven,
        Frequency.weekdays => (s?.weekdays ?? {}).contains(d.weekday),
      };
      if (ok) out.add(d);
    }
    return out;
  }

  DateTime? nextDelivery() {
    if (isOnline) return state.serverNext;
    for (final d in upcomingDeliveryDays()) {
      if (!state.skipped.contains(d)) return d;
    }
    return null;
  }

  Future<void> pause(int days) async {
    if (isOnline) {
      await _call(() => _api.post('/me/pause', {'days': days}));
      return;
    }
    final sub = state.subscription;
    if (sub == null) return;
    state = state.copyWith(subscription: sub.copyWith(endsOn: sub.endsOn.add(Duration(days: days))));
  }

  Future<void> cancelPlan() async {
    if (isOnline) {
      await _call(() => _api.post('/me/cancel-plan', {'reason': 'customer'}));
      return;
    }
    state = state.copyWith(clearSubscription: true);
  }

  void changePlanNextRecharge(int planIndex, Tier tier) => state = state.copyWith(planIndex: planIndex, tier: tier);

  Future<String?> reportIssue(List<String> reasons, String note) async {
    if (!isOnline) return 'TK-10231';
    try {
      final j = await _api.post('/me/issue', {'reasons': reasons, 'note': note}) as Map<String, dynamic>;
      return '${j['ticketNo']}';
    } on ApiException catch (e) {
      showAppMessage(e.message);
      return null;
    }
  }

  // =====================================================================
  // referrals
  // =====================================================================
  Future<bool> sendInvite(String name, {String? phone, String channel = 'WhatsApp'}) async {
    if (isOnline) {
      return _call(() => _api.post('/levels/give', {'phone': phone ?? '', 'name': name, 'channel': channel}));
    }
    final slots = [...state.giveSlots];
    final i = slots.indexWhere((s) => s.status == 'open');
    if (i < 0) return false;
    slots[i] = SlotUse(name: name, initials: _initials(name), detail: dateFull(DateTime.now()), status: 'waiting', earned: 0);
    state = state.copyWith(giveSlots: slots);
    return true;
  }

  void cancelInvite(int index) {
    final slots = [...state.giveSlots];
    slots[index] = const SlotUse(name: 'Open slot', initials: '+', detail: 'Available to Give', status: 'open', earned: 0);
    state = state.copyWith(giveSlots: slots);
  }

  /// Accept the first pending level request.
  Future<bool> acceptInvite() async {
    final req = state.pendingRequests.firstOrNull;
    if (req == null) return false;
    if (isOnline) return _call(() => _api.post('/levels/${req.$1}/accept'));
    state = state.copyWith(
      pendingInvite: false,
      pendingRequests: state.pendingRequests.skip(1).toList(),
      takeUsed: state.takeUsed < 10 ? state.takeUsed + 1 : state.takeUsed,
      levelsReceived: [...state.levelsReceived, (req.$2, 'Level ${req.$3}', 'Today', 3700)],
      inviters: [...state.inviters, Inviter(name: req.$2, initials: _initials(req.$2), code: '', linkedOn: 'today')],
    );
    return true;
  }

  /// "Save for later": keep the request, close the screen.
  void saveInviteForLater() {}

  Future<bool> declineInvite() async {
    final req = state.pendingRequests.firstOrNull;
    if (req == null) return false;
    if (isOnline) return _call(() => _api.post('/levels/${req.$1}/decline'));
    state = state.copyWith(pendingInvite: false, pendingRequests: state.pendingRequests.skip(1).toList());
    return true;
  }

  // =====================================================================
  // settings / business
  // =====================================================================
  void toggleNotif(String k) => state = state.copyWith(notif: {...state.notif, k: !(state.notif[k] ?? false)});

  Future<void> setBusinessListed(bool v) async {
    state = state.copyWith(businessListed: v);
    if (isOnline) await saveBusiness(listed: v);
  }

  Future<bool> saveBusiness({String? name, String? category, String? phone, String? description, bool? listed}) async {
    if (!isOnline) return true;
    return _call(() => _api.put('/me/business', {
          'name': name ?? state.businessName ?? 'Patel Kirana Store', 'category': category ?? 'Grocery & daily needs',
          'phone': phone, 'description': description, 'listed': listed ?? state.businessListed,
        }));
  }

  void setJallinkBenefits(bool v) => state = state.copyWith(jallinkBenefits: v, mode: v ? state.mode : SaveMode.instant);

  // =====================================================================
  // partner
  // =====================================================================
  Future<void> toggleDuty() async {
    if (isOnline) {
      await _call(() => _api.post('/partner/duty', {'on': !state.onDuty}), partner: true);
      return;
    }
    state = state.copyWith(onDuty: !state.onDuty);
  }

  void setOwner(bool v) => state = state.copyWith(isOwner: v);

  Future<bool> markDelivered(int stopNo, {String? code}) async {
    final stop = state.stops.firstWhere((s) => s.no == stopNo);
    if (isOnline && stop.id != null) {
      return _call(() => _api.post('/partner/deliveries/${stop.id}/deliver', {if (code != null) 'code': code}), partner: true);
    }
    final now = DateTime.now();
    final stops = [
      for (final s in state.stops)
        if (s.no == stopNo)
          s.copyWith(status: StopStatus.processing, time: '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}')
        else
          s
    ];
    state = state.copyWith(
      stops: stops,
      walletProcessing: state.walletProcessing + stop.cans * _rules.payPerCan(stop.tier),
    );
    return true;
  }

  Future<bool> acceptCustomer(String requestId, String memberId) =>
      _call(() => _api.post('/partner/requests/$requestId/accept', {'memberId': memberId}), partner: true);

  Future<bool> declineCustomer(String requestId, String reason) =>
      _call(() => _api.post('/partner/requests/$requestId/decline', {'reason': reason}), partner: true);

  Future<void> moveToRider(int cans, String toName, {List<String> deliveryIds = const []}) async {
    if (isOnline) {
      final r = state.riders.where((x) => x.name == toName).firstOrNull;
      if (r?.id != null) await _call(() => _api.post('/partner/assign', {'memberId': r!.id, 'deliveryIds': deliveryIds}), partner: true);
      return;
    }
    final riders = [
      for (final r in state.riders)
        if (r.name == toName)
          Rider(name: r.name, initials: r.initials, route: r.route, vehicle: r.vehicle, assigned: r.assigned + cans, delivered: r.delivered, isYou: r.isYou)
        else if (r.name == 'Mohan A.')
          Rider(name: r.name, initials: r.initials, route: r.route, vehicle: r.vehicle, assigned: r.assigned - cans, delivered: r.delivered, isYou: r.isYou)
        else
          r
    ];
    state = state.copyWith(riders: riders);
  }

  Future<bool> withdraw(int amount) async {
    if (isOnline) return _call(() => _api.post('/partner/withdraw', {'amount': amount}), partner: true);
    if (amount < _rules.withdrawMin || amount > state.walletAvailable) return false;
    state = state.copyWith(
      walletAvailable: state.walletAvailable - amount,
      ledger: [LedgerEntry(title: 'Withdrawal to HDFC ••5678', detail: 'Today · processing', amount: -amount, kind: 'withdrawal'), ...state.ledger],
      withdrawals: [(amount, 'Today', 'Processing'), ...state.withdrawals],
    );
    return true;
  }

  static String _initials(String n) {
    final parts = n.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((p) => p.isEmpty ? '' : p[0].toUpperCase()).join();
  }
}
