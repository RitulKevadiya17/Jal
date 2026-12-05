import 'models.dart';

/// Mirrors the `settings` table. In production these come from GET /v1/settings
/// (the admin web edits them); the app never decides money on its own.
class Rules {
  const Rules({
    this.instantDiscountPct = 5,
    this.referralCreditPct = 5,
    this.giveSlots = 3,
    this.takeSlots = 10,
    this.creditAllowedWithInstant = true,
    this.premiumFromFloor = 2,
    this.cutoffHour = 20,
    this.issueWindowHours = 3,
    this.maxPauseDays = 15,
    this.payPerCanStandard = 2200,
    this.payPerCanPremium = 2500,
    this.bulkPerJarStandard = 3500,
    this.bulkPerJarPremium = 3800,
    this.withdrawMin = 50000,
  });

  final int instantDiscountPct, referralCreditPct, giveSlots, takeSlots;
  final bool creditAllowedWithInstant;
  final int premiumFromFloor, cutoffHour, issueWindowHours, maxPauseDays;
  final int payPerCanStandard, payPerCanPremium, bulkPerJarStandard, bulkPerJarPremium, withdrawMin;

  Tier tierForFloor(int floor) => floor >= premiumFromFloor ? Tier.premium : Tier.standard;
  int payPerCan(Tier t) => t == Tier.premium ? payPerCanPremium : payPerCanStandard;
  int bulkRate(Tier t) => t == Tier.premium ? bulkPerJarPremium : bulkPerJarStandard;
}

/// The bill. Same formula the database enforces on `orders`:
/// total = subtotal − instant_discount − promo_discount − credit_used.
class Bill {
  const Bill({
    required this.subtotal,
    required this.instantDiscount,
    required this.creditUsed,
    required this.referrerEarns,
    required this.mode,
  });
  final int subtotal, instantDiscount, creditUsed, referrerEarns;
  final SaveMode mode;
  int get total => subtotal - instantDiscount - creditUsed;

  static Bill compute({
    required Rules rules,
    required int planPrice,
    required SaveMode mode,
    required bool useCredit,
    required int creditAvailable,
  }) {
    final instant = mode == SaveMode.instant ? (planPrice * rules.instantDiscountPct / 100).round() : 0;
    final canUseCredit = useCredit && (mode == SaveMode.referral || rules.creditAllowedWithInstant);
    final afterDiscount = planPrice - instant;
    final credit = canUseCredit ? (creditAvailable < afterDiscount ? creditAvailable : afterDiscount) : 0;
    final earns = mode == SaveMode.referral ? (planPrice * rules.referralCreditPct / 100).round() : 0;
    return Bill(subtotal: planPrice, instantDiscount: instant, creditUsed: credit, referrerEarns: earns, mode: mode);
  }
}
