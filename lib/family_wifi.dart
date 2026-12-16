import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

enum WifiProblem { network, invitation, expired, disconnected }

/// A single foreground session. Only listen on the selected LAN interface,
/// never a wildcard, VPN or cellular address. No discovery broadcast is needed.
Future<InternetAddress> familyWifiAddress() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  for (final pattern in [
    RegExp(r'^(ap|swlan|softap|wlan1|wifi_ap)'),
    RegExp(r'^(wlan|wifi)'),
    RegExp(r'^(eth|en\d)'),
  ]) {
    for (final net in interfaces.where((n) => pattern.hasMatch(n.name))) {
      for (final address in net.addresses) {
        final b = address.rawAddress;
        if (b[0] == 10 ||
            (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
            (b[0] == 192 && b[1] == 168)) {
          return address;
        }
      }
    }
  }
  throw WifiProblem.network;
}

/// The first five digits locate a host on the same private IPv4 /16.
/// The seven random digits are mixed into the key exchange, never sent.
class FamilyWifi {
  FamilyWifi({
    required this.onPin,
    required this.onPacket,
    required this.onFailure,
    this.address = familyWifiAddress,
    this.port = 39463,
    this.lifetime = const Duration(minutes: 10),
  });

  final void Function(String pin) onPin;
  final void Function(Map<String, dynamic> data) onPacket;
  final void Function(WifiProblem problem) onFailure;
  final Future<InternetAddress> Function() address;
  final int port;
  final Duration lifetime;
  ServerSocket? _listener;
  _Channel? _peer;
  Timer? _expiry, _heartbeat;
  bool _closed = false;
  int _attempts = 0;
  static const _timeout = Duration(seconds: 6);

  void _expire() => _fail(WifiProblem.expired);

  Future<String> invite() async {
    final ip = await address();
    final bytes = ip.rawAddress;
    final host = bytes[2] * 256 + bytes[3];
    final random = Random.secure().nextInt(10000000);
    final code =
        '${host.toString().padLeft(5, '0')}${random.toString().padLeft(7, '0')}';
    final server = await ServerSocket.bind(ip, port);
    _listener = server;
    _expiry = Timer(lifetime, _expire);
    server.listen((socket) async {
      final remote = socket.remoteAddress.rawAddress;
      if (_closed ||
          _peer != null ||
          remote[0] != bytes[0] ||
          remote[1] != bytes[1]) {
        socket.destroy();
        return;
      }
      final channel = _peer = _Channel(socket);
      try {
        final pin = await channel
            .handshake(code, senior: true)
            .timeout(_timeout);
        if (_closed) return;
        unawaited(server.close());
        _listener = null;
        _start(channel, pin);
      } catch (_) {
        channel.close();
        _peer = null;
        if (++_attempts >= 6) _expire();
      }
    }, onError: (_) => _fail(WifiProblem.network));
    return code;
  }

  Future<void> join(String code) async {
    if (!RegExp(r'^[0-9]{12}$').hasMatch(code)) throw WifiProblem.invitation;
    final host = int.parse(code.substring(0, 5));
    if (host > 65535) throw WifiProblem.invitation;
    final ip = await address();
    final bytes = Uint8List.fromList(ip.rawAddress);
    bytes[2] = host >> 8;
    bytes[3] = host & 255;
    final target = InternetAddress.fromRawAddress(bytes);
    if (target == ip && !ip.isLoopback) throw WifiProblem.invitation;
    final socket = await Socket.connect(
      target,
      port,
      sourceAddress: ip,
      timeout: _timeout,
    );
    final channel = _peer = _Channel(socket);
    final pin = await channel.handshake(code, senior: false).timeout(_timeout);
    _expiry = Timer(lifetime, _expire);
    _start(channel, pin);
  }

  void _start(_Channel channel, String pin) {
    onPin(pin);
    _heartbeat = Timer.periodic(
      const Duration(seconds: 10),
      (_) => send({'type': 'ping'}),
    );
    unawaited(_listen(channel));
  }

  Future<void> _listen(_Channel channel) async {
    try {
      while (!_closed) {
        final packet = await channel.receive().timeout(
          const Duration(seconds: 35),
        );
        if (!_closed && packet['type'] != 'ping') onPacket(packet);
      }
    } catch (_) {
      _fail(WifiProblem.disconnected);
    }
  }

