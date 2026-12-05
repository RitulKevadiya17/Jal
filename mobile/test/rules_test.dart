import 'package:flutter_test/flutter_test.dart';
import 'package:jallink/data/models.dart';
import 'package:jallink/data/rules.dart';

/// Same worked example as backend/db/tests/referral_worked_example.sql.
void main() {
  const rules = Rules();

  test('instant discount is 5% of the plan', () {
    final b = Bill.compute(rules: rules, planPrice: 100000, mode: SaveMode.instant, useCredit: false, creditAvailable: 0);
    expect(b.instantDiscount, 5000);
    expect(b.total, 95000);
    expect(b.referrerEarns, 0);
  });

  test('referral mode: no discount, referrer earns 5%', () {
    final b = Bill.compute(rules: rules, planPrice: 200000, mode: SaveMode.referral, useCredit: false, creditAvailable: 0);
    expect(b.instantDiscount, 0);
    expect(b.total, 200000);
    expect(b.referrerEarns, 10000);
  });

  test('C1 next plan: ₹1,000 minus ₹200 credit = ₹800', () {
    // C1 earned 5% of ₹1,000 + ₹2,000 + ₹1,000 = ₹200
    final b = Bill.compute(rules: rules, planPrice: 100000, mode: SaveMode.referral, useCredit: true, creditAvailable: 20000);
    expect(b.creditUsed, 20000);
    expect(b.total, 80000);
  });

  test('credit never makes the bill negative', () {
    final b = Bill.compute(rules: rules, planPrice: 33000, mode: SaveMode.instant, useCredit: true, creditAvailable: 99999);
    expect(b.total, 0);
    expect(b.creditUsed, 33000 - 1650);
  });

  test('floor decides tier', () {
    expect(rules.tierForFloor(0), Tier.standard);
    expect(rules.tierForFloor(1), Tier.standard);
    expect(rules.tierForFloor(2), Tier.premium);
  });
}
