import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'family_wifi.dart';
import 'preferences.dart';

const familyTest = kDebugMode && bool.fromEnvironment('TAPCALL_FAMILY_TEST');
final family = FamilySession();
bool get caregiverMode =>
    preferences.value?.getBool('family.caregiver') == true;

class FamilyMessage {
  const FamilyMessage(this.id, this.fields, {this.pending = false});
  final String id;
  final Map<String, dynamic> fields;
  final bool pending;
  String get text => fields['body'] as String;
  bool has(String key) => fields.containsKey(key);
  DateTime? time(String key) => (fields[key] as Timestamp?)?.toDate().toLocal();
}

class FamilySession extends ChangeNotifier {
  FamilySession({
    bool Function()? caregiver,
    this.wifiAddress = familyWifiAddress,
  }) : _caregiver = caregiver ?? (() => caregiverMode);

  final bool Function() _caregiver;
  final Future<InternetAddress> Function() wifiAddress;
  bool local = !familyTest;
  bool cloudAvailable = familyTest;
  FamilyWifi? _wifi;
  WifiProblem? wifiProblem;
  int _lastId = 0;
  Map<String, dynamic> link = {};
  List<FamilyMessage> messages = [];
  bool ready = false, busy = false, cached = false, pushReady = false;
  bool failed = false, unavailable = false;
  String? get pair => link['pair'];
  bool get expired =>
      link['expires'] is int &&
      DateTime.now().millisecondsSinceEpoch >= link['expires'];
  bool get connected =>
      pair != null && link['role'] == (_caregiver() ? 'caregiver' : 'senior');
  FamilyMessage? get next {
    for (final m in messages) {
      if (!m.has('confirmed')) return m;
    }
    return null;
  }

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _device;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _feed;
  StreamSubscription<String>? _tokens;
  Timer? _expiry;
  String _language = 'en';
  final _writes = <String>{};
  CollectionReference<Map<String, dynamic>> get _collection =>
      FirebaseFirestore.instance.collection('pairs/$pair/messages');

  static Future<void>? _emulatorSetup;

