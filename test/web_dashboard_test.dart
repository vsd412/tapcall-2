import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/main.dart';
import 'package:tapcall_two/sos_history.dart';
import 'package:tapcall_two/web_dashboard.dart';
import 'package:tapcall_two/web_dashboard_settings.dart';

void main() {
  test('every private endpoint checks PIN before reading or dispatching', () {
    final api = DashboardApi(
      status: () => throw StateError('unauthorized read'),
      contacts: () => throw StateError('unauthorized read'),
      sos: () => throw StateError('unauthorized read'),
      notice: (_, _) => throw StateError('unauthorized notice'),
    );
    expect(api.pin, matches(r'^[0-9]{6}$'));
    for (final path in ['status', 'contacts', 'sos', 'notice']) {
      for (final pin in [null, 'invalid']) {
        expect(
          api
              .handle(path == 'notice' ? 'POST' : 'GET', '/api/$path', pin)
              .status,
          401,
        );
      }
    }
    api.changePin('012345');
    expect(api.handle('POST', '/api/notice', api.pin, body: '{').status, 400);
    expect(
      api
          .handle(
            'POST',
            '/api/notice',
            api.pin,
            body: '{"message":"  ","sender":"A"}',
          )
          .status,
      400,
    );
    api.changePin('123456');
    expect(api.handle('GET', '/api/status', '012345').status, 401);
    for (var i = 1; i < 10; i++) {
      expect(api.handle('GET', '/api/status', 'invalid').status, 401);
    }
    expect(api.handle('GET', '/api/status', api.pin).status, 429);
  });

  testWidgets(
    'home exposes live tiles and SOS history and speaks incoming notices',
    (t) async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'lock': false,
        'sosHistory': [SosEntry(now, coordinates: '22.3,114.2').encode()],
      });
      final spoken = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'speak') {
          spoken.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      final book = ContactBook();
      await book.write([
        const Person('Lin', '85212345678'),
        const UtilityItem(Utility.time),
      ]);
      await t.pumpWidget(TapCall(book: book, provider: WhatsApp()));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Web Dashboard'), 250);
      await t.tap(find.text('Web Dashboard'));
      await t.pumpAndSettle();
      final dashboard = t
          .widget<WebDashboardSettings>(find.byType(WebDashboardSettings))
          .dashboard;
      expect(dashboard.port, isNull);
      final api = dashboard.api;
      Object get(String path) {
        final reply = api.handle('GET', '/api/$path', api.pin);
        expect(reply.status, 200);
        return jsonDecode(jsonEncode(reply.body)) as Object;
      }

      expect(get('status'), containsPair('totalButtons', 2));
      expect(get('contacts'), [
        {
          'page': 1,
          'slot': 1,
          'type': 'contact',
          'name': 'Lin',
          'number': '85212345678',
        },
        {'page': 1, 'slot': 2, 'type': 'utility', 'name': 'time'},
      ]);
      expect(get('sos'), [
        {'time': now.toUtc().toIso8601String(), 'coordinates': '22.3,114.2'},
      ]);
      DashboardReply send() => api.handle(
        'POST',
        '/api/notice',
        api.pin,
        body: jsonEncode({'sender': 'Lin', 'message': 'I will visit today.'}),
      );
      expect(send().status, 200);
      expect(send().status, 409);
      await t.pumpAndSettle();
      expect(find.text('I will visit today.'), findsOneWidget);
      expect(spoken, ['Lin. I will visit today.']);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Test Incoming Notice'));
      await t.tap(find.text('Test Incoming Notice'));
      await t.pumpAndSettle();
      expect(find.text('Thinking of you today.'), findsOneWidget);
      expect(spoken.last, 'Family. Thinking of you today.');
    },
  );
}
