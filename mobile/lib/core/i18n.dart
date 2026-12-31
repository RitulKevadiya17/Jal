import 'dart:io';

import 'package:flutter/material.dart';

import 'gu.dart';
import 'theme.dart';

/// The app language: 'en', 'gu' or 'hi' (Hindi shows English until its text list is added). Saved on the phone, next to the login file.
final lang = ValueNotifier<String>('en');
bool get isGu => lang.value == 'gu';

File get _file => File('${Directory.systemTemp.parent.path}/files/jallink_lang.txt');

Future<void> loadLang() async {
  try {
    if (!await _file.exists()) return;
    final v = (await _file.readAsString()).trim();
    if (v == 'en' || v == 'gu' || v == 'hi') lang.value = v;
  } catch (_) {}
}

Future<void> setLang(String v) async {
  if (v != 'en' && v != 'gu' && v != 'hi') return;
  _cache.clear();
  lang.value = v;
  try {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(v);
  } catch (_) {}
}

/// Translates one piece of English app text into the chosen language.
/// Exact lines come from guText. Lines with values in them ("3 bottles left", "Ask Vijay again")
/// match a pattern line ("{} bottles left"), and each value is translated too.
/// Text that isn't in the list (names, addresses, numbers) comes back as it is.
String tr(String s) {
  if (!isGu || s.isEmpty) return s;
  final hit = _cache[s];
  if (hit != null) return hit;
  final r = _tr(s, 0);
  if (_cache.length > 5000) _cache.clear();
  _cache[s] = r;
  return r;
}

final _cache = <String, String>{};

String _tr(String s, int depth) {
  final exact = guText[s];
  if (exact != null) return exact;
  if (depth > 4 || s.trim().isEmpty || !_hasLatin.hasMatch(s)) return s;
  for (final p in _patterns) {
    final m = p.re.firstMatch(s);
    if (m == null) continue;
    final values = [for (var i = 1; i <= m.groupCount; i++) _tr(m.group(i)!, depth + 1)];
    var next = 0;
    return p.to.replaceAllMapped(_slot, (x) {
      final i = x.group(1) == null || x.group(1)!.isEmpty ? next++ : int.parse(x.group(1)!);
      return i < values.length ? values[i] : '';
    });
  }
  if (s.contains('\n')) return s.split('\n').map((x) => _tr(x, depth + 1)).join('\n');
  if (s.contains(' · ')) return s.split(' · ').map((x) => _tr(x, depth + 1)).join(' · ');
  return s;
}

final _hasLatin = RegExp('[A-Za-z]');
final _slot = RegExp(r'\{(\d*)\}');

class _Pattern {
  _Pattern(this.from, this.to) : re = RegExp('^${from.split('{}').map(RegExp.escape).join('(.+?)')}\$', dotAll: true);
  final String from, to;
  final RegExp re;
  int get weight => from.replaceAll('{}', '').length;
}

// Longest fixed text first, so "{} bottles left" wins over "{} left".
final List<_Pattern> _patterns = [
  for (final e in guText.entries)
    if (e.key.contains('{}')) _Pattern(e.key, e.value),
]..sort((a, b) => b.weight.compareTo(a.weight));

/// Rebuilds every Tr below it when the language changes. Placed once above the screens (main.dart).
class LangScope extends InheritedNotifier<ValueNotifier<String>> {
  LangScope({super.key, required super.child}) : super(notifier: lang);
  static void watch(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LangScope>();
}

/// Text in the chosen language. Same use as Text for the app's plain text.
class Tr extends StatelessWidget {
  const Tr(this.data, {super.key, this.style, this.textAlign, this.overflow, this.maxLines, this.softWrap});
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    LangScope.watch(context);
    return Text(tr(data), style: style, textAlign: textAlign, overflow: overflow, maxLines: maxLines, softWrap: softWrap);
  }
}

/// The language choice: two buttons, used on the first screen and in Account.
class LangSwitch extends StatelessWidget {
  const LangSwitch({super.key});
  @override
  Widget build(BuildContext context) {
    LangScope.watch(context);
    Widget opt(String code, String label) {
      final on = lang.value == code;
      return Semantics(
        button: true,
        selected: on,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => setLang(code),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: on ? C.ink : Colors.transparent, borderRadius: BorderRadius.circular(20)),
            child: Text(label, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: on ? Colors.white : C.ink)),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(23), border: Border.all(color: C.ink.withValues(alpha: 0.12))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [opt('en', 'English'), opt('gu', 'ગુજરાતી')]),
    );
  }
}