  static Future<void> _connectEmulators() async {
    const host = '127.0.0.1';
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        projectId: 'demo-tapcall',
        appId: '1:123456789000:android:1234567890abcdef123456',
        messagingSenderId: '123456789000',
        apiKey: 'demo-key',
      ),
    );
    if (Firebase.app().options.projectId != 'demo-tapcall') {
      throw StateError('Unexpected test project');
    }
    await FirebaseAuth.instance.useAuthEmulator(
      host,
      9099,
      automaticHostMapping: false,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      host,
      8080,
      automaticHostMapping: false,
    );
  }

  Future<void> restore(String language) async {
    if (!familyTest) {
      try {
        cloudAvailable =
            await const MethodChannel(
              'tapcall/device',
            ).invokeMethod<bool>('familyCloudConfigured') ==
            true;
      } on PlatformException {
        cloudAvailable = false;
      } on MissingPluginException {
        cloudAvailable = false;
      }
    }
    if (cloudAvailable &&
        !busy &&
        link.isEmpty &&
        preferences.value?.getBool('family.enabled') == true) {
      local = false;
      await start(language, requestPermission: false);
    } else {
      notifyListeners();
    }
  }

  bool get canSwitch =>
      !busy &&
      link.isEmpty &&
      (local ||
          preferences.value?.getBool('family.enabled') != true ||
          (ready && !cached));

  Future<void> switchTransport() async {
    if (!canSwitch || familyTest || !cloudAvailable) return;
    busy = true;
    notifyListeners();
    try {
      if (!local) {
        await _device?.cancel();
        await _feed?.cancel();
        await _tokens?.cancel();
        _device = null;
        _feed = null;
        _tokens = null;
        _expiry?.cancel();
        await savePreference('family.enabled', false, notify: false);
      }
      local = !local;
      ready = failed = unavailable = cached = pushReady = false;
      wifiProblem = null;
      messages = [];
    } catch (error) {
      _error(error);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> start(String language, {bool requestPermission = true}) async {
    if (busy || local) return;
    _language = language;
    busy = true;
    failed = unavailable = false;
    notifyListeners();
    try {
      try {
        if (familyTest) {
          await (_emulatorSetup ??= _connectEmulators());
        } else if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp();
        }
      } catch (_) {
        unavailable = true;
        return;
      }
      final auth = FirebaseAuth.instance;
      final user = auth.currentUser ?? (await auth.signInAnonymously()).user!;
      await savePreference('family.enabled', true, notify: false);
      await _device?.cancel();
      _device = FirebaseFirestore.instance
          .collection('devices')
          .doc(user.uid)
          .snapshots(includeMetadataChanges: true)
          .listen((doc) {
            ready = true;
            cached = doc.metadata.isFromCache;
            final old = pair;
            link = Map<String, dynamic>.from(doc.data()?['link'] ?? {});
            _expiry?.cancel();
            if (link['expires'] != null && !expired) {
              _expiry = Timer(
                DateTime.fromMillisecondsSinceEpoch(
                  link['expires'],
                ).difference(DateTime.now()),
                notifyListeners,
              );
            }
            if (old != pair || _feed == null) _subscribe();
            notifyListeners();
          }, onError: _error);
      if (!familyTest) unawaited(_notifications(requestPermission));
    } catch (e) {
      _error(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _notifications(bool ask) async {
    try {
      final service = FirebaseMessaging.instance;
      final permission = ask
          ? await service.requestPermission()
          : await service.getNotificationSettings();
      if (permission.authorizationStatus != AuthorizationStatus.authorized) {
        pushReady = false;
        notifyListeners();
        return;
      }
      await service.setAutoInitEnabled(true);
      await _tokens?.cancel();
      _tokens = service.onRegistered.listen(
        _register,
        onError: (Object error) {
          pushReady = false;
          notifyListeners();
        },
      );
      await service.register();
    } catch (_) {
      pushReady = false;
      notifyListeners();
    }
  }

  Future<void> _register(String token) async {
    try {
      await _request({
        'action': 'register',
        'token': token,
        'language': _language,
      });
      pushReady = true;
    } catch (_) {
      pushReady = false;
    }
    notifyListeners();
  }

  void _error(Object error) {
    if (familyTest) {
      debugPrint(
        'Family test error ${error is FirebaseException ? error.code : error.runtimeType}',
      );
    }
    failed = true;
    notifyListeners();
  }

  Future<void> _request(Map<String, dynamic> data) async {
    if (familyTest) {
      // Use only the emulator identity. The native callable client also
      // consults the push SDK, which has no credentials in the USB build.
      if (Firebase.app().options.projectId != 'demo-tapcall') {
        throw StateError('Unexpected test project');
      }
      final token = await FirebaseAuth.instance.currentUser!.getIdToken();
      final response = await http
          .post(
            Uri.http('127.0.0.1:5001', '/demo-tapcall/us-central1/familyLink'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'data': data}),
          )
          .timeout(const Duration(seconds: 40));
      if (response.statusCode != 200 ||
          jsonDecode(response.body)['result'] == null) {
        throw StateError('Test pairing failed (${response.statusCode})');
      }
      return;
    }
    await FirebaseFunctions.instanceFor(
      region: 'asia-east2',
    ).httpsCallable('familyLink').call(data);
  }

  Future<void> action(String name, {String? code}) async {
    if (busy) return;
    if (local) return _localAction(name, code);
    if (!ready) return;
    busy = true;
    failed = false;
    notifyListeners();
    try {
      await _request({
        'action': name,
        if (code != null) 'code': code,
        if (name == 'approve') 'pin': link['pin'],
      });
    } catch (e) {
      _error(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void _subscribe() {
    unawaited(_feed?.cancel());
    _feed = null;
    messages = [];
    final current = pair;
    if (!connected) return;
    _feed = _collection
        .orderBy('sent')
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) {
            if (current != pair) return;
            messages = [
              for (final doc in snapshot.docs)
                FamilyMessage(
                  doc.id,
                  doc.data(),
                  pending: doc.metadata.hasPendingWrites,
                ),
            ];
            if (!_caregiver()) {
              for (final m in messages) {
                if (!m.has('received')) receipt(m, 'received');
              }
            }
            notifyListeners();
          },
          onError: (Object e) {
            if (current != pair) return;
            messages = [];
            _feed = null;
            _error(e);
          },
        );
  }

  bool get queueFull =>
      local && messages.length >= 100 && !messages.first.has('confirmed');

  void send(String body) {
    if (!connected ||
        queueFull ||
        !_caregiver() ||
        body.trim().isEmpty ||
        body.length > 500) {
      return;
    }
    if (local) {
      final id = (++_lastId).toString();
      _addLocal(id, body.trim());
      _wifi!.send({'type': 'message', 'id': id, 'body': body.trim()});
      notifyListeners();
      return;
    }
    failed = false;
    unawaited(
      _collection
          .doc()
          .set({'body': body.trim(), 'sent': FieldValue.serverTimestamp()})
          .catchError(_error),
    );
  }

  // Local snapshots include pending server timestamps, even while offline.
  // Treat a present but unresolved field as recorded to avoid duplicate taps.
  void receipt(FamilyMessage m, String key) {
    if (!connected ||
        _caregiver() ||
        m.has(key) ||
        !messages.any((item) => item.id == m.id && !item.has(key))) {
      return;
    }
    if (local) {
      _markLocal(m.id, key);
      _wifi!.send({'type': 'receipt', 'id': m.id, 'key': key});
      notifyListeners();
      return;
    }
    final id = '${m.id}/$key';
    if (!_writes.add(id)) return;
    unawaited(
      _collection
          .doc(m.id)
          .update({key: FieldValue.serverTimestamp()})
          .catchError(_error)
          .whenComplete(() => _writes.remove(id)),
    );
  }

  void _endLocal([WifiProblem? problem]) {
    _wifi?.close();
    _wifi = null;
    _lastId = 0;
    link = {};
    messages = [];
    wifiProblem = problem;
    notifyListeners();
  }

  Future<void> _localAction(String name, String? code) async {
    if (name == 'cancel') return _endLocal();
    if (name == 'approve' && !_caregiver() && link['pin'] != null) {
      _wifi!.send({'type': 'approved'});
      _pairedLocal();
      return;
    }
    if (link.isNotEmpty || name != (_caregiver() ? 'claim' : 'invite')) return;
    busy = true;
    wifiProblem = null;
    notifyListeners();
    final wifi = _wifi = FamilyWifi(
      address: wifiAddress,
      onPin: (pin) {
        link = {'pin': pin};
        notifyListeners();
      },
      onPacket: _localPacket,
      onFailure: _endLocal,
    );
    try {
      if (_caregiver()) {
        await wifi.join(code ?? '');
      } else {
        link = {'code': await wifi.invite()};
      }
    } catch (e) {
      _endLocal(
        e is WifiProblem
            ? e
            : _caregiver()
            ? WifiProblem.invitation
            : WifiProblem.network,
      );
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void _pairedLocal() {
    _wifi!.approved();
    link = {'role': _caregiver() ? 'caregiver' : 'senior', 'pair': 'wifi'};
    notifyListeners();
  }

  void _localPacket(Map<String, dynamic> packet) {
    final type = packet['type'];
    if (_caregiver() && link['pin'] != null && type == 'approved') {
      _pairedLocal();
      return;
    }
    if (!connected) throw const FormatException();
    final id = packet['id'] as String;
    if (!_caregiver() && type == 'message') {
      final body = packet['body'] as String;
      if (queueFull ||
          body.trim().isEmpty ||
          body.length > 500 ||
          id != '${_lastId + 1}') {
        throw const FormatException();
      }
      _lastId++;
      _addLocal(id, body);
      receipt(messages.last, 'received');
    } else if (_caregiver() && type == 'receipt') {
      _markLocal(id, packet['key'] as String);
      notifyListeners();
    } else {
      throw const FormatException();
    }
  }

  void _addLocal(String id, String body) {
    messages.add(FamilyMessage(id, {'body': body, 'sent': Timestamp.now()}));
    // Only retain recent history. Never evict an unconfirmed message.
    if (messages.length > 100 && messages.first.has('confirmed')) {
      messages.removeAt(0);
    }
  }

  void _markLocal(String id, String key) {
    if (!const {'received', 'shown', 'played', 'confirmed'}.contains(key)) {
      throw const FormatException();
    }
    final index = messages.indexWhere((item) => item.id == id);
    if (index == -1 || messages[index].has(key)) return;
    messages[index] = FamilyMessage(id, {
      ...messages[index].fields,
      key: Timestamp.now(),
    });
  }
}
