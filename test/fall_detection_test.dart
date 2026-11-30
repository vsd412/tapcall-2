import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/fall_alert.dart';
import 'package:tapcall_two/fall_detection.dart';
import 'package:tapcall_two/fall_monitor.dart';
import 'package:tapcall_two/home.dart';
import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final classifier = FallNeuralClassifier();
  test('both deterministic fall sequences exceed even low sensitivity', () {
    for (final mode in FallMode.values) {
      final r = classifier.simulate(mode);
      expect(r.features, hasLength(5));
      expect(r.score, inInclusiveRange(FallSensitivity.low.threshold, 1));
      expect(classifier.simulate(mode).score, r.score);
    }
  });
  test('walking and sitting stay below the most sensitive IMU threshold', () {
    for (final sit in [false, true]) {
      final samples = List.generate(FallNeuralClassifier.imuWindow, (i) {
        final angle = sit ? (i / 38).clamp(0, 1) * .9 : .1 * math.sin(i);
        final g = sit
            ? 1 + .3 * math.exp(-math.pow(i - 20, 2) / 10)
            : 1 + .22 * math.sin(i * .4);
        return (
          ax: g * math.sin(angle),
          ay: 0.0,
          az: g * math.cos(angle),
          gx: .3,
          gy: .1,
          gz: .2,
        );
      });
      expect(
        classifier.carried(samples).score,
        lessThan(FallSensitivity.high.threshold),
      );
    }
  });
  test('standing, walking and low-quality collapses are suppressed', () {
    for (final scene in ['standing', 'walking', 'dark']) {
      final frames = List.generate(FallNeuralClassifier.visionWindow, (i) {
        final t = (i / 4).clamp(0, 1);
        return (
          y: scene == 'dark'
              ? 0.3 + .5 * t
              : .45 + (scene == 'walking' ? 0.02 * math.sin(i) : 0),
          aspect: scene == 'dark' ? 2.4 - 1.8 * t : 2.2,
          quality: scene == 'dark' ? 0.2 : .95,
          seconds: i * .1,
        );
      });
      expect(
        classifier.vision(frames).score,
        lessThan(FallSensitivity.high.threshold),
      );
    }
    expect(classifier.vision([]).score, 0);
  });
  test(
    'local history reloads, prunes expired and malformed rows, and clears',
    () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance(), h = FallHistory(p);
      final now = DateTime.now();
      await p.setStringList(FallHistory.key, [
        'broken',
        FallEvent(
          now.subtract(const Duration(days: 31)),
          FallMode.carried,
          .91,
          'canceled',
          false,
        ).encode(),
      ]);
      await h.add(
        FallEvent(now, FallMode.standVision, .97, 'sos_triggered', true),
      );
      await p.reload();
      expect(p.getStringList(FallHistory.key), hasLength(1));
      final saved = FallHistory(p).events.single;
      expect(
        [saved.mode, saved.score, saved.outcome, saved.demo],
        [FallMode.standVision, .97, 'sos_triggered', true],
      );
      await h.clear();
      expect(FallHistory(p).events, isEmpty);
    },
  );
  testWidgets(
    'live stream gates by enablement, window length, cooldown and mode',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final messenger = t.binding.defaultBinaryMessenger;
      const channel = EventChannel('tapcall/fall');
      MockStreamHandlerEventSink? sink;
      final modes = <Object?>[];
      messenger.setMockStreamHandler(
        channel,
        MockStreamHandler.inline(
          onListen: (args, events) {
            modes.add(args);
            sink = events;
          },
        ),
      );
      final triggered = <FallReading>[];
      final monitor = FallMonitor(prefs, (r, demo) {
        if (!demo) triggered.add(r);
      });
      monitor.refresh();
      await t.pump();
      expect(modes, isEmpty);
      await prefs.setBool('fall.enabled', true);
      monitor.refresh();
      await t.pump();
      expect(modes, ['carried']);
      await prefs.setString('fall.mode', FallMode.standVision.name);
      monitor.refresh();
      await t.pump();
      expect(modes, ['carried', 'standVision']);
      void feed(int i) {
        final fallen = i >= 6;
        sink!.success([fallen ? 0.8 : .38, fallen ? 0.55 : 2.4, .96, i * .1]);
      }

      for (var i = 0; i < 15; i++) {
        feed(i);
      }
      await t.pump();
      expect(triggered, isEmpty);
      feed(15);
      await t.pump();
      expect(triggered.single.mode, FallMode.standVision);
      monitor.resolved();
      for (var i = 0; i < 16; i++) {
        feed(i);
      }
      await t.pump();
      expect(triggered, hasLength(1));
      await prefs.setBool('fall.enabled', false);
      monitor.refresh();
      await t.pump();
      expect(monitor.reading, isNull);
      monitor.dispose();
      messenger.setMockStreamHandler(channel, null);
    },
  );
  for (final seconds in [10, 15, 30]) {
    testWidgets('timeout fires once at exactly ${seconds}s', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final results = <bool>[];
      await t.pumpWidget(
        MaterialApp(
          home: FallAlert(
            reading: classifier.simulate(FallMode.carried),
            seconds: seconds,
            finish: results.add,
          ),
        ),
      );
      await t.pump(Duration(milliseconds: seconds * 1000 - 1));
      expect(results, isEmpty);
      await t.pump(const Duration(milliseconds: 1));
      expect(results, [true]);
      await t.pump(const Duration(seconds: 1));
      expect(results, [true]);
    });
  }
  testWidgets(
    'both demos share a cancelable 15s SOS route and stand button 1',
    (t) async {
      const number = '85223456789';
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'board': 'test',
        'sos': number,
      });
      final calls = RecordingCalls(), board = FakeBoard();
      final book = ContactBook();
      await book.write([const Person('Test contact', number)]);
      final spoken = <String>[];
      Completer<bool>? voiceReply;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (MethodCall c) async {
        if (c.method == 'speak') spoken.add(c.arguments['text'] as String);
        if (c.method == 'listenFallCancel') {
          return (voiceReply = Completer<bool>()).future;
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
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final f = find.text(label);
        await t.scrollUntilVisible(
          f,
          180,
          scrollable: find.byType(Scrollable).last,
        );
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
      }

      await tap('Fall Detection');
      final h = FallHistory(await SharedPreferences.getInstance());
      for (final action in ['touch', 'stand', 'voice', 'timeout', 'now']) {
        await h.prefs.setBool('fall.voice', action == 'voice');
        await tap(
          action == 'stand' || action == 'timeout'
              ? 'Simulate Stand Vision Fall (CV)'
              : 'Simulate Carried Fall (IMU)',
        );
        expect(find.byType(FallAlert), findsOneWidget);
        if (action == 'voice') {
          voiceReply!.complete(true);
          await t.pump();
        }
        if (action == 'stand') {
          board.press(1);
        }
        if (action == 'touch') {
          await t.tap(find.text("I'm OK — Cancel"));
        }
        if (action == 'now') {
          await t.tap(find.text('Call SOS Now'));
        }
        if (action == 'timeout') {
          await t.pump(const Duration(seconds: 14));
          expect(calls.numbers, isEmpty);
          expect(find.byType(FallAlert), findsOneWidget);
        }
        await t.pump(const Duration(seconds: 16));
        await t.pumpAndSettle();
        expect(find.byType(FallAlert), findsNothing);
        final trigger = action == 'timeout' || action == 'now';
        expect(h.events.first.outcome, trigger ? 'sos_triggered' : 'canceled');
        if (!trigger) expect(calls.numbers, isEmpty);
        if (action == 'timeout') expect(calls.numbers, [number]);
        // Home's existing call debounce uses a real monotonic clock.
        if (action == 'timeout') {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 730)),
          );
        }
      }
      expect(calls.numbers, [number, number]);
      expect(h.events, hasLength(5));
      expect(spoken.where((s) => s.startsWith('Possible fall')), hasLength(5));
      expect(spoken.where((s) => s.startsWith('SOS canceled')), hasLength(3));
    },
  );
}
