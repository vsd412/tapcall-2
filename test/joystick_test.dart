import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/board.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contact_tile.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/joystick_nav.dart';
import 'package:tapcall_two/main.dart';
import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  test('one complete ASCII notification maps to one joystick action', () {
    expect(
      [
        'UP',
        'DOWN',
        'LEFT',
        'RIGHT',
        'PRESS',
      ].map((s) => boardJoystick('JOY:$s\n')),
      JoystickAction.values,
    );
    for (final line in [
      'JOY:up\n',
      'JOY:UP',
      'JOY:UP\r\n',
      'JOY:UP\nJOY:PRESS\n',
      'BTN:1\n',
      'REL:1\n',
    ]) {
      expect(boardJoystick(line), isNull);
    }
  });

  testWidgets('board selects populated tiles and announces moves and pages', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'board': 'test', 'joystick': true});
    final book = ContactBook();
    await book.write([
      const Person('Ricky', '85212345678'),
      const UtilityItem(Utility.weather),
      const UtilityItem(Utility.sos),
      const UtilityItem(Utility.time),
    ]);
    final board = FakeBoard(), calls = RecordingCalls();
    final speech = <Map>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'speak') speech.add(call.arguments as Map);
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
    Future<void> move(JoystickAction action) async {
      board.onJoystick!(action);
      await t.pumpAndSettle();
    }

    Future<void> focus(
      JoystickAction action,
      String name,
      String spoken,
    ) async {
      await move(action);
      final selected = find.byWidgetPredicate(
        (w) => w is HomeActionTile && w.selected,
      );
      expect(
        find.descendant(of: selected, matching: find.text(name)),
        findsOneWidget,
      );
      expect(speech.last['text'], spoken);
    }

    await focus(JoystickAction.joyDown, 'Ricky', 'Ricky');
    await focus(JoystickAction.joyDown, 'Weather', 'Weather');
    await focus(JoystickAction.joyUp, 'Ricky', 'Ricky');
    await move(JoystickAction.joySelect);
    expect(calls.numbers, ['85212345678']);
    await focus(JoystickAction.joyRight, 'Time', 'Page 2. Time');
    final count = speech.length;
    await move(JoystickAction.joyDown);
    expect(speech.length, count);
    await move(JoystickAction.joySelect);
    expect(speech.last['clock'], true);
    await focus(JoystickAction.joyLeft, 'Ricky', 'Page 1. Ricky');
  });

  testWidgets('caregiver can enable, operate and hide the virtual joystick', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'lock': false});
    final book = ContactBook(), calls = RecordingCalls();
    await book.write([const Person('Ricky', '85212345678')]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(TapCall(book: book, provider: calls));
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> settings() async {
      await tap(find.byTooltip('Settings'));
      final entry = find.text('Joystick Navigation');
      await t.scrollUntilVisible(
        entry,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(entry);
    }

    Future<void> backHome() async {
      await tap(find.byType(BackButton));
      await tap(find.byType(BackButton));
    }

    expect(find.byType(VirtualJoystick), findsNothing);
    await settings();
    await tap(find.text('Enable joystick navigation'));
    await tap(find.text('Show virtual joystick on Home'));
    await backHome();
    await tap(find.byTooltip('Down'));
    expect(find.text('Selected'), findsOneWidget);
    await tap(find.text('OK'));
    expect(calls.numbers, ['85212345678']);
    await settings();
    await tap(find.text('Show virtual joystick on Home'));
    await backHome();
    expect(find.byType(VirtualJoystick), findsNothing);
  });
}
