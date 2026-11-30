import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/companion_mode.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';
import 'package:tapcall_two/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const live = SeniorConnection('http://192.168.1.42:8765', '012345', false);

  test('connection settings survive reloading preferences', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(appRole(prefs), AppRole.senior);
    expect(SeniorConnection.read(prefs).demo, isTrue);
    await live.save(prefs);
    SharedPreferences.resetStatic();
    final restored = SeniorConnection.read(
      await SharedPreferences.getInstance(),
    );
    expect(restored.demo, isFalse);
    expect(restored.host, live.host);
    expect(restored.pin, live.pin);
  });

  test('wrong PIN stops refresh before requesting personal data', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/status');
      return http.Response('', 401);
    });
    await expectLater(
      CompanionApi(live, client).fetch(),
      throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 401)),
    );
  });

  test(
    'fetches status, ordered buttons and SOS history and sends UTF-8 notices',
    () async {
      final paths = <String>[];
      final client = MockClient((r) async {
        expect(r.headers['X-TapCall-Pin'], live.pin);
        expect(r.followRedirects, isFalse);
        expect(r.url.origin, live.host);
        paths.add(r.url.path);
        final Object payload;
        switch ((r.method, r.url.path)) {
          case ('GET', '/api/status'):
            payload = {
              'connected': false,
              'language': 'zh-HK',
              'theme': 'dark',
              'lockEnabled': true,
              'totalButtons': 2,
            };
          case ('GET', '/api/contacts'):
            payload = [
              {
                'page': 1,
                'slot': 1,
                'name': '阿明',
                'type': 'contact',
                'number': '12345678',
              },
              {'page': 1, 'slot': 2, 'name': 'time', 'type': 'utility'},
            ];
          case ('GET', '/api/sos'):
            payload = [
              {'time': '2026-03-10T12:34:00Z', 'coordinates': '22.30,114.17'},
              {'time': '2026-03-09T12:00:00Z', 'coordinates': null},
            ];
          case ('POST', '/api/notice'):
            expect(jsonDecode(utf8.decode(r.bodyBytes)), {
              'sender': '家人',
              'message': '六點見',
            });
            payload = {'sent': true};
          default:
            throw StateError('Unexpected endpoint');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
      });
      final api = CompanionApi(live, client), data = await api.fetch();
      expect(data.status, (
        stand: false,
        lock: true,
        language: 'zh-HK',
        theme: 'dark',
        count: 2,
      ));
      expect(data.buttons.first.name, '阿明');
      expect(data.buttons.last, (page: 1, slot: 2, name: 'time', number: null));
      expect(data.alerts.first.time.toUtc(), DateTime.utc(2026, 3, 10, 12, 34));
      expect(data.alerts.last.coordinates, isNull);
      await api.sendNotice(' 家人 ', '六點見');
      expect(
        paths,
        unorderedEquals([
          '/api/status',
          '/api/contacts',
          '/api/sos',
          '/api/notice',
        ]),
      );
    },
  );

  test(
    'demo has multiple pages, a located alert and an offline notice feed',
    () async {
      final api = CompanionApi(
        const SeniorConnection('', '', true),
        MockClient((_) async => throw StateError('Demo made an HTTP request')),
      );
      final demo = await api.fetch();
      expect(demo.status.count, demo.buttons.length);
      expect(demo.buttons.last.page, 2);
      expect(demo.alerts.first.coordinates, isNotNull);
      await api.sendNotice('Mei', 'See you soon');
      await api.fetch();
      expect(api.demoNotices.single, (sender: 'Mei', message: 'See you soon'));
    },
  );

  testWidgets(
    'Chinese dark preview composes a notice and validates connection setup',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'appRole': 'caregiver',
        'language': 3,
        'theme': 2,
      });
      await t.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(TapCall(book: ContactBook(), provider: WhatsApp()));
      await t.pumpAndSettle();
      expect(find.text('演示预览'), findsOneWidget);
      expect(
        Theme.of(t.element(find.text('照护者模式'))).brightness,
        Brightness.dark,
      );
      await t.tap(find.text('连接设置'));
      await t.pumpAndSettle();
      await t.tap(find.byType(SwitchListTile));
      await t.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(t.widget<TextField>(fields.last).obscureText, isTrue);
      await t.tap(find.text('测试并连接'));
      await t.pumpAndSettle();
      expect(find.text('请输入手机网址和六位数 PIN。'), findsOneWidget);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '阿明');
      await t.enterText(find.byType(TextField).last, '六点见');
      await t.pumpAndSettle();
      final send = find.text('发送通知至老人屏幕');
      await t.ensureVisible(send);
      await t.tap(send);
      await t.pumpAndSettle();
      expect(find.widgetWithText(ListTile, '六点见'), findsOneWidget);
      expect(find.text('已加入演示动态'), findsOneWidget);
    },
  );

  testWidgets(
    'confirmed role switches survive restart and preserve senior buttons',
    (t) async {
      SharedPreferences.setMockInitialValues({'lock': false});
      final book = ContactBook();
      await book.write([const Person('Family', '12345678')]);
      Future<void> start() async {
        await t.pumpWidget(TapCall(book: book, provider: WhatsApp()));
        await t.pumpAndSettle();
      }

      await start();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      final entry = find.text('App Mode (Senior / Caregiver)');
      await t.scrollUntilVisible(entry, 240);
      await t.tap(entry);
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(appRole(prefs), AppRole.senior);
      await t.tap(entry);
      await t.pumpAndSettle();
      await t.tap(
        find.widgetWithText(FilledButton, 'Switch to Caregiver Mode'),
      );
      await t.pumpAndSettle();
      expect(find.text('Demo Preview'), findsOneWidget);
      expect(appRole(prefs), AppRole.caregiver);
      await t.pumpWidget(const SizedBox());
      SharedPreferences.resetStatic();
      await start();
      expect(find.byType(Home), findsNothing);
      await t.tap(find.text('Switch to Senior Mode'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Switch to Senior Mode'));
      await t.pumpAndSettle();
      expect(find.text('Family'), findsOneWidget);
      expect(appRole(await SharedPreferences.getInstance()), AppRole.senior);
    },
  );
}
