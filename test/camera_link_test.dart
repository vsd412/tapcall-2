import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/camera_link.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/fall_alert.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/message_test_panel.dart';
import 'package:tapcall_two/fall_monitor.dart';
import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  const phone = '10000000000';
  testWidgets(
    'Test sends only after confirmation and distinguishes network and MMS failures',
    (t) async {
      SharedPreferences.setMockInitialValues({'sos': phone});
      final prefs = await SharedPreferences.getInstance();
      final link = CameraLink(
        prefs,
        (_, _) => fail('Diagnostic triggered SOS'),
      );
      addTearDown(link.dispose);
      final messenger = t.binding.defaultBinaryMessenger;
      var sends = 0;
      messenger.setMockMethodCallHandler(deviceTools, (c) async {
        if (c.method == 'messageTestStatus') {
          return sends == 0
              ? {}
              : {
                  'sms': 'failed',
                  'sms.resultCode': 112,
                  'mms': 'rejected',
                  'mms.resultCode': -1,
                  'mms.response': 225,
                  'time': 12345,
                };
        }
        if (c.method == 'allowSms') return true;
        expect(c.method, 'messageTestSend');
        expect(c.arguments, {'number': phone, 'locale': 'en'});
        sends++;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MessageTestPanel(link: link)),
        ),
      );
      for (final label in ['Cancel', 'Send once']) {
        await t.tap(find.text('Test SMS and sample video'));
        await t.pumpAndSettle();
        expect(sends, 0);
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }
      expect(sends, 1);
      expect(find.textContaining('Network error'), findsOneWidget);
      expect(find.textContaining('MMS service denied'), findsOneWidget);
      expect(find.textContaining('MMS 225'), findsOneWidget);
    },
  );

  testWidgets(
    'No Wi-Fi still gives a BLE alert. Shadow, wrong stand and cancelled decisions cannot send',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'sos': phone,
        'board': 'a',
        'fall.stand': true,
      });
      final prefs = await SharedPreferences.getInstance();
      var alerts = 0;
      final m = FallMonitor(prefs, (_, _) => alerts++);
      final messenger = t.binding.defaultBinaryMessenger;
      final methods = <String>[];
      messenger.setMockMethodCallHandler(deviceTools, (c) async {
        methods.add(c.method);
        if (c.method == 'cameraLinkWifi') {
          return {'state': 'done', 'delivery': 'missing'};
        }
        if (c.method == 'cameraLinkDecision') {
          expect(c.arguments['send'], isFalse);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      addTearDown(m.dispose);
      m.setStandConnected(true);
      await m.camera.arm(phone, 'a', false);
      m.reportStandVisionFall(1);
      expect(alerts, 0);
      m.reportStandVisionFall(100);
      expect(alerts, 1);
      await t.pump();
      expect(methods, ['cameraLinkWifi']);
      await prefs.setString('board', 'b');
      expect(m.camera.armed, false);
      await m.camera.decide(m.reading!.cameraId!, true);
      await prefs.setBool('fall.shadow', true);
      await m.camera.arm(phone, 'b', true);
      expect(m.camera.armed, false);
      expect(methods, ['cameraLinkWifi', 'cameraLinkDecision']);
    },
  );
  for (final action in ['cancel', 'send', 'timeout', 'test']) {
    testWidgets('Stand video SOS or local USB check · $action', (t) async {
      final trial = action == 'test';
      final board = FakeBoard();
      String? event;
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'sos': phone,
        'fall.seconds': 15,
        if (!trial) ...{
          'board': 'test',
          'fall.stand': true,
          'video.board': 'test',
          'video.number': phone,
        },
      });
      final book = ContactBook(), calls = RecordingCalls();
      await book.write([const Person('Test', phone)]);
      final messenger = t.binding.defaultBinaryMessenger;
      final decisions = <Map>[];
      var started = false;
      messenger.setMockMethodCallHandler(deviceTools, (MethodCall call) async {
        switch (call.method) {
          case 'allowSms':
            expect(trial, isFalse);
            return true;
          case 'cameraLinkWifi':
            expect(call.arguments['number'], phone);
            expect(call.arguments['score'], 100);
            expect(trial, isFalse);
            event = call.arguments['id'];
            started = true;
            return {'active': true, 'state': 'wireless', 'number': phone};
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
              if (trial) 'id': 'test-1',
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
          home: Home(book: book, provider: calls, board: board),
        ),
      );
      await t.pumpAndSettle();
      if (trial) {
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
        await tap('SOS video and messaging');
        expect(find.textContaining('5 min'), findsNothing);
        await tap('USB · 28 s self-test · no sending');
      } else {
        expect(board.connectedIds, contains('test'));
        board.onFall!(100);
        await t.pump();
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
        'id': event,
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
