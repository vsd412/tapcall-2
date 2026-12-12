import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/medication_alert.dart';
import 'package:tapcall_two/medications.dart';

import 'board_test.dart' show FakeBoard, RecordingCalls;

const pill = MedicationReminder(
  id: 'pill',
  name: 'Breakfast pill',
  hour: 8,
  minute: 30,
  dosageNote: 'After breakfast',
  missedAlertMinutes: 15,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bad schedules and history rows do not hide valid records', () async {
    SharedPreferences.setMockInitialValues({
      'medications.v1': [
        '{',
        'null',
        '{}',
        jsonEncode({...pill.toJson(), 'hour': 31}),
        jsonEncode(pill.toJson()),
      ],
      'medicationChecks.v1': [
        '[]',
        '{"status":"bad","id":"pill","name":"Test","day":"2026-11-1"}',
        jsonEncode(
          MedicationEntry(
            'pill',
            'Test',
            '2026-11-1',
            CheckIn.taken,
            DateTime(2026, 11, 1),
          ).toJson(),
        ),
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    final store = Medications(prefs);
    expect(store.skippedInvalidData, isTrue);
    expect(store.reminders.single.id, 'pill');
    expect(store.history.single.status, CheckIn.taken);
    await prefs.setString('medications.v1', 'invalid');
    expect(Medications(prefs).reminders, isEmpty);
  });

  test('daily schedules, snoozes and check-ins survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = Medications(prefs);
    await store.save(pill);
    final morning = DateTime(2026, 11, 1, 8, 30);
    final restart = Medications(prefs);
    final r = restart.reminders.single;
    expect(r.toJson(), pill.toJson());
    expect(restart.due(morning.subtract(const Duration(seconds: 1))), isEmpty);
    expect(restart.due(morning), [r]);
    await restart.checkIn(r, CheckIn.snoozed, morning);
    expect(
      Medications(prefs).due(morning.add(const Duration(minutes: 9))),
      isEmpty,
    );
    final again = morning.add(const Duration(minutes: 10));
    expect(restart.due(again), [r]);
    await restart.checkIn(r, CheckIn.taken, again);
    expect(Medications(prefs).due(again), isEmpty);
    expect(restart.history.map((e) => e.status), [
      CheckIn.taken,
      CheckIn.snoozed,
    ]);
    final tomorrow = DateTime(2026, 11, 2, 8, 30);
    expect(restart.due(tomorrow), [r]);
    await restart.save(r.withEnabled(false));
    expect(restart.due(tomorrow), isEmpty);
    await restart.remove(r.id);
    expect(Medications(prefs).reminders, isEmpty);
    await restart.prune(DateTime(2026, 12, 3));
    expect(Medications(prefs).history, isEmpty);
  });

  test(
    'missed check is claimed once across overlapping ticks, clear and restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance(),
          now = DateTime(2026, 11, 1, 8, 45);
      final store = Medications(prefs);
      await store.save(pill);
      await store.setSms(true);
      int sent = 0;
      Future<void> send(MedicationReminder r) async {
        sent++;
      }

      await store.checkMissed(now.subtract(const Duration(seconds: 1)), send);
      expect(sent, 0);
      await Future.wait([
        store.checkMissed(now, send),
        store.checkMissed(now, send),
      ]);
      expect(store.history.single.status, CheckIn.missed);
      await store.clearHistory(now);
      final restart = Medications(prefs);
      expect(restart.history, isEmpty);
      await restart.checkMissed(now, send);
      expect(sent, 1);
      await restart.checkIn(pill, CheckIn.taken, now);
      await restart.clearHistory(now);
      expect(restart.due(now), isEmpty);
      final tomorrow = now.add(const Duration(days: 1));
      await restart.setSms(false);
      await restart.checkMissed(tomorrow, send);
      expect(restart.history.single.status, CheckIn.missed);
      expect(sent, 1);
      final later = now.add(const Duration(days: 2));
      await restart.checkIn(pill, CheckIn.taken, later);
      await restart.setSms(true);
      await restart.checkMissed(later, send);
      expect(sent, 1);
    },
  );

  testWidgets(
    'foreground alert speaks, accepts stand snooze and simulated Taken',
    (t) async {
      SharedPreferences.setMockInitialValues({'board': 'test', 'lock': false});
      final prefs = await SharedPreferences.getInstance();
      await Medications(prefs).save(
        const MedicationReminder(
          id: 'pill',
          name: 'Breakfast pill',
          hour: 0,
          minute: 0,
          dosageNote: 'After breakfast',
        ),
      );
      final board = FakeBoard(), calls = RecordingCalls(), speech = <String>[];
      final book = ContactBook();
      await book.write([const UtilityItem(Utility.medications)]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') speech.add(call.arguments['text']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: calls, board: board),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(MedicationAlert), findsOneWidget);
      expect(find.text('After breakfast'), findsOneWidget);
      expect(speech.single, contains('Breakfast pill'));
      board.press(2);
      await t.pumpAndSettle();
      expect(find.byType(MedicationAlert), findsNothing);
      expect(Medications(prefs).history.single.status, CheckIn.snoozed);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Medication Reminders'), 250);
      await t.pumpAndSettle();
      await t.tap(find.text('Medication Reminders'));
      await t.pumpAndSettle();
      await t.tap(find.text('Simulate Reminder Now'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remind me in 10 min'));
      await t.pumpAndSettle();
      await t.tap(find.text('Simulate Reminder Now'));
      await t.pumpAndSettle();
      board.press(1);
      await t.pumpAndSettle();
      expect(calls.numbers, isEmpty);
      expect(Medications(prefs).history.first.status, CheckIn.taken);
      expect(speech.last, contains('saved'));
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('0 / 1'), findsOneWidget);
      await t.tap(find.text('Medications'));
      await t.pumpAndSettle();
      expect(speech.last, contains('Next reminder'));
      await t.tap(find.text('Taken'));
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'missed check never sends SMS even with permission and a contact',
    (t) async {
      final now = DateTime(2026, 11, 1, 19);
      final earlier = now.subtract(const Duration(minutes: 16));
      final prefsForTest = <String, Object>{
        'sos': '85212345678',
        'medicationSms': true,
      };
      SharedPreferences.setMockInitialValues(prefsForTest);
      final prefs = await SharedPreferences.getInstance();
      final book = ContactBook();
      await book.write([const Person('Family', '85212345678')]);
      await Medications(prefs).save(
        MedicationReminder(
          id: 'r',
          name: 'Evening walk',
          hour: earlier.hour,
          minute: earlier.minute,
          missedAlertMinutes: 15,
        ),
      );
      final sms = <Object?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'permissionStatus') return {'sms': true};
        if (call.method == 'sendSosSms') sms.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: RecordingCalls(), now: () => now),
        ),
      );
      await t.pumpAndSettle();

      expect(sms, isEmpty);
      expect(Medications(prefs).history.single.status, CheckIn.missed);
      await t.pump(const Duration(seconds: 16));
      expect(sms, isEmpty);
      await t.tap(find.text('Taken'));
      await t.pumpAndSettle();
      expect(Medications(prefs).history.first.status, CheckIn.taken);

      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'resume catches an overdue reminder and a denied SMS permission; checklist rolls over at midnight',
    (t) async {
      var now = DateTime(2026, 11, 1, 8);
      SharedPreferences.setMockInitialValues({
        'medicationSms': true,
        'sos': '85212345678',
      });
      final prefs = await SharedPreferences.getInstance();
      final book = ContactBook();
      await book.write([
        const UtilityItem(Utility.medications),
        const Person('Family', '85212345678'),
      ]);
      await Medications(prefs).save(pill);
      final methods = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        methods.add(call.method);
        if (call.method == 'permissionStatus') return {'sms': false};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: RecordingCalls(), now: () => now),
        ),
      );
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime(2026, 11, 1, 9);
      await t.pump(const Duration(seconds: 16));
      expect(Medications(prefs).history, isEmpty);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byType(MedicationAlert), findsOneWidget);
      expect(Medications(prefs).history.single.status, CheckIn.missed);
      expect(methods, isNot(contains('permissionStatus')));
      expect(methods, isNot(contains('sendSosSms')));
      await t.tap(find.text('Remind me in 10 min'));
      await t.pumpAndSettle();
      await t.tap(find.text('Medications'));
      await t.pumpAndSettle();
      await t.tap(find.text('Taken'));
      await t.pumpAndSettle();
      expect(Medications(prefs).taken(pill, now), isTrue);
      expect(find.text('Taken'), findsNothing);
      now = DateTime(2026, 11, 2, 0, 1);
      await t.pump(const Duration(seconds: 16));
      await t.pumpAndSettle();
      expect(find.text('Taken'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
