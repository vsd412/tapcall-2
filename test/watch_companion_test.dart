import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/watch_companion.dart';
import 'package:tapcall_two/watch_settings.dart';

void main() {
  testWidgets('watch settings persist options, send cards, and simulate actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      calls.add(call);
      if (call.method == 'sendWatchCheckIn' ||
          call.method == 'sendWatchQuickCard') {
        return true;
      }
      if (call.method == 'drainWatchEvents') return <dynamic>[];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var sosConfirmed = 0;
    final store = WatchCompanion(
      prefs,
      confirmSos: () => sosConfirmed++,
      onError: () {},
    )..start();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: WatchSettings(store))),
    );

    expect(store.enabled, isFalse);
    await tester.tap(find.text('Enable companion'));
    await tester.pumpAndSettle();
    expect(store.enabled, isTrue);

    await tester.tap(find.text('Send Check-In Ping to Watch'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.method == 'sendWatchCheckIn'), isTrue);

    await tester.tap(find.text('Simulate watch “Find Phone”'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.method == 'speak'), isTrue);
    expect(store.history.first.action, 'find');
    expect(sosConfirmed, 0);
  });

  testWidgets('drains queued watch events on resume and respects SOS opt-in', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'watch.enabled': true});
    final prefs = await SharedPreferences.getInstance();
    var pending = <Map<String, dynamic>>[
      {'id': 'ev-1', 'action': 'ok', 'time': 1700000000000},
      {'id': 'ev-2', 'action': 'sos', 'time': 1700000005000},
    ];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(deviceTools, (call) async {
      if (call.method == 'drainWatchEvents') {
        final ack = (call.arguments as Map)['ack'] as List;
        if (ack.isNotEmpty) {
          pending = pending.where((e) => !ack.contains(e['id'])).toList();
        }
        return pending;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var sosConfirmed = 0;
    final store = WatchCompanion(
      prefs,
      confirmSos: () => sosConfirmed++,
      onError: () {},
    );
    addTearDown(store.dispose);

    store.start();
    await tester.pumpAndSettle();

    // Events are logged, but SOS does not fire while allowWatchSos is off.
    expect(store.history.length, 2);
    expect(sosConfirmed, 0);

    // Enable SOS from watch and deliver a new SOS event.
    await store.setOption(WatchOption.allowWatchSos, true);
    pending = [
      {'id': 'ev-3', 'action': 'sos', 'time': 1700000010000},
    ];
    await store.refresh();
    expect(sosConfirmed, 1);
  });
}
