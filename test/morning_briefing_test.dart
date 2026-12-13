import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tapcall_two/ai_voice.dart';
import 'package:tapcall_two/briefing_settings.dart';
import 'package:tapcall_two/checkin.dart';
import 'package:tapcall_two/voice_profiles.dart';
import 'package:tapcall_two/speech_subtitle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/main.dart';
import 'package:tapcall_two/morning_briefing.dart';
import 'package:tapcall_two/preferences.dart';
import 'package:tapcall_two/words.dart';
import 'package:tapcall_two/weather.dart';

import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('localized briefing includes weekday, time, reading and tips', () async {
    final now = DateTime(2026, 11, 30, 8, 35);
    final expected = [
      [
        'Good morning!',
        'Monday',
        'November',
        '8:35',
        '18 degrees',
        '90 percent',
        'jacket',
        'umbrella',
      ],
      ['早安', '星期一', '11月', '8:35', '攝氏18度', '百分之90', '外套', '傘'],
      ['早安', '星期一', '11月', '8:35', '摄氏18度', '百分之90', '外套', '伞'],
    ];
    for (var i = 0; i < locales.length; i++) {
      final text = await briefingText(
        Words.forLocale(locales[i]),
        now,
        const WeatherReading(temperature: 18, humidity: 90),
        '',
      );
      for (final part in expected[i]) {
        expect(text, contains(part));
      }
    }
    final en = Words.forLocale(locales.first);
    expect(
      await briefingText(
        en,
        DateTime(2026, 1, 1, 12),
        const WeatherReading(temperature: 28, humidity: 50),
        '',
      ),
      allOf(startsWith('Good afternoon'), contains('water')),
    );
    expect(
      await briefingText(en, DateTime(2026, 1, 1, 18), null, ''),
      startsWith('Good evening'),
    );
    expect(
      await briefingText(en, DateTime(2026, 1, 1, 23), null, ' Hello Mom! '),
      allOf(
        contains('restful night'),
        contains('Hello Mom!'),
        contains('unavailable'),
        isNot(contains('degrees')),
      ),
    );
  });

  late SharedPreferences prefs;
  final now = DateTime(2026, 12, 13, 14, 5);
  const en = Words.forLocale(Locale('en'));
  const reading = WeatherReading(temperature: 16, humidity: 88);
  const online = BriefingOptions(
    useLlm: true,
    profileId: 'second',
    greeting: 'Local only',
  );
  final requests = <http.Request>[];
  late AiVoiceEngine engine;
  late String reply;
  late int status;
  setUp(() async {
    requests.clear();
    SharedPreferences.setMockInitialValues({
      'voiceConnection': '{"privacyAccepted":true}',
      'voiceExternalEnabled': true,
      'voiceProfiles': jsonEncode([
        VoiceProfile(id: 'first', name: 'First'),
        VoiceProfile(
          id: 'second',
          name: 'Second',
          personality: 'Warm friend',
          language: 'zh-HK',
          url: 'https://test.invalid/chat',
          model: 'model',
          key: 'test-key',
        ),
      ]),
    });
    preferences.value = prefs = await SharedPreferences.getInstance();
    reply = '{"action":"chat","reply":"午安，氣溫16度，濕度百分之88，記得帶外套。"}';
    status = 200;
    engine = AiVoiceEngine(
      clientFactory: () => MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': reply},
                },
              ],
            }),
          ),
          status,
        );
      }),
    );
  });

  Future<BriefingResult?> prepare(
    BriefingOptions options, {
    WeatherReading? weather = reading,
  }) => prepareBriefing(
    options: options,
    now: now,
    app: en,
    engine: engine,
    current: () => true,
    weather: (_) async => weather,
  );

  test(
    'default and invalid settings stay local, including after migration',
    () async {
      await prefs.setString('briefingGreeting', 'Welcome back');
      expect(
        (await prepare(BriefingOptions.load(prefs)))!.text,
        contains('Welcome back'),
      );
      await prefs.setString(BriefingOptions.key, '{');
      expect(
        (await prepare(BriefingOptions.load(prefs)))!.text,
        contains('Good afternoon'),
      );
      expect(requests, isEmpty);
      expect(dailyVoiceCount, 0);
    },
  );
  test(
    'profile selection uses live facts, shared quota and separate persona',
    () async {
      final result = (await prepare(online))!;
      expect(result.profile?.id, 'second');
      expect(result.language, 'zh-HK');
      expect(result.text, contains('午安'));
      final body = utf8.decode(requests.single.bodyBytes);
      for (final part in [
        '2026-12-13T14:05',
        '16 C',
        '88%',
        'Cantonese',
        'Warm friend',
      ]) {
        expect(body, contains(part));
      }
      expect(body, isNot(contains('Local only')));
      expect(body, isNot(contains('test-key')));
      const custom = BriefingOptions(
        useLlm: true,
        profileId: 'second',
        custom: true,
        persona: 'Gentle coach',
      );
      await custom.save();
      expect(prefs.getString(BriefingOptions.key), isNot(contains('test-key')));
      await prepare(BriefingOptions.load(prefs));
      expect(
        requests.last.body,
        allOf(contains('Gentle coach'), isNot(contains('Warm friend'))),
      );
      expect(findVoiceProfile('second')!.personality, 'Warm friend');
      expect(dailyVoiceCount, 2);
      await prefs.setInt('voiceDailyLimit', 2);
      expect((await prepare(online))!.text, contains('Local only'));
      expect(requests, hasLength(2));
      expect(dailyVoiceCount, 2);
    },
  );
  test('wrong weather readings are never spoken as generated facts', () async {
    reply =
        '{"action":"chat","reply":"Good afternoon. It is 30 degrees with 88 percent humidity."}';
    final fallback = (await prepare(online))!;
    expect(fallback.profile, isNull);
    expect(fallback.text, contains('16 degrees'));
    expect(fallback.text, isNot(contains('30 degrees')));
  });

  test(
    'automatic local weather does not prompt for missing permission',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        calls.add(call.method);
        return {'location': false};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await prefs.setBool('localWeather', true);
      expect(await briefingWeather(prefs), isNull);
      expect(calls, ['permissionStatus']);
    },
  );

  test(
    'no transmission without weather, consent or the selected profile',
    () async {
      expect(
        (await prepare(online, weather: null))!.text,
        contains('unavailable'),
      );
      await prefs.setBool('voiceExternalEnabled', false);
      expect((await prepare(online))!.text, contains('jacket'));
      await prefs.setBool('voiceExternalEnabled', true);
      await prefs.setString('voiceConnection', '{}');
      expect((await prepare(online))!.text, contains('jacket'));
      await prefs.setString('voiceConnection', '{"privacyAccepted":true}');
      await prefs.setString('voiceProfiles', '[]');
      expect((await prepare(online))!.text, contains('jacket'));
      expect(requests, isEmpty);
      expect(dailyVoiceCount, 0);
    },
  );
  test(
    'actions, malformed replies, network failures and rate limits fall back',
    () async {
      reply = '{"action":"trigger_sos","reply":"bad"}';
      expect((await prepare(online))!.text, contains('Local only'));
      reply = 'bad';
      expect((await prepare(online))!.text, contains('Local only'));
      status = 429;
      expect((await prepare(online))!.text, contains('Local only'));
      engine = AiVoiceEngine(
        clientFactory: () =>
            MockClient((_) async => throw http.ClientException('offline')),
      );
      expect((await prepare(online))!.text, contains('Local only'));
      engine = AiVoiceEngine(
        timeout: const Duration(milliseconds: 5),
        clientFactory: () =>
            MockClient((_) => Completer<http.Response>().future),
      );
      expect((await prepare(online))!.text, contains('Local only'));
    },
  );

  testWidgets(
    'drafts stay off disk until Save and preview does not change the check-in',
    (t) async {
      BriefingOptions? draft;
      await t.pumpWidget(
        MaterialApp(
          home: BriefingSettings(
            preview: (_, options) async {
              draft = options;
              return null;
            },
          ),
        ),
      );
      await t.tap(find.byType(Switch).first);
      await t.pumpAndSettle();
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Second').last);
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch).last);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'My own style');
      await t.enterText(find.byType(TextField).last, 'Hello there');
      await t.ensureVisible(find.text('Preview greeting'));
      await t.pumpAndSettle();
      await t.tap(find.text('Preview greeting'));
      await t.pumpAndSettle();
      expect(draft?.persona, 'My own style');
      expect(draft?.profileId, 'second');
      expect(prefs.containsKey(BriefingOptions.key), isFalse);
      expect(CheckInStore(prefs).lastCheckIn, isNull);
      await t.ensureVisible(find.text('Save'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(BriefingOptions.load(prefs).greeting, 'Hello there');
      expect(BriefingOptions.load(prefs).custom, isTrue);
    },
  );

  testWidgets(
    'a check-in on cold launch keeps the caption when startup finishes',
    (t) async {
      final start = DateTime.now();
      final store = CheckInStore(
        prefs,
        now: () => start.subtract(const Duration(minutes: 2)),
      );
      await store.setTimes([start.hour * 60 + start.minute]);
      await store.enable(true);
      await prefs.setBool('localWeather', true);
      final playback = Completer<bool>();
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'permissionStatus') return {'location': false};
        if (call.method == 'speak' &&
            call.arguments['waitForCompletion'] == true) {
          return playback.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        TapCall(
          book: ContactBook(),
          provider: RecordingCalls(),
          showSplash: true,
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text("I'm OK"));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 10));
      expect(find.byType(SpeechSubtitle), findsOneWidget);
      playback.complete(true);
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      expect(find.byType(SpeechSubtitle), findsNothing);
    },
  );

  for (final action in ['confirm', 'hide subtitles', 'mute', 'pause']) {
    testWidgets('real scheduled prompt with slow weather: $action', (t) async {
      var clock = DateTime(2026, 12, 13, 8);
      final store = CheckInStore(prefs, now: () => clock);
      await store.enable(true);
      if (action == 'mute') await prefs.setBool('speech', false);
      if (action == 'hide subtitles') {
        await prefs.setBool('voiceSubtitles', false);
      }
      final playback = Completer<bool>();
      clock = now;
      final data = Completer<WeatherReading?>();
      var loads = 0;
      final speech = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') {
          speech.add(call.arguments['text']);
          if (call.arguments['waitForCompletion'] == true) {
            return playback.future;
          }
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(
            book: ContactBook(),
            board: FakeBoard(),
            provider: RecordingCalls(),
            now: () => clock,
            loadWeather: (_) {
              loads++;
              return data.future;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      speech.clear();
      expect(loads, 0);
      expect(find.text('Close without checking in'), findsNothing);
      expect(find.text('Call SOS'), findsOneWidget);
      await t.tap(find.text("I'm OK"));
      await t.pumpAndSettle();
      expect(find.text("I'm OK"), findsNothing);
      expect(CheckInStore(prefs).lastCheckIn, now);
      expect(loads, action == 'mute' ? 0 : 1);
      if (action == 'pause') {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      data.complete(reading);
      await t.pumpAndSettle();
      if (action == 'confirm' || action == 'hide subtitles') {
        expect(
          speech.single,
          allOf(contains('Good afternoon'), contains('16 degrees')),
        );
      } else {
        expect(speech, isEmpty);
      }
      if (action == 'confirm') {
        expect(find.text('Check-in greeting'), findsOneWidget);
        await t.pump(const Duration(seconds: 35));
        expect(find.text(speech.single), findsOneWidget);
        playback.complete(true);
        await t.pump();
        await t.pump(const Duration(milliseconds: 1900));
        expect(find.byType(SpeechSubtitle), findsOneWidget);
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(SpeechSubtitle), findsNothing);
    });
  }
}
