import 'package:material_ui/material_ui.dart';

import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'family_panel.dart';
import 'family_session.dart';
import 'words.dart';
import 'calling.dart';
import 'contacts.dart';
import 'home.dart';
import 'preferences.dart';
import 'splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    preferences.value = await SharedPreferences.getInstance();
  } catch (_) {
    // Home retries loading preferences with its existing recovery screen.
  }
  final index = preferences.value?.getInt('language') ?? 0;
  final locale = index == 0
      ? WidgetsBinding.instance.platformDispatcher.locale
      : locales[index - 1];
  unawaited(
    family.restore(Words.forLocale(locale).pick('en', 'zh-Hant', 'zh-Hans')),
  );
  runApp(TapCall(book: ContactBook(), provider: WhatsApp(), showSplash: true));
}

class TapCall extends StatelessWidget {
  const TapCall({
    super.key,
    required this.book,
    required this.provider,
    this.showSplash = false,
  });
  final ContactBook book;
  final CallProvider provider;
  final bool showSplash;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: appearance,
    builder: (_, revision, child) {
      final prefs = preferences.value;
      final language = prefs?.getInt('language') ?? 0;
      return MaterialApp(
        locale: language == 0 ? null : locales[language - 1],
        themeMode: ThemeMode.values[prefs?.getInt('theme') ?? 0],
        darkTheme: _theme(true),
        title: 'TapCall',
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
        theme: _theme(false),
        home: SplashOverlay(
          enabled: showSplash,
          // Keep Home and its active speech when the startup overlay removes
          // its temporary Stack, including after a cold-start check-in.
          child: caregiverMode
              ? const CaregiverDashboard()
              : Home(
                  key: GlobalObjectKey(book),
                  book: book,
                  provider: provider,
                ),
        ),
      );
    },
  );
}

ThemeData _theme(bool dark) {
  final canvas = Color(dark ? 0xff0f1216 : 0xfff5f6f8);
  final surface = Color(dark ? 0xff1a1f27 : 0xffffffff);
  final edge = Color(dark ? 0xff2a313d : 0xffe5e7eb);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff176c60),
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        surface: surface,
        outlineVariant: edge,
        onSurface: Color(dark ? 0xfff3f5f7 : 0xff1c2929),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: canvas,
    appBarTheme: AppBarTheme(
      backgroundColor: canvas,
      centerTitle: false,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: surface,
      margin: EdgeInsets.zero,
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: .14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: edge),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xff141920) : const Color(0xfffafbfc),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: edge),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: edge),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: edge),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        side: BorderSide(color: edge),
      ),
    ),
  );
}
