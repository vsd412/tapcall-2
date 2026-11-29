import 'package:material_ui/material_ui.dart';
import 'family_notes.dart';
import 'words.dart';

class FamilyNoteHistory extends StatelessWidget {
  const FamilyNoteHistory({
    super.key,
    required this.notes,
    required this.speak,
  });
  final List<FamilyNote> notes;
  final ValueChanged<String> speak;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return Scaffold(
      appBar: AppBar(title: Text(w.familyNotes)),
      body: notes.isEmpty
          ? Center(
              child: Text(
                w.pick('No family messages yet', '還沒有家人留言', '还没有家人留言'),
                style: const TextStyle(fontSize: 24),
              ),
            )
          : ListView.builder(
              itemCount: notes.length,
              itemBuilder: (_, index) {
                final note = notes[index];
                return ListTile(
                  minVerticalPadding: 16,
                  title: Text(note.title, style: const TextStyle(fontSize: 26)),
                  subtitle: Text(
                    '${note.sender}\n${note.body}',
                    style: const TextStyle(fontSize: 21),
                  ),
                  trailing: const Icon(Icons.volume_up),
                  onTap: () => speak(note.body),
                );
              },
            ),
    );
  }
}

class FamilyNoteBoard extends StatefulWidget {
  const FamilyNoteBoard({
    super.key,
    required this.store,
    required this.preview,
  });
  final FamilyNotes store;
  final VoidCallback preview;
  @override
  State<FamilyNoteBoard> createState() => _FamilyNoteBoardState();
}

class _FamilyNoteBoardState extends State<FamilyNoteBoard> {
  final sender = TextEditingController(),
      title = TextEditingController(),
      body = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false;

  @override
  void dispose() {
    sender.dispose();
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> save(
    Future<void> Function() write, {
    VoidCallback? after,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await write();
      if (mounted) after?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(Words(context).error)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, notes = store.notes, w = Words(context);
    final clear = w.pick('Clear all', '全部清除', '全部清除');
    Widget field(
      TextEditingController controller,
      String label, {
      int lines = 1,
    }) => TextFormField(
      controller: controller,
      enabled: !busy,
      minLines: lines,
      maxLines: lines == 1 ? 1 : null,
      decoration: InputDecoration(labelText: label),
      validator: (text) => text == null || text.trim().isEmpty
          ? w.pick('Required', '必填', '必填')
          : null,
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Form(
          key: form,
          child: Column(
            children: [
              field(sender, w.pick('Sender name', '留言人', '留言人')),
              field(title, w.pick('Topic', '主題', '主题')),
              field(body, w.pick('Message', '留言內容', '留言内容'), lines: 2),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: busy
              ? null
              : () {
                  if (!form.currentState!.validate()) return;
                  FocusManager.instance.primaryFocus?.unfocus();
                  save(
                    () => store.addNote(
                      sender: sender.text,
                      title: title.text,
                      body: body.text,
                    ),
                    after: () {
                      sender.clear();
                      title.clear();
                      body.clear();
                    },
                  );
                },
          child: Text(w.pick('Add Family Message', '新增家人留言', '添加家人留言')),
        ),
        OutlinedButton(
          onPressed: busy
              ? null
              : () => save(
                  () => store.addNote(
                    sender: 'Ricky',
                    title: w.pick('Dinner tonight', '今晚過來吃飯', '今晚过来吃饭'),
                    body: w.pick(
                      'I’ll bring dinner over at six. Would you like your favourite soup?',
                      '我六點會帶晚飯過來。想喝你最喜歡的湯嗎？',
                      '我六点会带晚饭过来。想喝你最喜欢的汤吗？',
                    ),
                  ),
                  after: widget.preview,
                ),
          child: Text(
            w.pick('Simulate New Family Message', '模擬新家人留言', '模拟新家人留言'),
          ),
        ),
        if (notes.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(
                            w.pick(
                              'Clear all family messages?',
                              '清除所有家人留言？',
                              '清除所有家人留言？',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(w.cancel),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: Text(clear),
                            ),
                          ],
                        ),
                      );
                      if (mounted && confirmed == true) save(store.clearAll);
                    },
              child: Text(clear),
            ),
          ),
        for (final note in notes)
          ListTile(
            title: Text(note.title),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(note.sender),
                    Chip(
                      label: Text(
                        note.read
                            ? w.pick('Read', '已讀', '已读')
                            : w.pick('Unread', '未讀', '未读'),
                      ),
                    ),
                  ],
                ),
                Text(note.body),
              ],
            ),
            trailing: IconButton(
              tooltip: w.pick('Delete message', '刪除留言', '删除留言'),
              icon: const Icon(Icons.delete_outline),
              onPressed: busy
                  ? null
                  : () => save(() => store.deleteNote(note.id)),
            ),
          ),
      ],
    );
  }
}
