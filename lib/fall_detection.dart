import 'dart:math' as math;

enum FallMode { carried, standVision }

enum FallDetector { neural, threshold }

enum FallSensitivity {
  low(.9),
  balanced(.8),
  high(.65);

  const FallSensitivity(this.threshold);
  final double threshold;
}

/// Acceleration including gravity, in standard g.
typedef ImuSample = ({double ax, double ay, double az});

/// Normalized vertical centroid, physical height/width and foreground quality.
/// The camera adapter samples at ~10 Hz and sends only these scalars.
typedef Posture = ({double y, double aspect, double quality, double seconds});

double _unit(double x) => x.clamp(0.0, 1.0);
double _norm(double x, double y, double z) => math.sqrt(x * x + y * y + z * z);

// Fixed binary64 evaluation order for the two platform-dependent transcendentals.
double _angle(double cosine) {
  final c = cosine.clamp(-1.0, 1.0);
  var t = math.sqrt((1 - c.abs()) / (1 + c.abs()));
  for (var i = 0; i < 3; i++) {
    t = t / (1 + math.sqrt(1 + t * t));
  }
  final square = t * t;
  var series = 0.0;
  for (var i = 10; i >= 0; i--) {
    series = (i.isEven ? 1.0 : -1.0) / (2 * i + 1) + square * series;
  }
  final degrees = 16 * t * series * 180 / math.pi;
  return c < 0 ? 180 - degrees : degrees;
}

double _sigmoid(double value) {
  // Compute exp(-abs(value)) by reducing to [-ln(2)/2, ln(2)/2].
  final x = -value.abs();
  if (x < -745) return value < 0 ? 0 : 1;
  const ln2 = 0.6931471805599453;
  final k = (x / ln2 + 0.5).floor();
  final r = x - k * ln2;
  var sum = 1.0;
  for (var i = 15; i >= 1; i--) {
    sum = 1 + r * sum / i;
  }
  final e = sum * math.pow(2.0, k);
  return value < 0 ? e / (1 + e) : 1 / (1 + e);
}

class FallReading {
  const FallReading(
    this.mode,
    this.score,
    this.features, {
    this.cameraId,
    this.suspected = false,
  });
  final String? cameraId;
  final bool suspected;
  final FallMode mode;
  final double score;
  final List<double> features;
}

// Version 2 Colab-trained MLP (UMAFall + SisFall + synthetic phone drops, 50 Hz accel-only).
// W1[hidden][feature]; transpose a Keras Dense kernel.
class FallModelWeights {
  static const version = 2;
  static const mean = <double>[
    0.6881997507672926,
    3.9337841767381785,
    2.3487926671392256,
    1.8895263156572422,
    36.832066118921524,
    0.6639347800085624,
    0.4502401577898839,
    0.43520846572268296,
  ];
  static const std = <double>[
    0.1839339417666008,
    1.829673976806809,
    2.719420533786111,
    1.450050787671553,
    42.16798547138592,
    0.8496746730242732,
    0.6035645679891529,
    0.45871252464419976,
  ];
  static const w1 = <List<double>>[
    [
      -0.48229387402534485,
      -0.3651777505874634,
      -0.7746649384498596,
      -0.17665529251098633,
      -1.4826066493988037,
      -1.021700382232666,
      -0.013578973710536957,
      -0.8838382363319397,
    ],
    [
      -0.23509001731872559,
      0.5057657957077026,
      0.34672224521636963,
      -0.428031861782074,
      0.14901040494441986,
      -0.10664203017950058,
      0.014908534474670887,
      -0.354905903339386,
    ],
    [
      -0.20735576748847961,
      0.5508388876914978,
      0.2709082365036011,
      -0.39912503957748413,
      -0.09395046532154083,
      -0.21134282648563385,
      0.011609953828155994,
      -0.1978360414505005,
    ],
    [
      -0.7122769951820374,
      -0.20379413664340973,
      1.1167491674423218,
      -0.2139274626970291,
      0.41430148482322693,
      -1.3344721794128418,
      -0.7305006980895996,
      -0.5130780935287476,
    ],
    [
      -0.126552015542984,
      0.7674334049224854,
      1.1451255083084106,
      -0.9786586165428162,
      0.7058845162391663,
      -0.46987515687942505,
      0.008951093070209026,
      -0.901537299156189,
    ],
    [
      -1.4445562362670898,
      -0.9353043437004089,
      -0.519963264465332,
      -1.37741219997406,
      -0.22490017116069794,
      1.3926422595977783,
      1.0312104225158691,
      0.5308282971382141,
    ],
    [
      -0.6335281133651733,
      0.2176285684108734,
      0.9516736268997192,
      -0.47811681032180786,
      0.3103249669075012,
      -1.284801959991455,
      -0.8017918467521667,
      -0.4310690462589264,
    ],
    [
      -0.11592452973127365,
      0.8012409210205078,
      0.3715931475162506,
      0.6468716263771057,
      -1.6380149126052856,
      -0.4622644782066345,
      -0.4115200340747833,
      -0.9382359385490417,
    ],
  ];
  static const b1 = <double>[
    1.1668903827667236,
    1.2715531587600708,
    1.1989891529083252,
    0.16323111951351166,
    1.9307667016983032,
    0.24511843919754028,
    0.39470672607421875,
    1.51054048538208,
  ];
  static const w2 = <double>[
    -1.6522634029388428,
    0.9513366222381592,
    0.688356876373291,
    1.2845993041992188,
    1.2403074502944946,
    -1.592555284500122,
    0.8488682508468628,
    -1.4025256633758545,
  ];
  static const b2 = -1.154116153717041;
}

