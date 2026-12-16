import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tapcall_two/family_session.dart';
import 'package:tapcall_two/family_wifi.dart';

Future<InternetAddress> loopback() async => InternetAddress.loopbackIPv4;

Future<void> until(bool Function() condition) async {
  for (var i = 0; i < 300; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for the other phone');
}

void main() {
  late FamilySession senior, caregiver;
  setUp(() {
    senior = FamilySession(caregiver: () => false, wifiAddress: loopback);
    caregiver = FamilySession(caregiver: () => true, wifiAddress: loopback);
  });
  tearDown(() async {
    await senior.action('cancel');
    await caregiver.action('cancel');
  });

  Future<String> invite() async {
    await senior.action('invite');
    expect(senior.wifiProblem, isNull);
    final code = senior.link['code'] as String;
    expect(code, matches(r'^00001[0-9]{7}$'));
    expect(senior.canSwitch, isFalse);
    return code;
  }

  Future<void> claim(String code) async {
    await caregiver.action('claim', code: code);
    expect(caregiver.wifiProblem, isNull);
    await until(() => senior.link['pin'] != null);
    expect(senior.link['pin'], matches(r'^[0-9]{6}$'));
    expect(caregiver.link['pin'], senior.link['pin']);
    expect(senior.link.containsKey('code'), isFalse);
    expect(caregiver.canSwitch, isFalse);
  }

  test(
    'two sockets, approval, ordered messages and distinct receipts',
    () async {
      await claim(await invite());
      await caregiver.action('approve');
      caregiver.send('before approval');
      expect(caregiver.messages, isEmpty);
      expect(senior.connected, isFalse);
      await senior.action('approve');
      await until(() => caregiver.connected);
      expect(senior.connected, isTrue);
      senior.send('wrong role');
      caregiver.send('  ');
      caregiver.send('a' * 501);
      caregiver.send('今晚見！');
      caregiver.send('After lunch');
      await until(
        () =>
            caregiver.messages.length == 2 &&
            caregiver.messages.last.has('received'),
      );
      final first = senior.next!;
      expect(first.text, '今晚見！');
      expect(first.has('received'), isTrue);
      expect(first.has('shown'), isFalse);
      senior.receipt(first, 'shown');
      senior.receipt(first, 'played');
      await until(() => caregiver.messages.first.has('played'));
      expect(caregiver.messages.first.has('shown'), isTrue);
      expect(caregiver.messages.first.has('confirmed'), isFalse);
      senior.receipt(first, 'confirmed');
      senior.receipt(first, 'confirmed');
      expect(senior.next!.text, 'After lunch');
      await until(() => caregiver.messages.first.has('confirmed'));
      expect(caregiver.messages.first.time('confirmed'), isNotNull);
      expect(caregiver.messages.last.has('confirmed'), isFalse);
      await caregiver.action('cancel');
      await until(() => !senior.connected);
      expect(senior.wifiProblem, WifiProblem.disconnected);
      expect(senior.messages, isEmpty);
      expect(caregiver.messages, isEmpty);
      expect(senior.canSwitch, isTrue);
      await claim(await invite());
    },
  );

  test(
    'wrong code, retry, one peer per invitation and cancel before approval',
    () async {
      final code = await invite();
      final wrong = code.substring(0, 11) + (code.endsWith('9') ? '0' : '9');
      await caregiver.action('claim', code: wrong);
      expect(caregiver.wifiProblem, WifiProblem.invitation);
      expect(senior.link['code'], code);
      expect(caregiver.link, isEmpty);
      await claim(code);
      final another = FamilySession(
        caregiver: () => true,
        wifiAddress: loopback,
      );
      await another.action('claim', code: code);
      expect(another.link, isEmpty);
      expect(another.wifiProblem, WifiProblem.invitation);
      await senior.action('cancel');
      await until(() => caregiver.link.isEmpty);
      expect(caregiver.canSwitch, isTrue);
    },
  );

  test(
    'unavailable Wi-Fi and malformed invitations do not start a session',
    () async {
      final offline = FamilySession(
        caregiver: () => false,
        wifiAddress: () async => throw WifiProblem.network,
      );
      await offline.action('invite');
      expect(offline.wifiProblem, WifiProblem.network);
      expect(offline.link, isEmpty);
      for (final code in ['999999999999', 'abc', '']) {
        await caregiver.action('claim', code: code);
        expect(caregiver.wifiProblem, WifiProblem.invitation);
        expect(caregiver.link, isEmpty);
      }
    },
  );

  test('invitation expires and releases the listener', () async {
    final problem = Completer<WifiProblem>();
    final host = FamilyWifi(
      address: loopback,
      lifetime: const Duration(milliseconds: 70),
      onPin: (_) => fail('unexpected claim'),
      onPacket: (_) => fail('unexpected packet'),
      onFailure: problem.complete,
    );
    addTearDown(host.close);
    final code = await host.invite();
    expect(await problem.future, WifiProblem.expired);
    await caregiver.action('claim', code: code);
    expect(caregiver.link, isEmpty);
    await invite();
  });
}
