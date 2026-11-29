import 'package:material_ui/material_ui.dart';
import 'contacts.dart';
import 'contact_tile.dart';
import 'words.dart';

class TileManager extends StatelessWidget {
  const TileManager({
    super.key,
    required this.items,
    required this.busy,
    required this.edit,
    required this.remove,
    required this.save,
  });
  final List<HomeItem> items;
  final bool busy;
  final void Function([int?]) edit;
  final ValueChanged<int> remove;
  final ValueChanged<List<HomeItem>> save;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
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
              onSelected: (action) => save([...items, UtilityItem(action)]),
              itemBuilder: (_) => [
                for (final action in Utility.values)
                  PopupMenuItem(
                    value: action,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconBadge(
                          UtilityItem(action).badge.$1,
                          UtilityItem(action).badge.$2,
                          size: 32,
                        ),
                        const SizedBox(width: 8),
                        Text(UtilityItem(action).title(w)),
                      ],
                    ),
                  ),
              ],
              child: Chip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(w.pick('Add utility', '新增工具', '添加工具')),
              ),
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
        return Padding(
          key: ObjectKey(item),
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: ReorderableDelayedDragStartListener(
              index: i,
              enabled: !busy,
              child: ListTile(
                leading: const Icon(Icons.drag_handle_rounded),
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