class FallNeuralClassifier {
  static const imuWindow = 150, visionWindow = 16;
  // Stand Vision 5 → 3 → 1 MLP. Its adapter puts supporting evidence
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

  FallReading carried(
    List<ImuSample> samples, {
    FallDetector detector = FallDetector.neural,
  }) {
    const mode = FallMode.carried;
    final invalid = FallReading(mode, 0, List.filled(8, 0));
    if (samples.length != imuWindow) return invalid;
    final g = [for (final s in samples) _norm(s.ax, s.ay, s.az)];
    if (g.any((v) => !v.isFinite)) return invalid;
    var impact = 25;
    for (var i = 26; i <= 100; i++) {
      if (g[i] > g[impact]) impact = i;
    }
    double avg(int start, int end, double Function(int) term) {
      var sum = 0.0;
      for (var i = start; i <= end; i++) {
        sum += term(i);
      }
      return sum / (end - start + 1);
    }

    List<double> mean(int a, int b) => [
      avg(a, b, (i) => samples[i].ax),
      avg(a, b, (i) => samples[i].ay),
      avg(a, b, (i) => samples[i].az),
    ];
    final a = mean(0, 24), b = mean(110, 149);
    final n = _norm(a[0], a[1], a[2]), m = _norm(b[0], b[1], b[2]);
    if (n == 0 || m == 0) return invalid;
    final dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    double sq(double x) => x * x;
    final f = [
      _unit(1 - g.sublist(impact - 25, impact + 1).reduce(math.min)),
      g[impact],
      avg(impact - 5, impact + 5, (i) => sq(g[i] - 1)),
      [
        for (var i = impact - 5; i <= impact + 5; i++) (g[i] - g[i - 1]).abs(),
      ].reduce(math.max),
      _angle(dot / (n * m)),
      avg(
        110,
        149,
        (i) =>
            sq(samples[i].ax - b[0]) +
            sq(samples[i].ay - b[1]) +
            sq(samples[i].az - b[2]),
      ),
      avg(0, 24, (i) => sq(g[i] - 1)),
      (b[0] * (a[0] / n) + b[1] * (a[1] / n) + b[2] * (a[2] / n) - n).abs(),
    ];
    if (detector == FallDetector.threshold) {
      final score = f[1] < 1.8
          ? ((f[1] - 1.0) / 1.6).clamp(0.0, 0.35)
          : (0.50 * _unit((f[1] - 1.8) / 1.8) +
                    0.25 * _unit(f[0] / 0.45) +
                    0.25 * _unit(f[4] / 60.0))
                .clamp(0.0, 1.0);
      return FallReading(mode, score, f);
    }
    if (!(f[1] >= 2 && (f[0] >= .22 || f[4] >= 35) ||
        f[1] >= 1.55 && f[4] >= 50 && f[5] <= .08)) {
      return FallReading(mode, 0, f);
    }
    var logit = FallModelWeights.b2;
    for (var h = 0; h < 8; h++) {
      var v = FallModelWeights.b1[h];
      for (var i = 0; i < 8; i++) {
        v +=
            FallModelWeights.w1[h][i] *
            ((f[i] - FallModelWeights.mean[i]) / FallModelWeights.std[i]);
      }
      logit += FallModelWeights.w2[h] * math.max(0.0, v);
    }
    return FallReading(mode, _sigmoid(logit), f);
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

  FallReading simulate(
    FallMode mode, {
    FallDetector detector = FallDetector.neural,
  }) {
    if (mode == FallMode.carried) {
      return carried(
        List.generate(imuWindow, (i) {
          final rotation = (i - 56).clamp(0, 10) * math.pi / 20;
          final g = i < 54
              ? 1 + .08 * math.sin(i * .35)
              : i < 63
              ? 0.35
              : i == 63
              ? 2.4
              : i == 64
              ? 4.2
              : i == 65
              ? 3.1
              : i == 66
              ? 1.9
              : 1 + .06 * math.exp(-(i - 67) / 4) * math.cos(i);
          return (
            ax: g * math.sin(rotation),
            ay: 0.0,
            az: g * math.cos(rotation),
          );
        }),
        detector: detector,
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
