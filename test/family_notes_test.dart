import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/family_notes.dart';
import 'package:tapcall_two/home.dart';

import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<FamilyNotes> setup([Map<String, Object> values = const {}]) async {
    SharedPreferences.setMockInitialValues(values);
    return FamilyNotes(await SharedPreferences.getInstance());
  }

  test(
    'concurrent additions persist in order with independent read flags',
    () async {
      final store = await setup();
      await Future.wait([
        store.addNote(sender: 'Ricky', title: 'Visit', body: 'See you soon'),
        store.addNote(sender: 'May', title: 'Lunch', body: 'Soup today'),
      ]);
      final restored = FamilyNotes(await SharedPreferences.getInstance());
      await restored.prefs.reload();
      final latest = restored.latestUnread!;
      expect(
        [latest.sender, latest.title, latest.body],
        ['May', 'Lunch', 'Soup today'],
      );
      expect(restored.unreadCount, 2);
      await restored.markRead(latest.id);
      expect(store.notes.first.createdAt, latest.createdAt);
      expect(store.notes.first.read, true);
      expect(store.latestUnread!.sender, 'Ricky');
      await store.deleteNote(latest.id);
      expect(store.notes.length, 1);
      await store.clearAll();
      expect(restored.notes, isEmpty);
    },
  );

  testWidgets(
    'Home announces latest, replays, and stand button 1 acknowledges only the popup',
    (t) async {
      final store = await setup({'board': 'test'});
      await store.addNote(sender: 'May', title: 'Visit', body: 'See you soon');
      await store.addNote(
        sender: 'Ricky',
        title: 'Dinner',
        body: 'I’ll bring soup',
      );
      final book = ContactBook();
      await book.write([
        const Person('Family', '85212345678'),
        const UtilityItem(Utility.familyNotes),
      ]);
      final board = FakeBoard(), calls = RecordingCalls();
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
          home: Home(book: book, provider: calls, board: board),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('New message from Ricky'), findsOneWidget);
      expect(find.text('2 new messages', skipOffstage: false), findsOneWidget);
      expect(spoken, ['I’ll bring soup']);
      await t.tap(find.text('Replay'));
      await t.pumpAndSettle();
      expect(spoken, ['I’ll bring soup', 'I’ll bring soup']);
      board.press(1);
      await t.pumpAndSettle();
      expect(calls.numbers, isEmpty);
      expect(store.unreadCount, 1);
      expect(find.text('New message from May'), findsOneWidget);
      await t.tap(find.text('Got it'));
      await t.pumpAndSettle();
      expect(find.text('All caught up'), findsOneWidget);
      board.press(2);
      await t.pumpAndSettle();
      await t.tap(find.text('Dinner'));
      await t.pumpAndSettle();
      expect(spoken.last, 'I’ll bring soup');
    },
  );

  testWidgets('resume surfaces a new note and respects disabled speech', (
    t,
  ) async {
    final store = await setup({'speech': false});
    final spoken = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      spoken.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    await t.pumpWidget(
      MaterialApp(
        home: Home(book: ContactBook(), provider: WhatsApp()),
      ),
    );
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await store.addNote(sender: 'Ricky', title: 'Dinner', body: 'At six');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('At six'), findsOneWidget);
    await t.tap(find.text('Replay'));
    await t.pump();
    expect(spoken, isNot(contains('speak')));
  });

  testWidgets(
    'caregiver can save a message for Home and immediately preview a sample',
    (t) async {
      final store = await setup({'lock': false, 'speech': false});
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: ContactBook(), provider: WhatsApp()),
        ),
      );
      await t.pumpAndSettle();
      Future<void> openBoard() async {
        await t.tap(find.byTooltip('Settings'));
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView), const Offset(0, -600));
        await t.pumpAndSettle();
        await t.tap(find.text('Family Messages'));
        await t.pumpAndSettle();
      }

      await openBoard();
      final fields = find.byType(TextFormField);
      await t.enterText(fields.at(0), 'May');
      await t.enterText(fields.at(1), 'Visit');
      await t.enterText(fields.at(2), 'See you at noon');
      await t.tap(find.text('Add Family Message'));
      await t.pumpAndSettle();
      expect(store.unreadCount, 1);
      expect(find.text('New message from May'), findsNothing);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('New message from May'), findsOneWidget);
      await t.tap(find.text('Got it'));
      await t.pumpAndSettle();
      await openBoard();
      await t.tap(find.text('Simulate New Family Message'));
      await t.pumpAndSettle();
      expect(find.text('New message from Ricky'), findsOneWidget);
      expect(store.latestUnread!.title, 'Dinner tonight');
    },
  );
}
