import 'package:material_ui/material_ui.dart';
import 'family_session.dart';
import 'words.dart';

class FamilyPopup extends StatefulWidget {
  const FamilyPopup({
    super.key,
    required this.message,
    required this.receipt,
    required this.read,
    required this.stop,
    required this.sos,
  });
  final FamilyMessage message;
  final ValueChanged<String> receipt;
  final Future<bool> Function() read;
  final VoidCallback stop, sos;
  @override
  State<FamilyPopup> createState() => _FamilyPopupState();
}

class _FamilyPopupState extends State<FamilyPopup> with WidgetsBindingObserver {
  bool playing = false, failed = false, shown = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    markShown();
  }

  void markShown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !shown &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.isCurrentOf(context) == true) {
        shown = true;
        widget.receipt('shown');
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) markShown();
    if (state == AppLifecycleState.paused && playing) widget.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (playing) widget.stop();
    super.dispose();
  }

  Future<void> play() async {
    if (playing) return;
    setState(() {
      playing = true;
      failed = false;
    });
    bool completed = false;
    try {
      completed = await widget.read();
    } catch (_) {
      completed = false;
    }
    if (!mounted) return;
    if (completed) widget.receipt('played');
    setState(() {
      playing = false;
      failed = !completed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: BlockSemantics(
        child: Material(
          color: theme.colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        w.pick('Family message', '家人留言', '家人留言'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xffa21b22),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(88, 54),
                      ),
                      onPressed: () {
                        if (playing) widget.stop();
                        widget.sos();
                      },
                      child: const Text('SOS'),
                    ),
                  ],
                ),
                const Divider(height: 30),
                Expanded(
                  child: SingleChildScrollView(
                    child: Text(
                      widget.message.text,
                      style: const TextStyle(
                        fontSize: 30,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (failed) Text(w.pick('Voice unavailable', '未能朗讀', '无法朗读')),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 56),
                    textStyle: const TextStyle(fontSize: 21),
                  ),
                  icon: const Icon(Icons.volume_up_outlined),
                  onPressed: playing ? null : play,
                  label: Text(
                    playing
                        ? w.pick('Reading…', '朗讀中', '朗读中')
                        : w.pick('Read aloud', '朗讀留言', '朗读留言'),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 72),
                    textStyle: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  icon: const Icon(Icons.check_circle_outline),
                  onPressed: () {
                    if (shown) widget.receipt('confirmed');
                  },
                  label: Text(w.pick('I got it', '我收到了', '我收到了')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
