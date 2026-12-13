import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/main.dart';
import 'package:tapcall_two/sos_history.dart';

class TestCalls implements CallProvider {
  final videoRequests = <String>[];
  final chats = <String>[];
  CallOutcome outcome = CallOutcome.manual;
  Completer<CallOutcome>? pending;
  @override
  Future<CallOutcome> video(String number, {String? name}) async {
    videoRequests.add(number);
    return pending?.future ?? Future.value(outcome);
  }

  @override
  Future<CallOutcome> chat(String number) async {
    chats.add(number);
    return CallOutcome.opened;
  }

  bool lookupAllowed = false;
  @override
  Future<bool> allowLookup() async => lookupAllowed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (_) async => null);
  });
  test('local and international contacts retain the intended number', () {
    expect(Person.parseNumber('2345 6789'), '85223456789');
    expect(Person.parseNumber('+44 (20) 7123-4567'), '442071234567');
    expect(Person.parseNumber('0044 20 71234567'), '442071234567');
    expect(Person.parseNumber('12abc'), isNull);
    expect(Person.parseNumber('++85223'), isNull);
  });

  test('WhatsApp supports number-only and named video shortcuts', () async {
    const channel = MethodChannel('tapcall/whatsapp');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final requests = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'video');
      requests.add(call.arguments);
      return 'opened';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const number = '85255431758';
    await WhatsApp().video(number);
    await WhatsApp().video(number, name: 'R');
    expect(requests, [
      number,
      {'number': number, 'name': 'R'},
    ]);
  });

  Future<TestCalls> start(
    WidgetTester t, {
    bool empty = false,
    bool two = false,
    bool sos = false,
  }) async {
    SharedPreferences.setMockInitialValues(empty ? {} : {'lock': false});
    final book = ContactBook();
    if (!empty) {
      await book.write([
        const Person('Family', '85223456789'),
        if (two) const Person('Friend', '85234567890'),
        if (sos) const UtilityItem(Utility.sos),
      ]);
    }
    final calls = TestCalls();
    await t.pumpWidget(TapCall(book: book, provider: calls));
    await t.pumpAndSettle();
    return calls;
  }

  for (final label in ['Family', 'SOS']) {
    testWidgets('$label opens video without a launch announcement', (t) async {
      final calls = await start(t, sos: true);
      calls.outcome = CallOutcome.opened;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sos', '85223456789');
      final spoken = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') spoken.add(call.arguments['text']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(calls.videoRequests, ['85223456789']);
      expect(spoken, isEmpty);
    });
  }

  testWidgets('unconfirmed SMS stays pending without automatic resend', (
    t,
  ) async {
    final calls = await start(t, sos: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sos', '85223456789');
    await prefs.setBool('smsEnabled', true);
    int submissions = 0;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'sendSosSms') {
        submissions++;
        return 'pending';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    calls.outcome = CallOutcome.missing;
    await t.tap(find.text('SOS'));
    await t.pumpAndSettle();
    expect(find.text('Waiting for carrier confirmation.'), findsOneWidget);
    await t.pump(const Duration(seconds: 30));
    expect(submissions, 1);
  });

  testWidgets(
    'SOS starts calling while SMS is pending and suppresses duplicate texts even after a failed call',
    (t) async {
      final calls = await start(t, sos: true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('sos', '85223456789');
      await prefs.setString('smsMessage', '請致電給我');
      await prefs.setBool('smsEnabled', true);
      final pending = Completer<void>();
      final messages = <Object?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'sendSosSms') {
          messages.add(call.arguments);
          if (messages.length == 1) {
            await pending.future;
            throw PlatformException(code: 'unavailable');
          }
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      calls.outcome = CallOutcome.missing;
      await t.tap(find.text('Family'));
      await t.pump();
      expect(messages, isEmpty);
      await t.tap(find.text('SOS'));
      await t.pump();
      expect(calls.videoRequests, hasLength(2));
      await t.tap(find.text('SOS'));
      await t.pump();
      pending.complete();
      await t.pumpAndSettle();
      expect(messages, [
        {'number': '85223456789', 'message': '請致電給我'},
      ]);
      expect(calls.videoRequests, hasLength(3));
      expect(
        find.text('SMS failed. Check the network, SIM and permissions.'),
        findsOneWidget,
      );
      await t.tap(find.text('SOS'));
      await t.pump();
      expect(messages, hasLength(2));
    },
  );

  for (final (payload, minutes) in <(Object, int)>[
    ([22.5, 114], 0),
    ({'latitude': 22.5, 'longitude': 114}, 0),
    ({'latitude': 22.5, 'longitude': 114, 'cached': true, 'ageMs': 119999}, 1),
  ]) {
    testWidgets(
      'SOS starts video before location resolves and includes fix in SMS and history: $payload',
      (t) async {
        final calls = await start(t, sos: true);
        calls.outcome = CallOutcome.opened;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('sos', '85223456789');
        await prefs.setString('smsMessage', 'Help');
        for (final key in ['smsEnabled', 'sosLocation']) {
          await prefs.setBool(key, true);
        }
        final fix = Completer<Object>();
        final commands = <MethodCall>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(deviceTools, (call) async {
          commands.add(call);
          if (call.method == 'sosLocation') return fix.future;
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(deviceTools, null),
        );
        await t.tap(find.text('SOS'));
        await t.pump();
        expect(calls.videoRequests, ['85223456789']);
        expect(find.text('Connecting…'), findsOneWidget);
        expect(commands.where((c) => c.method == 'sendSosSms'), isEmpty);
        expect(
          commands
              .where((c) => c.method == 'sosLocation')
              .map((c) => c.arguments['cacheOnly']),
          [false],
        );
        fix.complete(payload);
        await t.pumpAndSettle();
        final entry = SosHistory(prefs).entries().single;
        expect(entry.coordinates, '22.50000,114.00000');
        expect(
          commands
              .singleWhere((c) => c.method == 'sendSosSms')
              .arguments['message'],
          sosMessage(
            'Help',
            entry.coordinates,
            cached: minutes > 0,
            ageMinutes: minutes,
          ),
        );
        expect(calls.chats, isEmpty);
      },
    );
  }
  testWidgets('SOS still sends plain-text SMS when location is unavailable', (
    t,
  ) async {
    final calls = await start(t, sos: true);
    calls.outcome = CallOutcome.missing;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sos', '85223456789');
    await prefs.setString('smsMessage', 'Help');
    await prefs.setBool('smsEnabled', true);
    await prefs.setBool('sosLocation', true);
    final commands = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      commands.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    await t.tap(find.text('SOS'));
    await t.pumpAndSettle();
    expect(calls.videoRequests, ['85223456789']);
    expect(
      commands
          .singleWhere((c) => c.method == 'sendSosSms')
          .arguments['message'],
      'Help',
    );
    expect(SosHistory(prefs).entries().single.coordinates, isNull);
  });

  testWidgets(
    'Home warms enabled SOS location on resume and throttles refreshes',
    (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var warms = 0;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'warmSosLocation') warms++;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await start(t);
      expect(warms, 0);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('sosLocation', true);
      void lifecycle(AppLifecycleState state) =>
          t.binding.handleAppLifecycleStateChanged(state);
      lifecycle(AppLifecycleState.paused);
      lifecycle(AppLifecycleState.resumed);
      await t.pump();
      expect(warms, 1);
      lifecycle(AppLifecycleState.paused);
      lifecycle(AppLifecycleState.resumed);
      await t.pump(const Duration(minutes: 2));
      expect(warms, 2);
      lifecycle(AppLifecycleState.paused);
      await t.pump(const Duration(minutes: 3));
      expect(warms, 2);
      lifecycle(AppLifecycleState.resumed);
      await t.pump();
      expect(warms, 3);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'caregiver saves language, theme, contact order and SOS across restart',
    (t) async {
      final calls = await start(t, two: true, sos: true);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Contacts & Home Buttons'));
      await t.pumpAndSettle();
      final list = t.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorderItem!(0, 1);
      await t.pumpAndSettle();
      expect(
        (await ContactBook().read()).whereType<Person>().first.name,
        'Friend',
      );
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.text('Appearance & Language'));
      await t.pumpAndSettle();
      final appearance = t
          .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .toList();
      appearance[0].onChanged!(2);
      await t.pumpAndSettle();
      final languages = t
          .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .last;
      languages.onChanged!(2);
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('SOS 緊急呼叫'));
      await t.tap(find.text('SOS 緊急呼叫'));
      await t.pumpAndSettle();
      final sos = t
          .widgetList<DropdownButton<String>>(
            find.byType(DropdownButton<String>),
          )
          .last;
      sos.onChanged!('85234567890');
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await t.pumpWidget(TapCall(book: ContactBook(), provider: calls));
      await t.pumpAndSettle();
      final app = t.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.locale!.scriptCode, 'Hant');
      expect(app.themeMode, ThemeMode.dark);
      await t.tap(find.text('SOS'));
      await t.pumpAndSettle();
      expect(calls.videoRequests, ['85234567890']);
    },
  );

  testWidgets('adding a person persists name and international number', (
    t,
  ) async {
    await start(t, empty: true);
    expect(find.text('Add a person'), findsNothing);
    final gear = find.byTooltip('Settings');
    await t.tap(gear);
    await t.pump();
    expect(find.text('Add a person'), findsNothing);
    final hold = await t.startGesture(t.getCenter(gear));
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(seconds: 2));
    await hold.up();
    await t.pumpAndSettle();
    await t.tap(find.text('Contacts & Home Buttons'));
    await t.pumpAndSettle();
    await t.tap(find.text('Add a person'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Family');
    await t.enterText(find.byType(TextField).last, '2345 6789');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Family'), findsOneWidget);
    expect(
      (await ContactBook().read()).whereType<Person>().single.number,
      '85223456789',
    );
  });

  testWidgets(
    'two quick taps request one call and chat needs an explicit tap',
    (t) async {
      final calls = await start(t);
      calls.pending = Completer();
      await t.tap(find.text('Family'));
      await t.tap(find.text('Family'));
      await t.pump();
      expect(calls.videoRequests, ['85223456789']);
      calls.pending!.complete(CallOutcome.manual);
      await t.pumpAndSettle();
      expect(calls.chats, isEmpty);
      await t.tap(find.text('Open chat'));
      await t.pumpAndSettle();
      expect(calls.chats, ['85223456789']);
    },
  );

  testWidgets('granting video call permissions retries the same contact once', (
    t,
  ) async {
    final calls = await start(t);
    calls.outcome = CallOutcome.permission;
    await t.tap(find.text('Family'));
    await t.pumpAndSettle();
    calls.lookupAllowed = true;
    calls.outcome = CallOutcome.opened;
    await t.tap(find.text('Allow access'));
    await t.pumpAndSettle();
    expect(calls.videoRequests, ['85223456789', '85223456789']);
    expect(calls.chats, isEmpty);
  });

  testWidgets('declining video call permissions still offers a chat', (
    t,
  ) async {
    final calls = await start(t);
    calls.outcome = CallOutcome.permission;
    await t.tap(find.text('Family'));
    await t.pumpAndSettle();
    await t.tap(find.text('Allow access'));
    await t.pumpAndSettle();
    expect(calls.videoRequests, hasLength(1));
    expect(find.text('Open chat'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calls.chats, isEmpty);
  });
  testWidgets(
    'caregiver edits persist and cancelling removal keeps the person',
    (t) async {
      await start(t);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Contacts & Home Buttons'));
      await t.pumpAndSettle();
      await t.tap(find.text('Family'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Anna');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(
        (await ContactBook().read()).whereType<Person>().single.name,
        'Anna',
      );
      await t.tap(find.byTooltip('Remove contact'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(
        (await ContactBook().read()).whereType<Person>().single.name,
        'Anna',
      );
      await t.tap(find.byTooltip('Remove contact'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Remove contact'));
      await t.pumpAndSettle();
      expect(await ContactBook().read(), isEmpty);
    },
  );
  testWidgets(
    'alternating contacts cannot start a second launch during or immediately after handoff',
    (t) async {
      final calls = await start(t, two: true);
      calls.pending = Completer();
      await t.tap(find.text('Family'));
      for (var i = 0; i < 20; i++) {
        await t.tap(find.text(i.isEven ? 'Friend' : 'Family'));
      }
      calls.pending!.complete(CallOutcome.opened);
      await t.pumpAndSettle();
      await t.tap(find.text('Friend'));
      expect(calls.videoRequests, ['85223456789']);
    },
  );

  testWidgets(
    'twenty failed attempts leave the next selected contact callable',
    (t) async {
      final calls = await start(t, two: true);
      calls.outcome = CallOutcome.missing;
      for (var i = 0; i < 20; i++) {
        await t.tap(find.text(i.isEven ? 'Friend' : 'Family'));
        await t.pump();
      }
      expect(
        calls.videoRequests,
        List.generate(20, (i) => i.isEven ? '85234567890' : '85223456789'),
      );
    },
  );
}
