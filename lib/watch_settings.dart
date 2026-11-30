import 'package:material_ui/material_ui.dart';

import 'watch_companion.dart';
import 'words.dart';

class WatchSettings extends StatelessWidget {
  const WatchSettings(this.store, {super.key});
  final WatchCompanion store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final w = Words(context), p = w.pick;
      void notice(String message) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }

      Future<void> run(Future<void> Function() action) async {
        try {
          await action();
        } catch (_) {
          notice(w.error);
        }
      }

      Widget setting(WatchOption key, String title) => SwitchListTile(
        title: Text(title),
        value: store.option(key),
        onChanged: key == WatchOption.enabled || store.enabled
            ? (v) => run(() => store.setOption(key, v))
            : null,
      );
      Widget button(
        String title,
        Future<void> Function() action, {
        bool allowed = true,
      }) => OutlinedButton(
        onPressed: store.enabled && allowed ? () => run(action) : null,
        child: Text(title),
      );
      Future<void> post(bool quick) async {
        final sent = await store.send(quick: quick, words: w);
        notice(
          sent
              ? p(
                  'Posted on phone. Check your watch.',
                  '已在手機發送，請查看手錶。',
                  '已在手机发送，请查看手表。',
                )
              : p(
                  'Enable TapCall watch notifications in Permissions.',
                  '請在權限管理開啟手錶通知。',
                  '请在权限管理开启手表通知。',
                ),
        );
      }

      String label(String action) => switch (action) {
        'ok' => p("I'm OK", '我很好', '我很好'),
        'find' => p('Find Phone', '找手機', '找手机'),
        _ => p('SOS requested', '已要求 SOS', '已请求 SOS'),
      };
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          setting(
            WatchOption.enabled,
            p('Enable companion', '啟用手錶連動', '启用手表联动'),
          ),
          setting(
            WatchOption.allowFindPhone,
            p('Allow Find Phone', '允許找手機', '允许找手机'),
          ),
          setting(
            WatchOption.allowWatchSos,
            p('Allow SOS requests from watch', '允許手錶要求 SOS', '允许手表请求 SOS'),
          ),
          button(
            p('Send Check-In Ping to Watch', '傳送平安確認到手錶', '发送平安确认到手表'),
            () => post(false),
          ),
          button(
            p('Send Quick Control Card to Watch', '傳送快捷控制卡到手錶', '发送快捷控制卡到手表'),
            () => post(true),
          ),
          button(
            p('Clear watch notifications', '清除手錶通知', '清除手表通知'),
            store.clearCards,
          ),
          button(
            p('Simulate watch “I’m OK”', '模擬手錶「我很好」', '模拟手表“我很好”'),
            () => store.simulate(find: false),
          ),
          button(
            p('Simulate watch “Find Phone”', '模擬手錶「找手機」', '模拟手表“找手机”'),
            () => store.simulate(find: true),
            allowed: store.option(WatchOption.allowFindPhone),
          ),
          ListTile(
            title: Text(p('Watch history', '手錶紀錄', '手表记录')),
            trailing: TextButton(
              onPressed: store.history.isEmpty
                  ? null
                  : () => run(store.clearHistory),
              child: Text(p('Clear', '清除', '清除')),
            ),
          ),
          for (final e in store.history)
            ListTile(
              title: Text(label(e.action)),
              subtitle: Text(
                DateTime.fromMillisecondsSinceEpoch(
                  e.time,
                ).toString().split('.').first,
              ),
            ),
        ],
      );
    },
  );
}
