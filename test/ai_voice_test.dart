import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Exercise the installed plugin's optimistic cache and platform write failure.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:tapcall_two/ai_voice.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/main.dart';
import 'package:tapcall_two/words.dart';
import 'package:tapcall_two/weather.dart';
import 'package:tapcall_two/ui_sheets.dart';
import 'package:tapcall_two/caregiver.dart' show deviceTools;
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/voice_sheet.dart';
import 'package:tapcall_two/voice_profiles.dart';
import 'package:tapcall_two/voice_settings.dart';
import 'package:tapcall_two/preferences.dart';
import 'contact_avatar_test.dart' show pixel;
import 'package:tapcall_two/tile_manager.dart';
import 'board_test.dart' show FakeBoard, RecordingCalls;
import 'calling_test.dart' show TestCalls;

class FailedProfileStore extends InMemorySharedPreferencesStore {
  FailedProfileStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String type, String key, Object value) async =>
      key == 'flutter.voiceProfiles' ? false : super.setValue(type, key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const w = Words.forLocale(Locale('en'));
  test(
    'quiet preference writes persist without invalidating appearance',
    () async {
      SharedPreferences.setMockInitialValues({});
      preferences.value = await SharedPreferences.getInstance();
      final before = appearance.value;
      await savePreference('voiceDailyLimit', 12, notify: false);
      expect(preferences.value!.getInt('voiceDailyLimit'), 12);
      expect(appearance.value, before);
    },
  );

  testWidgets(
    'profile avatar round-trips photo and shape and supports icon fallback',
    (t) async {
      final profile = VoiceProfile(
        id: 'photo',
        photo: pixel,
        avatarShape: AvatarShape.roundedSquare,
      );
      final saved = VoiceProfile.read(jsonDecode(jsonEncode(profile)));
      expect(saved.photo, pixel);
      expect(saved.avatarShape, AvatarShape.roundedSquare);
      Future<void> render(VoiceProfile p) => t.pumpWidget(
        MaterialApp(home: Center(child: VoiceProfileAvatar(p, size: 64))),
      );
      await render(saved);
      expect(
        find.descendant(
          of: find.byType(VoiceProfileAvatar),
          matching: find.byType(ClipRRect),
        ),
        findsOneWidget,
      );
      expect(t.getSize(find.byType(Image)), const Size.square(64));
      await render(VoiceProfile.read({'id': 'icon', 'icon': 'book'}));
      expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
    },
  );

  const assistants = [
    UtilityItem(Utility.voiceAssistant),
    UtilityItem(Utility.voiceAssistant, profileId: 'p1'),
    UtilityItem(Utility.voiceAssistant, profileId: 'p2'),
  ];
  Future<void> seedAssistants({String personality = ''}) async {
    SharedPreferences.setMockInitialValues({
      'voiceAssistant': true,
      'voiceConnection': '{"privacyAccepted":true,"externalEnabled":true}',
      'voiceProfiles': jsonEncode([
        VoiceProfile(
          id: 'p1',
          name: 'Reader',
          personality: '  Explain each chapter in a calm and friendly way.  ',
        ),
        VoiceProfile(
          id: 'p2',
          name: 'Guide',
          key: 'demo',
          model: 'model',
          url: 'https://example.org/chat',
          voiceName: 'guide-voice',
          personality: personality,
        ),
      ]),
    });
    preferences.value = await SharedPreferences.getInstance();
  }

  void expectSingleLine(WidgetTester tester, String label) {
    final text = tester.widget<Text>(find.text(label));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  }

  testWidgets('saved assistants show personality and empty fallback', (
    t,
  ) async {
    await seedAssistants();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VoiceSettings(simulate: () {})),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Reader'), 150);
    expectSingleLine(t, 'Explain each chapter in a calm and friendly way.');
    expectSingleLine(t, 'No personality set');
  });
  testWidgets(
    'picker disables existing assistants and adds a distinct profile',
    (t) async {
      await seedAssistants();
      List<HomeItem> board = assistants.take(2).toList();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TileManager(
              items: board,
              busy: false,
              edit: ([_]) {},
              remove: (_) {},
              save: (v) => board = v,
            ),
          ),
        ),
      );
      await t.tap(find.text('Add utility'));
      await t.pumpAndSettle();
      await t.tap(find.text('Voice Assistant').last);
      await t.pumpAndSettle();
      expect(
        find.widgetWithText(SimpleDialog, 'Choose Voice Assistant'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check), findsNWidgets(2));
      expectSingleLine(t, 'Explain each chapter in a calm and friendly way.');
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      expect(board, assistants);
    },
  );
  testWidgets(
    'Home listens on first tap, cancels stale results and uses the tapped profile for time',
    (t) async {
      await seedAssistants(personality: 'Speak warmly.');
      final book = ContactBook();
      await book.write(assistants);
      final first = Completer<Map>();
      var listens = 0, cancels = 0;
      final spoken = <Map>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') {
          return ++listens == 1
              ? await first.future
              : {'text': 'what time is it'};
        }
        if (call.method == 'cancelListening') cancels++;
        if (call.method == 'speak') spoken.add(call.arguments as Map);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((request) async {
          final prompt =
              jsonDecode(request.body)['messages'][0]['content'] as String;
          expect(prompt, contains('Speak warmly.'));
          final time = TimeOfDay.now().format(t.element(find.text('Guide')));
          expect(prompt, contains('Verified current device time: $time'));
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'action': 'tell_time',
                      'reply': 'Good morning, it is $time.',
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
          home: Home(book: book, provider: TestCalls(), voiceEngine: engine),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      expect(listens, 1);
      expect(find.byType(VoiceSheet), findsNothing);
      expect(find.text('Listening…'), findsOneWidget);
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      first.complete({'text': 'help me'});
      await t.pumpAndSettle();
      expect(cancels, 1);
      expect(find.text('Start SOS'), findsNothing);
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      expect(spoken.last['voice'], 'guide-voice');
      expect(spoken.last['text'], startsWith('Good morning'));
      expect(find.text(spoken.last['text']), findsOneWidget);
    },
  );
  testWidgets(
    'master governs saved assistants and protects all external traffic',
    (t) async {
      await seedAssistants(personality: 'Speak like a friendly guide.');
      final prefs = preferences.value!;
      await prefs.setString('voiceActiveProfileId', 'p2');
      await prefs.reload();
      expect(feedbackProfile?.id, 'p2');
      final book = ContactBook();
      await book.write([assistants.last, assistants.first]);
      final queries = ['what time is it', '依家幾點，天氣點樣', 'weather'];
      final prompts = <String>[];
      final spoken = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') return {'text': queries.removeAt(0)};
        if (call.method == 'speak') {
          spoken.add(call.arguments['text']);
          return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((request) async {
          prompts.add(jsonDecode(request.body)['messages'][0]['content']);
          if (prompts.length == 3) return http.Response('', 503);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'action': prompts.length == 1 ? 'tell_time' : 'chat',
                      'reply': prompts.length == 1
                          ? 'Hello from your guide.'
                          : 'Rain today, my friend.',
                    }),
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      const reading = WeatherReading(
        temperature: 20,
        humidity: 80,
        sky: Sky.rain,
      );
      await t.pumpWidget(
        MaterialApp(
          home: Home(
            book: book,
            provider: TestCalls(),
            voiceEngine: engine,
            loadWeather: (_) async => reading,
          ),
        ),
      );
      await t.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await t.tap(find.text('Guide'));
        await t.pumpAndSettle();
        expect(prompts.last, contains('Speak like a friendly guide.'));
        expect(prompts.last, contains('Verified current device time:'));
        expect(
          prompts.last.contains('Verified current weather: Rain.'),
          i != 0,
        );
        expect(
          find.text(i == 2 ? 'Local · Guide' : 'LLM · Guide'),
          findsOneWidget,
        );
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
      }
      expect(spoken, [
        'Hello from your guide.',
        'Rain today, my friend.',
        reading.speech(w),
      ]);
      await prefs.setBool('voiceAssistant', false);
      expect(feedbackProfile, isNull);
      await t.tap(find.text('Guide'));
      await t.pumpAndSettle();
      expect(spoken.last, contains('Enable Voice Assistant'));
      expect(prompts, hasLength(3));
    },
  );

  test(
    'disabled commands block both recognized and model-proposed calls and SOS',
    () async {
      var requests = 0;
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((request) async {
          requests++;
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'action': requests == 1 ? 'trigger_sos' : 'call_contact',
                      'contact_name': 'Family',
                      'reply': 'Starting',
                    }),
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      for (final phrase in [
        'call Family',
        'SOS',
        'tell me a story',
        'hello Family',
      ]) {
        final result = await engine.interpretCandidates(
          [phrase],
          w,
          localCommands: false,
          externalEnabled: true,
          privacyAccepted: true,
          people: const [Person('Family', '85223456789')],
          url: 'https://example.org/chat',
          key: 'demo',
          model: 'model',
        );
        expect(result.intent.action, VoiceAction.chat);
        expect(result.intent.online, false);
        expect(result.intent.reply, contains('Enable Voice Assistant'));
      }
      expect(requests, 0);
    },
  );

  testWidgets(
    'direct turn takes the microphone from hands-free, reports an error and resumes',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'voiceAssistant': true,
        'voiceAlwaysListen': true,
      });
      final book = ContactBook();
      await book.write([const UtilityItem(Utility.voiceAssistant)]);
      final background = Completer<Map>();
      final direct = Completer<Map>();
      var attempts = 0, cancels = 0;
      final spoken = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speaking') return false;
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') {
          attempts++;
          if (attempts == 1) return await background.future;
          if (attempts == 2) return await direct.future;
          return {'error': 'no_match'};
        }
        if (call.method == 'cancelListening') cancels++;
        if (call.method == 'speak') spoken.add(call.arguments['text']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: TestCalls()),
        ),
      );
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 2));
      expect(attempts, 1);
      await t.tap(find.text('Voice Assistant'));
      await t.pumpAndSettle();
      expect(cancels, 1);
      background.complete({'text': 'help me'});
      await t.pump(const Duration(seconds: 3));
      expect(attempts, 2);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Listening…'),
        ),
        findsOneWidget,
      );
      direct.complete({'error': 'network'});
      // Flush the reply without advancing through the subtitle's layout frames
      // and into the next background recognition retry.
      await t.pump();
      await t.pump();
      expect(spoken.last, 'Check your network and try again.');
      expect(find.text(spoken.last), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await t.pump(const Duration(seconds: 2));
      expect(attempts, 3);
    },
  );
  test('wake phrases normalize separators, spacing and duplicates', () {
    const spaced = 'keyword1  /               keyword2';
    expect(parseWakePhrases(spaced), ['keyword1', 'keyword2']);
    expect(formatWakePhrases(spaced), 'keyword1 / keyword2');
    expect(parseWakePhrases('Hi  Guide／HI Guide,二，三、四;五；六\n七//'), [
      'Hi Guide',
      '二',
      '三',
      '四',
      '五',
      '六',
      '七',
    ]);
    const phrases = 'Guide / Guide Two / Helper';
    expect(wakePhraseStatus('Guide Two', phrases, '', w), (
      triggered: true,
      command: '',
    ));
    expect(wakePhraseStatus('Helper, time', phrases, '', w), (
      triggered: true,
      command: 'time',
    ));
  });
  for (final failWrite in [false, true]) {
    testWidgets(
      'migrates a connection and handles editor persistence failure: $failWrite',
      (t) async {
        SharedPreferences.setMockInitialValues({
          'voiceConnection':
              '{"url":"https://old.example.org/chat","key":"old","model":"legacy"}',
        });
        preferences.value = await SharedPreferences.getInstance();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(body: VoiceSettings(simulate: () {})),
          ),
        );
        await t.pumpAndSettle();
        expect(voiceProfiles.single.model, 'legacy');
        final add = find.text('Add AI Assistant');
        await t.scrollUntilVisible(
          add,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.ensureVisible(add);
        await t.pumpAndSettle();
        await t.tap(add);
        await t.pumpAndSettle();
        Future<void> field(String label, String value) async {
          final input = find.widgetWithText(TextFormField, label);
          await t.ensureVisible(input);
          await t.enterText(input, value);
        }

        await field('Name', 'Reader');
        await field('Personality / Instructions', 'Keep replies short.');
        await field('Provider endpoint URL', 'https://example.org/chat');
        await field('Model name', 'reader');
        await field('API Key', 'key');
        FocusManager.instance.primaryFocus?.unfocus();
        await t.pumpAndSettle();
        final save = find.text('Save Profile');
        await t.ensureVisible(save);
        await t.pumpAndSettle();
        final prefs = preferences.value!;
        final active = prefs.getString('voiceActiveProfileId');
        if (failWrite) {
          final previous = SharedPreferencesStorePlatform.instance;
          SharedPreferencesStorePlatform.instance = FailedProfileStore(
            await previous.getAll(),
          );
          addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
        }
        await t.tap(save);
        await t.pumpAndSettle();
        if (failWrite) {
          expect(find.text('Assistant saved.'), findsNothing);
          expect(find.text(w.error), findsOneWidget);
          expect(voiceProfiles.map((p) => p.model), ['legacy']);
          expect(prefs.getString('voiceActiveProfileId'), active);
          return;
        }
        expect(voiceProfiles.map((v) => v.model), ['legacy', 'reader']);
        expect(voiceProfiles.last.personality, 'Keep replies short.');
      },
    );
  }
  testWidgets(
    'hands-free waits for speech, ignores chatter, strips wake word and stops at SOS',
    (t) async {
      final profile = VoiceProfile(
        id: 'p',
        name: 'Guide',
        url: 'https://example.org/chat',
        model: 'model',
        key: 'key',
      );
      SharedPreferences.setMockInitialValues({
        'voiceProfiles': jsonEncode([profile]),
        'voiceAlwaysListen': true,
        'voiceAlwaysListenProfileId': 'p',
        'voiceAssistant': true,
        'voiceExternalEnabled': true,
        'voiceConnection': '{"privacyAccepted":true}',
      });
      preferences.value = await SharedPreferences.getInstance();
      bool speaking = true;
      var listens = 0, requests = 0;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        deviceTools,
        (call) async => switch (call.method) {
          'speaking' => speaking,
          'allowMicrophone' => true,
          'listen' => {
            'text': [
              'The radio is on',
              'Guide, tell a story',
              'SOS',
            ][listens++],
          },
          _ => null,
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          deviceTools,
          null,
        ),
      );
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          requests++;
          expect(jsonDecode(r.body)['messages'][1]['content'], 'tell a story');
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"action":"chat","reply":"Hello"}'},
                },
              ],
            }),
            200,
          );
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VoiceSheet(
              engine: engine,
              people: const [],
              speak: (_, {language, voiceName, pitch, rate, category}) async {},
              weather: (_) async => '',
            ),
          ),
        ),
      );
      Future<void> tick() async {
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
      }

      await t.pumpAndSettle();
      await tick();
      expect(listens, 0);
      speaking = false;
      await tick();
      expect(requests, 0);
      expect(find.text('Waiting for wake phrase...'), findsOneWidget);
      await tick();
      expect(requests, 1);
      await tick();
      expect(find.text('Start SOS'), findsOneWidget);
      await tick();
      expect(listens, 3);
      expect(requests, 1);
    },
  );
  test(
    'external chat needs consent and never enables local commands',
    () async {
      SharedPreferences.setMockInitialValues({
        'voiceExternalEnabled': true,
        'voiceConnection': '{bad',
      });
      final prefs = preferences.value = await SharedPreferences.getInstance();
      expect(externalVoiceEnabled, false);
      expect(voiceCommandsEnabled, false);
      await prefs.setString('voiceConnection', '{"privacyAccepted":true}');
      await prefs.reload();
      expect(externalVoiceEnabled, true);
      expect(prefs.getBool('voiceAssistant'), isNull);
      expect(prefs.getBool('voiceAlwaysListen'), isNull);
      await prefs.setBool('voiceAssistant', false);
      expect(voiceCommandsEnabled, false);
    },
  );

  testWidgets('enabling external chat preserves an explicit local opt-out', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'voiceAssistant': false,
      'voiceConnection': '{"privacyAccepted":true}',
    });
    final prefs = preferences.value = await SharedPreferences.getInstance();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VoiceSettings(simulate: () {})),
      ),
    );
    final toggle = find.widgetWithText(
      SwitchListTile,
      'Enable external LLM (companion chat)',
    );
    await t.scrollUntilVisible(
      toggle,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(toggle);
    await t.tap(toggle);
    await t.pumpAndSettle();
    await prefs.reload();
    expect(externalVoiceEnabled, true);
    expect(prefs.getBool('voiceAssistant'), false);
    expect(voiceCommandsEnabled, false);
  });

  testWidgets('disabling external chat immediately blocks saved endpoint', (
    t,
  ) async {
    final profile = VoiceProfile(
      id: 'p',
      name: 'Reader',
      url: 'https://api.example.org/chat',
      model: 'model',
      key: 'secret',
    );
    SharedPreferences.setMockInitialValues({
      'voiceProfiles': jsonEncode([profile]),
      'voiceActiveProfileId': 'p',
      'voiceAssistant': true,
      'voiceExternalEnabled': true,
      'voiceConnection': jsonEncode({
        'externalEnabled': true,
        'privacyAccepted': true,
      }),
    });
    preferences.value = await SharedPreferences.getInstance();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VoiceSettings(simulate: () {})),
      ),
    );
    final toggle = find.widgetWithText(
      SwitchListTile,
      'Enable external LLM (companion chat)',
    );
    await t.scrollUntilVisible(
      toggle,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(toggle);
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(preferences.value!.getBool('voiceExternalEnabled'), false);
    expect(voiceConnection['externalEnabled'], false);
    expect(voiceProfiles.single.url, profile.url);
    expect(find.text('API Usage Safeguards'), findsOneWidget);

    int requests = 0;
    final engine = AiVoiceEngine(
      clientFactory: () => MockClient((_) async {
        requests++;
        return http.Response('{}', 500);
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoiceSheet(
            engine: engine,
            keyboard: true,
            people: const [],
            speak: (_, {language, voiceName, pitch, rate, category}) async {},
            weather: (_) async => '',
          ),
        ),
      ),
    );
    const phrase = 'Tell me a story';
    await t.enterText(find.byType(TextField), phrase);
    await t.ensureVisible(find.text('Run command'));
    await t.tap(find.text('Run command'));
    await t.pumpAndSettle();
    expect(find.text(engine.offline(phrase, w).reply), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets(
    'profile selection changes speech and prompt, daily cap stops HTTP',
    (t) async {
      final profiles = [
        VoiceProfile(id: 'a', name: 'Reader'),
        VoiceProfile(
          id: 'b',
          name: 'Guide',
          icon: 'book',
          language: 'en-US',
          voiceName: 'voice-b',
          pitch: 1.15,
          rate: .8,
          personality: 'Speak gently.',
          url: 'https://example.org/chat',
          model: 'model',
          key: 'key',
        ),
      ];
      SharedPreferences.setMockInitialValues({
        'voiceProfiles': jsonEncode(profiles),
        'voiceActiveProfileId': 'a',
        'voiceAssistant': true,
        'voiceExternalEnabled': true,
        'voiceConnection': '{"privacyAccepted":true}',
        'voiceDailyLimit': 1,
      });
      preferences.value = await SharedPreferences.getInstance();
      int requests = 0;
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          requests++;
          final prompt = jsonDecode(r.body)['messages'][0]['content'] as String;
          expect(prompt, contains('in this character and tone'));
          expect(prompt, endsWith('"Speak gently."'));
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"action":"chat","reply":"Hello"}'},
                },
              ],
            }),
            200,
          );
        }),
      );
      final spoken = <Object?>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VoiceSheet(
              engine: engine,
              keyboard: true,
              people: const [],
              speak:
                  (text, {language, voiceName, pitch, rate, category}) async {
                    spoken.add([text, language, voiceName, pitch, rate]);
                  },
              weather: (_) async => '',
            ),
          ),
        ),
      );
      await t.tap(find.widgetWithText(ChoiceChip, 'Guide'));
      await t.pumpAndSettle();
      expect(preferences.value!.getString('voiceActiveProfileId'), 'b');
      await t.enterText(find.byType(TextField), 'Tell me a story');
      for (int i = 0; i < 2; i++) {
        await t.ensureVisible(find.text('Run command'));
        await t.ensureVisible(find.text('Run command'));
        await t.tap(find.text('Run command'));
        await t.pumpAndSettle();
      }
      expect(spoken.first, ['Hello', 'en-US', 'voice-b', 1.15, .8]);
      expect(requests, 1);
      expect(dailyVoiceCount, 1);
    },
  );
  test(
    'wake phrase rejects chatter, accepts names and preserves emergencies',
    () {
      expect(filterWakePhrase('Radio news', 'Assistant', 'Guide', w), '');
      expect(
        filterWakePhrase('Guide, tell a story', 'Assistant', 'Guide', w),
        'tell a story',
      );
      expect(filterWakePhrase('助手，幾點', '助手', 'Guide', w), '幾點');
      expect(filterWakePhrase('SOS', 'Assistant', 'Guide', w), 'SOS');
    },
  );
  test(
    'weather and time use verified facts and fall back locally on failure or cap',
    () async {
      var requests = 0, readings = 0;
      var fail = false;
      String? wrongFact;
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          requests++;
          if (fail) return http.Response('', 503);
          final messages = jsonDecode(r.body)['messages'];
          final prompt = messages[0]['content'] as String;
          final weather = messages[1]['content'] == 'weather';
          expect(prompt, contains('Verified current device time: 09:15'));
          expect(prompt.contains('Verified current weather: 22 C'), weather);
          expect(prompt, contains('Be cheerful'));
          final reply = weather ? 'A lovely 22 C today.' : '早上好，现在是 09:15。';
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'choices': [
                  {
                    'message': {
                      'content': jsonEncode({
                        'action': weather ? 'tell_weather' : 'tell_time',
                        'reply': wrongFact ?? reply,
                      }),
                    },
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      Future<VoiceIntent> ask(
        String text, {
        bool external = true,
        bool quota = true,
      }) async => (await engine.interpretCandidates(
        [text],
        w,
        key: 'demo',
        url: 'https://example.org/chat',
        model: 'demo',
        currentTime: '09:15',
        weatherLookup: (_) async {
          readings++;
          return '22 C';
        },
        personality: 'Be cheerful',
        externalEnabled: external,
        privacyAccepted: true,
        reserveTurn: () async => quota,
        fallback: false,
      )).intent;
      expect((await ask('现在几点')).reply, '早上好，现在是 09:15。');
      expect((await ask('weather')).reply, 'A lovely 22 C today.');
      for (final phrase in ['help me', '救命', '不要救命']) {
        expect(
          (await ask(phrase)).action,
          phrase == '不要救命' ? VoiceAction.chat : VoiceAction.triggerSos,
        );
      }
      expect(
        (await ask('weather', quota: false)).action,
        VoiceAction.tellWeather,
      );
      expect((await ask('现在几点', external: false)).action, VoiceAction.tellTime);
      expect(readings, 1);
      expect(requests, 2);
      fail = true;
      for (final (question, action) in [
        ('weather', VoiceAction.tellWeather),
        ('what time is it', VoiceAction.tellTime),
      ]) {
        final intent = await ask(question);
        expect(intent.online, false);
        expect(intent.action, action);
      }
      expect(requests, 4);
      fail = false;
      wrongFact = '依家夜晚 9 點 15 分啦，記得 10 點前早啲休息！';
      final expressive = await ask('现在几点');
      expect(expressive.online, true);
      expect(expressive.reply, wrongFact);
    },
  );
  test(
    'core phrases and cancellations bypass the configured endpoint',
    () async {
      final engine = AiVoiceEngine(
        clientFactory: () => throw StateError('Unexpected HTTP request'),
      );
      for (final group in {
        VoiceAction.callContact: [
          '打个电话给Mary',
          '幫我搵Mary',
          '我想找Mary',
          '視像畀Mary',
          'phone Mary',
          'ring Mary',
          'video call Mary',
          'help me call Mary',
          'i want to call Mary',
          '给妈妈打个电话',
          '叫一下妈妈',
          '搵媽媽',
          '幫我打電話畀媽媽吧',
        ],
        VoiceAction.tellTime: ['几时', '幾多點', '什么时间', 'ＴＩＭＥ？', '报时', '報時'],
        VoiceAction.tellWeather: [
          'hot or cold',
          '气温',
          '落雨',
          'forecast',
          'raining',
          '冷不冷',
          '下不下雨',
          '凍唔凍',
        ],
        VoiceAction.triggerSos: [
          '快救命呀',
          'please help me now',
          'i fell',
          'emergency',
          '救我',
          '我跌親',
          '紧急求助',
        ],
        VoiceAction.chat: [
          "don't call Mary",
          'do not dial Mary',
          'not an emergency',
          '唔好幫手',
          '取消求助',
          '不要打给妈妈',
          '不是紧急求助',
          '唔使打畀媽媽',
          '唔係緊急求助',
        ],
      }.entries) {
        for (final text in group.value) {
          expect(
            (await engine.interpret(
              text,
              w,
              key: 'key',
              url: 'https://example.com',
              model: 'm',
              externalEnabled: true,
              privacyAccepted: true,
              fallback: false,
            )).action,
            group.key,
            reason: text,
          );
        }
      }
      const people = [Person('我的媽媽', '1'), Person('媽媽手機', '1')];
      expect(resolveSpokenContact('幫我打畀媽媽吧', '', people)?.number, '1');
      expect(
        matchVoiceContact('媽媽', [...people, const Person('媽媽家', '2')]),
        isNull,
      );
    },
  );

  test(
    'recognition alternatives recover clean time and saved contact',
    () async {
      const engine = AiVoiceEngine();
      final time = await engine.interpretCandidates(['城塞几点', '现在几点'], w);
      expect(time.matchedText, '现在几点');
      expect(time.intent.action, VoiceAction.tellTime);
      final call = await engine.interpretCandidates(
        ['call Merry', 'please uh call Mary now'],
        w,
        people: const [Person('Mary', '1')],
      );
      expect(call.intent.contactName, 'Mary');
      expect(call.matchedText, 'please uh call Mary now');
    },
  );
  test('questions about a past call cannot trigger dialing', () async {
    const people = [Person('Mary', '1'), Person('媽媽', '2')];
    expect(
      resolveSpokenContact('What time did I call Mary?', 'Mary', people),
      isNull,
    );
    expect(resolveSpokenContact('媽媽昨天打電話來了嗎', '媽媽', people), isNull);
    expect(resolveSpokenContact('我想同媽媽傾偈', '媽媽', people)?.number, '2');
    expect(resolveSpokenContact('Can you call Mary', '', people)?.number, '1');
    expect(
      resolveSpokenContact('I want to talk to Mary', 'Someone', people),
      isNull,
    );
    final answer = await const AiVoiceEngine().interpretCandidates(
      ['What time did I call Mary?'],
      w,
      people: people,
    );
    expect(answer.intent.action, VoiceAction.tellTime);
  });

  test('LAN accepts only local hosts and cloud requires HTTPS', () {
    for (final host in [
      'localhost',
      '127.0.0.1',
      '10.1.2.3',
      '192.168.1.2',
      '172.31.0.1',
      'box.local',
    ]) {
      expect(validVoiceUrl('http://$host/v1', VoiceEndpointMode.lan), isTrue);
      expect(
        validVoiceUrl('http://$host/v1', VoiceEndpointMode.cloud),
        isFalse,
      );
    }
    for (final host in [
      '172.32.0.1',
      '172.15.0.1',
      '192.168.1.999',
      'box.local.example',
      'user@localhost',
      'example.com',
    ]) {
      expect(validVoiceUrl('https://$host/v1', VoiceEndpointMode.lan), isFalse);
    }
  });

  test(
    'connection probe classifies failures and omits an empty LAN key',
    () async {
      for (final status in VoiceConnectionStatus.values) {
        final engine = AiVoiceEngine(
          timeout: const Duration(milliseconds: 30),
          clientFactory: () => MockClient((r) async {
            expect(r.headers.containsKey('Authorization'), isFalse);
            expect(jsonDecode(r.body)['max_tokens'], 32);
            return switch (status) {
              VoiceConnectionStatus.ok => http.Response(
                jsonEncode({
                  'choices': [
                    {
                      'message': {'content': '{"action":"chat","reply":"ok"}'},
                    },
                  ],
                }),
                200,
              ),
              VoiceConnectionStatus.unauthorized => http.Response('', 403),
              VoiceConnectionStatus.badModelOrEndpoint => http.Response(
                '',
                404,
              ),
              VoiceConnectionStatus.rateLimited => http.Response('', 429),
              VoiceConnectionStatus.networkError => throw http.ClientException(
                'offline',
              ),
              VoiceConnectionStatus.timeout =>
                Completer<http.Response>().future,
              VoiceConnectionStatus.invalidFormat => http.Response('{}', 200),
              _ => throw StateError('Unexpected request'),
            };
          }),
        );
        expect(
          (await engine.testConnection(
            mode: VoiceEndpointMode.lan,
            url: status == VoiceConnectionStatus.invalidUrl
                ? 'http://public.example'
                : 'http://localhost',
            model: status == VoiceConnectionStatus.missingConfig ? '' : 'm',
          )).status,
          status,
        );
      }
    },
  );

  testWidgets('speech network error exposes keyboard recovery', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      deviceTools,
      (call) async => switch (call.method) {
        'allowMicrophone' => true,
        'listen' => {'text': null, 'error': 'network'},
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VoiceSheet(
            people: const [],
            speak: (_, {language, voiceName, pitch, rate, category}) async {},
            weather: (_) async => '',
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Tap to speak'));
    await t.pumpAndSettle();
    expect(find.text('Check your network or type below.'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
  test(
    'sends JSON mode request and reads structured multilingual reply',
    () async {
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          expect(
            r.url.toString(),
            'https://api.example.com/v1/chat/completions',
          );
          expect(r.headers['Authorization'], 'Bearer demo');
          final body = jsonDecode(r.body);
          expect(body['model'], 'demo-model');
          expect(body['response_format'], {'type': 'json_object'});
          expect(body['messages'].last['content'], '你好');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': '{"action":"chat","reply":"你好！"}'},
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      expect(
        (await engine.interpret(
          '你好',
          w,
          key: 'demo',
          externalEnabled: true,
          privacyAccepted: true,
          url: 'https://api.example.com/v1/chat/completions',
          model: 'demo-model',
        )).reply,
        '你好！',
      );
    },
  );
  test('offline commands work across the three interface languages', () async {
    const engine = AiVoiceEngine();
    for (final command in ['Call Ricky', '帮我打给Ricky', '致電 Ricky']) {
      final intent = await engine.interpret(command, w);
      expect(intent.action, VoiceAction.callContact);
      expect(intent.contactName, 'Ricky');
    }
    for (final entry in {
      'What time is it?': VoiceAction.tellTime,
      '现在几点': VoiceAction.tellTime,
      '幾點': VoiceAction.tellTime,
      'weather': VoiceAction.tellWeather,
      '外面天气怎么样': VoiceAction.tellWeather,
      '天氣': VoiceAction.tellWeather,
      'SOS': VoiceAction.triggerSos,
      '我摔倒了救命': VoiceAction.triggerSos,
      '幫手': VoiceAction.triggerSos,
      'cancel SOS': VoiceAction.chat,
      'hello': VoiceAction.chat,
    }.entries) {
      expect(
        (await engine.interpret(entry.key, w)).action,
        entry.value,
        reason: entry.key,
      );
    }
  });
  test('ambiguous and unknown names cannot resolve to a number', () {
    const people = [Person('Ricky Chan', '1'), Person('Rick Lee', '2')];
    expect(matchVoiceContact('RICKY', people)?.number, '1');
    expect(matchVoiceContact('Rick', people), isNull);
    expect(matchVoiceContact('Unknown', people), isNull);
    expect(
      matchVoiceContact('Rick', [
        const Person('Rick', '1'),
        const Person('Rick', '2'),
      ]),
      isNull,
    );
  });
  test('rejects otherwise valid JSON exceeding 256 KiB', () async {
    final body = jsonEncode({
      'choices': [
        {
          'message': {
            'content': jsonEncode({'action': 'chat', 'reply': 'online reply'}),
          },
        },
      ],
    });
    final engine = AiVoiceEngine(
      clientFactory: () => MockClient(
        (_) async => http.Response('${' ' * (256 * 1024)}$body', 200),
      ),
    );
    final result = await engine.interpret(
      'hello',
      w,
      key: 'key',
      externalEnabled: true,
      privacyAccepted: true,
      url: 'https://example.org/chat',
      model: 'test',
      fallback: false,
    );
    expect(result.reply, 'Online assistant unavailable. Check voice settings.');
  });

  test('malformed profile rows preserve adjacent profiles', () async {
    SharedPreferences.setMockInitialValues({
      'voiceProfiles': '[{"id":"a"},42,{"id":"bad","photo":"!"},{"id":"b"}]',
    });
    preferences.value = await SharedPreferences.getInstance();
    expect(voiceProfiles.map((p) => p.id), ['a', 'b']);
  });
  test(
    'blank, malformed, unsupported, timed out and failed responses recover',
    () async {
      for (final send in <Future<http.Response> Function(http.Request)>[
        (_) async => http.Response('', 503),
        (_) async => http.Response('{"choices":[]}', 200),
        (_) async =>
            http.Response('{"choices":[{"message":{"content":" "}}]}', 200),
        (_) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '{"action":"dial","reply":"ok"}'},
              },
            ],
          }),
          200,
        ),
        (_) async => throw http.ClientException('offline'),
        (_) => Completer<http.Response>().future,
      ]) {
        final engine = AiVoiceEngine(
          clientFactory: () => MockClient(send),
          timeout: const Duration(milliseconds: 20),
        );
        expect(
          (await engine.interpret('time', w, key: 'demo')).action,
          VoiceAction.tellTime,
        );
        final disabled = await engine.interpret(
          'hello',
          w,
          key: 'demo',
          externalEnabled: true,
          privacyAccepted: true,
          url: 'https://api.example.com/v1/chat/completions',
          model: 'demo',
          fallback: false,
        );
        expect(disabled.action, VoiceAction.chat);
        expect(disabled.reply, isNotEmpty);
      }
    },
  );

  testWidgets(
    'direct SOS waits for confirmation, cancels and dispatches once',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'voiceAssistant': true,
        'sos': '85223456789',
      });
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') return {'text': '我摔倒了救命'};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final book = ContactBook();
      await book.write([
        const UtilityItem(Utility.voiceAssistant),
        const Person('Ricky', '85223456789'),
      ]);
      final calls = TestCalls();
      await t.pumpWidget(TapCall(book: book, provider: calls));
      await t.pumpAndSettle();
      await t.tap(find.text('Voice Assistant'));
      await t.pumpAndSettle();
      expect(calls.videoRequests, isEmpty);
      await t.ensureVisible(find.text('Cancel'));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(calls.videoRequests, isEmpty);
      await t.tap(find.text('Voice Assistant'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Start SOS'));
      await t.tap(find.text('Start SOS'));
      await t.pumpAndSettle();
      expect(calls.videoRequests, ['85223456789']);
    },
  );
  test(
    'a model cannot substitute another saved name in an explicit command',
    () {
      const people = [Person('Rick', '1'), Person('Ricky', '2')];
      expect(resolveSpokenContact('Call Ricky', 'Rick', people)?.number, '2');
      expect(
        resolveSpokenContact('Could you reach Ricky', 'Rick', people),
        isNull,
      );
      expect(
        resolveSpokenContact('Could you reach Ricky', 'Mary', people),
        isNull,
      );
    },
  );

  test(
    'provider configuration uses the chat route and a short non-thinking reply',
    () async {
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          expect(r.url.toString(), 'https://api.deepseek.com/chat/completions');
          final body = jsonDecode(r.body);
          expect(body['model'], 'deepseek-flash');
          expect(body['thinking'], {'type': 'disabled'});
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"action":"chat","reply":"ok"}'},
                },
              ],
            }),
            200,
          );
        }),
      );
      expect(
        (await engine.testConnection(
          url: 'https://api.deepseek.com',
          model: 'deepseek-chat',
          key: 'test',
        )).status,
        VoiceConnectionStatus.ok,
      );
      expect(
        chatEndpoint('https://example.org/v1/'),
        'https://example.org/v1/chat/completions',
      );
      expect(
        chatModel('https://example.org/chat', 'deepseek-chat'),
        'deepseek-chat',
      );
    },
  );

  test('offline daily conversation draws distinct editable replies', () async {
    SharedPreferences.setMockInitialValues({
      'warmReminder.hello.en': ['Welcome!', 'Good to see you.'],
    });
    preferences.value = await SharedPreferences.getInstance();
    const engine = AiVoiceEngine();
    final replies = <String>{};
    for (final message in ['Hello', 'Hi']) {
      replies.add(
        (await engine.interpretCandidates([message], w)).intent.reply,
      );
    }
    expect(replies, {'Welcome!', 'Good to see you.'});
    expect(
      engine.offline('多謝', Words.forLocale(locales[1])).reply,
      isNot(contains('SOS')),
    );
    expect(
      engine.offline('你好吗', Words.forLocale(locales[2])).reply,
      isNot(contains('SOS')),
    );
  });

  testWidgets(
    'ordinary voice call uses only a saved number with LLM disabled',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'voiceAssistant': true,
        'voiceExternalEnabled': false,
      });
      final book = ContactBook();
      await book.write([
        const Person('媽媽', '85223456789'),
        const UtilityItem(Utility.voiceAssistant),
      ]);
      final video = TestCalls();
      final messenger = t.binding.defaultBinaryMessenger;
      final dialed = <String>[];
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') return {'text': '打電話畀媽媽'};
        if (call.method == 'phoneCall') {
          dialed.add(call.arguments['number']);
          return 'opened';
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(TapCall(book: book, provider: video));
      await t.pumpAndSettle();
      await t.tap(find.text('Voice Assistant'));
      await t.pumpAndSettle();
      expect(dialed, ['85223456789']);
      expect(video.videoRequests, isEmpty);
      expect(
        resolveSpokenContact('please talk to Mom', '999', const [
          Person('Mom', '1'),
        ]),
        isNull,
      );
      expect(
        resolveSpokenContact('I like Mom', 'Mom', const [Person('Mom', '1')]),
        isNull,
      );
    },
  );

  testWidgets(
    'stand opens assistant and final microphone result calls a saved contact',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'board': 'test',
        'voiceAssistant': true,
      });
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Object? listenLanguage;
      final book = ContactBook(), board = FakeBoard(), calls = RecordingCalls();
      await book.write([
        const Person('Ricky', '85223456789'),
        const UtilityItem(Utility.voiceAssistant),
      ]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') {
          listenLanguage = call.arguments;
          return {
            'text': 'Video call Vicky',
            'candidates': ['Video call Vicky', 'Video call Ricky'],
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: calls, board: board),
        ),
      );
      await t.pumpAndSettle();
      board.press(2);
      await t.pump();
      await t.pumpAndSettle();
      expect(find.byType(VoiceSheet), findsNothing);
      expect(listenLanguage, {
        'language': 'en-US',
        'extended': false,
        'speed': 'balanced',
      });
      expect(calls.numbers, ['85223456789']);
    },
  );

  testWidgets(
    'Local replies follow app language until the caregiver selects a language',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'voiceAssistant': true,
        'language': 3,
      });
      final spoken = <Map>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') return {'text': '依家幾點'};
        if (call.method == 'speak') spoken.add(call.arguments as Map);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final book = ContactBook();
      await book.write([const UtilityItem(Utility.voiceAssistant)]);
      await t.pumpWidget(TapCall(book: book, provider: TestCalls()));
      await t.pumpAndSettle();
      await t.tap(find.text('语音助手'));
      await t.pumpAndSettle();
      expect(spoken.last['language'], 'zh-CN');
      expect(spoken.last['forceLanguage'], true);
      expect(spoken.last['text'], startsWith('现在'));
      await preferences.value!.setString('voiceLanguage', 'en-US');
      await t.tap(find.text('语音助手'));
      await t.pumpAndSettle();
      expect(spoken.last['language'], 'en-US');
    },
  );
  for (final (label, value) in [('Fast', 'fast'), ('Slower', 'patient')]) {
    testWidgets('feedback categories and $label response speed reach Home', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'voiceAssistant': true,
      });
      final book = ContactBook();
      await book.write([
        const UtilityItem(Utility.voiceAssistant),
        const Person('Family', '85212345678'),
        const UtilityItem(Utility.weather),
        const UtilityItem(Utility.time),
      ]);
      final spoken = <Map>[];
      final listens = <Map>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') {
          listens.add(call.arguments as Map);
          return {'text': 'what time is it'};
        }
        if (call.method == 'speak') spoken.add(call.arguments as Map);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(TapCall(book: book, provider: TestCalls()));
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      Future<void> back() async {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }

      await tap(find.byTooltip('Settings'));
      await tap(find.text('Voice Assistant'));
      await tap(find.text('Customize spoken items'));
      await tap(find.text('Page switching'));
      await back();
      expect(find.text('Voice Assistant'), findsOneWidget);
      expect(find.text('3 of 4 on'), findsOneWidget);
      await tap(find.text(label));
      expect(preferences.value!.getString('voiceResponseSpeed'), value);
      await back();
      await back();
      spoken.clear();
      await tap(find.byIcon(Icons.chevron_right));
      expect(find.text('2 / 2'), findsOneWidget);
      expect(spoken, isEmpty);
      await tap(find.text('Time'));
      expect(spoken.last['clock'], true);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await tap(find.byIcon(Icons.chevron_left));
      await tap(find.text('Voice Assistant'));
      expect(listens.single['speed'], value);
      await tap(find.text('Family'));
      expect(spoken.any((v) => v['text'] == 'Calling Family'), false);
    });
  }
  testWidgets('caregiver enables offline simulation and gets a spoken reply', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'lock': false});
    final spoken = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'speak') spoken.add(call.arguments['text']);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    await t.pumpWidget(TapCall(book: ContactBook(), provider: TestCalls()));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.text('LLM AI Assistant'), findsNothing);
    await t.scrollUntilVisible(find.text('Voice Assistant'), 250);
    await t.tap(find.text('Voice Assistant'));
    await t.pumpAndSettle();
    // The LLM submenu sits under the master switch.
    final spokenTop = t.getTopLeft(find.text('Spoken feedback')).dy;
    final aiTile = find.text('LLM AI Assistant');
    await t.scrollUntilVisible(aiTile, 250);
    await t.ensureVisible(aiTile);
    await t.pumpAndSettle();
    expect(t.getTopLeft(aiTile).dy, lessThan(spokenTop));
    // Advanced Settings (with hands-free always-listening) lives in Voice Assistant, collapsed by default.
    final advanced = find.text('Advanced Settings');
    await t.scrollUntilVisible(advanced, 250);
    await t.ensureVisible(advanced);
    await t.pumpAndSettle();
    expect(find.text('System speech recognition'), findsNothing);
    await t.tap(advanced);
    await t.pumpAndSettle();
    expect(find.text('System speech recognition'), findsOneWidget);
    final field = find.widgetWithText(
      TextFormField,
      'Wake phrases (separate with /)',
    );
    await t.ensureVisible(field);
    await t.enterText(field, 'One ／  Two / one /');
    await t.pump();
    expect(find.widgetWithText(Chip, 'Two'), findsOneWidget);
    final controller = t.widget<TextFormField>(field).controller!;
    expect(controller.text, 'One ／  Two / one /');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(preferences.value!.getString('voiceWakeWord'), 'One / Two');
    expect(controller.text, 'One / Two');
    await t.enterText(field, 'Two,\n Three');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pump();
    expect(controller.text, 'Two / Three');
    // Navigate to nested AI Assistant and back to Voice Assistant.
    await t.scrollUntilVisible(
      aiTile,
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(aiTile);
    await t.pumpAndSettle();
    await t.tap(aiTile);
    await t.pumpAndSettle();
    expect(find.text('Privacy and your provider'), findsOneWidget);
    final external = find.widgetWithText(
      SwitchListTile,
      'Enable external LLM (companion chat)',
    );
    await t.scrollUntilVisible(
      external,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(t.widget<SwitchListTile>(external).onChanged, isNull);
    await t.ensureVisible(find.byType(CheckboxListTile));
    await t.pumpAndSettle();
    await t.tap(find.byType(CheckboxListTile));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(external).onChanged, isNotNull);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Voice Assistant'), findsOneWidget);
    // Enable built-in local voice commands and simulate a command right from Voice Assistant.
    final enableCmd = find.text('Enable Voice Assistant');
    await t.scrollUntilVisible(
      enableCmd,
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(enableCmd);
    await t.pumpAndSettle();
    await t.tap(enableCmd);
    await t.pumpAndSettle();
    final simulate = find.text('Simulate Voice Command');
    await t.scrollUntilVisible(
      simulate,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(simulate);
    await t.pumpAndSettle();
    await t.tap(simulate);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '现在几点');
    await t.ensureVisible(find.text('Run command'));
    await t.tap(find.text('Run command'));
    await t.pumpAndSettle();
    expect(find.text('Local reply'), findsOneWidget);
    expect(find.text(spoken.single), findsOneWidget);
  });

  for (final subtitles in [true, false]) {
    testWidgets('two-stage Home listening with subtitles $subtitles', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'voiceAssistant': true,
        'voiceAlwaysListen': true,
        'voiceSubtitles': subtitles,
      });
      var promptSpeaking = false;
      final extended = <bool>[];
      final spoken = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speaking') return promptSpeaking;
        if (call.method == 'allowMicrophone') return true;
        if (call.method == 'listen') {
          extended.add(call.arguments['extended'] as bool);
          return {
            'candidates': extended.length == 1
                ? ['a system', 'Assistant']
                : ['what time is it'],
          };
        }
        if (call.method == 'speak') spoken.add(call.arguments['text']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(TapCall(book: ContactBook(), provider: TestCalls()));
      await t.pumpAndSettle();
      final pause = find.byTooltip('Pause hands-free listening');
      expect(
        find.descendant(of: find.byType(AppBar), matching: pause),
        findsOneWidget,
      );
      expect(find.textContaining('Hands-free on'), findsNothing);
      await t.tap(pause);
      await t.pump();
      await t.tap(find.byTooltip('Resume hands-free listening'));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(extended, [false]);
      expect(spoken.last, 'Listening');
      expect(find.text('Speak…'), findsOneWidget);
      expect(
        find.text('Listening, go ahead…'),
        subtitles ? findsOneWidget : findsNothing,
      );
      promptSpeaking = true;
      await t.pump(const Duration(milliseconds: 150));
      expect(extended, [false]);
      promptSpeaking = false;
      await t.pump(const Duration(milliseconds: 150));
      await t.pump();
      expect(extended, [false, true]);
      expect(spoken.last, matches(RegExp(r'\d+:\d\d')));
      expect(find.text('Speak…'), findsNothing);
      expect(
        find.text('You said: what time is it'),
        subtitles ? findsOneWidget : findsNothing,
      );
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('typing the daily turn limit saves numbers including zero', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    preferences.value = await SharedPreferences.getInstance();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VoiceSettings(simulate: () {})),
      ),
    );
    final field = find.widgetWithText(
      TextFormField,
      'Daily external turn limit',
    );
    await t.scrollUntilVisible(
      field,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    for (final limit in [47, 0]) {
      await t.enterText(field, '$limit');
      if (limit == 0) {
        FocusManager.instance.primaryFocus!.unfocus();
      } else {
        await t.testTextInput.receiveAction(TextInputAction.done);
      }
      await t.pump();
      expect(preferences.value!.getInt('voiceDailyLimit'), limit);
    }
  });

  testWidgets('a full-height sheet is capped and blurs the backdrop', (
    t,
  ) async {
    const key = Key('sheet-content');
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTapCallSheet<void>(
              context: context,
              builder: (_) => const SizedBox.expand(key: key),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsOneWidget);
    addTearDown(t.view.resetViewInsets);
    t.view.viewInsets = const FakeViewPadding(bottom: 200);
    await t.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsOneWidget);
    final height = t.getSize(find.byType(Navigator)).height;
    expect(
      t.getTopLeft(find.byKey(key)).dy,
      greaterThanOrEqualTo(height * 0.22 - 0.01),
    );
  });

  test('custom voice tone presets save, list, and delete cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    preferences.value = await SharedPreferences.getInstance();
    expect(allTonePresets.length, builtInTonePresets.length);
    const custom = VoiceTonePreset(
      id: 'tone_custom_1',
      name: 'Grandma Slow',
      pitch: 0.90,
      rate: 0.75,
    );
    await saveCustomTonePreset(custom);
    expect(findTonePreset('tone_custom_1')?.name, 'Grandma Slow');
    customTonePresets.clear();
    allTonePresets.clear();
    expect(customTonePresets.single.id, custom.id);
    expect(allTonePresets.last.id, custom.id);
    await savePreference('voiceConnection', '{"externalEnabled":true}');
    voiceConnection.clear();
    expect(voiceConnection['externalEnabled'], true);
    await savePreference('voiceConnection', '{"externalEnabled":false}');
    expect(voiceConnection['externalEnabled'], false);
    await applySpokenTonePreset(custom);
    expect(preferences.value!.getString('voiceToneId'), 'tone_custom_1');
    expect(preferences.value!.getDouble('voiceRate'), 0.75);
    await deleteCustomTonePreset('tone_custom_1');
    expect(findTonePreset('tone_custom_1'), isNull);
    expect(preferences.value!.getString('voiceToneId'), 'preset_clear');
  });
}
