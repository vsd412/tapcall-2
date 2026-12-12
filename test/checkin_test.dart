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
  late SharedPreferences prefs;
  late DateTime now;
  late CheckInStore store;
  setUp(() async {
    now = DateTime(2026, 12, 13, 8);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = CheckInStore(prefs, now: () => now);
  });
  test('invalid rows cannot block startup or arm stale alerts', () async {
    await prefs.setString('checkin.window.v1', '{');
    expect(CheckInStore(prefs).enabled, isFalse);
    await prefs.setString(
      'checkin.window.v1',
      '{"history":[null,[],["bad","prompt"],["2026-12-01","checkin"]]}',
    );
    expect(CheckInStore(prefs).history.single.event, CheckInEvent.checkin);
  });
  test(
    'multiple local slots, preview and dismiss do not change deadline',
    () async {
      expect(store.hours, 24);
      await store.setTimes([18 * 60, 540, 540]);
      await store.enable(true);
      final deadline = store.timeoutAt;
      expect(deadline, DateTime(2026, 12, 14, 8));
      store.practice();
      await store.respond(true);
      expect(store.lastCheckIn, isNull);
      now = DateTime(2026, 12, 13, 9);
      await store.tick();
      expect(store.promptAt, now);
      expect(store.nextPrompt, DateTime(2026, 12, 13, 18));
      await store.respond(false);
      expect(store.timeoutAt, deadline);
      now = DateTime(2026, 12, 13, 18, 2);
      await store.tick();
      store = CheckInStore(prefs, now: () => now);
      await store.respond(true);
      expect(store.lastCheckIn, now);
      expect(store.timeoutAt, now.add(const Duration(hours: 24)));
      expect(store.nextPrompt, DateTime(2026, 12, 14, 9));
    },
  );
  test('overdue without prompt, restart, clear and rearm', () async {
    await store.enable(true);
    await store.setHours(1);
    await store.setTimes([600]);
    now = now.add(const Duration(hours: 1));
    await Future.wait([store.tick(), store.tick()]);
    expect(store.promptAt, isNull);
    expect(store.history.single.event, CheckInEvent.timeout);
    await store.clearHistory();
    store = CheckInStore(prefs, now: () => now);
    await store.tick();
    expect(store.history, isEmpty);
    expect(store.alertSentForWindow, isTrue);
    now = now.add(const Duration(hours: 1));
    await store.tick();
    await store.respond(true);
    expect(store.alertSentForWindow, isFalse);
    now = now.add(const Duration(days: 31));
    await store.prune();
    expect(store.history, isEmpty);
    await store.enable(false);
    expect(store.timeoutAt, isNull);
  });
  test(
    'legacy care cards release their slots without moving other items out of order',
    () async {
      await prefs.setStringList('homeTiles.v1', [
        '{"utility":"checkIn"}',
        '{"utility":"time"}',
        '{"utility":"medications"}',
        '{"utility":"sos"}',
      ]);
      expect(await ContactBook().read(), [
        const UtilityItem(Utility.time),
        const UtilityItem(Utility.sos),
      ]);
      expect(prefs.getStringList('homeTiles.v1'), hasLength(2));
    },
  );
  testWidgets(
    'touch cannot reset timeout. Resume shows scheduled prompt, stand confirms',
    (t) async {
      final board = FakeBoard();
      await prefs.setString('board', 'saved');
      await store.enable(true);
      final book = ContactBook();
      await book.write([const UtilityItem(Utility.time)]);
      final alarms = <Map>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (c) async {
        if (c.method == 'scheduleCareTimeout') alarms.add(c.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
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
      expect(board.onMotion, isNull);
      now = now.add(const Duration(minutes: 30));
      await t.tap(find.text('Time'));
      await t.pumpAndSettle();
      expect(CheckInStore(prefs).timeoutAt, store.timeoutAt);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(hours: 1));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsOneWidget);
      board.press(1);
      await t.pumpAndSettle();
      expect(find.byType(CheckInPrompt), findsNothing);
      expect(CheckInStore(prefs).lastCheckIn, now);
      expect(
        alarms.last['deadline'],
        now.add(const Duration(hours: 24)).millisecondsSinceEpoch,
      );
      expect(alarms.last['live'], false);
    },
  );
  testWidgets('real prompt still invokes configured SOS without confirming', (
    t,
  ) async {
    const person = Person('Family', '85212345678');
    final book = ContactBook();
    await book.write([person]);
    await prefs.setString('sos', person.number);
    await store.enable(true);
    now = now.add(const Duration(hours: 1));
    final calls = RecordingCalls();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      MaterialApp(
        home: Home(book: book, provider: calls, now: () => now),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Call SOS'));
    await t.pumpAndSettle();
    expect(calls.numbers, [person.number]);
    expect(CheckInStore(prefs).lastCheckIn, isNull);
  });
}
