import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fall_detection.dart';
import 'camera_link.dart';
import 'words.dart';

class FallEvent {
  const FallEvent(this.at, this.mode, this.score, this.outcome, this.demo);
  final DateTime at;
  final FallMode mode;
  final double score;
  final String outcome;
  final bool demo;
  String encode() =>
      jsonEncode([at.millisecondsSinceEpoch, mode.name, score, outcome, demo]);
  static FallEvent? decode(String data) {
    try {
      final v = jsonDecode(data) as List;
      return FallEvent(
        DateTime.fromMillisecondsSinceEpoch(v[0] as int),
        FallMode.values.byName(v[1] as String),
        (v[2] as num).toDouble(),
        v[3] as String,
        v[4] as bool,
      );
    } catch (_) {
      return null;
    }
  }
}

class FallHistory {
  FallHistory(this.prefs);
  final SharedPreferences prefs;
  static const key = 'fall.events';
  List<FallEvent> get events => (prefs.getStringList(key) ?? [])
      .map(FallEvent.decode)
      .whereType<FallEvent>()
      .where(
        (e) =>
            !e.at.isBefore(DateTime.now().subtract(const Duration(days: 30))),
      )
      .toList();
  Future<bool> prune() =>
      prefs.setStringList(key, events.map((e) => e.encode()).toList());
  Future<bool> add(FallEvent event) => prefs.setStringList(key, [
    event.encode(),
    ...events.map((e) => e.encode()),
  ]);
  Future<bool> clear() => prefs.remove(key);
}

extension FallPreferences on SharedPreferences {
  bool get carriedEnabled =>
      getBool('fall.carried') ??
      ((getBool('fall.enabled') ?? false) &&
          getString('fall.mode') != FallMode.standVision.name);
  bool get standEnabled =>
      getBool('fall.stand') ??
      ((getBool('fall.enabled') ?? false) &&
          getString('fall.mode') == FallMode.standVision.name);
}

