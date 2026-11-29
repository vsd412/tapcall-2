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
      final text = await briefingText(Words.forLocale(locales[i]), now, (
        temperature: 18,
        humidity: 90,
      ), '');
      for (final part in expected[i]) {
        expect(text, contains(part));
      }
    }
    final en = Words.forLocale(locales.first);
    expect(
      await briefingText(en, DateTime(2026, 1, 1, 12), (
        temperature: 28,
        humidity: 50,
      ), ''),
      allOf(startsWith('Good afternoon'), contains('water')),
    );
    expect(
      await briefingText(en, DateTime(2026, 1, 1, 18), null, ''),
      startsWith('Good evening'),
    );
    expect(
      await briefingText(en, now, null, '  Hello Mom!  '),
      allOf(
        startsWith('Hello Mom!'),
        contains('Monday'),
        contains('Weather is unavailable'),
      ),
    );
  });

  test('morning window and opt-in survive a preferences reload', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(2026, 11, 30, hour, minute);
    expect(await claimMorning(prefs, at(6)), isFalse);
    await prefs.setBool('briefingAuto', true);
    expect(await claimMorning(prefs, at(5, 59)), isFalse);
    expect(await claimMorning(prefs, at(12)), isFalse);
    expect(await claimMorning(prefs, at(6)), isTrue);
    await prefs.reload();
    expect(await claimMorning(prefs, at(11, 59)), isFalse);
    expect(await claimMorning(prefs, DateTime(2026, 12, 1, 11, 59)), isTrue);
  });

  testWidgets(
    'home, stand and morning resume deliver single offline briefings',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'board': 'test',
        'localWeather': true,
        'briefingGreeting': 'Hello Mom!',
        'briefingAuto': true,
      });
      final book = ContactBook();
      await book.write([
        const UtilityItem(Utility.time),
        const UtilityItem(Utility.morningBriefing),
      ]);
      final messages = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') {
          messages.add(call.arguments['text'] as String);
          expect(call.arguments['translations'], hasLength(3));
        }
        return null; // Approximate location unavailable.
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final board = FakeBoard();
      var now = DateTime(2026, 11, 30, 8);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(
            book: book,
            provider: RecordingCalls(),
            board: board,
            now: () => now,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(messages, hasLength(1));
      expect(
        messages.single,
        allOf(startsWith('Hello Mom!'), contains('Weather is unavailable')),
      );
      expect(find.text(messages.single), findsOneWidget);
      Future<void> resume() async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
      }

      await resume();
      expect(messages, hasLength(1));
      now = now.add(const Duration(days: 1));
      await resume();
      expect(messages, hasLength(2));
      await t.tap(find.text('Morning Briefing'));
      await t.pumpAndSettle();
      board.press(2);
      await t.pumpAndSettle();
      expect(messages, hasLength(4));
    },
  );
  testWidgets('caregiver can save a greeting, enable mornings and preview', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'lock': false,
      'localWeather': true,
    });
    final messenger = t.binding.defaultBinaryMessenger;
    final spoken = <String>[];
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'speak') spoken.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      TapCall(book: ContactBook(), provider: RecordingCalls()),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Morning Briefing'), 300);
    await t.tap(find.text('Morning Briefing'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), 'Hello Dad!');
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    await t.tap(find.text('Play Briefing Now'));
    await t.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('briefingAuto'), isTrue);
    expect(prefs.getString('briefingGreeting'), 'Hello Dad!');
    expect(prefs.getString('briefingDay'), isNull);
    expect(spoken.single, startsWith('Hello Dad!'));
  });
}
