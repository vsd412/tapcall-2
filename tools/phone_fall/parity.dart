import 'dart:convert';
import 'dart:io';

import 'package:tapcall_two/fall_detection.dart';

// Read JVM traces and verify both Dart branches on every resampled window.
Future<void> main() async {
  final classifier = FallNeuralClassifier();
  var checked = 0;
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final trace = jsonDecode(line) as Map<String, dynamic>;
    final samples = <ImuSample>[];
    int? last;
    for (final frame in trace['frames'] as List<dynamic>) {
      final row = frame as List<dynamic>;
      final ms = row[0] as int;
      if (last != null && ms != last + 20) samples.clear();
      last = ms;
      samples.add((
        ax: row[2] as double,
        ay: row[3] as double,
        az: row[4] as double,
      ));
      if (samples.length < FallNeuralClassifier.imuWindow) {
        if (row.length != 6) throw StateError('Early window at $ms');
        continue;
      }
      final nn = classifier.carried(samples);
      final rule = classifier.carried(
        samples,
        detector: FallDetector.threshold,
      );
      final expected = [row[6], row[7], ...row[9] as List<dynamic>];
      final actual = [nn.score, rule.score, ...nn.features];
      for (var i = 0; i < actual.length; i++) {
        if (actual[i] != expected[i]) {
          throw StateError(
            'Mismatch at $ms column $i: ${actual[i]} vs ${expected[i]}',
          );
        }
      }
      checked++;
      samples.removeAt(0);
    }
  }
  stdout.writeln(checked);
}
