import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/i18n.dart';
import 'core/theme.dart';
import 'core/ui.dart';
import 'data/api.dart';
import 'features/start/start.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLang();
  // A language picked in Account is saved on the server too (for SMS and notices later).
  onLangChanged = (code) { if (api.signedIn) api.put('/me/lang', {'lang': code}).ignore(); };
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark));
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['Anek Latin', 'Anek Gujarati'], 'Copyright 2021 The Anek Project Authors. SIL Open Font License 1.1.');
  });
  runApp(const JalLinkApp());
}

class JalLinkApp extends StatelessWidget {
  const JalLinkApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'JalLink',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        // Keep text readable but stop very large system fonts from breaking layouts.
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return LangScope(child: MediaQuery(data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3)), child: child!));
        },
        home: const Splash(),
      );
}
