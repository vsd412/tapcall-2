import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' show BluetoothDevice;

import 'dart:async';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'caregiver.dart';
import 'preferences.dart';
import 'weather.dart';
import 'board.dart';
import 'calling.dart';
import 'contact_tile.dart';
import 'contacts.dart';
import 'editor.dart';
import 'words.dart';

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.book,
    required this.provider,
    this.board,
  });
  final TapBoard? board;
  final ContactBook book;
  final CallProvider provider;
  @override
  State<Home> createState() => _HomeState();
}

enum _Choice { lookup, chat }

class _HomeState extends State<Home> {
  List<Person>? people;
  bool managing = false, working = false, loadFailed = false;
  static const colors = [
    Color(0xff16584f),
    Color(0xff244d73),
    Color(0xff72482f),
  ];

  @override
  void initState() {
    super.initState();
    board.onVolume = (v) => hardware('volume', v);
    board.onMotion = () => hardware('wake', null);
    load();
  }

  late final board = widget.board ?? TapBoard();
  bool connected = false;
  int page = 0;

  @override
  void dispose() {
    retry?.cancel();
    board.close();
    super.dispose();
  }

  Timer? retry;
  bool reconnecting = false;
  Future<void> hardware(String method, Object? args) async {
    try {
      final result = await deviceTools.invokeMethod(method, args);
      if (mounted && method == 'control' && result == false) {
        String unavailable(Words w) => w.pick(
          'Call control unavailable. Check the board service or use WhatsApp.',
          '通話按鈕無法使用，請檢查控制板服務或使用 WhatsApp。',
          '通话按钮无法使用，请检查控制板服务或使用 WhatsApp。',
        );
        message(unavailable(Words(context)), translate: unavailable);
      }
    } on PlatformException {
      if (mounted) message(Words(context).error, translate: (v) => v.error);
    } on MissingPluginException {
      return;
    }
  }

