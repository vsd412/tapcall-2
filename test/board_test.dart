import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tapcall_two/board.dart';
import 'package:tapcall_two/caregiver.dart';
import 'package:tapcall_two/calling.dart';
import 'package:tapcall_two/contacts.dart';
import 'package:tapcall_two/home.dart';

class PendingDevice extends Fake implements BluetoothDevice {
  final started = Completer<void>();
  final release = Completer<void>();
  int disconnects = 0;

  @override
  Future<void> connect({Duration? timeout, int? mtu, bool? autoConnect}) {
    started.complete();
    return release.future;
  }

  @override
  Future<void> disconnect({
    int? timeout,
    bool? queue,
    int? androidDelay,
  }) async {
    disconnects++;
    throw StateError('teardown failed');
  }
}

class FakeBoard extends TapBoard {
  final connectedIds = <String>[];
  late void Function(int) press;
  late void Function() loseConnection;

  List<BluetoothDevice> devices = [BluetoothDevice.fromId('test')];

  @override
  Future<List<BluetoothDevice>> scan() async => devices;

  @override
  Future<void> connect(
    BluetoothDevice device,
    void Function(int) onButton,
    void Function() onLost,
  ) async {
    connectedIds.add(device.remoteId.str);
    press = onButton;
    loseConnection = onLost;
  }
}

class SlowBoard extends FakeBoard {
  final scanning = Completer<void>();
  final pairing = Completer<void>();
  @override
  Future<List<BluetoothDevice>> scan() async {
    await scanning.future;
    return devices;
  }

  @override
  Future<void> connect(
    BluetoothDevice device,
    void Function(int) onButton,
    void Function() onLost,
  ) async {
    await pairing.future;
    await super.connect(device, onButton, onLost);
  }
}

class RetryingBoard extends FakeBoard {
  int attempts = 0;
  @override
  Future<void> connect(
    BluetoothDevice device,
    void Function(int) onButton,
    void Function() onLost,
  ) async {
    attempts++;
    if (attempts == 2 || attempts == 3) throw StateError('Offline');
    await super.connect(device, onButton, onLost);
  }
}

class RecordingCalls implements CallProvider {
  final numbers = <String>[];
  @override
  Future<CallOutcome> video(String number, {String? name}) async {
    numbers.add(number);
    return CallOutcome.opened;
  }

  @override
  Future<CallOutcome> chat(String number) => throw UnsupportedError('chat');
  @override
  Future<bool> allowLookup() => throw UnsupportedError('lookup');
}

