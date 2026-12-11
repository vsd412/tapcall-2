import 'package:flutter/services.dart';

enum CallOutcome { opened, ignored, invalid, permission, manual, missing, unavailable }

/// Implement this contract for an additional calling app or platform.
abstract interface class CallProvider {
  Future<CallOutcome> video(String number, {String? name});
  Future<CallOutcome> chat(String number);
  Future<bool> allowLookup();
}

class WhatsApp implements CallProvider {
  static const _channel = MethodChannel('tapcall/whatsapp');

  @override
  Future<CallOutcome> video(String number, {String? name}) => _open(
    'video',
    name == null ? number : {'number': number, 'name': name},
  );
  @override
  Future<CallOutcome> chat(String number) => _open('chat', number);
  @override
  Future<bool> allowLookup() async =>
      await _channel.invokeMethod<bool>('allowLookup') ?? false;

  Future<CallOutcome> _open(String method, Object arguments) async {
    final result = await _channel.invokeMethod<String>(method, arguments);
    return CallOutcome.values.firstWhere(
      (s) => s.name == result,
      orElse: () => CallOutcome.unavailable,
    );
  }
}
