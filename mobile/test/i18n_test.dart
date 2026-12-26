import 'package:flutter_test/flutter_test.dart';
import 'package:jallink/core/format.dart';
import 'package:jallink/core/gu.dart';
import 'package:jallink/core/i18n.dart';

void main() {
  tearDown(() => setLang('en'));

  test('English text stays as it is', () {
    expect(tr('Find a partner'), 'Find a partner');
  });

  test('Gujarati: exact lines, values and dates', () async {
    await setLang('gu');
    expect(tr('Find a partner'), 'પાર્ટનર શોધો');
    expect(tr('3 bottles'), '3 બોટલ');
    expect(tr('12 of 30 bottles left'), '30 માંથી 12 બોટલ બાકી');
    expect(tr('Ask Vijay again'), 'Vijay ને ફરી પૂછો');
    expect(tr('4 bottles · Morning 6–9'), '4 બોટલ · સવાર 6–9');
    expect(tr('Ritul Kevadiya'), 'Ritul Kevadiya');
    expect(plural(2, 'bottle'), '2 બોટલ');
    expect(relDay(todayIst()), 'આજે');
    expect(dayMonth('2026-12-27'), '27 ડિસે');
  });

  test('every Gujarati line keeps the same number of values', () {
    final slot = RegExp(r'\{\d*\}');
    for (final e in guText.entries) {
      expect(slot.allMatches(e.value).length, '{}'.allMatches(e.key).length, reason: e.key);
    }
  });
}
