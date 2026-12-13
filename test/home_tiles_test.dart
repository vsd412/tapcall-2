import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contact_tile.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (_) async => null);
  });

  test(
    'upgrade preserves ordered contacts, photos and SOS selection exactly once',
    () async {
      SharedPreferences.setMockInitialValues({
        'people.v1': [
          jsonEncode({'name': '家人', 'number': '85212345678', 'photo': 'AQID'}),
          jsonEncode({'name': 'Family', 'number': '442071234567'}),
        ],
        'sos': '85212345678',
      });
      final book = ContactBook();
      final migrated = (await book.read()).cast<Person>();
      expect(migrated.map((p) => p.name), ['家人', 'Family']);
      expect(migrated.first.photo, [1, 2, 3]);
      expect(migrated.first.avatarShape, AvatarShape.circle);
      expect(migrated.first.number, '85212345678');
      expect(
        (await SharedPreferences.getInstance()).getString('sos'),
        migrated.first.number,
      );
      await book.write([const UtilityItem(Utility.weather), migrated.last]);
      final next = await book.read();
      expect((next.first as UtilityItem).action, Utility.weather);
      expect((next.last as Person).number, '442071234567');
      await book.write([]);
      expect(await book.read(), isEmpty);
    },
  );

  testWidgets('holding and dragging a utility changes its physical slot', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'lock': false});
    final book = ContactBook();
    await book.write([
      const UtilityItem(Utility.weather),
      const Person('Family', '85212345678'),
    ]);
    await t.pumpWidget(TapCall(book: book, provider: WhatsApp()));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Contacts & Home Buttons'));
    await t.pumpAndSettle();
    final drag = await t.startGesture(t.getCenter(find.text('Weather')));
    await t.pump(const Duration(milliseconds: 600));
    for (var step = 0; step < 10; step++) {
      await drag.moveBy(const Offset(0, 16));
      await t.pump(const Duration(milliseconds: 32));
    }
    await drag.up();
    await t.pumpAndSettle();
    final items = await book.read();
    expect(items.first, isA<Person>());
    expect((items.last as UtilityItem).action, Utility.weather);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Weather'),
        matching: find.text('P1 · 2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('clock feedback uses the shared speech language and tone', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'voiceLanguage': 'zh-HK',
      'voice': 'saved-voice',
      'voicePitch': 1.15,
      'voiceRate': 0.8,
    });
    final spoken = <Map>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(deviceTools, (
      call,
    ) async {
      if (call.method == 'speak') spoken.add(call.arguments as Map);
      return null;
    });
    final book = ContactBook();
    await book.write([const UtilityItem(Utility.time)]);
    await t.pumpWidget(TapCall(book: book, provider: WhatsApp()));
    await t.pumpAndSettle();
    await t.tap(find.text('Time'));
    await t.pumpAndSettle();
    expect(spoken.last, containsPair('clock', true));
    expect(spoken.last['language'], 'zh-HK');
    expect(spoken.last['voice'], 'saved-voice');
    expect(spoken.last['pitch'], 1.15);
    expect(spoken.last['rate'], 0.8);
  });

  testWidgets(
    'page two keeps the same first slot with the board disconnected',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final book = ContactBook();
      await book.write([
        const UtilityItem(Utility.sos),
        const Person('Family', '85212345678'),
        const UtilityItem(Utility.weather),
        const UtilityItem(Utility.time),
      ]);
      await t.pumpWidget(TapCall(book: book, provider: WhatsApp()));
      await t.pumpAndSettle();
      final nextButton = t.getCenter(find.byIcon(Icons.chevron_right));
      final first = t.getRect(find.byType(HomeActionTile).first);
      expect(find.byType(HomeActionTile), findsNWidgets(3));
      await t.tap(find.byIcon(Icons.chevron_right));
      await t.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(t.getCenter(find.byIcon(Icons.chevron_right)), nextButton);
      expect(find.text('Time'), findsOneWidget);
      expect(t.getRect(find.byType(HomeActionTile)), first);
      await t.tap(find.byIcon(Icons.chevron_left));
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
    },
  );

  testWidgets(
    'muted lock hints, utility configuration and voice settings stay quiet until preview',
    (t) async {
      SharedPreferences.setMockInitialValues({'speech.notice': false});
      final methods = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        methods.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final book = ContactBook();
      await t.pumpWidget(TapCall(book: book, provider: WhatsApp()));
      await t.pumpAndSettle();
      expect(find.text('No contacts yet'), findsOneWidget);
      final gear = find.byTooltip('Settings');
      await t.tap(gear);
      await t.pumpAndSettle();
      expect(find.text('Hold Settings for 2 seconds'), findsOneWidget);
      final hold = await t.startGesture(t.getCenter(gear));
      await t.pump(const Duration(seconds: 2));
      await hold.up();
      await t.pumpAndSettle();
      await t.tap(find.text('Contacts & Home Buttons'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add utility'));
      await t.pumpAndSettle();
      await t.tap(find.text('Time & Weather'));
      await t.pumpAndSettle();
      await t.tap(find.text('Time'));
      await t.pumpAndSettle();
      expect((await book.read()).single, isA<UtilityItem>());
      expect(find.text('P1 · 1'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.text('Voice Assistant'));
      await t.pumpAndSettle();
      expect(methods, isNot(contains('speak')));
      expect(methods, isNot(contains('preview')));
      await t.scrollUntilVisible(
        find.text('Preview voice'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Preview voice'));
      await t.pumpAndSettle();
      expect(methods.last, 'preview');
    },
  );
}