class FallMonitor extends ChangeNotifier {
  FallMonitor(this.prefs, this.alert) {
    if (kDebugMode &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_watchDesktop());
    }
  }

  static const _usb = MethodChannel('tapcall/usbShadow');
  int _syncGeneration = 0;
  bool _watching = false;
  Future<void> _watchDesktop() async {
    _watching = true;
    _usb.setMethodCallHandler((call) async {
      if (call.method == 'changed') await _syncShadow(call.arguments as bool?);
    });
    try {
      final current = await _usb.invokeMethod<bool>('read');
      if (current != null && _syncGeneration == 0) await _syncShadow(current);
    } on MissingPluginException {
      // Hosts without the optional demo bridge retain the local preference.
    } on PlatformException {
      return;
    }
  }

  bool? _desktopShadow;
  bool get desktopControlled => _desktopShadow != null;

  Future<void> _syncShadow(bool? value) async {
    if (_closed) return;
    final revision = ++_syncGeneration;
    if (value is bool) {
      _desktopShadow = value;
      notifyListeners();
    }
    // Native writes the existing preference even when Flutter is backgrounded.
    // Retain the most recent setting when the USB owner releases the control.
    await prefs.reload();
    if (_closed || revision != _syncGeneration) return;
    if (value == null) _desktopShadow = null;
    notifyListeners();
  }

  final SharedPreferences prefs;
  final void Function(FallReading, bool) alert;
  late final camera = CameraLink(prefs, (id, suspect) {
    if (_closed || pending || shadowMode) return false;
    // USB reports an event class, without a calibrated confidence score.
    _accept(
      FallReading(
        FallMode.standVision,
        -1,
        const [],
        cameraId: id,
        suspected: suspect,
      ),
      false,
    );
    return pending;
  });
  final classifier = FallNeuralClassifier();
  bool get carriedEnabled => prefs.carriedEnabled;
  bool get standEnabled => prefs.standEnabled;
  bool get enabled => carriedEnabled || standEnabled;

  Future<bool> setDetectionEnabled(FallMode source, bool value) async {
    // Preserve the other source's legacy value before updating the master flag.
    final carried = source == FallMode.carried;
    final other = carried ? 'fall.stand' : 'fall.carried';
    if (!prefs.containsKey(other) &&
        !await prefs.setBool(other, carried ? standEnabled : carriedEnabled)) {
      return false;
    }
    if (!await prefs.setBool(carried ? 'fall.carried' : 'fall.stand', value)) {
      return false;
    }
    return prefs.setBool('fall.enabled', enabled);
  }

  FallDetector get detector =>
      prefs.getString('fall.detector') == FallDetector.threshold.name
      ? FallDetector.threshold
      : FallDetector.neural;
  FallSensitivity get sensitivity => FallSensitivity.values.firstWhere(
    (v) => v.name == prefs.getString('fall.sensitivity'),
    orElse: () => FallSensitivity.balanced,
  );
  int get seconds => [15, 30, 45].contains(prefs.getInt('fall.seconds'))
      ? prefs.getInt('fall.seconds')!
      : 30;
  static const device = MethodChannel('tapcall/device');
  bool get shadowMode =>
      _desktopShadow ?? prefs.getBool('fall.shadow') ?? false;
  String? eventId;
  Duration? remaining;
  bool polling = false;
  Map<dynamic, dynamic> capabilities = {};
  Future<void> checkHardware() async {
    try {
      final data = await device.invokeMapMethod('fallCapabilities');
      if (_closed || data == null) return;
      capabilities = data;
      if (carriedEnabled &&
          data['serviceRunning'] == true &&
          data['lastFeatures'] is List &&
          !demoReading &&
          !pending) {
        reading = FallReading(
          FallMode.carried,
          data['lastScore'] as double,
          (data['lastFeatures'] as List).cast<double>(),
        );
      }
      if (carriedEnabled && data['stopped'] == true) {
        await setDetectionEnabled(FallMode.carried, false);
      }
      if (!_closed) notifyListeners();
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> nativeConfig({bool arm = false, bool update = false}) async {
    try {
      if (carriedEnabled) {
        await device.invokeMethod(
          update ? 'updateCarriedFallConfig' : 'startCarriedFallService',
          {
            'threshold': sensitivity.threshold,
            'seconds': seconds,
            'shadow': shadowMode,
            'neural': detector == FallDetector.neural,
            'arm': arm,
          },
        );
      } else if (!update) {
        await device.invokeMethod('stopCarriedFallService');
      }
    } on PlatformException {
      if (!_closed) {
        unavailable = true;
        notifyListeners();
      }
    } on MissingPluginException {
      return;
    }
  }

  Future<void> pollNative(
    bool Function() ready,
    void Function(bool) action,
  ) async {
    if (polling || !carriedEnabled || !ready()) return;
    polling = true;
    try {
      final data = await device.invokeMapMethod('pendingFallAlert');
      if (_closed || !carriedEnabled || !ready()) return;
      if (data != null) {
        if (!pending) {
          eventId = data['id'] as String;
          remaining = Duration(milliseconds: data['remaining'] as int);
          pending = true;
          alert(
            FallReading(
              FallMode.carried,
              data['score'] as double,
              (data['features'] as List).cast<double>(),
            ),
            false,
          );
        }
        if (eventId == data['id'] && data['action'] != null) {
          action(data['action'] == 'fall.sos');
        } else if (eventId == data['id'] && data['remaining'] == 0) {
          action(true);
        }
      } else if (!pending) {
        final raw = await device.invokeMethod<String>('fallShadowEvents');
        final rows = jsonDecode(raw ?? '[]') as List;
        if (rows.isEmpty || _closed) return;
        final history = FallHistory(prefs);
        for (final row in rows) {
          final at = DateTime.fromMillisecondsSinceEpoch(row['at'] as int);
          if (!history.events.any(
            (e) => e.at == at && e.outcome == 'shadow_detected',
          )) {
            if (!await history.add(
              FallEvent(
                at,
                FallMode.carried,
                (row['score'] as num).toDouble(),
                'shadow_detected',
                false,
              ),
            )) {
              return;
            }
          }
        }
        await device.invokeMethod('fallShadowEvents', [
          for (final row in rows) row['id'],
        ]);
        if (!_closed) notifyListeners();
      }
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    } finally {
      polling = false;
    }
  }

  FallReading? reading;
  bool demoReading = false;
  int _lastPaint = -250;
  bool unavailable = false, pending = false, _closed = false;
  final _clock = Stopwatch()..start();
  Duration? _last;
  final _poses = <Posture>[];
  StreamSubscription<dynamic>? _source;
  int _generation = 0;

  bool standConnected = false;

  void setStandConnected(bool connected) {
    if (_closed || standConnected == connected) return;
    standConnected = connected;
    if (standEnabled) {
      refresh(source: FallMode.standVision);
    } else {
      notifyListeners();
    }
  }

  void reportStandVisionFall(int scorePercent, {Words? words}) {
    if (_closed || !standEnabled) return;
    if (standConnected &&
        !pending &&
        camera.armed &&
        (scorePercent == 100 ||
            (scorePercent == 1 && camera.includeSuspects))) {
      final id = 'stand-${_clock.elapsedMicroseconds}';
      final evt = FallReading(
        FallMode.standVision,
        -1,
        const [],
        cameraId: id,
        suspected: scorePercent == 1,
      );
      _accept(evt, false);
      if (pending && identical(reading, evt)) {
        unawaited(
          camera.fetch(
            id,
            scorePercent,
            words ?? Words.forLocale(PlatformDispatcher.instance.locale),
          ),
        );
      }
      return;
    }
    final score = scorePercent.clamp(0, 100) / 100.0;
    _accept(FallReading(FallMode.standVision, score, const <double>[]), false);
  }

  void refresh({FallMode? source, bool arm = false}) {
    if (_closed) return;
    if (source == null || reading?.mode == source) {
      reading = null;
      demoReading = false;
    }
    unavailable = false;
    notifyListeners();
    if (source != FallMode.standVision) nativeConfig(arm: arm);
    if (source == FallMode.carried) return;
    final generation = ++_generation;
    // EventChannel sends cancel and listen over the same FIFO method channel.
    _source?.cancel();
    _source = null;

    _poses.clear();
    if (!standEnabled || standConnected) return;
    _source = const EventChannel('tapcall/fall')
        .receiveBroadcastStream(FallMode.standVision.name)
        .listen(
          (event) {
            if (generation != _generation || _closed) return;
            if (event is List) _sample(event.cast<double>());
          },
          onError: (_) {
            if (!_closed && generation == _generation) _sample([]);
          },
        );
  }

  void _sample(List<double> values) {
    if (values.length < 4) {
      _poses.clear();
      reading = null;
      unavailable = values.isEmpty;
      notifyListeners();
      return;
    }
    if (values.length == 4) {
      _poses.add((
        y: values[0],
        aspect: values[1],
        quality: values[2],
        seconds: values[3],
      ));
      if (_poses.length > FallNeuralClassifier.visionWindow) _poses.removeAt(0);
      if (_poses.length == FallNeuralClassifier.visionWindow) {
        _accept(classifier.vision(_poses), false);
      }
    }
  }

  void simulate(FallMode mode) =>
      _accept(classifier.simulate(mode, detector: detector), true);
  void _accept(FallReading result, bool demo) {
    if (pending) return;
    reading = result;
    demoReading = demo;
    // Score every window, but a caregiver only needs four UI updates per second.
    if (demo || _clock.elapsedMilliseconds - _lastPaint >= 250) {
      _lastPaint = _clock.elapsedMilliseconds;
      notifyListeners();
    }
    if ((result.cameraId == null && result.score < sensitivity.threshold) ||
        (!demo &&
            _last != null &&
            _clock.elapsed - _last! < const Duration(seconds: 60))) {
      return;
    }
    if (shadowMode) {
      _last = _clock.elapsed;
      FallHistory(prefs)
          .add(
            FallEvent(
              DateTime.now(),
              result.mode,
              result.score,
              'shadow_detected',
              demo,
            ),
          )
          .then((_) {
            if (!_closed) notifyListeners();
          });
      return;
    }
    pending = true;
    _last = _clock.elapsed;
    alert(result, demo);
  }

  void resolved() {
    eventId = null;
    remaining = null;
    pending = false;
    notifyListeners();
  }

  @override
  void dispose() {
    camera.dispose();
    standConnected = false;
    _closed = true;
    if (_watching) _usb.setMethodCallHandler(null);
    _generation++;
    _source?.cancel();
    super.dispose();
  }
}
