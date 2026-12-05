import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jallink/core/theme.dart';
import 'package:jallink/core/widgets.dart';

// Widget tests avoid AppTheme (it loads Google Fonts over the network); they use the raw colour tokens.
Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData(extensions: const [JalColors.dark]),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('jar gauge describes jars left for screen readers', (tester) async {
    await tester.pumpWidget(_wrap(const JarGauge(left: 12, total: 27)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('12 of 27 jars left'), findsOneWidget);
  });

  testWidgets('pill shows its label', (tester) async {
    await tester.pumpWidget(_wrap(const Pill('Active')));
    expect(find.text('Active'), findsOneWidget);
  });
}
