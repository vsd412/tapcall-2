import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fall_detection.dart';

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

class FallMonitor extends ChangeNotifier {
  FallMonitor(this.prefs, this.alert);
  final SharedPreferences prefs;
  final void Function(FallReading, bool) alert;
  final classifier = FallNeuralClassifier();
  bool get enabled => prefs.getBool('fall.enabled') ?? false;
  FallMode get mode => prefs.getString('fall.mode') == FallMode.standVision.name
      ? FallMode.standVision
      : FallMode.carried;
  FallSensitivity get sensitivity => FallSensitivity.values.firstWhere(
    (v) => v.name == prefs.getString('fall.sensitivity'),
    orElse: () => FallSensitivity.balanced,
  );
  int get seconds => [10, 30].contains(prefs.getInt('fall.seconds'))
      ? prefs.getInt('fall.seconds')!
      : 15;
  FallReading? reading;
  bool demoReading = false;
  int _lastPaint = -250;
  bool unavailable = false, pending = false, _closed = false;
  final _clock = Stopwatch()..start();
  Duration? _last;
  final _imu = <ImuSample>[], _poses = <Posture>[];
  StreamSubscription<dynamic>? _source;
  int _generation = 0;

  void refresh() {
    if (_closed) return;
    final generation = ++_generation;
    reading = null;
    unavailable = false;
    notifyListeners();
    // EventChannel sends cancel and listen over the same FIFO method channel.
    _source?.cancel();
    _source = null;
    _imu.clear();
    _poses.clear();
    if (!enabled) return;
    _source = const EventChannel('tapcall/fall')
        .receiveBroadcastStream(mode.name)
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
      _imu.clear();
      _poses.clear();
      reading = null;
      unavailable = values.isEmpty;
      notifyListeners();
      return;
    }
    if (mode == FallMode.carried && values.length == 6) {
      _imu.add((
        ax: values[0],
        ay: values[1],
        az: values[2],
        gx: values[3],
        gy: values[4],
        gz: values[5],
      ));
      if (_imu.length > FallNeuralClassifier.imuWindow) _imu.removeAt(0);
      if (_imu.length == FallNeuralClassifier.imuWindow) {
        _accept(classifier.carried(_imu), false);
      }
    } else if (mode == FallMode.standVision && values.length == 4) {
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

  void simulate(FallMode mode) => _accept(classifier.simulate(mode), true);
  void _accept(FallReading result, bool demo) {
    if (pending) return;
    reading = result;
    demoReading = demo;
    // Score every window, but a caregiver only needs four UI updates per second.
    if (demo || _clock.elapsedMilliseconds - _lastPaint >= 250) {
      _lastPaint = _clock.elapsedMilliseconds;
      notifyListeners();
    }
    if (result.score < sensitivity.threshold ||
        (!demo &&
            _last != null &&
            _clock.elapsed - _last! < const Duration(seconds: 60))) {
      return;
    }
    pending = true;
    _last = _clock.elapsed;
    alert(result, demo);
  }

  void resolved() {
    pending = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _generation++;
    _source?.cancel();
    super.dispose();
  }
}
