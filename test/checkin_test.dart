import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/checkin.dart';
import 'package:tapcall_two/checkin_prompt.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';

import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;
  late SharedPreferences prefs;
  late CheckInStore store;
  setUp(() async {
    now = DateTime.now().subtract(const Duration(days: 3));
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = CheckInStore(prefs, now: () => now);
  });

  test('invalid data cannot block loading or discard valid rows', () async {
    await prefs.setString('checkin.window.v1', '{');
    expect(CheckInStore(prefs).history, isEmpty);
    await prefs.setString(
      'checkin.window.v1',
      '{"source":"unknown","history":[null,[],["bad","prompt"],["2026-12-01","checkin"]]}',
    );
    expect(CheckInStore(prefs).history.single.event, CheckInEvent.checkin);
  });

  test('practice timeout leaves regular monitoring armed', () async {
    await store.enable(true);
    await store.setNotify(true);
    final due = store.deadline;
    await store.startPrompt(simulate: true);
    now = now.add(const Duration(minutes: 15));
    final logs = <bool>[];
    await store.escalate((demo) async => logs.add(demo));
    expect(logs, [true]);
    expect(CheckInStore(prefs).deadline!.isAtSameMomentAs(due!), true);
    now = now.add(const Duration(days: 1));
    await store.enable(false);
    await store.enable(true);
    expect(store.deadline, now.add(const Duration(hours: 12)));
  });

  test('threshold, grace and passive resets survive reload', () async {
    expect(store.enabled, false);
    expect(store.notifySms, false);
    expect(store.inactivityHours, 12);
    expect(store.promptGraceMinutes, 15);
    await store.enable(true);
    for (final source in ActivitySource.values) {
      now = now.add(const Duration(hours: 11, minutes: 59));
      await store.startPrompt();
      expect(store.promptAt, isNull);
      now = now.add(const Duration(minutes: 1));
      await store.startPrompt();
      expect(store.promptAt, now);
      await store.activity(source);
      store = CheckInStore(prefs, now: () => now);
      expect(store.promptAt, isNull);
      expect(store.lastActivitySource, source);
      expect(store.lastActivityAt!.isAtSameMomentAs(now), true);
      expect(store.alertSentForWindow, false);
    }
  });

  test(
    'only one escalation per window across competing ticks and restarts',
    () async {
      await store.enable(true);
      await store.setNotify(true);
      await store.setGrace(5);
      await store.setHours(6);
      var sends = 0;
      Future<void> send(bool demo) async {
        expect(demo, false);
        sends++;
      }

      for (var expected = 1; expected <= 2; expected++) {
        await store.activity(ActivitySource.motion);
        now = now.add(const Duration(hours: 6));
        await store.startPrompt();
        now = now.add(const Duration(minutes: 4));
        await store.escalate(send);
        expect(sends, expected - 1);
        now = now.add(const Duration(minutes: 1));
        await Future.wait([store.escalate(send), store.escalate(send)]);
        store = CheckInStore(prefs, now: () => now);
        await store.startPrompt();
        await store.escalate(send);
        expect(store.deadline, isNull);
        expect(sends, expected);
        expect(
          store.history.where((e) => e.event == CheckInEvent.inactivityAlert),
          hasLength(expected),
        );
      }
    },
  );

  test('history keeps the 30-day boundary and prunes on reload', () async {
    await store.activity(ActivitySource.checkin);
    now = now.add(const Duration(days: 30));
    await store.startPrompt(simulate: true);
    expect(store.history, hasLength(2));
    now = now.add(const Duration(seconds: 1));
    store = CheckInStore(prefs, now: () => now);
    await store.prune();
    expect(CheckInStore(prefs).history.single.event, CheckInEvent.prompt);
    await store.clearHistory();
    expect(CheckInStore(prefs).history, isEmpty);
    expect(store.promptAt, isNotNull);
  });

  testWidgets(
    'PIR stays disabled and slot one checks in on the tile and prompt',
    (t) async {
      final board = FakeBoard();
      final book = ContactBook();
      await book.write([const UtilityItem(Utility.checkIn)]);
      await prefs.setString('board', 'stand');
      await prefs.setBool('lock', false);
      // Start the saved prompt within its grace period.
      final live = CheckInStore(prefs);
      await live.activity(ActivitySource.touch);
      await live.startPrompt(simulate: true);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, board: board, provider: RecordingCalls()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsOneWidget);
      expect(board.onMotion, isNull);
      expect(CheckInStore(prefs).lastActivitySource, ActivitySource.touch);
      board.press(1);
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsNothing);
      expect(CheckInStore(prefs).lastActivitySource, ActivitySource.checkin);
      expect(find.textContaining('Checked in ·'), findsOneWidget);
      final count = CheckInStore(prefs).history.length;
      board.press(1);
      await t.pumpAndSettle();
      expect(find.textContaining('Checked in ·'), findsOneWidget);
      expect(CheckInStore(prefs).history.length, count + 1);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(CheckInStore(prefs).lastActivitySource, ActivitySource.touch);
      await t.scrollUntilVisible(find.text('Daily Check-In'), 250);
      await t.tap(find.text('Daily Check-In'));
      await t.pumpAndSettle();
      await t.tap(find.text('Simulate Inactivity Prompt'));
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsOneWidget);
      board.press(1);
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsNothing);
      expect(CheckInStore(prefs).lastActivitySource, ActivitySource.checkin);
    },
  );

  testWidgets(
    'an overdue window opens a spoken prompt and Call SOS uses the configured contact',
    (t) async {
      const person = Person('Family', '85212345678');
      final book = ContactBook();
      await book.write([person]);
      await prefs.setString('sos', person.number);
      await store.enable(true);
      await store.activity(ActivitySource.touch);
      final calls = RecordingCalls();
      final spoken = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') {
          spoken.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: calls),
        ),
      );
      await t.pumpAndSettle();
      expect(spoken.single, contains('doing okay'));
      expect(CheckInStore(prefs).alertSentForWindow, false);
      await t.tap(find.text('Call SOS'));
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsNothing);
      expect(calls.numbers, [person.number]);
      expect(CheckInStore(prefs).lastActivitySource, ActivitySource.call);
    },
  );

  for (final allowed in [true, false]) {
    testWidgets(
      'resume catches up with expired grace, SMS permission $allowed',
      (t) async {
        const person = Person('Family', '85212345678');
        final book = ContactBook();
        await book.write([person]);
        await prefs.setString('sos', person.number);
        await store.enable(true);
        await store.setNotify(true);
        now = now.add(const Duration(hours: 12));
        await store.startPrompt();
        final sent = <Object?>[];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(deviceTools, (call) async {
          if (call.method == 'permissionStatus') return {'sms': allowed};
          if (call.method == 'sendSosSms') sent.add(call.arguments);
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(deviceTools, null),
        );
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await t.pumpWidget(
          MaterialApp(
            home: Home(book: book, provider: RecordingCalls()),
          ),
        );
        await t.pumpAndSettle();
        expect(CheckInStore(prefs).promptAt, isNotNull);
        for (var i = 0; i < 2; i++) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpAndSettle();
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        }
        expect(CheckInStore(prefs).alertSentForWindow, true);
        expect(sent, isEmpty);
      },
    );
  }
}