  Future<void> speak(
    String text, {
    String Function(Words)? translate,
    bool clock = false,
  }) async {
    if (preferences.value?.getBool('speech') == false) return;
    try {
      await deviceTools.invokeMethod('speak', {
        'text': text,
        'clock': clock,
        if (translate != null)
          'translations': [
            for (final locale in locales) translate(Words.forLocale(locale)),
          ],
        'voice': preferences.value?.getString('voice') ?? '',
      });
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  void lost() {
    if (!mounted) return;
    setState(() {
      connected = false;
      page = 0;
    });
    retry?.cancel();
    retry = Timer(const Duration(seconds: 5), restoreBoard);
  }

  Future<void> restoreBoard() async {
    final id = preferences.value?.getString('board');
    if (!mounted || connected || reconnecting || id == null || id.isEmpty) {
      return;
    }
    reconnecting = true;
    try {
      await board.connect(BluetoothDevice.fromId(id), handleButton, lost);
      if (mounted) setState(() => connected = true);
    } catch (_) {
      lost();
    } finally {
      reconnecting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> configureBoard() async {
    if (reconnecting) return;
    retry?.cancel();
    final w = Words(context);
    setState(() => working = true);
    try {
      if (connected) {
        await preferences.value?.remove('board');
        await board.close();
        if (mounted) {
          setState(() {
            connected = false;
            page = 0;
          });
        }
        return;
      }
      final devices = await board.scan();
      if (!mounted) return;
      if (devices.isEmpty) {
        message(w.noBoard, translate: (v) => v.noBoard);
        return;
      }
      final device = devices.length == 1
          ? devices.first
          : await showDialog<BluetoothDevice>(
              context: context,
              builder: (ctx) => SimpleDialog(
                title: Text(w.connectBoard),
                children: [
                  for (final d in devices)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, d),
                      child: Text(d.remoteId.str),
                    ),
                ],
              ),
            );
      if (device == null || !mounted) return;
      await board.connect(device, handleButton, lost);
      await preferences.value?.setString('board', device.remoteId.str);
      if (!mounted) {
        await board.close();
        return;
      }
      setState(() => connected = true);
    } catch (_) {
      if (mounted) message(w.boardError, translate: (v) => v.boardError);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void handleButton(int slot) {
    if (mounted && connected && (slot == 251 || slot == 252)) {
      hardware('control', slot);
      return;
    }
    if (!mounted ||
        !connected ||
        managing ||
        working ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (slot == 253) {
      sos();
      return;
    }
    final count = people?.length ?? 0;
    if (slot == 254 || slot == 255) {
      final last = (count + 2) ~/ 3;
      setState(() => page = (page + (slot == 254 ? -1 : 1)).clamp(0, last));
      String announce(Words v) => page == last
          ? v.pick('Time and weather', '時間及天氣', '时间和天气')
          : v.pick('Page ${page + 1}', '第 ${page + 1} 頁', '第 ${page + 1} 页');
      speak(announce(Words(context)), translate: announce);
    } else {
      if (page == (count + 2) ~/ 3) {
        if (slot == 1) showTime();
        if (slot == 2) weather();
        return;
      }
      final index = page * 3 + slot - 1;
      if (index >= 0 && index < count) call(people![index]);
    }
  }

  Future<void> load() async {
    try {
      preferences.value = await SharedPreferences.getInstance();
      appearance.value++;
      final rows = await widget.book.read();
      if (mounted) {
        setState(() {
          people = rows;
          loadFailed = false;
        });
        restoreBoard();
      }
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  void message(
    String text, {
    String Function(Words)? translate,
    bool clock = false,
  }) {
    speak(text, translate: translate, clock: clock);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> update(List<Person> next, {String? replacementSos}) async {
    setState(() => working = true);
    try {
      final storedSos = preferences.value?.getString('sos');
      final removedSos =
          storedSos != null &&
          storedSos.isNotEmpty &&
          !next.any((person) => person.number == storedSos);
      // Clear the old target first so an interrupted save cannot revive it later.
      if (removedSos) await savePreference('sos', '');
      await widget.book.write(next);
      if (mounted) {
        setState(() {
          people = next;
          page = 0;
        });
      }
      if (removedSos && replacementSos != null) {
        await savePreference('sos', replacementSos);
      }
    } catch (_) {
      if (mounted) message(Words(context).error, translate: (v) => v.error);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> edit([int? index]) async {
    final value = await Navigator.of(context).push<Person>(
      MaterialPageRoute(
        builder: (_) =>
            ContactEditor(person: index == null ? null : people![index]),
      ),
    );
    if (value == null || !mounted) return;
    final next = [...people!];
    if (index == null) {
      next.add(value);
    } else {
      next[index] = value;
    }
    final updatingSos =
        index != null &&
        people![index].number == preferences.value?.getString('sos');
    await update(next, replacementSos: updatingSos ? value.number : null);
  }

  Future<void> remove(int index) async {
    final w = Words(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(w.remove),
        content: Text(people![index].name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(w.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(w.remove),
          ),
        ],
      ),
    );
    if (mounted && yes == true) await update([...people!]..removeAt(index));
  }

  Future<_Choice?> options(Person person, Words w, bool permission) =>
      showDialog<_Choice>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(person.name),
          content: Text(permission ? w.permission : w.manual),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(w.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, _Choice.chat),
              child: Text(w.openChat),
            ),
            if (permission)
              FilledButton(
                onPressed: () => Navigator.pop(ctx, _Choice.lookup),
                child: Text(w.enable),
              ),
          ],
        ),
      );

  final launchClock = Stopwatch()..start();
  int? acceptedAt;

  int? lastSmsAt;
  String? lastSmsNumber;

  Future<void> sendSosMessage(String number) async {
    final p = preferences.value;
    final text = p?.getString('smsMessage')?.trim() ?? '';
    if (p?.getBool('smsEnabled') != true || text.isEmpty) return;
    final now = launchClock.elapsedMilliseconds;
    if (lastSmsNumber == number &&
        lastSmsAt != null &&
        now - lastSmsAt! < 30000)
      return;
    lastSmsNumber = number;
    lastSmsAt = now;
    try {
      await deviceTools.invokeMethod('sendSosSms', {
        'number': number,
        'message': text,
      });
    } on PlatformException {
      if (mounted)
        message(Words(context).pick('SMS unavailable.', '無法傳送短訊。', '无法发送短信。'));
    } on MissingPluginException {
      return;
    }
  }

  Future<void> call(Person person, {bool emergency = false}) async {
    final last = acceptedAt;
    if (working ||
        (last != null && launchClock.elapsedMilliseconds - last < 700)) {
      return;
    }
    setState(() => working = true);
    final w = Words(context);
    try {
      String announce(Words v) => v.pick(
        '${emergency ? "SOS. " : ""}Calling ${person.name}',
        '${emergency ? "緊急通話。" : ""}正在致電 ${person.name}',
        '${emergency ? "紧急通话。" : ""}正在呼叫 ${person.name}',
      );
      speak(announce(w), translate: announce);
      if (emergency) unawaited(sendSosMessage(person.number));
      var outcome = await widget.provider.video(person.number);
      while (mounted &&
          (outcome == CallOutcome.manual ||
              outcome == CallOutcome.permission)) {
        speak(
          outcome == CallOutcome.permission ? w.permission : w.manual,
          translate: (v) =>
              outcome == CallOutcome.permission ? v.permission : v.manual,
        );
        final choice = await options(
          person,
          w,
          outcome == CallOutcome.permission,
        );
        if (choice == null || !mounted) return;
        if (choice == _Choice.chat) {
          outcome = await widget.provider.chat(person.number);
        } else {
          final allowed = await widget.provider.allowLookup();
          if (!mounted) return;
          outcome = allowed
              ? await widget.provider.video(person.number)
              : CallOutcome.manual;
        }
      }
      if (outcome == CallOutcome.opened) {
        acceptedAt = launchClock.elapsedMilliseconds;
      } else if (mounted && outcome != CallOutcome.ignored) {
        message(
          outcome == CallOutcome.missing ? w.missing : w.error,
          translate: (v) =>
              outcome == CallOutcome.missing ? v.missing : v.error,
        );
      }
    } catch (_) {
      if (mounted) message(w.error, translate: (v) => v.error);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void sos() {
    final number = preferences.value?.getString('sos');
    for (final person in people ?? <Person>[]) {
      if (person.number == number) {
        call(person, emergency: true);
        return;
      }
    }
    String unconfigured(Words w) => w.pick(
      'Choose an SOS contact in Settings.',
      '請在設定選擇緊急聯絡人。',
      '请在设置选择紧急联系人。',
    );
    message(unconfigured(Words(context)), translate: unconfigured);
  }

  void showTime() {
    final now = DateTime.now();
    message(
      '${MaterialLocalizations.of(context).formatFullDate(now)} ${TimeOfDay.fromDateTime(now).format(context)}',
      clock: true,
    );
  }

  bool checkingWeather = false;

  Future<void> weather() async {
    if (checkingWeather) return;
    checkingWeather = true;
    try {
      final local = preferences.value?.getBool('localWeather') ?? false;
      final position = local
          ? await deviceTools.invokeListMethod<double>('weatherLocation')
          : null;
      if (!mounted) return;
      if (local && position == null) {
        String missing(Words w) => w.pick(
          'Location unavailable. Check the phone’s location settings.',
          '無法取得位置，請檢查手機的位置設定。',
          '无法获取位置，请检查手机的位置设置。',
        );
        message(missing(Words(context)), translate: missing);
        return;
      }
      final report = await fetchWeather(coordinates: position);
      if (!mounted) return;
      String announce(Words v) => v.pick(
        '${local ? 'Local weather, Open-Meteo' : 'Hong Kong Observatory'}: ${report.temperature} degrees Celsius. Humidity ${report.humidity} percent.',
        '${local ? '本地天氣，Open-Meteo' : '香港天文台'}：攝氏 ${report.temperature} 度，濕度百分之${report.humidity}。',
        '${local ? '本地天气，Open-Meteo' : '香港天文台'}：摄氏 ${report.temperature} 度，湿度百分之${report.humidity}。',
      );
      message(announce(Words(context)), translate: announce);
    } catch (_) {
      if (mounted) {
        String unavailable(Words w) =>
            w.pick('Weather unavailable. Try again.', '暫時無法取得天氣。', '暂时无法获取天气。');
        message(unavailable(Words(context)), translate: unavailable);
      }
    } finally {
      checkingWeather = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final rows = people;
    final locked = preferences.value?.getBool('lock') ?? true;
    final hold = preferences.value?.getInt('hold') ?? 2;
    String holdHint(Words v) => v.pick(
      'Hold Settings for $hold seconds',
      '按住設定 $hold 秒',
      '按住设置 $hold 秒',
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'TapCall 2',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (rows != null)
            if (managing)
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: const Icon(Icons.close),
                onPressed: working
                    ? null
                    : () => setState(() => managing = false),
              )
            else if (!working)
              SettingsButton(
                label: w.manage,
                seconds: locked ? hold : 0,
                hint: () => message(holdHint(w), translate: holdHint),
                open: () => setState(() => managing = true),
              ),
        ],
      ),
      body: SafeArea(
        child: rows == null
            ? Center(
                child: loadFailed
                    ? FilledButton(onPressed: load, child: Text(w.retry))
                    : const CircularProgressIndicator(),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      managing ? w.manage : w.people,
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Text(
                        w.empty,
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                  if (managing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(58),
                        ),
                        onPressed: working ? null : () => edit(),
                        icon: const Icon(Icons.person_add_alt_1),
                        label: Text(
                          w.add,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                    ),
                  if (managing)
                    OutlinedButton.icon(
                      onPressed: working || reconnecting
                          ? null
                          : configureBoard,
                      icon: const Icon(Icons.bluetooth),
                      label: Text(
                        connected ? w.disconnectBoard : w.connectBoard,
                      ),
                    ),
                  if (connected && !managing && rows.isNotEmpty)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).previousPageTooltip,
                          onPressed: page > 0 ? () => handleButton(254) : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text('${page + 1} / ${(rows.length + 2) ~/ 3 + 1}'),
                        IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).nextPageTooltip,
                          onPressed: page < (rows.length + 2) ~/ 3
                              ? () => handleButton(255)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  if (managing) ...[
                    ReorderableListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: rows.length,
                      onReorderItem: (from, to) {
                        if (working) return;
                        final next = [...rows];
                        final item = next.removeAt(from);
                        next.insert(to, item);
                        update(next);
                      },
                      itemBuilder: (_, i) => ListTile(
                        key: ObjectKey(rows[i]),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          rows[i].name,
                          style: const TextStyle(fontSize: 22),
                        ),
                        subtitle: Text('+${rows[i].number}'),
                        onTap: working ? null : () => edit(i),
                        trailing: IconButton(
                          tooltip: w.remove,
                          onPressed: working ? null : () => remove(i),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                    ),
                    CaregiverOptions(
                      people: {
                        for (final person in rows) person.number: person.name,
                      },
                      onError: message,
                    ),
                  ],
                  for (var i = 0; i < rows.length; i++)
                    if (!managing && (!connected || i ~/ 3 == page))
                      ContactTile(
                        person: rows[i],
                        label: w.video,
                        color: colors[i % colors.length],
                        onTap: working ? null : () => call(rows[i]),
                      ),
                  if (!managing &&
                      (!connected || page == (rows.length + 2) ~/ 3))
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: showTime,
                          child: Text(w.pick('Time', '時間', '时间')),
                        ),
                        OutlinedButton(
                          onPressed: weather,
                          child: Text(
                            preferences.value?.getBool('localWeather') == true
                                ? w.pick('Local weather', '本地天氣', '本地天气')
                                : w.pick('Hong Kong weather', '香港天氣', '香港天气'),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: working ? null : sos,
                          child: const Text('SOS'),
                        ),
                      ],
                    ),
                ],
              ),
      ),
    );
  }
}
