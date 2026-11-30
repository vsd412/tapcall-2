import 'package:material_ui/material_ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'calling.dart';
import 'companion_mode.dart';
import 'companion_screen.dart';
import 'contacts.dart';
import 'home.dart';
import 'preferences.dart';
import 'splash.dart';

void main() => runApp(
  TapCall(book: ContactBook(), provider: WhatsApp(), showSplash: true),
);

class TapCall extends StatefulWidget {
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
  State<TapCall> createState() => _TapCallState();
}

class _TapCallState extends State<TapCall> {
  late final startup = SharedPreferences.getInstance().then((prefs) {
    if (mounted) preferences.value = prefs;
    return prefs;
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<SharedPreferences>(
    future: startup,
    builder: (_, snapshot) => ValueListenableBuilder<int>(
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
            enabled: widget.showSplash,
            child: snapshot.connectionState != ConnectionState.done
                ? const SizedBox.expand()
                : prefs != null && appRole(prefs) == AppRole.caregiver
                ? const CompanionScreen()
                : Home(book: widget.book, provider: widget.provider),
          ),
        );
      },
    ),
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
  );
}
