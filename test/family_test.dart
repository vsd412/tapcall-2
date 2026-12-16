import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/family_panel.dart';
import 'package:tapcall_two/family_popup.dart';
import 'package:tapcall_two/family_session.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/main.dart';
import 'package:tapcall_two/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const first = FamilyMessage('1', {'body': 'Call after lunch'});
  const second = FamilyMessage('2', {'body': 'See you tomorrow'});
  setUp(() async {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    SharedPreferences.setMockInitialValues({'lock': false});
    preferences.value = await SharedPreferences.getInstance();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceTools, (_) async => null);
  });

  test(
    'unconfirmed queue survives reconstruction and pending confirmation advances once',
    () {
      final session = FamilySession()..messages = [first, second];
      expect(session.next, first);
      final restored = FamilySession()..messages = List.of(session.messages);
      expect(restored.next, first);
      restored.messages[0] = const FamilyMessage('1', {
        'body': 'Call after lunch',
        'confirmed': null,
      }, pending: true);
      expect(restored.next, second);
    },
  );

  testWidgets(
    'display, audio completion and explicit confirmation are distinct',
    (t) async {
      final events = <String>[];
      final playback = Completer<bool>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FamilyPopup(
              message: first,
              receipt: events.add,
              read: () => playback.future,
              stop: () {},
              sos: () => events.add('sos'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(events, ['shown']);
      await t.tap(find.text('Read aloud'));
      await t.pump();
      expect(events, ['shown']);
      playback.complete(true);
      await t.pumpAndSettle();
      expect(events, ['shown', 'played']);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text(first.text), findsOneWidget);
      await t.tap(find.text('SOS'));
      await t.tap(find.text('I got it'));
      expect(events, ['shown', 'played', 'sos', 'confirmed']);
    },
  );

  testWidgets('SOS interrupts speech and never confirms the message', (
    t,
  ) async {
    final events = <String>[];
    final playback = Completer<bool>();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FamilyPopup(
            message: first,
            receipt: events.add,
            read: () => playback.future,
            stop: () => playback.complete(false),
            sos: () => events.add('sos'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Read aloud'));
    await t.pump();
    await t.tap(find.text('SOS'));
    await t.pumpAndSettle();
    expect(events, ['shown', 'sos']);
  });

  testWidgets('protected senior can invite locally without changing roles', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: FamilyPanel(protected: true))),
    );
    await t.pumpAndSettle();
    expect(find.text('Local Wi-Fi'), findsOneWidget);
    expect(find.text('Connect to family service'), findsNothing);
    expect(find.text('Create invitation'), findsOneWidget);
    await t.tap(find.text('Use this phone as caregiver'));
    await t.pumpAndSettle();
    expect(find.text('Switch'), findsNothing);
    expect(caregiverMode, isFalse);
  });

  testWidgets('caregiver role replaces senior home and persists', (t) async {
    await t.pumpWidget(TapCall(book: ContactBook(), provider: WhatsApp()));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Family & caregiver mode'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Family & caregiver mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Family & caregiver mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Use this phone as caregiver'));
    await t.pumpAndSettle();
    await t.tap(find.text('Switch'));
    await t.pumpAndSettle();
    expect(caregiverMode, isTrue);
    expect(find.byType(CaregiverDashboard), findsOneWidget);
    expect(find.text('12-digit invitation'), findsOneWidget);
    expect(find.text('Request pairing'), findsOneWidget);
    expect(find.text('Create invitation'), findsNothing);
    expect(find.byType(Home), findsNothing);
    await t.tap(find.text('Switch to senior mode'));
    await t.pumpAndSettle();
    await t.tap(find.text('Switch'));
    await t.pumpAndSettle();
    expect(caregiverMode, isFalse);
    expect(find.byType(Home), findsOneWidget);
  });
}
