import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/care_alerts.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/medications.dart';
import 'package:tapcall_two/medication_card.dart';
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

  for (final oldLayout in [true, false]) {
    testWidgets(
      'page zero is touch-only and scrolls for either legacy layout: $oldLayout',
      (t) async {
        await prefs.setBool('medicationPage', oldLayout);
        await prefs.setString('board', 'stand');
        await prefs.setString('sos', contacts.keys.first);
        final controls = <Object?>[];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(deviceTools, (call) async {
          if (call.method == 'control') controls.add(call.arguments);
          return null;
        });
        final board = FakeBoard(), calls = RecordingCalls();
        final meds = Medications(prefs);
        for (var i = 0; i < 40; i++) {
          await meds.save(
            MedicationReminder(
              id: '$i',
              name: 'Dose $i',
              hour: 13,
              minute: i,
              dosageNote: '1 tablet',
            ),
          );
        }
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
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
        expect(find.text('1 / 1'), findsOneWidget);
        expect(find.text('One'), findsOneWidget);
        expect(find.byType(MedicationCard), findsNothing);
        board.press(254);
        await t.pumpAndSettle();
        expect(find.text('0 · Medications'), findsOneWidget);
        expect(find.text('13:00 · 1 tablet'), findsOneWidget);
        final size = t.getSize(find.byKey(const ValueKey('0')));
        for (final key in [1, 2, 3, 251, 252, 253, 254]) {
          board.press(key);
        }
        await t.pumpAndSettle();
        expect(controls, isEmpty);
        expect(calls.numbers, isEmpty);
        expect(Medications(prefs).history, isEmpty);
        await t.scrollUntilVisible(
          find.text('Dose 39'),
          420,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(t.getSize(find.byKey(const ValueKey('39'))), size);
        await t.tap(find.text('Dose 39'));
        await t.pumpAndSettle();
        expect(Medications(prefs).history.single.id, '39');
        board.loseConnection();
        await t.pump(const Duration(seconds: 16));
        await t.pumpAndSettle();
        expect(find.text('Dose 39').hitTestable(), findsOneWidget);
        board.press(255);
        await t.pumpAndSettle();
        expect(find.text('One'), findsOneWidget);
        board.press(1);
        await t.pumpAndSettle();
        expect(calls.numbers, [contacts.keys.first]);
      },
    );
  }

  testWidgets('an empty list stays left of page one even with no contacts', (
    t,
  ) async {
    await book.write([]);
    await t.pumpWidget(
      MaterialApp(
        home: Home(book: book, provider: RecordingCalls()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('No contacts yet'), findsOneWidget);
    final nextButton = t.getCenter(find.byIcon(Icons.chevron_right));
    await t.timedDrag(
      find.text('No contacts yet'),
      const Offset(220, 0),
      const Duration(seconds: 2),
    );
    await t.pumpAndSettle();
    expect(find.text('No medications to show'), findsOneWidget);
    expect(t.getCenter(find.byIcon(Icons.chevron_right)), nextButton);
    await t.tap(find.byIcon(Icons.chevron_right));
    await t.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
  });
}
