import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/ai_voice.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/main.dart';
import 'package:tapcall_two/words.dart';
import 'package:tapcall_two/caregiver.dart' show deviceTools;
import 'package:tapcall_two/home.dart';
import 'board_test.dart' show FakeBoard, RecordingCalls;
import 'calling_test.dart' show TestCalls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const w = Words.forLocale(Locale('en'));
  test(
    'sends JSON mode request and reads structured multilingual reply',
    () async {
      final engine = AiVoiceEngine(
        clientFactory: () => MockClient((r) async {
          expect(r.url.toString(), defaultVoiceUrl);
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
          'time',
          w,
          key: 'demo',
          fallback: false,
        );
        expect(disabled.action, VoiceAction.chat);
        expect(disabled.reply, isNotEmpty);
      }
    },
  );

  testWidgets('typed SOS waits for confirmation, cancels and dispatches once', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'voiceAssistant': true,
      'sos': '85223456789',
    });
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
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
    await t.tap(find.text('Type a command'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '我摔倒了救命');
    await t.tap(find.text('Run command'));
    await t.pumpAndSettle();
    expect(calls.videoRequests, isEmpty);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.text('SOS canceled.'), findsOneWidget);
    expect(calls.videoRequests, isEmpty);
    await t.tap(find.text('Run command'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start SOS'));
    await t.pumpAndSettle();
    expect(calls.videoRequests, ['85223456789']);
  });
  test(
    'a model cannot substitute another saved name in an explicit command',
    () {
      const people = [Person('Rick', '1'), Person('Ricky', '2')];
      expect(resolveSpokenContact('Call Ricky', 'Rick', people)?.number, '2');
      expect(
        resolveSpokenContact('Please phone Ricky', 'Rick', people),
        isNull,
      );
      expect(
        resolveSpokenContact('Please phone Ricky', 'Mary', people),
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
          expect(call.arguments, 'en-US');
          return 'Call Ricky';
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
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Tap to speak'));
      await t.pumpAndSettle();
      expect(calls.numbers, ['85223456789']);
    },
  );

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
    await t.scrollUntilVisible(find.text('AI Voice Assistant'), 250);
    await t.tap(find.text('AI Voice Assistant'));
    await t.pumpAndSettle();
    await t.tap(find.text('Enable voice assistant'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Simulate Voice Command'));
    await t.tap(find.text('Simulate Voice Command'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '现在几点');
    await t.tap(find.text('Run command'));
    await t.pumpAndSettle();
    expect(find.text('Offline commands'), findsOneWidget);
    expect(find.text(spoken.single), findsOneWidget);
  });
}
