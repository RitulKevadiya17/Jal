// Plain models used by the screens. Field names follow the database (docs/DATABASE.md).

enum Tier { standard, premium }

enum SaveMode { instant, referral }

enum Frequency { daily, alternate, weekdays }

enum AppRole { customer, partner }

class Partner {
  const Partner({
    required this.id,
    required this.name,
    required this.initials,
    required this.rating,
    required this.ratingCount,
    required this.km,
    required this.area,
    required this.slots,
    required this.since,
    this.tag,
    this.phone = '98765 43210',
    this.acceptingNew = true,
  });
  final String id, name, initials, area, slots, since, phone;
  /// False when the partner's area is at capacity (server: has_capacity).
  final bool acceptingNew;
  final double rating, km;
  final int ratingCount;
  final String? tag;
}

class PlanOption {
  const PlanOption({required this.id, required this.jars, required this.validityDays, required this.price});
  final String id;
  final int jars, validityDays, price; // price in paise
  int get perJar => (price / jars).round();
}

class Address {
  const Address({required this.label, required this.line1, required this.area, required this.floor, this.note, this.lat = 21.7600, this.lng = 72.1500, this.landmark, this.city, this.pincode});
  final String label, line1, area;
  final int floor;
  final String? note, landmark, city, pincode;
  final double lat, lng;
  String get floorText => floor == 0 ? 'Ground floor' : '${_ord(floor)} floor';
  static String _ord(int n) => n == 1 ? '1st' : n == 2 ? '2nd' : n == 3 ? '3rd' : '${n}th';
}

class Subscription {
  const Subscription({
    required this.partnerId,
    required this.tier,
    required this.plan,
    required this.jarsUsed,
    required this.startsOn,
    required this.endsOn,
    required this.pricePaid,
    this.paused = false,
  });
  final String partnerId;
  final Tier tier;
  final PlanOption plan;
  final int jarsUsed, pricePaid;
  final DateTime startsOn, endsOn;
  final bool paused;
  int get jarsLeft => plan.jars - jarsUsed;

  Subscription copyWith({int? jarsUsed, DateTime? endsOn, bool? paused, PlanOption? plan, Tier? tier}) => Subscription(
        partnerId: partnerId,
        tier: tier ?? this.tier,
        plan: plan ?? this.plan,
        jarsUsed: jarsUsed ?? this.jarsUsed,
        startsOn: startsOn,
        endsOn: endsOn ?? this.endsOn,
        pricePaid: pricePaid,
        paused: paused ?? this.paused,
      );
}

class Schedule {
  const Schedule({required this.frequency, required this.weekdays, required this.jarsPerDelivery, required this.slot});
  final Frequency frequency;
  final Set<int> weekdays; // ISO 1..7
  final int jarsPerDelivery;
  final String slot;
}

class Inviter {
  const Inviter({required this.name, required this.initials, required this.code, required this.linkedOn});
  final String name, initials, code, linkedOn;
}

class SlotUse {
  const SlotUse({required this.name, required this.initials, required this.detail, required this.status, required this.earned});
  final String name, initials, detail, status; // status: used | waiting | open
  final int earned;
}

class CreditEntry {
  const CreditEntry({required this.title, required this.detail, required this.amount});
  final String title, detail;
  final int amount;
}

class Business {
  const Business({required this.id, required this.name, required this.category, required this.rating, required this.ratingCount, required this.km});
  final String id, name, category;
  final double rating, km;
  final int ratingCount;
}

// ---------------- partner side ----------------

enum StopStatus { pending, processing, done, issue, skipped }

class Stop {
  const Stop({
    required this.no,
    required this.customer,
    required this.initials,
    required this.address,
    required this.tier,
    required this.cans,
    required this.status,
    this.time,
    this.note,
    this.jarsLeft = 12,
    this.planJars = 27,
    this.id,
    this.isNew = false,
  });
  final int no, cans, jarsLeft, planJars;
  /// Server delivery id (null in offline demo).
  final String? id;
  final bool isNew;
  final String customer, initials, address;
  final Tier tier;
  final StopStatus status;
  final String? time, note;

  Stop copyWith({StopStatus? status, String? time}) => Stop(
        no: no,
        customer: customer,
        initials: initials,
        address: address,
        tier: tier,
        cans: cans,
        status: status ?? this.status,
        time: time ?? this.time,
        note: note,
        jarsLeft: jarsLeft,
        planJars: planJars,
        id: id,
        isNew: isNew,
      );
}

class Rider {
  const Rider({required this.name, required this.initials, required this.route, required this.vehicle, required this.assigned, required this.delivered, this.isYou = false, this.id, this.onDuty = true});
  final String name, initials, route, vehicle;
  final String? id;
  final bool onDuty;
  final int assigned, delivered;
  final bool isYou;
  int get pending => assigned - delivered;
}

class LedgerEntry {
  const LedgerEntry({required this.title, required this.detail, required this.amount, required this.kind});
  final String title, detail, kind; // earning | withdrawal | deduction | bonus
  final int amount;
}

/// A new customer waiting for the fleet owner to accept (server: partner_connections).
class PartnerRequest {
  const PartnerRequest({required this.id, required this.customer, required this.address, required this.floor, required this.tier,
      required this.planJars, required this.amountHeld, required this.respondBy, this.landmark});
  final String id, customer, address;
  final int floor, planJars, amountHeld;
  final Tier tier;
  final DateTime respondBy;
  final String? landmark;
}
