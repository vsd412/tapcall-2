import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'fall_detection.dart';
import 'words.dart';

String modeLabel(Words w, FallMode mode) => mode == FallMode.carried
    ? w.pick('Carried Mode (Phone Sensors)', '隨身模式（手機感應器）', '随身模式（手机传感器）')
    : w.pick('Call Stand Mode (Vision Prototype)', '底座模式（視覺原型）', '底座模式（视觉原型）');
String fallPrompt(Words w) => w.pick(
  "Possible fall detected. Press I'm OK to cancel, otherwise SOS will start automatically.",
  '可能發生跌倒。請按「我沒事」取消，否則將自動啟動緊急呼叫。',
  '可能发生摔倒。请按“我没事”取消，否则将自动启动紧急呼叫。',
);
String reassurance(Words w) =>
    w.pick("SOS canceled. Take your time.", '已取消緊急呼叫，請慢慢來。', '已取消紧急呼叫，请慢慢来。');

class FallAlert extends StatefulWidget {
  const FallAlert({
    super.key,
    required this.reading,
    required this.seconds,
    required this.finish,
    this.voice = false,
    this.remaining,
  });
  final FallReading reading;
  final int seconds;
  final Duration? remaining;
  final bool voice;
  final ValueChanged<bool> finish;
  @override
  State<FallAlert> createState() => _FallAlertState();
}

class _FallAlertState extends State<FallAlert>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController ring;
  late final Timer timer;
  bool expired = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final duration = widget.remaining ?? Duration(seconds: widget.seconds);
    ring = AnimationController(vsync: this, duration: duration)..forward();
    timer = Timer(duration, () {
      expired = true;
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        widget.finish(true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (expired && state == AppLifecycleState.resumed) widget.finish(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer.cancel();
    ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    Widget action(String title, Color color, bool sos) => SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: () => widget.finish(sos),
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: Size.fromHeight(sos ? 56 : 82),
        ),
        child: Text(title, style: TextStyle(fontSize: sos ? 20 : 26)),
      ),
    );
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xff102324),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  children: [
                    Chip(
                      label: Text(
                        widget.reading.cameraId != null
                            ? widget.reading.suspected
                                  ? w.pick(
                                      'Camera · Possible fall',
                                      '相機 · 疑似跌倒',
                                      '相机 · 疑似摔倒',
                                    )
                                  : w.pick(
                                      'Camera · Fall detected',
                                      '相機 · 偵測到跌倒',
                                      '相机 · 检测到摔倒',
                                    )
                            : '${modeLabel(w, widget.reading.mode)} · ${(widget.reading.score * 100).round()}%',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      fallPrompt(w),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 23, color: Colors.white),
                    ),
                    if (widget.voice)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          w.pick(
                            "After the prompt, say “I'm OK” to cancel.",
                            "提示後說「我沒事」即可取消。",
                            "提示后说“我没事”即可取消。",
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: AnimatedBuilder(
                        animation: ring,
                        builder: (_, _) => SizedBox.square(
                          dimension: 140,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CircularProgressIndicator(
                                value: 1 - ring.value,
                                strokeWidth: 9,
                                color: Colors.white,
                                backgroundColor: Colors.white24,
                              ),
                              Center(
                                child: Text(
                                  '${((1 - ring.value) * (ring.duration!.inMilliseconds / 1000)).ceil()}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 52,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    action(
                      w.pick("I'm OK — Cancel", '我沒事，取消', '我没事，取消'),
                      const Color(0xff147341),
                      false,
                    ),
                    const SizedBox(height: 12),
                    action(
                      w.pick('Call SOS Now', '立即緊急呼叫', '立即紧急呼叫'),
                      const Color(0xffab2933),
                      true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