  void approved() => _expiry?.cancel();

  void send(Map<String, dynamic> packet) {
    if (_closed) return;
    unawaited(
      _peer!.send(packet).catchError((_) => _fail(WifiProblem.disconnected)),
    );
  }

  void _fail(WifiProblem problem) {
    if (_closed) return;
    close();
    onFailure(problem);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _expiry?.cancel();
    _heartbeat?.cancel();
    unawaited(_listener?.close());
    _peer?.close();
  }
}

// Bound each frame before buffering. An invitation never accepts an arbitrary
// length line or a serialized object from the network.
Stream<Uint8List> _frames(Socket socket) async* {
  final header = ByteData(2);
  var offset = 0;
  var body = Uint8List(0);
  await for (final chunk in socket) {
    for (final byte in chunk) {
      if (offset < 2) {
        header.setUint8(offset++, byte);
        if (offset == 2) {
          final length = header.getUint16(0);
          if (length == 0 || length > 4096) throw const FormatException();
          body = Uint8List(length);
        }
      } else {
        body[offset - 2] = byte;
        offset++;
        if (offset == 2 + body.length) {
          yield body;
          offset = 0;
        }
      }
    }
  }
}

class _Channel {
  _Channel(this.socket) : frames = StreamIterator(_frames(socket)) {
    unawaited(socket.done.catchError((_) {}));
  }

  final Socket socket;
  final StreamIterator<Uint8List> frames;
  final _cipher = Chacha20.poly1305Aead();
  late final SecretKey _out, _in;
  int _sent = 0, _received = 0;
  Future<void> _writes = Future.value();

  Future<Uint8List> _read() async {
    if (!await frames.moveNext()) throw const SocketException('Closed');
    return frames.current;
  }

  Future<void> _write(List<int> bytes) {
    socket.add([bytes.length >> 8, bytes.length & 255, ...bytes]);
    return socket.flush();
  }

  /// Fresh keys per attempt. Bind both public keys in role order and derive
  /// separate keys for each direction plus a number to compare in person.
  Future<String> handshake(String code, {required bool senior}) async {
    final exchange = X25519();
    final pair = await exchange.newKeyPair();
    final local = (await pair.extractPublicKey()).bytes;
    await _write(local);
    final remote = await _read();
    if (remote.length != 32) throw const FormatException();
    final secret = await exchange.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(remote, type: KeyPairType.x25519),
    );
    if ((await secret.extractBytes()).every((b) => b == 0)) {
      throw const FormatException();
    }
    final material = await Hkdf(hmac: Hmac.sha256(), outputLength: 68)
        .deriveKey(
          secretKey: secret,
          nonce: ascii.encode('TapCall Wi-Fi v1'),
          info: [
            ...(senior ? local : remote),
            ...(senior ? remote : local),
            ...ascii.encode(code),
          ],
        );
    final keys = material.bytes;
    final host = SecretKey(keys.sublist(0, 32));
    final guest = SecretKey(keys.sublist(32, 64));
    _out = senior ? host : guest;
    _in = senior ? guest : host;
    if (!senior) await send({'type': 'claim'});
    if ((await receive())['type'] != (senior ? 'claim' : 'verify')) {
      throw const FormatException();
    }
    if (senior) await send({'type': 'verify'});
    final number = ByteData.sublistView(Uint8List.fromList(keys)).getUint32(64);
    return (number % 1000000).toString().padLeft(6, '0');
  }

  Uint8List _nonce(int count) =>
      (ByteData(12)..setUint64(4, count)).buffer.asUint8List();

  Future<void> send(Map<String, dynamic> data) =>
      _writes = _writes.then((_) async {
        final box = await _cipher.encrypt(
          utf8.encode(jsonEncode(data)),
          secretKey: _out,
          nonce: _nonce(_sent++),
        );
        await _write(box.concatenation(nonce: false));
      });

  Future<Map<String, dynamic>> receive() async {
    final bytes = await _read();
    if (bytes.length <= 16) throw const FormatException();
    final split = bytes.length - 16;
    final clear = await _cipher.decrypt(
      SecretBox(
        bytes.sublist(0, split),
        nonce: _nonce(_received++),
        mac: Mac(bytes.sublist(split)),
      ),
      secretKey: _in,
    );
    return jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
  }

  void close() {
    socket.destroy();
    unawaited(frames.cancel());
  }
}
