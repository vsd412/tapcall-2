import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/permissions.dart';
import 'package:tapcall_two/preferences.dart';
import 'package:tapcall_two/sos_history.dart';
import 'package:tapcall_two/sos_log_view.dart';
import 'package:tapcall_two/words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('damaged history and contact rows preserve valid neighbors', () async {
    final entry = SosEntry(DateTime.now());
    SharedPreferences.setMockInitialValues({
      'sosHistory': [entry.encode(), '{', '{"time":false}', entry.encode()],
      'homeTiles.v1': [
        '{"name":"A","number":"1"}',
        '{',
        '[]',
        '{"name":"B","number":"2"}',
      ],
    });
    expect(
      SosHistory(
        await SharedPreferences.getInstance(),
      ).entries().map((e) => e.time),
      [entry.time, entry.time],
    );
    expect(
      (await ContactBook().read()).whereType<Person>().map((p) => p.name),
      ['A', 'B'],
    );
  });
  test('cached SOS location includes age in each supported language', () {
    for (final (locale, label) in [
      (locales[0], 'Last known location (1 minute ago)'),
      (locales[1], '最後已知位置（1 分鐘前）'),
      (locales[2], '最后已知位置（1 分钟前）'),
    ]) {
      expect(
        sosMessage(
          'SOS',
          '1,2',
          words: Words.forLocale(locale),
          cached: true,
          ageMinutes: 1,
        ),
        contains(label),
      );
    }
  });
  test('SOS coordinates produce localized labels and a tappable maps link', () {
    final coordinates = formatCoordinates([22.123456, -0.5]);
    expect(
      sosMessage('Help', coordinates),
      'Help\nCurrent location: 22.12346,-0.50000\nView on map: https://maps.google.com/?q=22.12346,-0.50000',
    );
    expect(
      sosMessage(
        '我需要帮助，请给我打电话。',
        coordinates,
        words: const Words.forLocale(
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        ),
      ),
      '我需要帮助，请给我打电话。\n当前位置坐标：22.12346,-0.50000\n在地图上查看位置：https://maps.google.com/?q=22.12346,-0.50000',
    );
    expect(
      sosMessage(
        '我需要幫助，請致電給我。',
        coordinates,
        words: const Words.forLocale(
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        ),
      ),
      '我需要幫助，請致電給我。\n目前位置座標：22.12346,-0.50000\n在地圖上查看位置：https://maps.google.com/?q=22.12346,-0.50000',
    );
    for (final invalid in [
      null,
      <num>[],
      [91, 0],
      [0, double.nan],
    ]) {
      expect(sosMessage('Help', formatCoordinates(invalid)), 'Help');
    }
  });
  test(
    'history prunes on save and load, honors Never, and stays cleared after a late fix',
    () async {
      SharedPreferences.setMockInitialValues({'sosRetention': 0});
      final prefs = await SharedPreferences.getInstance(),
          history = SosHistory(prefs);
      final old = SosEntry(DateTime.now().subtract(const Duration(days: 180)));
      final recent = SosEntry(DateTime.now());
      await history.add(old);
      await history.prune();
      expect(history.entries().length, 1);
      await prefs.setInt('sosRetention', 7);
      await history.add(recent);
      expect(prefs.getStringList('sosHistory'), hasLength(1));
      await prefs.setStringList('sosHistory', [recent.encode(), old.encode()]);
      await history.prune();
      expect(prefs.getStringList('sosHistory'), [recent.encode()]);
      await history.clear();
      await history.locate(recent, '1,2');
      expect(history.entries(), isEmpty);
    },
  );
  testWidgets('clear now allows cancellation and requires confirmation', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    preferences.value = prefs;
    final history = SosHistory(prefs);
    await history.add(SosEntry(DateTime.now()));
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SosLogView())));
    await t.tap(find.text('Clear now'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(history.entries(), hasLength(1));
    await t.tap(find.text('Clear now'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Clear now'));
    await t.pumpAndSettle();
    expect(find.text('No SOS history'), findsOneWidget);
  });
  testWidgets('permissions display Android grants and refresh after settings', (
    t,
  ) async {
    bool allowed = false;
    final actions = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (MethodCall call) async {
      actions.add(call.method);
      if (call.method == 'permissionStatus') {
        return {
          for (final key in [
            'contacts',
            'phone',
            'sms',
            'location',
            'nearby',
            'callNotifications',
            'buttons',
            'return',
          ])
            key: allowed,
        };
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: PermissionsPage())),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Not granted · Find saved'), findsOneWidget);
    await t.tap(find.byTooltip('Open Android settings').first);
    expect(actions.last, 'appSettings');
    allowed = true;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.textContaining('Granted · Find saved'), findsOneWidget);
    expect(find.textContaining('Granted · Answer or decline'), findsOneWidget);
    final notificationButton = find.descendant(
      of: find.widgetWithText(ListTile, 'Notification access (Incoming calls)'),
      matching: find.byType(IconButton),
    );
    await t.ensureVisible(notificationButton);
    await t.tap(notificationButton);
    expect(actions.last, 'notificationAccess');
    await t.ensureVisible(find.text('One-tap video confirm & return after calls'));
    await t.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, 'One-tap video confirm & return after calls'),
        matching: find.byType(IconButton),
      ),
    );
    expect(actions.last, 'accessibility');
  });
}
