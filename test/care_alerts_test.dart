import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/care_alerts.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/medications.dart';
import 'board_test.dart' show RecordingCalls, FakeBoard;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const contacts = {'85212345678': 'One', '85223456789': 'Two'};
  final now = DateTime(2026, 12, 13, 12);
  const drug = MedicationReminder(
    id: 'a',
    name: 'Example A',
    hour: 8,
    minute: 0,
    dosageNote: '1 tablet',
    missedAlertMinutes: 15,
  );
  late SharedPreferences prefs;
  late CareAlerts alerts;
  late ContactBook book;
  final requests = <Map>[];
  bool permission = false;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    alerts = CareAlerts(prefs, 'medication', contacts);
    book = ContactBook();
    await book.write([
      for (final e in contacts.entries) Person(e.value, e.key),
    ]);
    requests.clear();
    permission = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (c) async {
      if (c.method == 'allowSms') return permission;
      if (c.method == 'sendCareNotice') requests.add(c.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
  });
  testWidgets(
    'separate opt-in, denied permission and simulated alerts stay local',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CareRecipients(alerts: alerts, changed: () {}),
          ),
        ),
      );
      await t.tap(find.text('Caregivers'));
      await t.pumpAndSettle();
      for (final name in contacts.values) {
        await t.tap(find.text(name).last);
        await t.pumpAndSettle();
      }
      expect(alerts.numbers, contacts.keys.toList());
      await expectLater(alerts.setLive(true), throwsStateError);
      expect(alerts.live, isFalse);
      permission = true;
      await alerts.setLive(true);
      await alerts.dispatch('practice', practice: true);
      expect(requests.single['live'], false);
      expect(CareAlerts(prefs, 'checkin', contacts).live, isFalse);
      await alerts.select([contacts.keys.first]);
      expect(alerts.live, isFalse);
    },
  );

  testWidgets(
    'skip claims the dose once and addresses two selected caregivers',
    (t) async {
      await alerts.select([...contacts.keys, ...contacts.keys]);
      permission = true;
      await alerts.setLive(true);
      await Medications(prefs).save(drug);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: RecordingCalls(), now: () => now),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Skip this dose'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 16));
      expect(requests.single['numbers'], contacts.keys.toList());
      expect(requests.single['message'], contains('Example A'));
      expect(requests.single['message'], contains('08:00'));
      expect(requests.single['live'], true);
      final restored = Medications(prefs);
      expect(restored.history.first.status, CheckIn.skipped);
      expect(restored.taken(drug, now), false);
      expect(restored.due(now), isEmpty);
      await restored.clearHistory(now);
      expect(Medications(prefs).due(now), isEmpty);
      expect(restored.due(now.add(const Duration(days: 1))), hasLength(1));
    },
  );

  for (final dedicated in [true, false]) {
    testWidgets(
      'multiple medicines use correct home and stand slots, dedicated=$dedicated',
      (t) async {
        await prefs.setString('board', 'stand');
        final board = FakeBoard();
        final meds = Medications(prefs);
        await meds.setDedicated(dedicated);
        for (var i = 0; i < 5; i++) {
          await meds.save(
            MedicationReminder(
              id: '$i',
              name: 'Dose $i',
              hour: i + 13,
              minute: 0,
              dosageNote: '1 tablet',
            ),
          );
        }
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final calls = RecordingCalls();
        await t.pumpWidget(
          MaterialApp(
            home: Home(
              book: book,
              board: board,
              provider: calls,
              now: () => now,
            ),
          ),
        );
        await t.pumpAndSettle();
        if (dedicated) {
          expect(find.text('Dose 0'), findsNothing);
          board.press(3);
          expect(Medications(prefs).history, isEmpty);
          board.press(255);
          await t.pumpAndSettle();
        }
        expect(find.text('13:00 · 1 tablet'), findsOneWidget);
        board.press(dedicated ? 1 : 3);
        await t.pumpAndSettle();
        await t.tap(find.text('Dose 0'));
        await t.pumpAndSettle();
        expect(Medications(prefs).history.single.id, '0');
        if (!dedicated) {
          board.press(255);
          await t.pumpAndSettle();
        }
        await t.tap(find.text('Dose 1'));
        await t.pumpAndSettle();
        expect(Medications(prefs).history.first.id, '1');
        expect(calls.numbers, isEmpty);
      },
    );
  }
}
