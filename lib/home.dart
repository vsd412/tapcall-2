import 'package:material_ui/material_ui.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' show BluetoothDevice;

import 'dart:async';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'caregiver.dart';
import 'checkin.dart';
import 'checkin_prompt.dart';
import 'checkin_settings.dart';
import 'sos_history.dart';
import 'permissions.dart';
import 'preferences.dart';
import 'weather.dart';
import 'board.dart';
import 'calling.dart';
import 'contact_tile.dart';
import 'contacts.dart';
import 'editor.dart';
import 'words.dart';
import 'settings_hub.dart';
import 'tile_manager.dart';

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

class _HomeState extends State<Home>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final handoff =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1200),
      )..addStatusListener((_) {
        if (mounted) setState(() {});
      });
  bool launchingVideo = false;
  List<HomeItem>? items;
  Iterable<Person> get people => items?.whereType<Person>() ?? const [];
  bool managing = false, working = false, loadFailed = false;
  SettingsSection? section;

  @override
  void initState() {
    super.initState();
    board.onVolume = (v) => hardware('volume', v);
    WidgetsBinding.instance.addObserver(this);
    board.onMotion = () {
      if (!mounted) return;
      hardware('wake', null);
      recordActivity(ActivitySource.motion);
    };
    load();
  }

  late final board = widget.board ?? TapBoard();
  bool connected = false;
  int page = 0;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    guardianTimer?.cancel();
    handoff.dispose();
    retry?.cancel();
    board.close();
    super.dispose();
  }

  CheckInStore? guardian;
  Timer? guardianTimer;
  MaterialPageRoute<void>? promptRoute;
  bool get foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    guardianTimer?.cancel();
    if (state == AppLifecycleState.resumed && items != null) {
      unawaited(watchGuardian(guardian!.prune()));
      tickGuardian();
    }
  }

  String guardianStatus(Words w) {
    final g = guardian!;
    if (!g.enabled) return w.pick('Off', '已關閉', '已关闭');
    final at = g.lastActivityAt;
    if (at == null) return w.pick('On', '已開啟', '已开启');
    final m = DateTime.now().difference(at).inMinutes;
    return w.pick(
      'On · Last seen ${m}m ago',
      '已開啟 · $m 分鐘前有活動',
      '已开启 · $m 分钟前有活动',
    );
  }

  void recordActivity(ActivitySource source) {
    final g = guardian;
    if (g == null) return;
    final prompted = g.promptAt != null || promptRoute != null;
    guardianChanged(g.activity(source));
    if (source == ActivitySource.checkin ||
        (prompted && source == ActivitySource.motion)) {
      String confirm(Words w) => source == ActivitySource.motion
          ? w.pick(
              'Thank you! Movement detected.',
              '收到，已感應到您的活動。',
              '收到，已感应到您的活动。',
            )
          : w.pick(
              'Thank you! Checked in for today.',
              '收到，今天平安簽到成功！',
              '收到，今天平安签到成功！',
            );
      speak(confirm(Words(context)), translate: confirm);
    }
  }

  void guardianChanged(Future<void> write) {
    unawaited(watchGuardian(write));
    tickGuardian();
  }

  Future<void> watchGuardian(Future<void> work) async {
    try {
      await work;
    } catch (_) {
      if (mounted) notice(Words(context).error);
    }
  }

  void promptSos() {
    recordActivity(ActivitySource.touch);
    sos();
  }

  Future<void> sendGuardianSms(bool demo) async {
    final g = guardian!;
    final status = await deviceTools.invokeMapMethod<String, bool>(
      'permissionStatus',
    );
    final number = preferences.value?.getString('sos');
    if (!mounted ||
        (!demo && !g.enabled) ||
        !g.notifySms ||
        !g.alertSentForWindow ||
        status?['sms'] != true ||
        !people.any((p) => p.number == number)) {
      return;
    }
    final w = Words(context), h = g.inactivityHours;
    final body = demo
        ? w.pick(
            'TapCall test check-in: the practice prompt received no response.',
            'TapCall 測試：模擬提醒未收到回應。',
            'TapCall 测试：模拟提醒未收到回应。',
          )
        : w.pick(
            'TapCall check-in notice: no activity detected for $h hours. Please give them a call to check in.',
            'TapCall 平安通知：已有 $h 小時未偵測到活動，請致電問候。',
            'TapCall 平安通知：已有 $h 小时未检测到活动，请致电问候。',
          );
    await deviceTools.invokeMethod('sendSosSms', {
      'number': number,
      'message': body,
    });
  }

  void tickGuardian() {
    guardianTimer?.cancel();
    final g = guardian;
    if (!mounted || g == null || !foreground) return;
    final now = g.now();
    final due = g.deadline;
    if (due != null && !due.isAfter(now) && (!working || g.promptAt != null)) {
      unawaited(
        watchGuardian(
          g.promptAt == null ? g.startPrompt() : g.escalate(sendGuardianSms),
        ),
      );
    }
    if (g.promptAt != null && promptRoute == null) {
      final route = MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CheckInPrompt(
          ok: () => recordActivity(ActivitySource.checkin),
          sos: promptSos,
        ),
      );
      promptRoute = route;
      Navigator.of(context).push(route);
      speak(promptQuestion(Words(context)), translate: promptQuestion);
    } else if (g.promptAt == null && promptRoute != null) {
      Navigator.of(context).removeRoute(promptRoute!);
      promptRoute = null;
    }
    setState(() {});
    // Refresh the local day at midnight, even if the home screen stays open.
    final midnight = DateTime(now.year, now.month, now.day + 1);
    var next = midnight;
    if (managing && g.enabled) {
      next = now.add(const Duration(minutes: 1));
    }
    final deadline = g.deadline;
    if (deadline != null && deadline.isBefore(next)) {
      next = working && !deadline.isAfter(now)
          ? now.add(const Duration(seconds: 1))
          : deadline;
    }
    guardianTimer = Timer(next.difference(now), () {
      unawaited(watchGuardian(g.prune()));
      tickGuardian();
    });
  }

  Timer? retry;
  bool reconnecting = false;
  Future<void> hardware(String method, Object? args) async {
    try {
      final result = await deviceTools.invokeMethod(method, args);
      if (mounted && method == 'control' && result == false) {
        String unavailable(Words w) => w.pick(
          'Call control unavailable. Check the Call Stand service or use WhatsApp.',
          '通話按鈕無法使用，請檢查底座服務或使用 WhatsApp。',
          '通话按钮无法使用，请检查底座服务或使用 WhatsApp。',
        );
        message(unavailable(Words(context)), translate: unavailable);
      }
    } on PlatformException {
      if (!mounted) return;
      final w = Words(context);
      if (method == 'control') {
        message(w.error, translate: (v) => v.error);
      } else {
        notice(w.error);
      }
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
    setState(() => reconnecting = true);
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
        notice(w.noBoard);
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
      if (mounted) notice(w.boardError);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void handleButton(int slot) {
    if (mounted && connected && (slot == 251 || slot == 252)) {
      hardware('control', slot);
      return;
    }
    if (mounted && connected && foreground && promptRoute?.isCurrent == true) {
      if (slot == 1) recordActivity(ActivitySource.checkin);
      if (slot == 253) promptSos();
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
    if (slot == 254 || slot == 255) {
      changePage(slot == 254 ? -1 : 1);
    } else if (slot >= 1 && slot <= 3) {
      activateTile(page * 3 + slot - 1);
    }
  }

  int get pages => ((items?.length ?? 0) + 2) ~/ 3;

  void changePage(int delta) {
    final next = page + delta;
    if (working || next < 0 || next >= pages) return;
    recordActivity(ActivitySource.touch);
    setState(() => page = next);
    String announce(Words v) =>
        v.pick('Page ${next + 1}', '第 ${next + 1} 頁', '第 ${next + 1} 页');
    speak(announce(Words(context)), translate: announce);
  }

  void activateTile(int index) {
    final rows = items;
    if (working || rows == null || index >= rows.length) return;
    switch (rows[index]) {
      case UtilityItem(action: Utility.checkIn):
        recordActivity(ActivitySource.checkin);
      case Person person:
        call(person);
      case UtilityItem(action: Utility.time):
        recordActivity(ActivitySource.touch);
        showTime();
      case UtilityItem(action: Utility.weather):
        recordActivity(ActivitySource.touch);
        weather();
      case UtilityItem(action: Utility.sos):
        sos();
    }
  }

  Future<void> load() async {
    try {
      preferences.value = await SharedPreferences.getInstance();
      guardian ??= CheckInStore(preferences.value!);
      await guardian!.prune();
      await SosHistory(preferences.value!).prune();
      appearance.value++;
      final rows = await widget.book.read();
      if (mounted) {
        setState(() {
          items = rows;
          loadFailed = false;
        });
        restoreBoard();
        tickGuardian();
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
    if (!managing) speak(text, translate: translate, clock: clock);
    notice(text);
  }

  void notice(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> update(List<HomeItem> next, {String? replacementSos}) async {
    if (working) return;
    setState(() => working = true);
    try {
      final storedSos = preferences.value?.getString('sos');
      final removedSos =
          storedSos != null &&
          storedSos.isNotEmpty &&
          !next.whereType<Person>().any((person) => person.number == storedSos);
      // Clear the old target first so an interrupted save cannot revive it later.
      if (removedSos) await savePreference('sos', '');
      await widget.book.write(next);
      if (mounted) {
        setState(() {
          items = next;
          page = 0;
        });
      }
      if (removedSos && replacementSos != null) {
        await savePreference('sos', replacementSos);
      }
    } catch (_) {
      if (mounted) notice(Words(context).error);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> edit([int? index]) async {
    final value = await Navigator.of(context).push<Person>(
      MaterialPageRoute(
        builder: (_) => ContactEditor(
          person: index == null ? null : items![index] as Person,
        ),
      ),
    );
    if (value == null || !mounted) return;
    final next = [...items!];
    if (index == null) {
      next.add(value);
    } else {
      next[index] = value;
    }
    final updatingSos =
        index != null &&
        (items![index] as Person).number == preferences.value?.getString('sos');
    await update(next, replacementSos: updatingSos ? value.number : null);
  }

  Future<void> remove(int index) async {
    final w = Words(context);
    final removeLabel = items![index] is Person
        ? w.remove
        : w.pick('Remove button', '移除按鍵', '移除按键');
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(removeLabel),
        content: Text(items![index].title(w)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(w.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(removeLabel),
          ),
        ],
      ),
    );
    if (mounted && yes == true) await update([...items!]..removeAt(index));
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

  Future<void> recordSos(String? number) async {
    final p = preferences.value!;
    final text =
        p.getString('smsMessage')?.trim() ?? Words(context).defaultSosMessage;
    final draft = number != null && p.getBool('whatsappSos') == true;
    final entry = SosEntry(
      DateTime.now(),
      number: draft ? number : null,
      draft: draft ? text : null,
    );
    final history = SosHistory(p);
    final now = launchClock.elapsedMilliseconds;
    final send =
        number != null &&
        p.getBool('smsEnabled') == true &&
        text.isNotEmpty &&
        (lastSmsNumber != number ||
            lastSmsAt == null ||
            now - lastSmsAt! >= 30000);
    if (send) {
      lastSmsNumber = number;
      lastSmsAt = now;
    }
    Future<void> persist(Future<bool> write) async {
      try {
        if (!await write) throw StateError('History write failed');
        if (mounted && section == SettingsSection.sos) setState(() {});
      } catch (_) {
        if (mounted) notice(Words(context).error);
      }
    }

    unawaited(persist(history.add(entry)));
    String? coordinates;
    if (p.getBool('sosLocation') == true) {
      try {
        coordinates = formatCoordinates(
          await deviceTools
              .invokeListMethod<num>('sosLocation')
              .timeout(const Duration(seconds: 2), onTimeout: () => null),
        );
      } on PlatformException {
        coordinates = null;
      } on MissingPluginException {
        coordinates = null;
      }
      if (coordinates != null) {
        unawaited(persist(history.locate(entry, coordinates)));
      }
    }
    if (!send) return;
    try {
      await deviceTools.invokeMethod('sendSosSms', {
        'number': number,
        'message': sosMessage(text, coordinates),
      });
    } on PlatformException {
      if (mounted) {
        message(Words(context).pick('SMS unavailable.', '無法傳送短訊。', '无法发送短信。'));
      }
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
    recordActivity(ActivitySource.call);
    final w = Words(context);
    try {
      String announce(Words v) => v.pick(
        '${emergency ? "SOS. " : ""}Calling ${person.name}',
        '${emergency ? "緊急通話。" : ""}正在致電 ${person.name}',
        '${emergency ? "紧急通话。" : ""}正在呼叫 ${person.name}',
      );
      speak(announce(w), translate: announce);
      Future<CallOutcome> video() async {
        setState(() => launchingVideo = true);
        try {
          final result = await widget.provider.video(person.number);
          if (mounted && result == CallOutcome.opened) handoff.forward(from: 0);
          return result;
        } finally {
          if (mounted) setState(() => launchingVideo = false);
        }
      }

      final launch = video();
      if (emergency) unawaited(recordSos(person.number));
      var outcome = await launch;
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
          outcome = allowed ? await video() : CallOutcome.manual;
        }
      }
      if (outcome == CallOutcome.opened) {
        acceptedAt = launchClock.elapsedMilliseconds;
      } else if (mounted && outcome != CallOutcome.ignored) {
        String reason(Words v) => switch (outcome) {
          CallOutcome.invalid => v.invalid,
          CallOutcome.missing => v.missing,
          _ => v.error,
        };
        message(reason(w), translate: reason);
      }
    } catch (_) {
      if (mounted) message(w.error, translate: (v) => v.error);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void sos() {
    final number = preferences.value?.getString('sos');
    for (final person in people) {
      if (person.number == number) {
        call(person, emergency: true);
        return;
      }
    }
    recordActivity(ActivitySource.touch);
    unawaited(recordSos(null));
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
  ({bool local, num temperature, TimeOfDay at})? lastWeather;

  String? weatherReading() {
    final report = lastWeather;
    if (report == null ||
        report.local != (preferences.value?.getBool('localWeather') ?? false)) {
      return null;
    }
    return '${report.temperature} °C · ${report.at.format(context)}';
  }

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
      setState(
        () => lastWeather = (
          local: local,
          temperature: report.temperature,
          at: TimeOfDay.now(),
        ),
      );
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

  void back() {
    setState(() {
      if (section != null) {
        section = null;
      } else {
        managing = false;
      }
    });
  }

  Widget settingsBody(Words w) {
    final current = section;
    final names = {for (final person in people) person.number: person.name};
    if (current == null) {
      return SettingsHub(
        checkInStatus: guardianStatus(w),
        count: items!.length,
        connected: connected,
        sosName: names[preferences.value?.getString('sos')],
        open: (value) => setState(() => section = value),
      );
    }
    if (current == SettingsSection.checkIn) {
      return CheckInSettings(
        store: guardian!,
        changed: guardianChanged,
        simulate: () {
          guardianChanged(guardian!.startPrompt(simulate: true));
        },
      );
    }
    if (current == SettingsSection.permissions) return const PermissionsPage();
    if (current == SettingsSection.tiles) {
      return TileManager(
        items: items!,
        busy: working,
        edit: edit,
        remove: remove,
        save: update,
      );
    }
    return CaregiverOptions(
      key: ValueKey(current),
      section: current,
      people: names,
      onError: notice,
      boardControl: ListTile(
        leading: const Icon(Icons.bluetooth),
        title: Text(connected ? w.disconnectBoard : w.connectBoard),
        subtitle: Text(
          reconnecting
              ? w.pick('Reconnecting…', '重新連接中…', '正在重新连接…')
              : connectionLabel(w, connected),
        ),
        onTap: working || reconnecting ? null : configureBoard,
      ),
    );
  }

  Widget homeBody(Words w) {
    final rows = items;
    if (rows == null) {
      return Center(
        child: loadFailed
            ? FilledButton(onPressed: load, child: Text(w.retry))
            : const CircularProgressIndicator(),
      );
    }
    if (rows.isEmpty) {
      return Center(
        child: Text(w.empty, style: Theme.of(context).textTheme.titleLarge),
      );
    }
    final l10n = MaterialLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      child: Column(
        children: [
          for (var slot = 0; slot < 3; slot++) ...[
            if (slot > 0) const SizedBox(height: 14),
            Expanded(
              child: SizedBox.expand(
                child: page * 3 + slot < rows.length
                    ? HomeActionTile(
                        item: rows[page * 3 + slot],
                        lastCheckIn: guardian?.lastCheckIn,
                        weatherReading: weatherReading(),
                        onTap: working
                            ? null
                            : () => activateTile(page * 3 + slot),
                      )
                    : null,
              ),
            ),
          ],
          if (pages > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: l10n.previousPageTooltip,
                    onPressed: working || page == 0
                        ? null
                        : () => changePage(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Text('${page + 1} / $pages'),
                  ),
                  IconButton(
                    tooltip: l10n.nextPageTooltip,
                    onPressed: working || page + 1 >= pages
                        ? null
                        : () => changePage(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final p = preferences.value;
    final hold = p?.getInt('hold') ?? 2;
    final pageView = PopScope(
      canPop: !managing,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && managing) back();
      },
      child: Scaffold(
        appBar: managing
            ? AppBar(
                leading: BackButton(onPressed: back),
                title: Text(
                  section?.title(w) ?? w.manage,
                  maxLines: 2,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            : AppBar(
                titleSpacing: 18,
                title: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 9,
                        color: connected
                            ? const Color(0xff16966e)
                            : const Color(0xff9a7351),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.bluetooth, size: 18),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          connectionLabel(w, connected),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  if (items != null && !working)
                    SettingsButton(
                      label: w.manage,
                      seconds: p?.getBool('lock') == false ? 0 : hold,
                      hint: () => notice(
                        w.pick(
                          'Hold Settings for $hold seconds',
                          '按住設定 $hold 秒',
                          '按住设置 $hold 秒',
                        ),
                      ),
                      open: () {
                        ScaffoldMessenger.of(context).clearSnackBars();
                        setState(() => managing = true);
                        tickGuardian();
                      },
                    ),
                  const SizedBox(width: 12),
                ],
              ),
        body: SafeArea(
          child: managing
              ? settingsBody(w)
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    homeBody(w),
                    if (launchingVideo || handoff.isAnimating)
                      BlockSemantics(
                        child: ColoredBox(
                          color: Theme.of(context).scaffoldBackgroundColor,
                          child: Center(
                            child: Text(
                              w.pick('Connecting…', '正在接通…', '正在接通…'),
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: managing
          ? null
          : (_) => recordActivity(ActivitySource.touch),
      child: pageView,
    );
  }
}
