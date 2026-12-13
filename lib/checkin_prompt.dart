import 'package:material_ui/material_ui.dart';
import 'words.dart';

String promptQuestion(Words w) => w.pick(
  "Time to check in. Are you doing okay?",
  '平安簽到時間到了，您還好嗎？',
  '平安签到时间到了，您还好吗？',
);

class CheckInPrompt extends StatelessWidget {
  const CheckInPrompt({
    super.key,
    required this.ok,
    required this.sos,
    required this.preview,
  });
  final VoidCallback ok, sos;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (preview)
                      Text(
                        w.pick('Preview only', '僅供預覽', '仅供预览'),
                        textAlign: TextAlign.center,
                      ),
                    const Icon(
                      Icons.favorite_outline_rounded,
                      size: 64,
                      color: Color(0xff087565),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      promptQuestion(w),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 32),
                    FilledButton(
                      onPressed: ok,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 88),
                      ),
                      child: Text(
                        w.pick("I'm OK", '我很好', '我很好'),
                        style: const TextStyle(fontSize: 32),
                      ),
                    ),
                    if (!preview) ...[
                      const SizedBox(height: 20),
                      OutlinedButton(
                        onPressed: sos,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 64),
                        ),
                        child: Text(
                          w.pick('Call SOS', '緊急呼叫', '紧急呼叫'),
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                    ],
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
