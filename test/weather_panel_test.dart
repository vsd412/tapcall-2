import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/ai_voice.dart';
import 'package:tapcall_two/caregiver.dart' show deviceTools;
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/preferences.dart';
import 'package:tapcall_two/warm_reminders.dart';
import 'package:tapcall_two/weather.dart';
import 'package:tapcall_two/words.dart';
import 'calling_test.dart' show TestCalls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const english = Words.forLocale(Locale('en'));
  const rain = WeatherReading(temperature: 18, humidity: 90, sky: Sky.rain);

  test('station icons and location weather codes use separate mappings', () {
    Map station(int value) => {
      'data': [
        {'place': 'Hong Kong Observatory', 'value': value},
      ],
    };
    final hk = parseWeather({
      'temperature': station(20),
      'humidity': station(80),
      'icon': [61],
    }, local: false);
    expect(hk.sky, Sky.overcast);
    for (final (i, word) in ['Overcast', '陰天', '阴天'].indexed) {
      final w = Words.forLocale(locales[i]);
      expect(hk.speech(w), contains(word));
      expect(hk.panel(w), contains(word));
    }
    WeatherReading local(int? code, {int humidity = 78}) => parseWeather({
      'current': {
        'temperature_2m': 20.4,
        'relative_humidity_2m': humidity,
        'weather_code': code,
      },
    }, local: true);
    expect(local(61).sky, Sky.lightRain);
    expect(local(0).sky, Sky.clear);
    expect(local(2).sky, Sky.partlyCloudy);
    expect(local(null).sky, Sky.unknown);
    expect(() => local(1, humidity: 101), throwsFormatException);
  });

  test(
    'time, wet weather and temperature choose distinct rotating tips',
    () async {
      SharedPreferences.setMockInitialValues({});
      preferences.value = await SharedPreferences.getInstance();
      expect(
        [
          5,
          12,
          18,
          22,
        ].map((h) => ReminderGroup.time(DateTime(2026, 12, 13, h))),
        ReminderGroup.values.take(4),
      );
      expect(ReminderGroup.weather(rain), ReminderGroup.wet);
      expect(
        ReminderGroup.weather(
          const WeatherReading(temperature: 18, humidity: 50),
        ),
        ReminderGroup.cold,
      );
      for (final group in ReminderGroup.values) {
        final rotation = ReminderRotation();
        expect(
          List.generate(3, (_) => rotation.next(group, english)).toSet(),
          hasLength(3),
        );
      }
    },
  );

  testWidgets('custom lines save only when submitted and enter the rotation', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = preferences.value = await SharedPreferences.getInstance();
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: ReminderSettings())),
      ),
    );
    await t.tap(find.text('Local presets'));
    await t.pumpAndSettle();
    await t.tap(find.text('Time of day'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Morning'));
    await t.tap(find.text('Morning'));
    await t.pumpAndSettle();
    await t.enterText(
      find.byType(TextField),
      'Hello there!\n\n Enjoy today.\nHello there!',
    );
    expect(prefs.containsKey(ReminderGroup.morning.storage(english)), isFalse);
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    await prefs.reload();
    expect(ReminderGroup.morning.choices(english), [
      'Hello there!',
      'Enjoy today.',
    ]);
    expect(
      ReminderGroup.morning.choices(Words.forLocale(locales[1])),
      hasLength(8),
    );
    final rotation = ReminderRotation();
    final sequence = List.generate(
      10,
      (_) => rotation.next(ReminderGroup.morning, english),
    );
    for (var i = 1; i < sequence.length; i++) {
      expect(sequence[i], isNot(sequence[i - 1]));
    }
  });

  testWidgets('weather refresh is silent, shared, and pauses in background', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'warmReminder.wet.en': ['Bring an umbrella.'],
    });
    final book = ContactBook();
    await book.write([
      const UtilityItem(Utility.weather),
      const UtilityItem(Utility.timeWeather),
    ]);
    final spoken = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'speak') {
        spoken.add(call.arguments['text']);
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    var loads = 0;
    var now = DateTime(2026, 12, 13, 9);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      MaterialApp(
        home: Home(
          book: book,
          provider: TestCalls(),
          now: () => now,
          loadWeather: (_) async {
            loads++;
            if (loads == 3) return null;
            return loads == 1
                ? const WeatherReading(
                    temperature: 21,
                    humidity: 60,
                    sky: Sky.sunny,
                  )
                : rain;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(loads, 1);
    expect(find.text('Sunny · 21 °C · 60%'), findsNWidgets(2));
    const interval = Duration(minutes: 10);
    now = now.add(interval);
    await t.pump(interval);
    await t.pumpAndSettle();
    expect(loads, 2);
    expect(find.text(rain.panel(english)), findsNWidgets(2));
    expect(find.byIcon(Icons.umbrella_outlined), findsNWidgets(2));
    expect(spoken, isEmpty);
    await t.tap(find.text('Time & Weather'));
    await t.pumpAndSettle();
    expect(spoken.single, contains('It is'));
    expect(spoken.single, contains(rain.speech(english)));
    expect(spoken.single, endsWith('Bring an umbrella.'));
    expect(find.text(spoken.single), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.tap(find.text('Weather'));
    await t.pumpAndSettle();
    expect(spoken.last, startsWith(rain.speech(english)));
    expect(spoken.last, isNot(contains('It is')));
    expect(loads, 2);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(interval);
    await t.pump(interval);
    expect(loads, 2);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(loads, 3);
    expect(find.text('Tap to retry'), findsNWidgets(2));
    await t.pump(const Duration(seconds: 30));
    await t.pumpAndSettle();
    expect(loads, 4);
    expect(find.text(rain.panel(english)), findsNWidgets(2));
    expect(spoken, hasLength(2));
  });

  testWidgets('panel feedback follows the active profile and both switches', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'voiceAssistant': true,
      'voiceExternalEnabled': true,
      'voiceConnection': '{"privacyAccepted":true}',
      'voiceActiveProfileId': 'selected',
      'voiceProfiles': jsonEncode([
        {
          'id': 'selected',
          'name': 'Reader',
          'model': 'demo',
          'url': 'https://example.org/chat',
          'key': 'test',
          'personality': 'Calm',
        },
      ]),
      'warmReminder.morning.en': ['Good morning at home.'],
    });
    final book = ContactBook();
    await book.write([const UtilityItem(Utility.time)]);
    final spoken = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'speak') {
        spoken.add(call.arguments['text']);
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    int requests = 0;
    final engine = AiVoiceEngine(
      clientFactory: () => MockClient((req) async {
        requests++;
        expect(req.body, contains('Calm'));
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'action': 'chat',
                    'reply': '[[REPORT]].Enjoy the morning.',
                  }),
                },
              },
            ],
          }),
          200,
        );
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Home(
          book: book,
          provider: TestCalls(),
          voiceEngine: engine,
          now: () => DateTime(2026, 12, 13, 8, 30),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tapTime() async {
      await t.tap(find.text('Time'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
    }

    await tapTime();
    expect(spoken.single, contains('8:30'));
    expect(spoken.single, endsWith('Enjoy the morning.'));
    expect(spoken.single, isNot(contains('..')));
    expect(spoken.single, isNot(contains('REPORT')));
    await preferences.value!.setBool('voiceLlmFeedback', false);
    await tapTime();
    expect(spoken.last, endsWith('Good morning at home.'));
    await preferences.value!.setBool('voiceLlmFeedback', true);
    await preferences.value!.setBool('voiceAssistant', false);
    await tapTime();
    expect(spoken.last, endsWith('Good morning at home.'));
    expect(requests, 1);
  });
  test(
    'personalized tips respect quota and reject actions and invented numbers',
    () async {
      var requests = 0;
      var allow = false;
      var reply = 'Take a quiet break.';
      var action = 'chat';
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          requests++;
          final messages = jsonDecode(r.body)['messages'];
          expect(messages[0]['content'], contains('Gentle reader'));
          expect(messages[1]['content'], contains('Rain'));
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({'action': action, 'reply': reply}),
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      Future<String?> tip() => engine.warmReminder(
        url: 'https://example.org/chat',
        model: 'test',
        key: 'test',
        mode: VoiceEndpointMode.cloud,
        personality: 'Gentle reader',
        words: english,
        now: DateTime(2026, 12, 13, 10),
        weather: rain.speech(english),
        reserveTurn: () async => allow,
      );
      expect(await tip(), isNull);
      expect(requests, 0);
      allow = true;
      expect(await tip(), reply);
      reply = 'It is 50 degrees.';
      expect(await tip(), isNull);
      action = 'trigger_sos';
      reply = 'Calling for help.';
      expect(await tip(), isNull);
    },
  );
}
