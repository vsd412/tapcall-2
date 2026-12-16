import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/camera_link.dart';
import 'package:tapcall_two/camera_settings.dart';

void main() {
  const channel = MethodChannel('tapcall/device');
  const ip = '192.168.1.14';
  for (final cancel in [false, true]) {
    testWidgets('Pair by physical confirmation, cancel = $cancel', (t) async {
      SharedPreferences.setMockInitialValues({});
      final link = CameraLink(
        await SharedPreferences.getInstance(),
        (_, _) => fail('Pairing must never start SOS'),
      );
      addTearDown(link.dispose);
      final messenger = t.binding.defaultBinaryMessenger;
      final finish = Completer<String?>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'messageTestStatus') return {};
        final args = call.arguments as Map;
        expect(args.containsKey('code'), isFalse);
        calls.add(call.method);
        switch (call.method) {
          case 'cameraLinkAddress':
            return '';
          case 'cameraLinkRequest':
            expect(args['ip'], ip);
            return '123AB-567CD';
          case 'cameraLinkFinish':
            expect(args['label'], '123AB-567CD');
            return finish.future;
          case 'cameraLinkCancel':
            finish.complete(null);
            return '';
          case 'cameraLinkPair':
            expect(args['ip'], ip);
            return ip;
          default:
            fail('Unexpected method ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      t.view.physicalSize = const Size(1080, 2100);
      t.view.devicePixelRatio = 1.5;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                CameraSettings(link: link, connected: false, stand: false),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('SOS video and messaging'));
      await t.pumpAndSettle();
      await t.tap(find.text('Pair camera'));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await t.enterText(find.byType(TextField), '256.0');
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('Check the camera IP.'), findsOneWidget);
      await t.enterText(find.byType(TextField), ip);
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('123AB-567CD'), findsOneWidget);
      if (cancel) {
        await t.tap(find.text('Cancel'));
      } else {
        finish.complete(ip);
      }
      await t.pumpAndSettle();
      expect(
        find.text('Camera verified'),
        cancel ? findsNothing : findsOneWidget,
      );
      expect(calls.contains('cameraLinkCancel'), cancel);
      if (!cancel) {
        await t.tap(find.text('Check Wi-Fi'));
        await t.pumpAndSettle();
        expect(calls.last, 'cameraLinkPair');
        expect(calls.where((m) => m == 'cameraLinkRequest').length, 1);
      }
      expect(link.armed, isFalse);
    });
  }
}
