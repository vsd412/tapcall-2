import 'dart:io';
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
  test('USB shadow follows the Mac, then releases the local control', () async {
    const channel = MethodChannel('tapcall/usbShadow');
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(channel, (call) async => true);
    addTearDown(() => bus.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({'fall.shadow': false});
    final prefs = await SharedPreferences.getInstance();
    final monitor = FallMonitor(prefs, (_, _) => fail('Unexpected alert'));
    addTearDown(monitor.dispose);
    await Future<void>.delayed(Duration.zero);
    expect(monitor.desktopControlled, isTrue);
    expect(monitor.shadowMode, isTrue);
    Future<void> update(bool? silent) async {
      if (silent != null) await prefs.setBool('fall.shadow', silent);
      await bus.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('changed', silent),
        ),
        null,
      );
    }

    await update(false);
    expect(monitor.shadowMode, isFalse);
    expect(monitor.desktopControlled, isTrue);
    await update(true);
    expect(monitor.shadowMode, isTrue);
    await update(null);
    expect(monitor.desktopControlled, isFalse);
    expect(monitor.shadowMode, isTrue);
    await prefs.setBool('fall.shadow', false);
    expect(monitor.shadowMode, isFalse);
    expect(monitor.carriedEnabled, isFalse);
  });
  for (final carried in [false, true]) {
    test(
      'stand scores use the shared threshold and cooldown with carried enabled: $carried',
      () async {
        SharedPreferences.setMockInitialValues({});
        final calls = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(FallMonitor.device, (call) async {
          calls.add(call.method);
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(FallMonitor.device, null),
        );
        final prefs = await SharedPreferences.getInstance();
        final alerts = <FallReading>[];
        final monitor = FallMonitor(prefs, (r, demo) {
          expect(demo, isFalse);
          alerts.add(r);
        });
        addTearDown(monitor.dispose);
        monitor.setStandConnected(true);
        await monitor.setDetectionEnabled(FallMode.carried, carried);
        monitor.reportStandVisionFall(100);
        expect(monitor.reading, isNull);
        await monitor.setDetectionEnabled(FallMode.standVision, true);
        expect(monitor.carriedEnabled, carried);
        expect(prefs.getBool('fall.enabled'), true);
        await monitor.nativeConfig();
        expect(calls, [
          carried ? 'startCarriedFallService' : 'stopCarriedFallService',
        ]);
        monitor.reportStandVisionFall(-1);
        expect(monitor.reading!.score, 0);
        expect(alerts, isEmpty);
        monitor.reportStandVisionFall(110);
        expect(alerts.single.score, 1);
        expect(alerts.single.mode, FallMode.standVision);
        expect(alerts.single.features, isEmpty);
        expect(monitor.pending, isTrue);
        monitor.resolved();
        monitor.reportStandVisionFall(100);
        expect(alerts, hasLength(1));
        await monitor.setDetectionEnabled(FallMode.standVision, false);
        monitor.reportStandVisionFall(0);
        expect(monitor.reading!.score, 1);
        expect(prefs.getBool('fall.enabled'), carried);
      },
    );
  }
  for (final mode in FallMode.values) {
    test(
      'legacy ${mode.name} selection survives an independent toggle',
      () async {
        SharedPreferences.setMockInitialValues({
          'fall.enabled': true,
          'fall.mode': mode.name,
        });
        final prefs = await SharedPreferences.getInstance();
        final monitor = FallMonitor(prefs, (_, _) {});
        addTearDown(monitor.dispose);
        expect(monitor.carriedEnabled, mode == FallMode.carried);
        expect(monitor.standEnabled, mode == FallMode.standVision);
        final other = mode == FallMode.carried
            ? FallMode.standVision
            : FallMode.carried;
        await monitor.setDetectionEnabled(other, true);
        await monitor.setDetectionEnabled(mode, false);
        expect(prefs.getBool('fall.enabled'), true);
        await monitor.setDetectionEnabled(other, false);
        expect(prefs.getBool('fall.enabled'), false);
      },
    );
  }
  test('external vision logs shadow events without opening an alert', () async {
    SharedPreferences.setMockInitialValues({
      'fall.stand': true,
      'fall.shadow': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final monitor = FallMonitor(prefs, (_, _) => fail('Unexpected alert'));
    addTearDown(monitor.dispose);
    monitor.reportStandVisionFall(99);
    monitor.reportStandVisionFall(99);
    expect(monitor.pending, isFalse);
    final event = FallHistory(prefs).events.single;
    expect(event.mode, FallMode.standVision);
    expect(event.outcome, 'shadow_detected');
    expect(event.score, .99);
  });
  test(
    'stand connection selects external vision and disconnection restores camera',
    () async {
      SharedPreferences.setMockInitialValues({
        'fall.enabled': true,
        'fall.mode': 'standVision',
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('tapcall/fall');
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final prefs = await SharedPreferences.getInstance();
      final monitor = FallMonitor(prefs, (_, _) {});
      addTearDown(monitor.dispose);
      monitor.unavailable = true;
      monitor.setStandConnected(true);
      expect(monitor.unavailable, isFalse);
      expect(calls, isEmpty);
      monitor.setStandConnected(false);
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['listen']);
      monitor.setStandConnected(true);
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['listen', 'cancel']);
    },
  );
  final classifier = FallNeuralClassifier();
  test('both deterministic fall sequences exceed even low sensitivity', () {
    for (final mode in FallMode.values) {
      final r = classifier.simulate(mode);
      expect(r.features, hasLength(mode == FallMode.carried ? 8 : 5));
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
        return (ax: g * math.sin(angle), ay: 0.0, az: g * math.cos(angle));
      });
      expect(
        classifier.carried(samples).score,
        lessThan(FallSensitivity.high.threshold),
      );
    }
  });
  test('neural model shares the native binary64 reference score', () {
    final samples = File('android/app/src/test/resources/carried_reference.csv')
        .readAsLinesSync()
        .map((row) {
          final axes = row.split(',').map(double.parse).toList();
          return (ax: axes[0], ay: axes[1], az: axes[2]);
        })
        .toList();
    expect(samples, hasLength(150));
    final r = classifier.carried(samples);
    expect(FallModelWeights.version, 2);
    expect(r.features, [0.5, 2.0, 2.25 / 11, 1.5, 90.0, 0.0, 0.0, 1.0]);
    expect(
      (ByteData(8)..setFloat64(0, r.score)).getUint64(0),
      4603351004776600650,
    );
  });
  test(
    'threshold-only mode triggers on impact+tilt without NN suppression',
    () {
      final dropAndPickUp = List.generate(FallNeuralClassifier.imuWindow, (i) {
        final angle = i > 65 ? 70 * math.pi / 180 : 0.0;
        final g = i >= 60 && i <= 64
            ? 0.5
            : i == 65
            ? 3.2
            : i >= 110
            ? 1 + (i.isEven ? 1.2 : -1.2)
            : 1.0;
        return (ax: g * math.sin(angle), ay: 0.0, az: g * math.cos(angle));
      });
      expect(
        classifier.carried(dropAndPickUp, detector: FallDetector.neural).score,
        lessThan(0.45),
      );
      expect(
        classifier
            .carried(dropAndPickUp, detector: FallDetector.threshold)
            .score,
        greaterThanOrEqualTo(0.80),
      );
      expect(
        classifier
            .simulate(FallMode.carried, detector: FallDetector.threshold)
            .score,
        greaterThanOrEqualTo(FallSensitivity.low.threshold),
      );
    },
  );
  test('shadow mode stores a detection silently', () async {
    SharedPreferences.setMockInitialValues({'fall.shadow': true});
    final prefs = await SharedPreferences.getInstance();
    final monitor = FallMonitor(prefs, (_, _) => fail('unexpected alarm'));
    monitor.simulate(FallMode.carried);
    expect(FallHistory(prefs).events.single.outcome, 'shadow_detected');
    expect(monitor.pending, false);
    monitor.dispose();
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
      expect(monitor.seconds, 30);
      monitor.refresh();
      await t.pump();
      expect(modes, isEmpty);
      await prefs.setBool('fall.enabled', true);
      monitor.refresh();
      await t.pump();
      expect(modes, isEmpty);
      await prefs.setString('fall.mode', FallMode.standVision.name);
      monitor.refresh();
      await t.pump();
      expect(modes, ['standVision']);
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
  testWidgets(
    'cold launch recovers native remaining time and resolves the same ID once',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'fall.carried': true,
        'sos': '85223456789',
      });
      final book = ContactBook();
      await book.write([const Person('Test contact', '85223456789')]);
      final calls = RecordingCalls(), resolved = <Object?>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'pendingFallAlert' && resolved.isEmpty) {
          return {
            'id': 'test-event',
            'remaining': 2400,
            'score': 0.95,
            'features': List.filled(8, 0.0),
          };
        }
        if (call.method == 'claimFallAlert') return 'resolved';
        if (call.method == 'resolveFallAlert') {
          expect(calls.numbers, ['85223456789']);
          resolved.add(call.arguments);
          return 'resolved';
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
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(FallAlert), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 401));
      await t.pumpAndSettle();
      expect(resolved, ['test-event']);
      expect(calls.numbers, ['85223456789']);
    },
  );
  for (final seconds in [15, 30, 45]) {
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
    'both demos share a cancelable 30s SOS route and stand button 1',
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
        if (c.method == 'allowFallCamera') return true;
        if (c.method == 'fallCapabilities') {
          return {
            'hasGyroscope': false,
            'accelerometerName': 'Test accelerometer',
            'hasAccelerometer': true,
            'accelerometerWakeUp': false,
          };
        }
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

      await tap('Fall Detection (Experimental)');
      await tap('Phone carried detection');
      await tap('Call Stand vision detection');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('fall.stand'), true);
      expect(prefs.getBool('fall.carried'), true);
      expect(find.text('Hardware & background readiness'), findsOneWidget);
      expect(find.text('Not needed — accelerometer-only'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Phone Threshold Only (No NN)'),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Detection engine'), findsOneWidget);
      expect(find.text('Phone Threshold Only (No NN)'), findsOneWidget);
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