void main() {
  testWidgets('stand progress follows scanning and pairing', (t) async {
    SharedPreferences.setMockInitialValues({});
    final board = SlowBoard();
    await t.pumpWidget(
      MaterialApp(
        home: Home(
          book: ContactBook(),
          provider: RecordingCalls(),
          board: board,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Stand offline'));
    await t.pump();
    expect(find.text('Scanning…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    board.scanning.complete();
    await t.pump();
    await t.pump();
    expect(find.text('Connecting…'), findsOneWidget);
    board.pairing.complete();
    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(board.connectedIds, ['test']);
  });
  testWidgets('automatic connection stays silent until a manual tap joins it', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({'board': 'saved'});
    final board = SlowBoard();
    await t.pumpWidget(
      MaterialApp(
        home: Home(
          book: ContactBook(),
          board: board,
          provider: RecordingCalls(),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Stand offline'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await t.tap(find.text('Stand offline'));
    await t.pump();
    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    board.pairing.complete();
    await t.pumpAndSettle();
    expect(board.connectedIds, ['saved']);
    expect(find.text('Stand connected'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets(
    'disconnect, repeated failures and successful retry preserve page two',
    (t) async {
      SharedPreferences.setMockInitialValues({'board': 'saved'});
      final board = RetryingBoard();
      final book = ContactBook();
      await book.write([
        for (var i = 0; i < 4; i++) Person('Person $i', '8521234567$i'),
      ]);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, board: board, provider: RecordingCalls()),
        ),
      );
      await t.pumpAndSettle();
      board.press(255);
      await t.pumpAndSettle();
      board.loseConnection();
      await t.pump();
      for (var attempt = 1; attempt <= 4; attempt++) {
        expect(board.attempts, attempt);
        expect(find.text('2 / 2'), findsOneWidget);
        expect(find.text('Person 3'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Reconnecting…'), findsNothing);
        await t.pump(const Duration(seconds: 5));
        await t.pump();
      }
      expect(find.text('Stand connected'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, board: board, provider: RecordingCalls()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
    },
  );

  for (final closeFirst in [true, false]) {
    test(
      'pending connection preserves its error during cleanup: $closeFirst',
      () async {
        final board = TapBoard(), device = PendingDevice();
        final original = StateError('connect failed');
        final pending = expectLater(
          board.connect(device, (_) => fail('button'), () => fail('lost')),
          throwsA(
            closeFirst
                ? isA<StateError>().having(
                    (e) => e.message,
                    'message',
                    'Connection superseded',
                  )
                : same(original),
          ),
        );
        await device.started.future;
        final closing = closeFirst ? board.close() : null;
        if (closeFirst) {
          device.release.complete();
        } else {
          device.release.completeError(original);
        }
        await pending;
        await closing;
        await board.close();
        expect(device.disconnects, 1);
      },
    );
  }
  test('fall notifications require one complete score from 0 to 100', () {
    for (final score in [0, 88, 100]) {
      expect(boardFall('FALL:$score\n'.codeUnits), score);
    }
    expect(boardFall('FALL:009\n'.codeUnits), 9);
    for (final line in [
      'FALL:101\n',
      'FALL:abc\n',
      'FALL:\n',
      'FALL:0001\n',
      'FALL:88',
      'FALL:88\r\n',
      'xFALL:88\n',
      'FALL:88\n\n',
      'BTN:1\n',
    ]) {
      expect(boardFall(line.codeUnits), isNull);
    }
  });
  test('only complete supported button presses trigger an action', () {
    for (final slot in [1, 2, 3, 251, 252, 253, 254, 255]) {
      expect(boardButton('BTN:$slot\n'.codeUnits), slot);
    }
    for (final text in [
      'BTN:1',
      'REL:1\n',
      'VOL:50\n',
      'PIR:1\n',
      'BTN:250\n',
      'BTN:1\nBTN:2\n',
    ]) {
      expect(boardButton(text.codeUnits), isNull);
    }
  });

  for (final cancelPicker in [false, true]) {
    testWidgets(
      'abandoned pairing reconnects saved stand (picker: $cancelPicker)',
      (t) async {
        SharedPreferences.setMockInitialValues({
          'lock': false,
          'board': 'saved',
        });
        final board = FakeBoard();
        board.devices = cancelPicker
            ? [BluetoothDevice.fromId('a'), BluetoothDevice.fromId('b')]
            : [];
        await t.pumpWidget(
          MaterialApp(
            home: Home(
              book: ContactBook(),
              provider: RecordingCalls(),
              board: board,
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(board.connectedIds, ['saved']);
        board.loseConnection();
        await t.pump();
        await t.tap(find.byTooltip('Settings'));
        await t.pumpAndSettle();
        await t.tap(find.text('Call Stand & Call Controls'));
        await t.pumpAndSettle();
        await t.tap(find.text('Connect Call Stand'));
        await t.pumpAndSettle();
        if (cancelPicker) {
          await t.pump(const Duration(seconds: 6));
          expect(board.connectedIds, ['saved']);
          await t.tapAt(const Offset(3, 3));
          await t.pumpAndSettle();
        }
        await t.pump(const Duration(seconds: 5));
        await t.pump();
        expect(board.connectedIds, ['saved', 'saved']);
      },
    );
  }

  testWidgets(
    'board keys follow the visible page and ignore unavailable slots and rapid taps',
    (t) async {
      SharedPreferences.setMockInitialValues({'lock': false});
      final book = ContactBook();
      await book.write([
        for (var i = 1; i <= 4; i++) Person('Person $i', '8522345678$i'),
        const UtilityItem(Utility.time),
      ]);
      final board = FakeBoard();
      final commands = <Object?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(deviceTools, (call) async {
        if (call.method == 'control') commands.add(call.arguments);
        if (call.method == 'speak' && call.arguments['clock'] == true) {
          commands.add('clock');
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(deviceTools, null));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final calls = RecordingCalls();
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: calls, board: board),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Call Stand & Call Controls'));
      await t.pumpAndSettle();
      await t.tap(find.text('Connect Call Stand'));
      await t.pumpAndSettle();
      board.press(1);
      board.press(251);
      board.press(252);
      await t.pump();
      expect(commands, [251, 252]);
      expect(calls.numbers, isEmpty);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      board.press(255);
      await t.pump();
      expect(find.text('Person 4'), findsOneWidget);
      expect(find.text('Person 1'), findsNothing);
      board.press(3);
      expect(calls.numbers, isEmpty);
      board.press(1);
      board.press(1);
      await t.pumpAndSettle();
      expect(calls.numbers, ['85223456784']);
      board.press(254);
      await t.pump();
      expect(find.text('Person 1'), findsOneWidget);
      board.press(255);
      board.press(255);
      await t.pump();
      expect(find.text('Time'), findsOneWidget);
      board.press(2);
      board.press(3);
      await t.pump();
      expect(calls.numbers, hasLength(1));
      expect(commands.last, 'clock');
      board.loseConnection();
      await t.pump();
      board.press(2);
      expect(calls.numbers, hasLength(1));
      await t.pump(const Duration(seconds: 5));
      await t.pump();
      expect(board.connectedIds, ['test', 'test']);
      await t.pumpWidget(const SizedBox());
      await t.pump();
      final restartedBoard = FakeBoard();
      await t.pumpWidget(
        MaterialApp(
          home: Home(book: book, provider: calls, board: restartedBoard),
        ),
      );
      await t.pumpAndSettle();
      expect(restartedBoard.connectedIds, ['test']);
    },
  );

  testWidgets(
    'top-left stand badge connects when offline, shows notice, and ignores taps when connected',
    (t) async {
      SharedPreferences.setMockInitialValues({'lock': false});
      final board = FakeBoard();
      await t.pumpWidget(
        MaterialApp(
          home: Home(
            book: ContactBook(),
            provider: RecordingCalls(),
            board: board,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Stand offline'), findsOneWidget);
      await t.tap(find.text('Stand offline'));
      await t.pumpAndSettle();
      expect(board.connectedIds, ['test']);
      expect(find.text('Stand connected'), findsOneWidget);
      expect(find.text('Call Stand connected.'), findsOneWidget);
      await t.tap(find.text('Stand connected'));
      await t.pumpAndSettle();
      expect(find.text('Stand connected'), findsOneWidget);
      expect(board.connectedIds, ['test']);
    },
  );
}
