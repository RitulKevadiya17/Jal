import 'package:flutter_test/flutter_test.dart';
import 'package:jallink/core/format.dart';

void main() {
  test('money in rupees', () {
    expect(rupee(65400), '₹654');
    expect(rupee(61060), '₹610.60');
    expect(rupee(250000), '₹2,500');
    expect(rupee(12345678), '₹1,23,456.78');
    expect(rupee(-3220), '−₹32.20');
  });
  test('dates', () {
    expect(dayMonth('2027-01-05'), '5 Jan');
    expect(dayShort('2027-01-05'), 'Tue, 5 Jan');
    expect(addDaysYmd('2027-01-31', 1), '2027-02-01');
    expect(hourText(20), '8 PM');
  });
  test('phone', () {
    expect(showPhone('+919876543210'), '98765 43210');
  });
}
