import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/camera_link.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/fall_alert.dart';
import 'package:tapcall_two/home.dart';
import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  const phone = '10000000000';
  for (final action in ['cancel', 'send', 'timeout', 'test']) {
    testWidgets('USB video SOS · $action', (t) async {
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'sos': phone,
        'fall.seconds': 15,
      });
      final book = ContactBook(), calls = RecordingCalls();
      await book.write([const Person('Test', phone)]);
      final messenger = t.binding.defaultBinaryMessenger;
      final decisions = <Map>[];
      final trial = action == 'test';
      var started = false;
      messenger.setMockMethodCallHandler(deviceTools, (MethodCall call) async {
        switch (call.method) {
          case 'allowSms':
            expect(trial, isFalse);
            return true;
          case 'cameraLinkStart':
            started = true;
            expect(call.arguments['trial'], trial);
            expect(call.arguments['number'], trial ? '' : phone);
            return {
              'active': true,
              'state': 'connecting',
              'trial': trial,
              'number': trial ? '' : phone,
            };
          case 'cameraLinkStatus':
            return {
              'active': true,
              'state': 'watching',
              'id': 'event-1',
              'trial': trial,
              'kind': trial ? 'test' : 'fall',
              'number': trial ? '' : phone,
            };
          case 'cameraLinkDecision':
            decisions.add(call.arguments as Map);
            return {'active': false, 'state': 'done'};
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: calls, board: FakeBoard()),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.text(text);
        await t.scrollUntilVisible(
          f,
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
      }

      await tap('Fall Detection (Experimental)');
      await tap('USB camera · SOS video');
      await tap(
        trial ? '28 s self-test · no sending' : 'Start 5 min · SOS and MMS',
      );
      if (!trial) {
        expect(started, isFalse);
        await t.tap(find.text('Start this session'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(started, isTrue);
      await t.pump(const Duration(milliseconds: 700));
      await t.pump(const Duration(milliseconds: 450));
      if (trial) {
        expect(find.byType(FallAlert), findsNothing);
        expect(calls.numbers, isEmpty);
        expect(decisions, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      expect(find.byType(FallAlert), findsOneWidget);
      expect(find.text('Camera · Fall detected'), findsOneWidget);
      expect(decisions, isEmpty);
      if (action != 'timeout') {
        await t.tap(
          find.text(action == 'cancel' ? "I'm OK — Cancel" : 'Call SOS Now'),
        );
      }
      await t.pump(const Duration(seconds: 16));
      await t.pumpAndSettle();
      expect(decisions.single, {
        'id': 'event-1',
        'number': phone,
        'send': action != 'cancel',
      });
      expect(calls.numbers, action == 'cancel' ? isEmpty : [phone]);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'Recipient change invalidates approval and shadow blocks a live start',
    (t) async {
      SharedPreferences.setMockInitialValues({'sos': phone});
      final prefs = await SharedPreferences.getInstance();
      final link = CameraLink(prefs, (_, _) => true);
      final calls = <MethodCall>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (c) async {
        calls.add(c);
        return {'active': c.method == 'cameraLinkStart', 'number': phone};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      Future<void> arm() => link.start(
        test: false,
        pre: 10,
        suspects: false,
        number: link.recipient,
        fall: 'Fall',
        suspect: 'Possible',
      );
      await arm();
      await prefs.setString('sos', '20000000000');
      await link.decide('x', true);
      expect(calls.last.arguments['send'], false);
      await prefs.setBool('fall.shadow', true);
      await arm();
      expect(calls.length, 2);
      link.dispose();
    },
  );
}
