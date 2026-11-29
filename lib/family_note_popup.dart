import 'package:material_ui/material_ui.dart';
import 'family_notes.dart';
import 'words.dart';

class FamilyNotePopup extends StatefulWidget {
  const FamilyNotePopup({
    super.key,
    required this.note,
    required this.speak,
    required this.markRead,
  });
  final FamilyNote note;
  final ValueChanged<String> speak;
  final Future<void> Function(String) markRead;

  @override
  State<FamilyNotePopup> createState() => FamilyNotePopupState();
}

class FamilyNotePopupState extends State<FamilyNotePopup> {
  bool saving = false, failed = false;

  @override
  void initState() {
    super.initState();
    replay();
  }

  void replay() => widget.speak(widget.note.body);

  Future<void> acknowledge() async {
    if (saving || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => saving = true);
    try {
      await widget.markRead(widget.note.id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.note, w = Words(context);
    final colors = Theme.of(context).colorScheme;
    final timestamp =
        '${MaterialLocalizations.of(context).formatMediumDate(note.createdAt)} · ${TimeOfDay.fromDateTime(note.createdAt).format(context)}';
    return PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true,
        backgroundColor: Color.alphaBlend(
          const Color(0x13ff9e43),
          colors.surface,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.secondaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Icon(Icons.mark_chat_unread_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      w.pick(
                        'New message from ${note.sender}',
                        '來自 ${note.sender} 的新留言',
                        '来自 ${note.sender} 的新留言',
                      ),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              note.title,
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(note.body, style: const TextStyle(fontSize: 24, height: 1.4)),
            const SizedBox(height: 16),
            Text(timestamp),
            if (failed) Text(w.error),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(120, 56)),
            onPressed: replay,
            icon: const Icon(Icons.volume_up),
            label: Text(w.pick('Replay', '重播語音', '重播语音')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 56)),
            onPressed: saving ? null : acknowledge,
            child: Text(w.pick('Got it', '知道了', '知道了')),
          ),
        ],
      ),
    );
  }
}
