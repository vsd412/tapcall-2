import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/photo_frame.dart';
import 'package:tapcall_two/photo_frame_screen.dart';

import 'board_test.dart' show FakeBoard, RecordingCalls;

class PendingCall extends RecordingCalls {
  final result = Completer<CallOutcome>();
  @override
  Future<CallOutcome> video(String number) => result.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const minute = Duration(minutes: 1);
  final frame = find.byType(PhotoFrameScreen);

  test(
    'preferences and ordered album survive reopening, edits and removal',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance(),
          store = PhotoFrameStore(prefs);
      expect(
        [
          store.enabled,
          store.idleMinutes,
          store.slideSeconds,
          store.showWeather,
        ],
        [false, 3, 15, true],
      );
      await store.setEnabled(true);
      await store.setIdleMinutes(10);
      await store.setSlideSeconds(8);
      await store.setShowWeather(false);
      await store.add('/one', 'First');
      await store.add('/two');
      final id = store.photos.first.id;
      await store.updateCaption(id, ' Updated ');
      await prefs.reload();
      final restored = PhotoFrameStore(prefs);
      expect(
        [
          restored.enabled,
          restored.idleMinutes,
          restored.slideSeconds,
          restored.showWeather,
        ],
        [true, 10, 8, false],
      );
      expect(restored.photos.map((p) => p.path), ['/one', '/two']);
      expect(restored.photos.first.id, id);
      expect(restored.photos.first.caption, 'Updated');
      await restored.remove(id);
      expect(store.photos.single.path, '/two');
    },
  );

  Future<FakeBoard> home(
    WidgetTester t, {
    bool enabled = true,
    RecordingCalls? calls,
  }) async {
    SharedPreferences.setMockInitialValues({
      'lock': false,
      'board': 'test',
      'photoFrame.enabled': enabled,
      'photoFrame.idleMinutes': 1,
      'photoFrame.showWeather': false,
    });
    final board = FakeBoard(), book = ContactBook();
    await book.write([const Person('Family', '85223456789')]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      MaterialApp(
        home: Home(
          book: book,
          provider: calls ?? RecordingCalls(),
          board: board,
        ),
      ),
    );
    await t.pumpAndSettle();
    return board;
  }

  testWidgets(
    'idle countdown restarts on activity and wake input is consumed',
    (t) async {
      final calls = RecordingCalls();
      final board = await home(t, calls: calls);
      await t.pump(const Duration(seconds: 50));
      board.press(254);
      await t.pump(const Duration(seconds: 59));
      expect(frame, findsNothing);
      await t.pump(const Duration(seconds: 1));
      expect(frame, findsOneWidget);
      await t.tap(frame);
      await t.pump();
      expect(find.text('Family'), findsOneWidget);
      for (final wake in [
        () => board.press(1),
        () => board.press(251),
        () => board.onMotion!(),
      ]) {
        await t.pump(minute);
        expect(frame, findsOneWidget);
        wake();
        await t.pump();
        expect(find.text('Family'), findsOneWidget);
      }
      expect(calls.numbers, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Settings stays open while idle and preview works when disabled',
    (t) async {
      await home(t);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.pump(minute);
      expect(frame, findsNothing);
      final entry = find.text('Standby Photo Frame');
      await t.scrollUntilVisible(entry, 220);
      await t.tap(entry);
      await t.pumpAndSettle();
      await t.tap(find.text('Enable standby frame'));
      await t.pumpAndSettle();
      await t.tap(find.text('Preview Standby Frame'));
      await t.pumpAndSettle();
      expect(frame, findsOneWidget);
      await t.tap(frame);
      await t.pump(minute);
      expect(find.text('Family'), findsOneWidget);
      expect(frame, findsNothing);
    },
  );

  testWidgets(
    'background time and an active call handoff do not trigger standby',
    (t) async {
      final calls = PendingCall();
      await home(t, calls: calls);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(minute);
      expect(frame, findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.tap(find.text('Family'));
      await t.pump(minute);
      expect(frame, findsNothing);
      calls.result.complete(CallOutcome.opened);
      await t.pumpAndSettle();
      await t.pump(minute);
      expect(frame, findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'deleted images are skipped and an empty album still shows the clock',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final store = PhotoFrameStore(await SharedPreferences.getInstance());
      await store.setShowWeather(false);
      final dir = Directory.systemTemp.createTempSync('tapcall-photos-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/family.png')
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
          ),
        );
      final second = file.copySync('${dir.path}/second.png');
      await store.add('${dir.path}/deleted.png', 'Missing');
      await store.add(file.path, 'Family album');
      await store.add(second.path, 'Second photo');
      await t.pumpWidget(
        MaterialApp(
          home: PhotoFrameScreen(
            store: store,
            wake: () {},
            refreshWeather: () async {},
          ),
        ),
      );
      expect(find.text('Family album'), findsOneWidget);
      expect(find.text('Missing'), findsNothing);
      await t.pump(const Duration(seconds: 15));
      expect(find.text('Second photo'), findsOneWidget);
      second.deleteSync();
      await t.pump(const Duration(seconds: 15));
      expect(find.text('Family album'), findsOneWidget);
      file.deleteSync();
      await t.pump(const Duration(seconds: 15));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Family album'), findsNothing);
      expect(find.textContaining(RegExp(r'^\d{2}:\d{2}$')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
