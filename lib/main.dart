import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'calling.dart';
import 'contacts.dart';
import 'home.dart';
import 'preferences.dart';

void main() => runApp(TapCall(book: ContactBook(), provider: WhatsApp()));

class TapCall extends StatelessWidget {
  const TapCall({super.key, required this.book, required this.provider});
  final ContactBook book;
  final CallProvider provider;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: appearance,
    builder: (_, revision, child) {
      final prefs = preferences.value;
      final language = prefs?.getInt('language') ?? 0;
      return MaterialApp(
        locale: language == 0 ? null : locales[language - 1],
        themeMode: ThemeMode.values[prefs?.getInt('theme') ?? 0],
        darkTheme: ThemeData.dark(useMaterial3: true),
        title: 'TapCall 2',
        debugShowCheckedModeBanner: false,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [
          Locale('en'),
          Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
            countryCode: 'HK',
          ),
          Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
            countryCode: 'TW',
          ),
          Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
            countryCode: 'CN',
          ),
        ],
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff125b54)),
          scaffoldBackgroundColor: Colors.white,
          useMaterial3: true,
        ),
        home: Home(book: book, provider: provider),
      );
    },
  );
}
