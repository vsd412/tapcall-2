import 'voice_profiles.dart';
import 'voice_settings.dart' show languageDisplayName;
import 'ui_sheets.dart';
import 'package:material_ui/material_ui.dart';
import 'contacts.dart';
import 'contact_tile.dart';
import 'words.dart';

class TileManager extends StatelessWidget {
  const TileManager({
    super.key,
    required this.items,
    this.medications,
    required this.busy,
    required this.edit,
    required this.remove,
    required this.save,
  });
  final List<HomeItem> items;
  final VoidCallback? medications;
  final bool busy;
  final void Function([int?]) edit;
  final ValueChanged<int> remove;
  final ValueChanged<List<HomeItem>> save;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    const local = UtilityItem(Utility.voiceAssistant);
    final profiles = voiceProfiles;
    final options = [
      local,
      for (final p in profiles)
        UtilityItem(Utility.voiceAssistant, profileId: p.id),
    ];
    Future<void> add(Utility action) async {
      if (action == Utility.timeWeather) {
        final chosen = await showTapCallDialog<Utility>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(w.pick('Add a panel', '新增按鍵', '添加卡片')),
            children: [
              for (final choice in [
                Utility.time,
                Utility.weather,
                Utility.timeWeather,
              ])
                ListTile(
                  minTileHeight: 64,
                  leading: Icon(UtilityItem(choice).badge.$1),
                  title: Text(UtilityItem(choice).title(w)),
                  subtitle: choice == Utility.timeWeather
                      ? Text(w.pick('One tap reads both', '按一下播報兩項', '一键播报两项'))
                      : null,
                  onTap: () => Navigator.pop(ctx, choice),
                ),
            ],
          ),
        );
        if (chosen != null && context.mounted) {
          save([...items, UtilityItem(chosen)]);
        }
        return;
      }
      if (action != Utility.voiceAssistant || profiles.isEmpty) {
        save([...items, UtilityItem(action)]);
        return;
      }
      final chosen = await showTapCallDialog<UtilityItem>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(
            w.pick('Choose Voice Assistant', '選擇要加入的語音助手', '选择要添加的语音助手'),
          ),
          children: [
            for (final option in options)
              Builder(
                builder: (_) {
                  final profile = findVoiceProfile(option.profileId);
                  final present = items.contains(option);
                  return ListTile(
                    enabled: !present,
                    leading: profile == null
                        ? IconBadge(local.badge.$1, local.badge.$2, size: 44)
                        : VoiceProfileAvatar(profile, size: 44),
                    title: Text(
                      profile?.name ??
                          w.pick(
                            'Voice Assistant (Local / Default)',
                            '語音助手（本機／預設）',
                            '语音助手（本地／默认）',
                          ),
                    ),
                    subtitle: profile == null
                        ? null
                        : Text(
                            profile.personality.trim().isNotEmpty
                                ? profile.personality.trim()
                                : "${w.pick('AI Assistant', 'AI 助手', 'AI 助手')} · ${languageDisplayName(profile.language, w)}",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: present ? const Icon(Icons.check) : null,
                    onTap: present ? null : () => Navigator.pop(ctx, option),
                  );
                },
              ),
          ],
        ),
      );
      if (chosen != null && context.mounted) save([...items, chosen]);
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.all(16),
      buildDefaultDragHandles: false,
      header: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: busy ? null : () => edit(),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(w.add),
            ),
            PopupMenuButton<Utility>(
              enabled: !busy,
              onSelected: add,
              itemBuilder: (_) => [
                for (final action in [
                  Utility.timeWeather,
                  Utility.sos,
                  Utility.voiceAssistant,
                ])
                  PopupMenuItem(
                    enabled:
                        action != Utility.voiceAssistant ||
                        options.any((o) => !items.contains(o)),
                    value: action,
                    child: Text(UtilityItem(action).title(w)),
                  ),
              ],
              child: Chip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(w.pick('Add utility', '新增工具', '添加工具')),
              ),
            ),
            if (medications != null)
              ActionChip(
                avatar: const Icon(Icons.medication_outlined, size: 18),
                label: Text(w.pick('Medication list', '用藥清單', '用药清单')),
                onPressed: busy ? null : medications,
              ),
          ],
        ),
      ),
      itemCount: items.length,
      onReorderItem: (from, to) {
        if (busy) return;
        final next = [...items];
        next.insert(to, next.removeAt(from));
        save(next);
      },
      itemBuilder: (context, i) {
        final item = items[i];
        final profile = item is UtilityItem
            ? findVoiceProfile(item.profileId)
            : null;
        return Padding(
          key: ObjectKey(item),
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ReorderableDelayedDragStartListener(
              index: i,
              enabled: !busy,
              child: ListTile(
                leading: profile == null
                    ? const Icon(Icons.drag_handle_rounded)
                    : VoiceProfileAvatar(profile, size: 44),
                title: Text(item.title(w)),
                subtitle: Text(
                  [
                    'P${i ~/ 3 + 1} · ${i % 3 + 1}',
                    if (item is Person) '+${item.number}',
                  ].join('    '),
                ),
                onTap: item is Person && !busy ? () => edit(i) : null,
                trailing: IconButton(
                  tooltip: item is Person
                      ? w.remove
                      : w.pick('Remove button', '移除按鍵', '移除按键'),
                  onPressed: busy ? null : () => remove(i),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
