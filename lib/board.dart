import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// The firmware sends one ASCII line per GATT notification.
int? boardButton(List<int> bytes) {
  final match = RegExp(
    r'^BTN:(1|2|3|251|252|253|254|255)\n$',
  ).firstMatch(String.fromCharCodes(bytes));
  return match == null ? null : int.parse(match[1]!);
}

int? boardFall(List<int> bytes) {
  final match = RegExp(
    r'^FALL:(\d{1,3})\n$',
  ).firstMatch(String.fromCharCodes(bytes));
  if (match == null) return null;
  final score = int.parse(match[1]!);
  return score <= 100 ? score : null;
}

class TapBoard {
  void Function(int)? onFall;
  static final serviceId = Guid('4fafc201-1fb5-459e-8fcc-c5c9c331914b');
  static final outputId = Guid('beb5483e-36e1-4688-b7f5-ea07361b26a8');

  void Function(int)? onVolume;
  void Function()? onMotion;
  BluetoothDevice? _device;
  StreamSubscription<List<int>>? _values;
  StreamSubscription<BluetoothConnectionState>? _state;

  Future<List<BluetoothDevice>> scan() async {
    await FlutterBluePlus.startScan(
      withServices: [serviceId],
      timeout: const Duration(seconds: 5),
    );
    await FlutterBluePlus.isScanning.where((active) => !active).first;
    return FlutterBluePlus.lastScanResults.map((r) => r.device).toList();
  }

  int _generation = 0;
  Future<void> _operations = Future.value();

  Future<void> connect(
    BluetoothDevice device,
    void Function(int) onButton,
    void Function() onLost,
  ) {
    final generation = ++_generation;
    void check() {
      if (generation != _generation) throw StateError('Connection superseded');
    }

    final operation = _operations.then((_) async {
      await _disconnect();
      check();
      _device = device;
      try {
        await device.connect(timeout: const Duration(seconds: 10));
        check();
        final services = await device.discoverServices();
        check();
        final service = services.singleWhere((s) => s.uuid == serviceId);
        final output = service.characteristics.singleWhere(
          (c) => c.uuid == outputId,
        );
        _values = output.onValueReceived.listen((bytes) {
          if (generation != _generation) return;
          final slot = boardButton(bytes);
          if (slot != null) {
            onButton(slot);
            return;
          }
          final score = boardFall(bytes);
          if (score != null) {
            onFall?.call(score);
            return;
          }
          final line = String.fromCharCodes(bytes);
          if (line == 'PIR:1\n') onMotion?.call();
          final match = RegExp(r'^VOL:(\d{1,3})\n$').firstMatch(line);
          if (match != null) {
            final value = int.parse(match[1]!);
            if (value <= 100) onVolume?.call(value);
          }
        });
        await output.setNotifyValue(true);
        check();
        _state = device.connectionState.listen((state) {
          if (generation == _generation &&
              state == BluetoothConnectionState.disconnected) {
            onLost();
          }
        });
      } catch (_) {
        await _disconnect();
        rethrow;
      }
    });
    _operations = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> close() {
    ++_generation;
    return _operations = _operations.then((_) => _disconnect());
  }

  Future<void> _disconnect() async {
    final device = _device;
    _device = null;
    try {
      await _state?.cancel();
    } catch (_) {}
    _state = null;
    try {
      await _values?.cancel();
    } catch (_) {}
    _values = null;
    try {
      await device?.disconnect();
    } catch (_) {}
  }
}
