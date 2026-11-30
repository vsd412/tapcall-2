import 'dart:math' as math;

enum FallMode { carried, standVision }

enum FallSensitivity {
  low(.9),
  balanced(.8),
  high(.65);

  const FallSensitivity(this.threshold);
  final double threshold;
}

/// Linear acceleration including gravity in g, angular rates in rad/s.
typedef ImuSample = ({
  double ax,
  double ay,
  double az,
  double gx,
  double gy,
  double gz,
});

/// Normalized vertical centroid, physical height/width and foreground quality.
/// The camera adapter samples at ~10 Hz and sends only these scalars.
typedef Posture = ({double y, double aspect, double quality, double seconds});

double _unit(double x) => x.clamp(0.0, 1.0);
double _norm(double x, double y, double z) => math.sqrt(x * x + y * y + z * z);

class FallReading {
  const FallReading(this.mode, this.score, this.features);
  final FallMode mode;
  final double score;
  final List<double> features;
}

class FallNeuralClassifier {
  static const imuWindow = 48, visionWindow = 16;
  // Shared hand-set 5 → 3 → 1 MLP. Each adapter puts supporting evidence
  // in the same order: transient, shape/impact, movement/dwell, pose/quiet,
  // and corroboration. Biases reject weak or isolated cues.
  static const weights = [
    [1.6, 1.4, 0.4, 0.0, 0.0],
    [0.0, 0.4, 1.2, 1.4, 0.0],
    [0.4, 0.0, 0.0, 0.8, 1.4],
  ];
  FallReading _evaluate(FallMode mode, List<double> x) {
    const bias = [-1.2, -1.0, -1.0], output = [2.0, 1.8, 1.2];
    var logit = -5.0;
    for (var h = 0; h < weights.length; h++) {
      var sum = bias[h];
      for (var i = 0; i < x.length; i++) {
        sum += weights[h][i] * x[i];
      }
      logit += output[h] * math.max(0, sum);
    }
    return FallReading(mode, 1 / (1 + math.exp(-logit)), List.unmodifiable(x));
  }

  FallReading carried(List<ImuSample> samples) {
    const mode = FallMode.carried;
    if (samples.length != imuWindow) return _empty(mode);
    final g = [for (final s in samples) _norm(s.ax, s.ay, s.az)];
    final gyro = [for (final s in samples) _norm(s.gx, s.gy, s.gz)];
    if ([...g, ...gyro].any((v) => !v.isFinite)) return _empty(mode);
    final peak = g.reduce(math.max), impact = g.indexOf(peak);
    // Require both a pre-impact interval and a settled tail.
    if (impact < 6 || impact > samples.length - 9) return _empty(mode);
    final minG = g.take(impact).reduce(math.min);
    final pre = samples.take(5), post = samples.skip(samples.length - 8);
    double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
    List<double> gravity(Iterable<ImuSample> v) => [
      mean(v.map((s) => s.ax)),
      mean(v.map((s) => s.ay)),
      mean(v.map((s) => s.az)),
    ];
    final a = gravity(pre), b = gravity(post);
    final scale = _norm(a[0], a[1], a[2]) * _norm(b[0], b[1], b[2]);
    if (scale < .1) return _empty(mode);
    final tiltDeg =
        math.acos(
          ((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / scale).clamp(-1, 1),
        ) *
        180 /
        math.pi;
    final postStillness = mean(
      post.map(
        (s) =>
            math.pow(s.ax - b[0], 2).toDouble() +
            math.pow(s.ay - b[1], 2) +
            math.pow(s.az - b[2], 2),
      ),
    );
    return _evaluate(mode, [
      _unit((1 - minG) / .8),
      _unit((peak - 1) / 2.4),
      _unit(gyro.reduce(math.max) / 5),
      _unit(tiltDeg / 90),
      _unit(1 - postStillness / .04),
    ]);
  }

  FallReading _empty(FallMode mode) =>
      FallReading(mode, 0, const [0, 0, 0, 0, 0]);

  FallReading vision(List<Posture> frames) {
    const mode = FallMode.standVision;
    if (frames.length != visionWindow ||
        frames.any(
          (f) =>
              !f.y.isFinite ||
              !f.aspect.isFinite ||
              !f.quality.isFinite ||
              !f.seconds.isFinite ||
              f.quality < .45 ||
              f.aspect <= 0,
        )) {
      return _empty(mode);
    }
    var speed = 0.0;
    for (var i = 1; i < frames.length; i++) {
      final dt = frames[i].seconds - frames[i - 1].seconds;
      if (dt <= 0 || dt > .35) return _empty(mode);
      speed = math.max(speed, (frames[i].y - frames[i - 1].y) / dt);
    }
    final tail = frames.sublist(frames.length - 5);
    final ys = tail.map((f) => f.y);
    final aspect = tail.fold(0.0, (s, f) => s + f.aspect) / tail.length;
    return _evaluate(mode, [
      _unit(speed / 1.2),
      _unit((1 - aspect / frames.first.aspect) / .7),
      tail.where((f) => f.y > .65).length / tail.length,
      _unit(1 - (ys.reduce(math.max) - ys.reduce(math.min)) / .12),
      frames.map((f) => f.quality).reduce(math.min),
    ]);
  }

  FallReading simulate(FallMode mode) {
    if (mode == FallMode.carried) {
      return carried(
        List.generate(imuWindow, (i) {
          final rotation = (i - 13).clamp(0, 8) * math.pi / 16;
          final g = i < 13
              ? 1 + .03 * math.sin(i)
              : i < 20
              ? 0.18
              : i == 20
              ? 3.8
              : 1 + .09 * math.exp(-(i - 21) / 3) * math.cos(i);
          return (
            ax: g * math.sin(rotation),
            ay: 0.0,
            az: g * math.cos(rotation),
            gx: 0.0,
            gy: i >= 13 && i <= 21 ? 5.2 : 0.02,
            gz: 0.0,
          );
        }),
      );
    }
    return vision(
      List.generate(visionWindow, (i) {
        final progress = _unit((i - 4) / 3);
        return (
          y: .38 + .4 * progress,
          aspect: 2.4 - 1.8 * progress,
          quality: .94,
          seconds: i * .1,
        );
      }),
    );
  }
}
