import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/speech_subtitle.dart';

import 'board_test.dart' show FakeBoard, RecordingCalls;

void main() {
  testWidgets(
    'page changes never show captions and stale completion cannot close a newer one',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final book = ContactBook();
      await book.write([
        const UtilityItem(Utility.time),
        const UtilityItem(Utility.time),
      ]);
      final playback = <Completer<bool>>[];
      final pages = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') {
          if (call.arguments['waitForCompletion'] == true) {
            playback.add(Completer<bool>());
            return playback.last.future;
          }
          pages.add(call.arguments['text']);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      await t.pumpWidget(
        MaterialApp(
          home: Home(
            book: book,
            provider: RecordingCalls(),
            board: FakeBoard(),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Medications'));
      await t.pumpAndSettle();
      expect(find.byType(SpeechSubtitle), findsNothing);
      await t.tap(find.byIcon(Icons.chevron_right));
      await t.pumpAndSettle();
      expect(pages, ['Medication list', 'Page 1']);
      expect(find.byType(SpeechSubtitle), findsNothing);
      for (var i = 0; i < 2; i++) {
        await t.tap(find.text('Time').last);
        await t.pumpAndSettle();
      }
      expect(playback.length, 2);
      playback.first.complete(true);
      await t.pump();
      await t.pump(const Duration(seconds: 10));
      expect(find.byType(SpeechSubtitle), findsOneWidget);
      await t.tap(find.byIcon(Icons.close_rounded));
      await t.pumpAndSettle();
      expect(find.byType(SpeechSubtitle), findsNothing);
      playback.last.complete(true);
      await t.pumpAndSettle();
      expect(find.byType(SpeechSubtitle), findsNothing);
    },
  );

  testWidgets(
    'large text and long replies scroll without truncating the body',
    (t) async {
      final reply = 'A long reply. ' * 60;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: SizedBox(
                width: 300,
                height: 260,
                child: SpeechSubtitle(
                  title: 'Check-in greeting',
                  text: reply,
                  heard: 'How are you?',
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.widget<Text>(find.text(reply)).maxLines, isNull);
      await t.drag(find.byType(SingleChildScrollView), const Offset(0, -150));
      await t.pumpAndSettle();
      expect(
        t.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        greaterThan(0),
      );
      expect(find.byIcon(Icons.close_rounded).hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
