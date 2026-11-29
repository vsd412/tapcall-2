import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'gallery_photo.dart';
import 'photo_frame.dart';
import 'words.dart';

class PhotoFrameSettings extends StatefulWidget {
  const PhotoFrameSettings({
    super.key,
    required this.store,
    required this.preview,
  });
  final PhotoFrameStore store;
  final VoidCallback preview;
  @override
  State<PhotoFrameSettings> createState() => _PhotoFrameSettingsState();
}

class _PhotoFrameSettingsState extends State<PhotoFrameSettings> {
  bool busy = false;
  Future<void> change(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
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

  Future<String?> caption([String initial = '']) {
    var value = initial;
    final w = Words(context);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(w.pick('Photo caption', '相片說明', '照片说明')),
        content: TextFormField(
          initialValue: initial,
          maxLength: 80,
          decoration: InputDecoration(hintText: w.pick('Optional', '選填', '选填')),
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(w.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, value),
            child: Text(w.save),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store, w = Words(context);
    Widget selector(
      String title,
      List<int> choices,
      int selected,
      String unit,
      Future<void> Function(int) save,
    ) => ListTile(
      title: Text(title),
      trailing: DropdownButton<int>(
        value: selected,
        items: [
          for (final n in choices)
            DropdownMenuItem(value: n, child: Text('$n $unit')),
        ],
        onChanged: busy
            ? null
            : (n) {
                if (n != null) change(() => save(n));
              },
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: Text(w.pick('Enable standby frame', '啟用待機相框', '启用待机相框')),
          value: store.enabled,
          onChanged: busy ? null : (v) => change(() => store.setEnabled(v)),
        ),
        selector(
          w.pick('Start after', '閒置時間', '闲置时间'),
          PhotoFrameStore.idleOptions,
          store.idleMinutes,
          w.pick('min', '分鐘', '分钟'),
          store.setIdleMinutes,
        ),
        selector(
          w.pick('Time per photo', '每張相片停留時間', '每张照片停留时间'),
          PhotoFrameStore.slideOptions,
          store.slideSeconds,
          w.pick('s', '秒', '秒'),
          store.setSlideSeconds,
        ),
        SwitchListTile(
          title: Text(w.pick('Show weather', '顯示天氣', '显示天气')),
          value: store.showWeather,
          onChanged: busy ? null : (v) => change(() => store.setShowWeather(v)),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.play_arrow),
          label: Text(w.pick('Preview Standby Frame', '預覽待機相框', '预览待机相框')),
          onPressed: busy ? null : widget.preview,
        ),
        const SizedBox(height: 24),
        Text(
          w.pick('Family photos', '家庭相片', '家庭照片'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final (index, photo) in store.photos.indexed)
          ListTile(
            leading: SizedBox.square(
              dimension: 48,
              child: photo.available
                  ? Image.file(
                      File(photo.path),
                      fit: BoxFit.cover,
                      cacheWidth: 120,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined),
                    )
                  : const Icon(Icons.broken_image_outlined),
            ),
            title: Text(
              photo.caption.isEmpty
                  ? w.pick(
                      'Photo ${index + 1}',
                      '相片 ${index + 1}',
                      '照片 ${index + 1}',
                    )
                  : photo.caption,
            ),
            onTap: busy
                ? null
                : () => change(() async {
                    final text = await caption(photo.caption);
                    if (text != null) await store.updateCaption(photo.id, text);
                  }),
            trailing: IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: w.clearPhoto,
              onPressed: busy
                  ? null
                  : () => change(() => store.remove(photo.id)),
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(w.pick('Add photo', '新增相片', '添加照片')),
          onPressed: busy
              ? null
              : () => change(() async {
                  final file = await pickGalleryPhoto(maxSize: 1920);
                  if (file == null || !mounted) return;
                  final text = await caption();
                  if (text != null) await store.add(file.path, text);
                }),
        ),
      ],
    );
  }
}
