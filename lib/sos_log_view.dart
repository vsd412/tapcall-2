import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'caregiver.dart' show deviceTools;
import 'preferences.dart';
import 'sos_history.dart';
import 'words.dart';

class SosLogView extends StatefulWidget {
  const SosLogView({super.key});
  @override
  State<SosLogView> createState() => _SosLogViewState();
}

class _SosLogViewState extends State<SosLogView> {
  late final history = SosHistory(preferences.value!);
  @override
  void initState() {
    super.initState();
    history.prune();
  }

  Future<void> clear() async {
    final w = Words(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(w.pick('Clear SOS history?', '清空 SOS 紀錄？', '清空 SOS 记录？')),
        content: Text(
          w.pick(
            'All entries and message drafts will be deleted.',
            '所有紀錄和訊息草稿將被刪除。',
            '所有记录和消息草稿将被删除。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(w.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(w.pick('Clear now', '立即清空', '立即清空')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await history.clear();
      if (mounted) setState(() {});
    }
  }

  Future<void> openDraft(SosEntry entry) async {
    try {
      final opened = await deviceTools.invokeMethod<bool>('openSosDraft', {
        'number': entry.number,
        'message': sosMessage(entry.draft!, entry.coordinates),
      });
      if (opened == true) return;
    } on PlatformException {
      // The caregiver can retry from this entry.
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(Words(context).error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pick = Words(context).pick, l10n = MaterialLocalizations.of(context);
    final entries = history.entries();
    return Column(
      children: [
        ListTile(
          title: Text(pick('SOS history', 'SOS 紀錄', 'SOS 记录')),
          trailing: TextButton(
            onPressed: entries.isEmpty ? null : clear,
            child: Text(pick('Clear now', '立即清空', '立即清空')),
          ),
        ),
        ListTile(
          title: Text(pick('Auto-clear after', '自動清除期限', '自动清除期限')),
          trailing: DropdownButton<int>(
            value: history.days,
            items: [
              for (final days in [7, 30, 90, 0])
                DropdownMenuItem(
                  value: days,
                  child: Text(
                    days == 0
                        ? pick('Never', '永不', '永不')
                        : pick('$days days', '$days 天', '$days 天'),
                  ),
                ),
            ],
            onChanged: (v) async {
              if (v == null) return;
              await savePreference('sosRetention', v);
              await history.prune();
              if (mounted) setState(() {});
            },
          ),
        ),
        if (entries.isEmpty)
          ListTile(
            title: Text(pick('No SOS history', '尚無 SOS 紀錄', '暂无 SOS 记录')),
          ),
        for (final entry in entries)
          ListTile(
            title: Text(
              '${l10n.formatShortDate(entry.time)} · ${TimeOfDay.fromDateTime(entry.time).format(context)}',
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.coordinates ??
                      pick('Location unavailable', '無法取得位置', '位置不可用'),
                ),
                if (entry.draft != null)
                  TextButton(
                    onPressed: () => openDraft(entry),
                    child: Text(
                      pick(
                        'Open WhatsApp draft',
                        '開啟 WhatsApp 草稿',
                        '打开 WhatsApp 草稿',
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
