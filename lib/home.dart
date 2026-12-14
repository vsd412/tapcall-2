import 'family_panel.dart';
import 'family_popup.dart';
import 'family_session.dart';
import 'speech_subtitle.dart';
import 'ui_sheets.dart';
import 'ai_voice.dart'
    show
        AiVoiceEngine,
        VoiceAction,
        VoiceEndpointMode,
        wakePhraseStatus,
        resolveSpokenContact,
        requestsVideo,
        voiceWords;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' show BluetoothDevice;

import 'dart:async';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'caregiver.dart';
import 'medication_alert.dart';
import 'care_alerts.dart';
import 'medication_card.dart';
import 'medications.dart';
import 'medication_settings.dart';
import 'checkin.dart';
import 'briefing_settings.dart';
import 'morning_briefing.dart';
import 'checkin_prompt.dart';
import 'checkin_settings.dart';
import 'sos_history.dart';
import 'fall_monitor.dart';
import 'fall_detection.dart';
import 'fall_settings.dart';
import 'fall_alert.dart';
import 'permissions.dart';
import 'preferences.dart';
import 'weather.dart';
import 'warm_reminders.dart';
import 'voice_profiles.dart';
import 'voice_sheet.dart';
import 'voice_settings.dart';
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
    this.now = DateTime.now,
    this.loadWeather,
    this.voiceEngine = const AiVoiceEngine(),
  });
  final AiVoiceEngine voiceEngine;
  final Future<WeatherReading?> Function(SharedPreferences)? loadWeather;
  final DateTime Function() now;
  final TapBoard? board;
  final ContactBook book;
  final CallProvider provider;
  @override
  State<Home> createState() => _HomeState();
}

enum _BoardPhase { scanning, connecting }

enum _Choice { lookup, chat }

class _HomeState extends State<Home>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final handoff =
      AnimationController(
        vsync: this,
        // Cover the 1800 ms native bounce window and 350 ms focus check.
        duration: const Duration(milliseconds: 2300),
      )..addStatusListener((_) {
        if (mounted) setState(() {});
      });
  bool launchingVideo = false;
  List<HomeItem>? items;
  Iterable<Person> get people => items?.whereType<Person>() ?? const [];
  bool managing = false, working = false, loadFailed = false;
  SettingsSection? section;
  int? directTile;
  bool requestingDirectMicrophone = false;
  String directStatus = '';
  Timer? handsFreeTimer;
  bool handsFreePaused = false;
  bool handsFreeListening = false;
  bool handsFreeBusy = false;
  bool handsFreeSheetOpen = false;
  int handsFreeGen = 0;
  int handsFreeErrors = 0;
  bool handsFreeAwake = false;
  Timer? subtitleTimer;
  int subtitleGeneration = 0;
  int? captionSource;
  String subtitleTitle = '', subtitleHeard = '', subtitleReply = '';

  bool get captionsEnabled =>
      preferences.value?.getBool('voiceSubtitles') ?? true;

  void _clearSubtitle() {
    subtitleTimer?.cancel();
    subtitleGeneration++;
    if (subtitleReply.isNotEmpty) setState(() => subtitleReply = '');
  }

  int? _showSubtitle({
    String heard = '',
    String? title,
    required String reply,
    bool waitForSpeech = false,
  }) {
    if (!captionsEnabled) return null;
    subtitleTimer?.cancel();
    final id = ++subtitleGeneration;
    setState(() {
      captionSource = directTile;
      subtitleTitle =
          title ?? Words(context).pick('Voice Assistant', '語音助手', '语音助手');
      subtitleHeard = heard;
      subtitleReply = reply;
    });
    if (!waitForSpeech && !handsFreeAwake) _finishSubtitle(id, spoken: false);
    return id;
  }

  void _finishSubtitle(int id, {required bool spoken}) {
    if (!mounted || id != subtitleGeneration) return;
    // Text-only replies need reading time. Spoken replies start their grace
    // period only after the native engine reports completion.
    final delay = spoken
        ? const Duration(seconds: 2)
        : Duration(seconds: (subtitleReply.runes.length ~/ 6).clamp(6, 60));
    subtitleTimer = Timer(delay, () {
      if (mounted && id == subtitleGeneration) _clearSubtitle();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    family.addListener(familyChanged);
    board.onVolume = (v) => hardware('volume', v);
    board.onFall = (score) =>
        falls?.reportStandVisionFall(score, words: Words(context));
    // PIR is paused pending hardware validation. Ignore wake and activity.
    board.onMotion = null;
    load();
  }

  void familyChanged() {
    if (!mounted) return;
    if (family.next != null) {
      if (handsFreeListening) stopHandsFree();
    } else {
      scheduleHandsFree();
    }
    setState(() {});
  }

  bool get showFamily =>
      family.next != null &&
      !managing &&
      items != null &&
      !working &&
      !launchingVideo &&
      !handoff.isAnimating &&
      directTile == null;

  Future<bool> readFamily(String text) async {
    final p = preferences.value!;
    return await deviceTools.invokeMethod<bool>('speak', {
          'text': text,
          'waitForCompletion': true,
          'language': localSpeechLanguage(Words(context)),
          'voice': p.getString('voice') ?? '',
          'pitch': p.getDouble('voicePitch') ?? builtInTonePresets.first.pitch,
          'rate': p.getDouble('voiceRate') ?? builtInTonePresets.first.rate,
        }) ??
        false;
  }

  void stopFamily() {
    unawaited(deviceTools.invokeMethod<void>('stop').catchError((_) {}));
  }

  late final board = widget.board ?? TapBoard();
  bool _connected = false;
  bool get connected => _connected;
  set connected(bool value) {
    _connected = value;
    falls?.setStandConnected(value);
  }

  // Regular pages are numbered from 1. Page 0 never occupies a tile slot.
  int page = 1;
  double pageDrag = 0;
  bool get onMedicinePage => page == 0;
  int get lastPage =>
      items == null || items!.isEmpty ? 1 : (items!.length + 2) ~/ 3;
  int get firstTile => (page - 1) * 3;

  @override
  void dispose() {
    family.removeListener(familyChanged);
    subtitleTimer?.cancel();
    handsFreeTimer?.cancel();
    if (handsFreeListening) {
      unawaited(deviceTools.invokeMethod('cancelListening').catchError((_) {}));
    }
    fallPoll?.cancel();
    board.onFall = null;
    falls?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    weatherTimer?.cancel();
    medicationTimer?.cancel();
    meds?.removeListener(refreshMedications);
    warmTimer?.cancel();
    guardianTimer?.cancel();
    handoff.dispose();
    retry?.cancel();
    board.close();
    super.dispose();
  }

  Timer? warmTimer;
  static const warmInterval = Duration(minutes: 2);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    scheduleWarm();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    guardianTimer?.cancel();
    scheduleWeather();
    // A foreground location permission prompt briefly makes the activity inactive.
    if (state != AppLifecycleState.resumed &&
        !(state == AppLifecycleState.inactive && requestingWeatherLocation)) {
      briefingGeneration++;
    }
    if (state == AppLifecycleState.resumed && items != null) {
      guardianPlan = null;
      unawaited(watchGuardian(guardian!.prune()));
      tickGuardian();
    }
    scheduleWarm();
    if (state == AppLifecycleState.resumed) {
      pollFall();
      checkMedications();
      scheduleHandsFree();
    } else if (state != AppLifecycleState.inactive ||
        !requestingDirectMicrophone) {
      stopHandsFree();
    }
  }

  void scheduleWarm() {
    if (warmTimer?.isActive == true) return;
    if (!mounted ||
        items == null ||
        managing ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        preferences.value?.getBool('sosLocation') != true) {
      return;
    }
    unawaited(warmLocation());
    warmTimer = Timer(warmInterval, scheduleWarm);
  }

  Future<void> warmLocation() async {
    try {
      await deviceTools.invokeMethod<void>('warmSosLocation');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  CheckInStore? guardian;
  Timer? guardianTimer;
  MaterialPageRoute<void>? promptRoute;
  bool get foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  String guardianStatus(Words w) {
    final g = guardian!;
    return g.enabled
        ? w.pick(
            '${g.times.length} daily · ${g.hours} h',
            '每天 ${g.times.length} 次 · ${g.hours} 小時',
            '每天 ${g.times.length} 次 · ${g.hours} 小时',
          )
        : w.pick('Off', '已關閉', '已关闭');
  }

  CareAlerts alerts(String key) => CareAlerts(preferences.value!, key, {
    for (final p in people) p.number: p.name,
  });
  String? guardianResult, medicationResult;
  Object? guardianPlan;

  String? alertStatus(Words w, String? value) => switch (value) {
    'simulated' => w.pick(
      'Last alert simulated. No SMS sent.',
      '上次為模擬，未發送短訊。',
      '上次为模拟，未发送短信。',
    ),
    'pending' => w.pick(
      'Waiting for carrier confirmation.',
      '尚未收到電訊商確認。',
      '尚未收到运营商确认。',
    ),
    'submitted' => w.pick(
      'SMS submitted. Delivery unconfirmed.',
      '已提交短訊，尚未確認送達。',
      '已提交短信，尚未确认送达。',
    ),
    'failed' => w.pick(
      'SMS failed. Check the network, SIM and permissions.',
      '短訊傳送失敗，請檢查網絡、SIM 卡和權限。',
      '短信发送失败，请检查网络、SIM 卡和权限。',
    ),
    'partial' => w.pick(
      'Some alerts failed. Check network, SIM and permissions.',
      '部分通知失敗，請檢查網絡、SIM 卡和權限。',
      '部分通知失败，请检查网络、SIM 卡和权限。',
    ),
    _ => null,
  };

  Future<void> syncGuardian() async {
    final g = guardian!;
    final w = Words(context), h = g.hours;
    final targets = alerts('checkin');
    final plan = (
      g.baseline,
      g.timeoutAt,
      g.alertSentForWindow,
      w.locale,
      targets.numbers.join(','),
      targets.live,
    );
    if (plan == guardianPlan) return;
    guardianPlan = plan;
    final status = await targets.dispatch(
      w.pick(
        'No safety check-in for $h hours. Please check in.',
        '已有 $h 小時未確認平安，請聯絡問候。',
        '已有 $h 小时未确认平安，请联系问候。',
      ),
      deadline: g.timeoutAt,
      baseline: g.baseline,
    );
    if (guardianPlan != plan) return;
    if (status == 'failed') guardianPlan = null;
    if (mounted && status != guardianResult) {
      setState(() => guardianResult = status);
    }
  }

  void guardianChanged(Future<void> write) {
    unawaited(watchGuardian(write));
    tickGuardian();
  }

  void respondGuardian(bool ok) {
    final g = guardian!;
    if (g.promptAt == null) return;
    final confirm = ok && !g.simulated;
    final generation = ++briefingGeneration;
    guardianChanged(
      g.respond(ok).then((_) async {
        if (!confirm ||
            !mounted ||
            generation != briefingGeneration ||
            !foreground) {
          return;
        }
        notice(
          Words(
            context,
          ).pick('Thank you. Checked in.', '謝謝，已確認平安。', '谢谢，已确认平安。'),
        );
        final prefs = preferences.value!;
        if (prefs.getBool('speech') == false) return;
        await playBriefing(context, BriefingOptions.load(prefs));
      }),
    );
  }

  int briefingGeneration = 0;

  Future<BriefingResult?> playBriefing(
    BuildContext route,
    BriefingOptions options,
  ) async {
    final generation = ++briefingGeneration;
    bool current() =>
        mounted &&
        route.mounted &&
        generation == briefingGeneration &&
        foreground &&
        !working &&
        finishFall == null &&
        promptRoute == null &&
        activeAlert == null &&
        directTile == null &&
        ModalRoute.of(route)?.isCurrent == true;
    if (!current()) return null;
    final title = route == context ? briefingTitle(Words(context)) : null;
    final result = await prepareBriefing(
      options: options,
      now: widget.now(),
      app: Words(context),
      engine: widget.voiceEngine,
      weather: (_) => readWeather(),
      current: current,
    );
    if (result == null || !current()) return null;
    final profile = result.profile;
    await speak(
      result.text,
      subtitleTitle: title,
      language: result.language,
      forceLanguage: true,
      voiceName: profile != null && profile.voiceName.isNotEmpty
          ? profile.voiceName
          : null,
      pitch: profile?.pitch,
      rate: profile?.rate,
    );
    return result;
  }

  Future<void> watchGuardian(Future<void> work) async {
    try {
      await work;
    } catch (_) {
      if (mounted) notice(Words(context).error);
    }
  }

  void promptSos() {
    if (guardian?.simulated == true) return;
    respondGuardian(false);
    sos();
  }

  void tickGuardian() {
    guardianTimer?.cancel();
    final g = guardian;
    if (!mounted || g == null || !foreground) return;
    final now = g.now();
    unawaited(watchGuardian(g.tick()));
    unawaited(watchGuardian(syncGuardian()));
    if (g.promptAt == null && promptRoute != null) {
      Navigator.of(context).removeRoute(promptRoute!);
      promptRoute = null;
    }
    final waiting = g.promptAt != null && promptRoute == null;
    final blocked =
        working ||
        finishFall != null ||
        activeAlert != null ||
        ModalRoute.of(context)?.isCurrent != true;
    if (waiting && !blocked) {
      final route = MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CheckInPrompt(
          preview: g.simulated,
          ok: () => respondGuardian(true),
          sos: promptSos,
        ),
      );
      promptRoute = route;
      Navigator.of(context).push(route);
      speak(promptQuestion(Words(context)), translate: promptQuestion);
    }
    setState(() {});
    var next = DateTime(now.year, now.month, now.day + 1);
    for (final date in [g.nextPrompt, if (!g.alertSentForWindow) g.timeoutAt]) {
      if (date != null && date.isBefore(next)) next = date;
    }
    guardianTimer = Timer(
      waiting && blocked ? const Duration(seconds: 2) : next.difference(now),
      () {
        unawaited(watchGuardian(g.prune()));
        tickGuardian();
      },
    );
  }

  Timer? retry;
  // A manual tap can join a pending retry without starting a second BLE operation.
  Future<void>? automaticConnection;
  _BoardPhase? boardPhase;
  bool get boardBusy => boardPhase != null;
  String boardStatus(Words w) => switch (boardPhase) {
    _BoardPhase.scanning => w.pick('Scanning…', '搜尋底座中…', '正在搜索底座…'),
    _BoardPhase.connecting => w.pick('Connecting…', '連接底座中…', '正在连接底座…'),
    null => connectionLabel(w, connected),
  };
  Widget boardProgress(double size) => SizedBox.square(
    dimension: size,
    child: const CircularProgressIndicator(strokeWidth: 2.5),
  );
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
    String? language,
    String? voiceName,
    double? pitch,
    double? rate,
    bool? forceLanguage,
    bool clock = false,
    bool fall = false,
    SpeechCategory? category,
    String? subtitleTitle,
    String heard = '',
  }) async {
    final audible =
        fall ||
        (preferences.value?.getBool('speech') != false &&
            (category == null || speechCategoryEnabled(category)));
    final caption = subtitleTitle == null
        ? null
        : _showSubtitle(
            title: subtitleTitle,
            reply: text,
            heard: heard,
            waitForSpeech: audible,
          );
    if (!audible) return;
    briefingGeneration++;
    if (caption == null && !handsFreeAwake) _clearSubtitle();
    final playback = deviceTools.invokeMethod<bool>('speak', {
      if (caption != null) 'waitForCompletion': true,
      'text': text,
      'clock': clock,
      'language': language ?? localSpeechLanguage(Words(context)),
      'forceLanguage':
          forceLanguage ??
          (voiceName ?? preferences.value?.getString('voice') ?? '').isEmpty,
      if (translate != null)
        'translations': [
          for (final locale in locales) translate(Words.forLocale(locale)),
        ],
      'voice': voiceName ?? preferences.value?.getString('voice') ?? '',
      'pitch':
          pitch ??
          preferences.value?.getDouble('voicePitch') ??
          builtInTonePresets.first.pitch,
      'rate':
          rate ??
          preferences.value?.getDouble('voiceRate') ??
          builtInTonePresets.first.rate,
    });
    // Leave assistant controls responsive while long replies are playing.
    final done = _speechResult(playback, caption);
    if (caption != null) {
      unawaited(done);
    } else {
      await done;
    }
  }

  Future<void> _speechResult(Future<bool?> playback, int? caption) async {
    bool? completed;
    try {
      completed = await playback;
    } on PlatformException {
      // Keep the text readable when no suitable voice is installed.
    } on MissingPluginException {
      // Speech is optional on other platforms.
    }
    if (caption == null || !mounted || caption != subtitleGeneration) return;
    if (completed == false) {
      _clearSubtitle();
    } else {
      _finishSubtitle(caption, spoken: completed == true);
    }
  }

  void lost() {
    if (!mounted) return;
    if (connected) setState(() => connected = false);
    armBoardRetry();
  }

  void armBoardRetry() {
    retry?.cancel();
    if (!mounted ||
        connected ||
        (preferences.value?.getString('board') ?? '').isEmpty) {
      return;
    }
    retry = Timer(const Duration(seconds: 5), restoreBoard);
  }

  Future<void> restoreBoard() async {
    final id = preferences.value?.getString('board');
    if (!mounted ||
        connected ||
        automaticConnection != null ||
        id == null ||
        id.isEmpty) {
      return;
    }
    if (working) {
      armBoardRetry();
      return;
    }
    try {
      automaticConnection = reconnectSavedBoard(id);
      await automaticConnection;
    } finally {
      automaticConnection = null;
      if (mounted && !boardBusy) armBoardRetry();
    }
  }

  Future<void> reconnectSavedBoard(String id) async {
    try {
      await board.connect(BluetoothDevice.fromId(id), handleButton, lost);
      if (mounted) setState(() => connected = true);
    } catch (_) {
      // Keep the offline badge and current page unchanged between attempts.
    }
  }

  Future<void> configureBoard() async {
    if (boardBusy || working) return;
    retry?.cancel();
    final w = Words(context);
    setState(() => working = true);
    try {
      if (connected) {
        await falls?.camera.disarm();
        await preferences.value?.remove('board');
        await board.close();
        if (mounted) setState(() => connected = false);
        return;
      }
      final pending = automaticConnection;
      if (pending != null) {
        setState(() => boardPhase = _BoardPhase.connecting);
        await pending;
        if (!mounted) return;
        if (connected) {
          notice(w.boardConnected);
          return;
        }
      }
      setState(() => boardPhase = _BoardPhase.scanning);
      final devices = await board.scan();
      if (!mounted) return;
      if (devices.isEmpty) {
        notice(w.noBoard);
        return;
      }
      if (devices.length > 1) setState(() => boardPhase = null);
      final device = devices.length == 1
          ? devices.first
          : await showTapCallDialog<BluetoothDevice>(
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
      setState(() => boardPhase = _BoardPhase.connecting);
      await board.connect(device, handleButton, lost);
      if (!mounted) {
        await board.close();
        return;
      }
      setState(() => connected = true);
      await preferences.value?.setString('board', device.remoteId.str);
      if (mounted) notice(w.boardConnected);
    } catch (_) {
      if (mounted) notice(w.boardError);
    } finally {
      if (mounted) {
        setState(() {
          working = false;
          boardPhase = null;
        });
        armBoardRetry();
      }
    }
  }

  Timer? fallPoll;
  (FallReading, bool)? deferredFall;
  void pollFall() {
    final deferred = deferredFall;
    if (deferred != null) showFall(deferred.$1, deferred.$2);
    falls?.pollNative(
      () =>
          mounted &&
          !working &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      (sos) => finishFall?.call(sos),
    );
  }

  FallMonitor? falls;
  void Function(bool)? finishFall;

  void showFall(FallReading reading, bool demo) {
    final monitor = falls!;
    if (!mounted ||
        working ||
        (!demo &&
            promptRoute?.isCurrent != true &&
            !medicationVisible &&
            ModalRoute.of(context)?.isCurrent != true) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      deferredFall = (reading, demo);
      return;
    }
    deferredFall = null;
    if (showFamily) stopFamily();
    final nav = Navigator.of(context);
    late final MaterialPageRoute<void> route;
    final at = DateTime.now();
    var done = false;
    void finish(bool trigger) async {
      if (done || !mounted) return;
      done = true;
      final id = monitor.eventId;
      if (id != null) {
        try {
          final claimed = await FallMonitor.device.invokeMethod<String>(
            'claimFallAlert',
            id,
          );
          if (claimed == null || claimed == 'fall.ok') trigger = false;
          if (claimed == 'fall.sos') trigger = true;
        } on PlatformException {
          done = false;
          return;
        }
        if (!mounted) return;
      }
      finishFall = null;
      if (monitor.prefs.getBool('fall.voice') == true) {
        hardware('stopFallVoice', null);
      }
      nav.removeRoute(route);
      final cameraId = reading.cameraId;
      if (cameraId != null) {
        unawaited(monitor.camera.decide(cameraId, trigger && !demo));
      }
      final saved = FallHistory(monitor.prefs).add(
        FallEvent(
          at,
          reading.mode,
          reading.score,
          trigger ? 'sos_triggered' : 'canceled',
          demo,
        ),
      );
      if (trigger) {
        sos();
      } else {
        speak(reassurance(Words(context)), translate: reassurance, fall: true);
      }
      if (id != null) {
        await FallMonitor.device.invokeMethod<String>('resolveFallAlert', id);
      }
      if (mounted) monitor.resolved();
      saved.then(
        (ok) {
          if (!ok && mounted) notice(Words(context).error);
        },
        onError: (Object _) {
          if (mounted) notice(Words(context).error);
        },
      );
    }

    route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => FallAlert(
        reading: reading,
        seconds: monitor.seconds,
        remaining: monitor.remaining,
        finish: finish,
        voice: monitor.prefs.getBool("fall.voice") ?? false,
      ),
    );
    finishFall = finish;
    nav.push(route);
    final words = Words(context);
    final voice = monitor.prefs.getBool('fall.voice') == true;
    speak(fallPrompt(words), translate: fallPrompt, fall: true).then((_) async {
      if (!mounted || done || !voice) return;
      try {
        if (await deviceTools.invokeMethod<bool>(
              'listenFallCancel',
              words.locale.toLanguageTag(),
            ) ==
            true) {
          finish(false);
        }
      } on PlatformException {
        return;
      } on MissingPluginException {
        return;
      }
    });
  }

  void handleButton(int slot) {
    // Only navigation keys operate the list. Separate safety dialogs keep their own controls.
    if (onMedicinePage &&
        !managing &&
        finishFall == null &&
        promptRoute == null &&
        slot != 254 &&
        slot != 255) {
      return;
    }
    if (mounted && connected && (slot == 251 || slot == 252)) {
      hardware('control', slot);
      return;
    }
    if (mounted && connected && finishFall != null) {
      if (slot == 1 || slot == 253) finishFall!(slot == 253);
      return;
    }
    if (mounted && connected && foreground && promptRoute?.isCurrent == true) {
      if (slot == 1) respondGuardian(true);
      if (slot == 253) promptSos();
      return;
    }
    if (mounted && connected && foreground && medicationVisible) {
      if (slot == 253) {
        sos();
      } else if (slot == 1 || slot == 2) {
        activeAlert!.currentState?.choose(
          slot == 1 ? CheckIn.taken : CheckIn.snoozed,
        );
      }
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
    if (showFamily) return;
    if (slot == 254 || slot == 255) {
      changePage(slot == 254 ? -1 : 1);
    } else if (slot >= 1 && slot <= 3) {
      activateTile(firstTile + slot - 1);
    }
  }

  Future<void> takeMedication(MedicationReminder r) async {
    try {
      if (await meds!.checkIn(r, CheckIn.taken, widget.now()) && mounted) {
        await confirmTaken();
      }
    } catch (_) {
      if (mounted) notice(Words(context).error);
    }
  }

  void changePage(int delta) {
    final next = page + delta;
    if (working || next < 0 || next > lastPage) return;
    // Keep captions for any speech still in progress.
    if (subtitleTimer?.isActive == true) _clearSubtitle();
    setState(() => page = next);
    String announce(Words v) => next == 0
        ? v.pick('Medication list', '用藥清單', '用药清单')
        : v.pick('Page $next', '第 $next 頁', '第 $next 页');
    speak(
      announce(Words(context)),
      translate: announce,
      category: SpeechCategory.page,
    );
  }

  void activateTile(int index) {
    final rows = items;
    if (working ||
        rows == null ||
        onMedicinePage ||
        index < 0 ||
        index >= rows.length) {
      return;
    }
    if (directTile != null) {
      final toggle =
          rows[index] is UtilityItem &&
          (rows[index] as UtilityItem).action == Utility.voiceAssistant;
      stopHandsFree();
      scheduleHandsFree();
      if (toggle) return;
    }
    switch (rows[index]) {
      case Person person:
        call(person);
      case UtilityItem(action: Utility.voiceAssistant, :final profileId):
        if (!voiceCommandsEnabled) {
          message(
            Words(context).pick(
              'Enable Voice Assistant in Settings.',
              '請在設定開啟語音助手。',
              '请在设置开启语音助手。',
            ),
          );
          return;
        }
        final profile = !llmEnabled
            ? null
            : profileId == null
            ? activeVoiceProfile
            : findVoiceProfile(profileId);
        stopHandsFree();
        directTile = index;
        _runVoiceTurn(handsFreeGen, direct: true, selected: profile);
      case UtilityItem(action: Utility.time):
      case UtilityItem(action: Utility.weather):
      case UtilityItem(action: Utility.timeWeather):
        unawaited(announcePanel((rows[index] as UtilityItem).action));
      case UtilityItem(action: Utility.sos):
        sos();
    }
  }

  Medications? meds;
  Timer? medicationTimer;
  GlobalKey<MedicationAlertState>? activeAlert;
  bool checkingMedications = false;
  DateTime? checkedDay, alertDay;

  void refreshMedications() {
    if (!mounted) return;
    setState(() {});
    if (meds!.reminders.any((r) => r.enabled) ||
        meds!.pendingSample(widget.now()) != null) {
      medicationTimer ??= Timer.periodic(
        const Duration(seconds: 15),
        (_) => checkMedications(),
      );
    } else {
      medicationTimer?.cancel();
      medicationTimer = null;
    }
  }

  bool get medicationVisible {
    final ctx = activeAlert?.currentContext;
    return ctx != null && ModalRoute.of(ctx)?.isCurrent == true;
  }

  Future<void> checkMedications() async {
    final store = meds;
    if (!mounted ||
        store == null ||
        checkingMedications ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    checkingMedications = true;
    try {
      final now = widget.now();
      if (!DateUtils.isSameDay(now, checkedDay)) {
        final alertContext = activeAlert?.currentContext;
        if (alertContext != null && !DateUtils.isSameDay(now, alertDay)) {
          final route = ModalRoute.of(alertContext);
          if (route != null && route.isActive) {
            Navigator.of(alertContext).removeRoute(route);
          }
        }
        await store.prune(now);
        checkedDay = now;
        if (mounted) setState(() {});
      }
      await store.checkMissed(now, notifyMissed);
      if (!mounted ||
          activeAlert != null ||
          promptRoute != null ||
          finishFall != null ||
          ModalRoute.of(context)?.isCurrent != true ||
          working ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final next = store.due(now).firstOrNull;
      if (next != null) unawaited(showMedication(next));
    } catch (_) {
      if (mounted) notice(Words(context).error);
    } finally {
      checkingMedications = false;
    }
  }

  Future<void> notifyMissed(MedicationReminder _) async {
    debugPrint('Missed reminder SMS simulated locally. No SMS sent.');
  }

  Future<void> announceMedication(String Function(Words) words) =>
      speak(words(Words(context)), translate: words);

  Future<void> showMedication(MedicationReminder r) async {
    if (activeAlert != null || finishFall != null || promptRoute != null) {
      return;
    }
    final day = widget.now();
    final key = GlobalKey<MedicationAlertState>();
    activeAlert = key;
    alertDay = day;
    unawaited(
      announceMedication(
        (w) => r.id.startsWith('sample-')
            ? w.pick(
                'This is a practice reminder. Press the green button to try checking in.',
                '這是模擬提醒，請按綠色按鈕練習確認。',
                '这是模拟提醒，请按绿色按钮练习确认。',
              )
            : w.pick(
                'Reminder for ${r.name}. ${r.dosageNote} Press the green button once you have taken it.',
                '現在提醒您：${r.name}。${r.dosageNote} 完成後請按綠色按鈕。',
                '现在提醒您：${r.name}。${r.dosageNote} 完成后请按绿色按钮。',
              ),
      ),
    );
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => MedicationAlert(
            key: key,
            reminder: r,
            live: !r.id.startsWith('sample-') && alerts('medication').live,
            respond: (status) async {
              final now = widget.now();
              if (!DateUtils.isSameDay(now, day)) return;
              final saved = await meds!.checkIn(r, status, now);
              if (!mounted || !saved) return;
              if (status == CheckIn.skipped) {
                unawaited(watchGuardian(notifySkipped(r)));
              }
              if (mounted && medicationVisible && status == CheckIn.taken) {
                await confirmTaken();
              }
            },
          ),
        ),
      );
    } finally {
      activeAlert = null;
    }
  }

  Future<void> confirmTaken() => announceMedication(
    (w) => w.pick(
      'Thank you. Your check-in is saved.',
      '謝謝，已記錄您的確認。',
      '谢谢，已记录您的确认。',
    ),
  );

  Future<void> notifySkipped(MedicationReminder r) async {
    final w = Words(context);
    final status = await alerts('medication').dispatch(
      w.pick(
        'Skipped medication: ${r.name} (${r.clock}). Please check in.',
        '已跳過 ${r.clock} 的「${r.name}」，請聯絡問候。',
        '已跳过 ${r.clock} 的“${r.name}”，请联系问候。',
      ),
      practice: r.id.startsWith('sample-'),
    );
    if (mounted) setState(() => medicationResult = status);
  }

  Future<void> load() async {
    try {
      preferences.value = await SharedPreferences.getInstance();
      guardian ??= CheckInStore(preferences.value!, now: widget.now);
      await guardian!.prune();
      await SosHistory(preferences.value!).prune();
      appearance.value++;
      final rows = await widget.book.read();
      if (mounted) {
        setState(() {
          items = rows;
          loadFailed = false;
        });
        meds ??= Medications(preferences.value!)
          ..addListener(refreshMedications);
        refreshMedications();
        falls ??= FallMonitor(preferences.value!, showFall);
        falls!.refresh();
        pollFall();
        fallPoll ??= Timer.periodic(const Duration(seconds: 1), (_) {
          final monitor = falls;
          if (monitor != null &&
              (monitor.enabled || monitor.pending || monitor.camera.active)) {
            pollFall();
          }
        });
        final history = FallHistory(preferences.value!);
        scheduleWarm();
        scheduleWeather();
        scheduleHandsFree();
        restoreBoard();
        if (preferences.value!.containsKey(FallHistory.key)) {
          await history.prune();
        }
        tickGuardian();
        checkMedications();
      }
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  void message(
    String text, {
    String Function(Words)? translate,
    SpeechCategory category = SpeechCategory.notice,
  }) {
    if (!managing) speak(text, translate: translate, category: category);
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
      for (final key in ['medication', 'checkin']) {
        final a = alerts(key);
        final kept = a.numbers
            .where((n) => next.whereType<Person>().any((p) => p.number == n))
            .toList();
        if (kept.length != a.numbers.length) {
          await a.select(kept);
          if (mounted && key == 'checkin') await syncGuardian();
        }
      }
      await widget.book.write(next);
      if (mounted) {
        setState(() {
          items = next;
          if (page > lastPage) page = lastPage;
        });
        scheduleWeather();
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
    final yes = await showTapCallDialog<bool>(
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
      showTapCallDialog<_Choice>(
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

  final pendingSms = <String>{};

  Future<void> recordSos(String? number) async {
    final p = preferences.value!;
    final w = Words(context);
    final text = p.getString('smsMessage')?.trim() ?? w.defaultSosMessage;
    final entry = SosEntry(DateTime.now());
    final history = SosHistory(p);
    final send =
        number != null &&
        p.getBool('smsEnabled') == true &&
        text.isNotEmpty &&
        pendingSms.add(number);
    Future<void> persist(Future<bool> write) async {
      try {
        if (!await write) throw StateError('History write failed');
        if (mounted && section == SettingsSection.sos) setState(() {});
      } catch (_) {
        if (mounted) notice(Words(context).error);
      }
    }

    unawaited(persist(history.add(entry)));
    var cached = false;
    var ageMinutes = 0;
    Future<String?> location() async {
      try {
        final fix = await deviceTools
            .invokeMethod<Object?>('sosLocation', {'cacheOnly': false})
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
        if (fix is Map) {
          final lat = fix['latitude'], lng = fix['longitude'];
          if (lat is! num || lng is! num) return null;
          final age = fix['ageMs'];
          ageMinutes = age is int ? age ~/ 60000 : 0;
          cached = fix['cached'] == true || ageMinutes >= 1;
          return formatCoordinates([lat, lng]);
        }
        return fix is List && fix.every((v) => v is num)
            ? formatCoordinates(fix.cast<num>())
            : null;
      } on PlatformException {
        return null;
      } on MissingPluginException {
        return null;
      }
    }

    final share = p.getBool('sosLocation') == true;
    final coordinates = share ? await location() : null;
    if (send) {
      unawaited(
        submitSosSms(
          number,
          sosMessage(
            text,
            coordinates,
            words: w,
            cached: cached,
            ageMinutes: ageMinutes,
          ),
        ),
      );
    }
    if (coordinates != null) await persist(history.locate(entry, coordinates));
  }

  Future<void> submitSosSms(String number, String text) async {
    try {
      final status = await deviceTools.invokeMethod<String>('sendSosSms', {
        'number': number,
        'message': text,
      });
      if (mounted && status == 'pending') {
        notice(alertStatus(Words(context), status)!);
      }
    } on PlatformException {
      if (mounted) notice(alertStatus(Words(context), 'failed')!);
    } on MissingPluginException {
      if (mounted) notice(Words(context).error);
    } finally {
      pendingSms.remove(number);
    }
  }

  Future<void> call(
    Person person, {
    bool emergency = false,
    bool phone = false,
    String? language,
  }) async {
    final last = acceptedAt;
    if (working ||
        handoff.isAnimating ||
        (last != null && launchClock.elapsedMilliseconds - last < 700)) {
      return;
    }
    setState(() => working = true);
    final w = voiceWords(language ?? 'auto', '', Words(context));
    try {
      // Invalidate pending greetings without delaying the handoff for speech.
      briefingGeneration++;
      _clearSubtitle();
      if (phone && !emergency) {
        final result = await deviceTools.invokeMethod<String>('phoneCall', {
          'number': person.number,
        });
        if (!mounted) return;
        if (result == 'opened') {
          acceptedAt = launchClock.elapsedMilliseconds;
        } else {
          message(
            result == 'permission'
                ? w.pick(
                    'Allow phone calls in Settings.',
                    '請在設定允許撥打電話。',
                    '请在设置允许拨打电话。',
                  )
                : w.error,
          );
        }
        return;
      }
      Future<CallOutcome> video() async {
        setState(() => launchingVideo = true);
        try {
          final result = await widget.provider.video(
            person.number,
            name: person.name,
          );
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
          language: language,
          category: SpeechCategory.notice,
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
    unawaited(recordSos(null));
    String unconfigured(Words w) => w.pick(
      'Choose an SOS contact in Settings.',
      '請在設定選擇緊急聯絡人。',
      '请在设置选择紧急联系人。',
    );
    message(
      unconfigured(Words(context)),
      translate: unconfigured,
      category: SpeechCategory.notice,
    );
  }

  Timer? weatherTimer;
  int weatherFailures = 0;
  static const weatherInterval = Duration(minutes: 10);
  WeatherReading? lastWeather;
  DateTime? weatherAt;
  bool? weatherSource;
  Future<WeatherReading?>? weatherRequest;
  bool requestingWeatherLocation = false;

  bool get localWeather => preferences.value?.getBool('localWeather') == true;
  bool get hasWeatherPanel =>
      items?.whereType<UtilityItem>().any(
        (item) =>
            item.action == Utility.weather ||
            item.action == Utility.timeWeather,
      ) ==
      true;

  bool get refreshWeather =>
      mounted && foreground && !managing && hasWeatherPanel;

  Duration get weatherRemaining {
    if (weatherSource != localWeather || weatherAt == null) {
      return Duration.zero;
    }
    final age = widget.now().difference(weatherAt!);
    if (age.isNegative || age >= weatherInterval) return Duration.zero;
    return weatherInterval - age;
  }

  void scheduleWeather() {
    weatherTimer?.cancel();
    if (!refreshWeather) return;
    final delay = weatherRemaining;
    if (delay == Duration.zero) {
      unawaited(readWeather());
    } else {
      weatherTimer = Timer(delay, scheduleWeather);
    }
  }

  Future<WeatherReading?> readWeather({bool interactive = false}) async {
    final prefs = preferences.value!;
    final local = localWeather;
    if (weatherSource != local) {
      weatherFailures = 0;
      weatherSource = local;
      weatherAt = null;
      lastWeather = null;
      weatherRequest = null;
    }
    if (weatherRemaining > Duration.zero) return lastWeather;
    final pending = weatherRequest;
    if (pending != null) return pending;

    Future<WeatherReading?> load() async {
      try {
        final lookup = widget.loadWeather;
        return await (lookup == null
                ? briefingWeather(prefs, interactive: interactive)
                : lookup(prefs))
            .timeout(Duration(seconds: interactive ? 21 : 15));
      } catch (_) {
        return null;
      }
    }

    requestingWeatherLocation = local && interactive;
    final task = weatherRequest = load();
    if (lastWeather == null && refreshWeather) setState(() {});
    final reading = await task;
    if (!mounted || weatherRequest != task) return null;
    weatherRequest = null;
    requestingWeatherLocation = false;
    if (localWeather != local) return null;
    setState(() {
      lastWeather = reading;
      weatherAt = reading == null ? null : widget.now();
    });
    weatherFailures = reading == null ? weatherFailures + 1 : 0;
    if (refreshWeather) {
      weatherTimer?.cancel();
      // Retry transient errors without speech, permission prompts or LLM use.
      weatherTimer = Timer(switch (weatherFailures) {
        1 => const Duration(seconds: 30),
        2 => const Duration(minutes: 2),
        _ => weatherInterval,
      }, scheduleWeather);
    }
    return reading;
  }

  String? weatherReading(Words w) {
    if (weatherSource != localWeather) return null;
    return lastWeather?.panel(w) ??
        (weatherRequest != null
            ? w.pick('Updating…', '更新中…', '更新中…')
            : w.pick('Tap to retry', '按一下重試', '点按重试'));
  }

  String unavailableWeather(Words w) => localWeather
      ? w.pick(
          'Weather unavailable. Check location and network access.',
          '暫無天氣資料，請檢查定位和網絡。',
          '暂无天气信息，请检查定位和网络。',
        )
      : w.pick('Weather unavailable. Try again.', '暫時無法取得天氣。', '暂时无法获取天气。');

  Future<String Function(Words)> weatherReport() async {
    final reading = await readWeather(interactive: true);
    return reading?.speech ?? unavailableWeather;
  }

  Future<void> announcePanel(Utility action) async {
    final generation = ++briefingGeneration;
    final startPage = page;
    bool current() =>
        mounted &&
        generation == briefingGeneration &&
        !working &&
        !managing &&
        page == startPage &&
        promptRoute == null &&
        activeAlert == null &&
        finishFall == null &&
        directTile == null &&
        ModalRoute.of(context)?.isCurrent == true;
    final app = Words(context);
    final time = action != Utility.weather;
    final weather = action != Utility.time;
    final reading = weather ? await readWeather(interactive: true) : null;
    if (!current()) return;
    final now = widget.now();
    final prefs = preferences.value!;
    final group = reading != null
        ? ReminderGroup.weather(reading)
        : ReminderGroup.time(now);
    VoiceProfile? selected;
    String? tip;
    if (prefs.getBool('speech') != false &&
        speechCategoryEnabled(SpeechCategory.utility) &&
        (!weather || reading != null) &&
        llmEnabled) {
      final profile = feedbackProfile;
      if (profile != null) {
        try {
          tip = await widget.voiceEngine.warmReminder(
            url: profile.url,
            model: profile.model,
            key: profile.key,
            mode: profile.mode,
            personality: profile.personality,
            now: now,
            includeTime: time,
            weather: reading?.speech(const Words.forLocale(Locale('en'))),
            words: voiceWords(
              resolveVoiceLanguage(profile.language, app),
              '',
              app,
            ),
            reserveTurn: reserveVoiceTurn,
          );
          if (tip != null) selected = profile;
        } catch (_) {
          // Keep verified facts and a local reminder if the endpoint is unavailable.
        }
      }
    }
    if (!current()) return;
    final language = resolveVoiceLanguage(selected?.language, app);
    final w = voiceWords(language, '', app);
    final lines = <String>[];
    if (time) {
      final format = await GlobalMaterialLocalizations.delegate.load(w.locale);
      if (!current()) return;
      final date = format.formatFullDate(now);
      final clock = format.formatTimeOfDay(TimeOfDay.fromDateTime(now));
      lines.add(
        w.pick('$date. It is $clock.', '$date，現在是$clock。', '$date，现在是$clock。'),
      );
    }
    if (weather) lines.add(reading?.speech(w) ?? unavailableWeather(w));
    final report = lines.join('\n');
    final message = tip ?? localReplies.next(group, w);
    final text = tip != null && tip.contains('[[REPORT]]')
        ? tip.replaceFirst(RegExp(r'\[\[REPORT\]\][。.!！]?'), '$report\n').trim()
        : '$report\n$message';
    final title = switch (action) {
      Utility.time => app.pick('Current time', '現在時間', '当前时间'),
      Utility.weather => app.pick('Current weather', '即時天氣', '实时天气'),
      _ => app.pick('Time & Weather', '時間與天氣', '时间与天气'),
    };
    if (!captionsEnabled) notice(text);
    await speak(
      text,
      clock: action == Utility.time,
      category: SpeechCategory.utility,
      language: language,
      forceLanguage: true,
      subtitleTitle: selected == null ? title : 'LLM · ${selected.name}',
      voiceName: selected != null && selected.voiceName.isNotEmpty
          ? selected.voiceName
          : null,
      pitch: selected?.pitch,
      rate: selected?.rate,
    );
  }

  bool get handsFreeEnabled =>
      preferences.value?.getBool('voiceAlwaysListen') == true &&
      voiceCommandsEnabled;

  bool get canRunHandsFree =>
      mounted &&
      items != null &&
      !managing &&
      !working &&
      directTile == null &&
      family.next == null &&
      !handsFreeSheetOpen &&
      !handsFreePaused &&
      handsFreeEnabled &&
      ModalRoute.of(context)?.isCurrent == true &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  void stopHandsFree({bool pauseByUser = false}) {
    handsFreeTimer?.cancel();
    handsFreeGen++;
    if (handsFreeListening) {
      unawaited(deviceTools.invokeMethod('cancelListening').catchError((_) {}));
    }
    if (!mounted) return;
    setState(() {
      handsFreeListening = false;
      directTile = null;
      requestingDirectMicrophone = false;
      handsFreeBusy = false;
      handsFreeAwake = false;
      subtitleTimer?.cancel();
      subtitleGeneration++;
      subtitleHeard = '';
      subtitleReply = '';
      if (pauseByUser) handsFreePaused = true;
    });
  }

  void scheduleHandsFree({
    Duration delay = const Duration(milliseconds: 1200),
  }) {
    handsFreeTimer?.cancel();
    if (!canRunHandsFree || handsFreeListening || handsFreeBusy) return;
    final gen = handsFreeGen;
    handsFreeTimer = Timer(delay, () async {
      if (!canRunHandsFree || gen != handsFreeGen) return;
      try {
        final speaking = await deviceTools.invokeMethod<bool>('speaking');
        if (!canRunHandsFree || gen != handsFreeGen) return;
        if (speaking == null) return;
        if (speaking) {
          scheduleHandsFree(
            delay: Duration(milliseconds: handsFreeAwake ? 150 : 1200),
          );
          return;
        }
        await _runVoiceTurn(gen);
      } catch (_) {
        // Native speech channel unavailable in tests or unsupported devices.
      }
    });
  }

  VoiceProfile? _handsFreeProfile() {
    if (!llmEnabled) return null;
    final id = preferences.value?.getString('voiceAlwaysListenProfileId') ?? '';
    if (id.isEmpty) return null;
    return voiceProfiles.where((v) => v.id == id).firstOrNull;
  }

  Future<void> _runVoiceTurn(
    int gen, {
    bool direct = false,
    VoiceProfile? selected,
  }) async {
    bool current() =>
        mounted &&
        gen == handsFreeGen &&
        (direct
            ? directTile != null && ModalRoute.of(context)?.isCurrent == true
            : canRunHandsFree);
    if (!current()) return;
    final app = Words(context);
    final profile = direct ? selected : _handsFreeProfile();
    final configuredLang = resolveVoiceLanguage(profile?.language, app);
    final listenWords = voiceWords(configuredLang, '', app);
    setState(() {
      handsFreeListening = true;
      handsFreeBusy = true;
    });
    final assistant =
        profile?.name ?? app.pick('Assistant reply', '助手回覆', '助手回复');
    void status(String label) => setState(() => directStatus = label);

    Future<void> reportError(Object? error) async {
      final value = switch (error) {
        'permission' => listenWords.pick(
          'Allow microphone access in Settings.',
          '請在設定允許麥克風權限。',
          '请在设置允许麦克风权限。',
        ),
        'network' => listenWords.pick(
          'Check your network and try again.',
          '請檢查網絡再試。',
          '请检查网络再试。',
        ),
        'language_unavailable' => listenWords.pick(
          'Install speech support for this language.',
          '請安裝此語言的語音套件。',
          '请安装此语言的语音包。',
        ),
        'unavailable' => listenWords.pick(
          'Enable a system speech service.',
          '請啟用系統語音服務。',
          '请启用系统语音服务。',
        ),
        _ => listenWords.pick(
          'Please tap and speak again.',
          '請再點一下並說一次。',
          '请再次点按并说一次。',
        ),
      };
      await speak(
        value,
        subtitleTitle: assistant,
        category: SpeechCategory.assistant,
        language: listenWords.pick('en-US', 'zh-HK', 'zh-CN'),
        voiceName: profile?.voiceName,
        pitch: profile?.pitch,
        rate: profile?.rate,
      );
    }

    if (direct) status(app.pick('Listening…', '聆聽中…', '正在听…'));
    final standbyDelay = Duration(
      milliseconds: switch (voiceResponseSpeed) {
        'fast' => 400,
        'patient' => 900,
        _ => 600,
      },
    );
    var nextDelay = direct ? const Duration(milliseconds: 1000) : standbyDelay;
    var awaitingCommand = false;
    try {
      requestingDirectMicrophone = direct;
      final allowed = await deviceTools.invokeMethod<bool>('allowMicrophone');
      if (!current()) return;
      requestingDirectMicrophone = false;
      if (!direct && allowed != true) {
        stopHandsFree(pauseByUser: true);
        if (mounted) {
          _showSubtitle(
            reply: app.pick(
              'Allow microphone access to use hands-free listening.',
              '請允許麥克風權限以使用免點擊聆聽。',
              '请允许麦克风权限以使用免点击聆听。',
            ),
          );
        }
        return;
      }
      final response = allowed != true
          ? {'error': 'permission'}
          : await deviceTools.invokeMapMethod<String, dynamic>('listen', {
              'speed': voiceResponseSpeed,
              'language': listenWords.pick('en-US', 'zh-HK', 'zh-CN'),
              'extended': !direct && handsFreeAwake,
            });
      if (!current()) return;
      final rawText = (response?['text'] as String? ?? '').trim();
      var candidates = [
        for (final item in (response?['candidates'] as List? ?? const []))
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
      if (candidates.isEmpty && rawText.isNotEmpty) candidates = [rawText];
      if (candidates.isEmpty) {
        final err = response?['error'];
        if (direct) {
          await reportError(err);
          return;
        }
        if (err == 'permission' || err == 'unavailable') {
          stopHandsFree(pauseByUser: true);
          return;
        }
        handsFreeErrors++;
        nextDelay = Duration(milliseconds: handsFreeErrors >= 3 ? 2500 : 1200);
        return;
      }
      handsFreeErrors = 0;
      if (mounted) setState(() => handsFreeListening = false);

      final wakeRequired =
          preferences.value?.getBool('voiceWakeWordEnabled') ?? true;
      if (!direct && !handsFreeAwake && wakeRequired) {
        final wakePhrase =
            preferences.value?.getString('voiceWakeWord') ??
            app.pick('Assistant', '助手', '助手');
        final filtered = <String>[];
        Words? wakeWords;
        for (final cand in candidates) {
          final candWords = voiceWords(configuredLang, cand, app);
          final stripped = wakePhraseStatus(
            cand,
            wakePhrase,
            profile?.name ?? '',
            candWords,
          );
          if (stripped.triggered) {
            wakeWords ??= candWords;
            if (stripped.command.isNotEmpty) filtered.add(stripped.command);
          }
        }
        if (filtered.isEmpty) {
          nextDelay = standbyDelay;
          if (wakeWords != null) {
            setState(() => handsFreeAwake = true);
            _showSubtitle(
              reply: wakeWords.pick(
                'Listening, go ahead…',
                '聽緊，請講指令…',
                '我在听，请说指令…',
              ),
            );
            await speak(
              wakeWords.pick('Listening', '聽緊', '我在听'),
              category: SpeechCategory.assistant,
              language: wakeWords.pick('en-US', 'zh-HK', 'zh-CN'),
              voiceName: profile != null && profile.voiceName.isNotEmpty
                  ? profile.voiceName
                  : null,
              pitch: profile?.pitch,
              rate: profile?.rate,
            );
            awaitingCommand = true;
            nextDelay = const Duration(milliseconds: 150);
          }
          return;
        }
        candidates = filtered;
      }

      if (handsFreeAwake) {
        setState(() => handsFreeAwake = false);
        _clearSubtitle();
      }
      final w = voiceWords(configuredLang, candidates.first, app);
      if (direct) {
        status(w.pick('Thinking…', '處理中…', '处理中…'));
      }
      Future<String>? weather;
      Future<String> lookup(Words words) =>
          weather ??= weatherReport().then((format) => format(words));
      final allowExternal = profile != null && llmEnabled;
      if (!mounted) return;
      final result = await widget.voiceEngine.interpretCandidates(
        candidates,
        w,
        currentTime: TimeOfDay.now().format(context),
        weatherLookup: lookup,
        people: people,
        language: configuredLang,
        localCommands: voiceCommandsEnabled,
        externalEnabled: allowExternal,
        privacyAccepted: voiceConnection['privacyAccepted'] == true,
        mode: profile?.mode ?? VoiceEndpointMode.cloud,
        key: profile?.key ?? '',
        url: profile?.url ?? '',
        model: profile?.model ?? '',
        personality: profile?.personality ?? '',
        reserveTurn: allowExternal ? reserveVoiceTurn : null,
        fallback: true,
      );
      if (!mounted || !current()) return;
      final replyTag = result.words.pick('en-US', 'zh-HK', 'zh-CN');
      final intent = result.intent;

      Future<void> say(String value) async {
        final source = intent.online ? 'LLM' : app.pick('Local', '本機', '本地');
        await speak(
          value,
          subtitleTitle: profile == null ? assistant : '$source · $assistant',
          heard: result.matchedText,
          category: SpeechCategory.assistant,
          language: replyTag,
          voiceName: profile != null && profile.voiceName.isNotEmpty
              ? profile.voiceName
              : null,
          pitch: profile?.pitch,
          rate: profile?.rate,
        );
      }

      switch (intent.action) {
        case VoiceAction.chat:
          await say(intent.reply);
        case VoiceAction.tellTime:
          final time = TimeOfDay.now().format(context);
          await say(
            intent.online
                ? intent.reply
                : result.words.pick(time, '依家係 $time', '现在是 $time'),
          );
        case VoiceAction.tellWeather:
          final report = intent.online
              ? intent.reply
              : await lookup(result.words);
          if (current()) await say(report);
        case VoiceAction.callContact:
          final person = resolveSpokenContact(
            result.matchedText,
            intent.contactName,
            people,
          );
          if (person == null) {
            await say(
              w.pick(
                'Please say the full name of one saved contact.',
                '請說出一位已儲存聯絡人的全名。',
                '请说出一位已保存联系人的全名。',
              ),
            );
          } else {
            await call(
              person,
              language: replyTag,
              phone: !requestsVideo(result.matchedText),
            );
            return;
          }
        case VoiceAction.triggerSos:
          final prompt = result.words.pick(
            'Start SOS now?',
            '立即啟動 SOS？',
            '立即启动 SOS？',
          );
          unawaited(
            speak(
              prompt,
              category: SpeechCategory.assistant,
              language: replyTag,
              voiceName: profile?.voiceName,
              pitch: profile?.pitch,
              rate: profile?.rate,
            ),
          );
          final confirmed = await showTapCallDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(prompt),
              actions: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(100, 56)),
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(w.pick('Cancel', '取消', '取消')),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                    minimumSize: const Size(120, 56),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(w.pick('Start SOS', '啟動 SOS', '启动 SOS')),
                ),
              ],
            ),
          );
          if (confirmed == true && current()) sos();
          return;
      }
    } catch (_) {
      if (direct && current()) await reportError(null);
    } finally {
      if (mounted && gen == handsFreeGen) {
        setState(() {
          handsFreeListening = false;
          directTile = null;
          requestingDirectMicrophone = false;
          handsFreeBusy = false;
        });
        if (handsFreeAwake && !awaitingCommand) {
          setState(() => handsFreeAwake = false);
          _clearSubtitle();
        }
        scheduleHandsFree(delay: nextDelay);
      }
    }
  }

  Future<void> simulateVoiceCommand() async {
    final w = Words(context);
    if (!voiceCommandsEnabled) {
      message(
        w.pick(
          'Enable the voice assistant in Settings.',
          '請在設定啟用語音助手。',
          '请在设置启用语音助手。',
        ),
      );
      return;
    }
    stopHandsFree();
    handsFreeSheetOpen = true;
    Object? action;
    try {
      action = await showTapCallSheet<Object>(
        context: context,
        maxHeightFactor: 0.78,
        builder: (_) => VoiceSheet(
          engine: widget.voiceEngine,
          people: people,
          speak: speak,
          keyboard: true,
          weather: (words) async => (await weatherReport())(words),
        ),
      );
    } finally {
      handsFreeSheetOpen = false;
    }
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (action case (
      person: Person person,
      language: String language,
      phone: bool phone,
    )) {
      await call(person, language: language, phone: phone);
    }
    if (action == Utility.sos) sos();
    scheduleHandsFree();
  }

  void back() {
    setState(() {
      if (section != null) {
        section =
            section == SettingsSection.voiceAssistant ||
                section == SettingsSection.feedbackEvents
            ? SettingsSection.speech
            : null;
      } else {
        managing = false;
        handsFreePaused = false;
      }
    });
    scheduleWarm();
    scheduleWeather();
    scheduleHandsFree();
  }

  Widget settingsBody(Words w) {
    final current = section;
    final names = {for (final person in people) person.number: person.name};
    if (current == null) {
      return SettingsHub(
        checkInStatus: guardianStatus(w),
        count: items!.length,
        boardStatus: boardStatus(w),
        sosName: names[preferences.value?.getString('sos')],
        open: (value) => setState(() => section = value),
      );
    }
    if (current == SettingsSection.family) {
      return FamilyPanel(
        protected:
            guardian!.enabled ||
            falls!.enabled ||
            meds!.reminders.any((r) => r.enabled),
      );
    }
    if (current == SettingsSection.voiceAssistant) {
      return VoiceSettings(simulate: simulateVoiceCommand);
    }
    if (current == SettingsSection.fall) return FallSettings(monitor: falls!);
    if (current == SettingsSection.medications) {
      return MedicationSettings(
        store: meds!,
        simulate: showMedication,
        status: alertStatus(w, medicationResult),
        recipients: CareRecipients(
          alerts: alerts('medication'),
          changed: () {
            if (mounted) setState(() {});
          },
        ),
      );
    }
    if (current == SettingsSection.checkIn) {
      return CheckInSettings(
        openBriefing: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => BriefingSettings(preview: playBriefing),
          ),
        ),
        recipients: CareRecipients(
          alerts: alerts('checkin'),
          changed: tickGuardian,
        ),
        status: alertStatus(w, guardianResult),
        store: guardian!,
        changed: guardianChanged,
        simulate: () {
          guardian!.practice();
          tickGuardian();
        },
      );
    }
    if (current == SettingsSection.permissions) return const PermissionsPage();
    if (current == SettingsSection.tiles) {
      return TileManager(
        items: items!,
        medications: () =>
            setState(() => section = SettingsSection.medications),
        busy: working,
        edit: edit,
        remove: remove,
        save: update,
      );
    }
    return CaregiverOptions(
      key: ValueKey(current),
      section: current,
      openFeedbackItems: () =>
          setState(() => section = SettingsSection.feedbackEvents),
      openVoiceAssistant: () =>
          setState(() => section = SettingsSection.voiceAssistant),
      simulateVoice: simulateVoiceCommand,
      people: names,
      onError: notice,
      boardControl: ListTile(
        leading: boardBusy ? boardProgress(24) : const Icon(Icons.bluetooth),
        title: Text(connected ? w.disconnectBoard : w.connectBoard),
        subtitle: Text(boardStatus(w)),
        onTap: working || boardBusy ? null : configureBoard,
      ),
    );
  }

  Widget handsFreePill(Words w) {
    final colors = Theme.of(context).colorScheme;
    final label = handsFreePaused
        ? w.pick('Resume hands-free listening', '繼續免點擊聆聽', '继续免点击聆听')
        : w.pick('Pause hands-free listening', '暫停免點擊聆聽', '暂停免点击聆听');
    final foreground = handsFreeAwake
        ? colors.onPrimary
        : handsFreePaused
        ? colors.onSurfaceVariant
        : colors.onSecondaryContainer;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: Material(
          color: handsFreeAwake
              ? colors.primary
              : handsFreePaused
              ? colors.surfaceContainerHighest
              : colors.secondaryContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(32),
            onTap: () {
              if (handsFreePaused) {
                setState(() {
                  handsFreePaused = false;
                  handsFreeErrors = 0;
                });
                scheduleHandsFree(delay: const Duration(milliseconds: 500));
              } else {
                stopHandsFree(pauseByUser: true);
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!handsFreePaused && !handsFreeAwake) ...[
                    const Icon(Icons.circle, size: 8, color: Color(0xff16966e)),
                    const SizedBox(width: 4),
                  ],
                  Icon(
                    handsFreePaused
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_rounded,
                    color: foreground,
                    size: 18,
                  ),
                  if (handsFreeAwake || directTile != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      directTile != null
                          ? directStatus
                          : w.pick('Speak…', '請說…', '请说…'),
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge?.copyWith(color: foreground),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget subtitleOverlay() {
    // Keep navigation and the SOS tile accessible. Prefer the opposite edge
    // from the assistant that just answered so it can be tapped again.
    bool sosAt(int slot) =>
        !onMedicinePage &&
        items?.elementAtOrNull(firstTile + slot) ==
            const UtilityItem(Utility.sos);
    final align = sosAt(0)
        ? Alignment.bottomCenter
        : captionSource != firstTile
        ? Alignment.topCenter
        : sosAt(2)
        ? Alignment.center
        : Alignment.bottomCenter;
    return Positioned.fill(
      left: 16,
      right: 16,
      top: 12,
      bottom: 72,
      child: Align(
        alignment: align,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 600,
            maxHeight: MediaQuery.sizeOf(context).height * 0.44,
          ),
          child: SpeechSubtitle(
            key: ValueKey(subtitleGeneration),
            title: subtitleTitle,
            heard: subtitleHeard,
            text: subtitleReply,
            onClose: _clearSubtitle,
          ),
        ),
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
    final l10n = MaterialLocalizations.of(context);
    final first = firstTile;
    final listName = w.pick('Medications', '用藥清單', '用药清单');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => pageDrag = 0,
      onHorizontalDragUpdate: (details) => pageDrag += details.delta.dx,
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        // A deliberate slow swipe should work even when the finger stops before lifting.
        if (pageDrag.abs() >= 64) {
          changePage(pageDrag < 0 ? 1 : -1);
        } else if (speed.abs() >= 250) {
          changePage(speed < 0 ? 1 : -1);
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
        child: Column(
          children: [
            if (onMedicinePage)
              Expanded(child: medicationList(w))
            else if (rows.isEmpty)
              Expanded(
                child: Center(
                  child: Text(
                    w.empty,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              )
            else
              for (var slot = 0; slot < 3; slot++) ...[
                if (slot > 0) const SizedBox(height: 14),
                Expanded(
                  child: SizedBox.expand(
                    child: first + slot < rows.length
                        ? HomeActionTile(
                            item: rows[first + slot],
                            activeStatus: directTile == first + slot
                                ? directStatus
                                : null,
                            weatherReading: weatherReading(w),
                            sky: weatherSource == localWeather
                                ? lastWeather?.sky
                                : null,
                            onTap: working
                                ? null
                                : () => activateTile(first + slot),
                          )
                        : null,
                  ),
                ),
              ],
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: page == 1
                            ? TextButton.icon(
                                onPressed: working
                                    ? null
                                    : () => changePage(-1),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(56, 48),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                ),
                                icon: const Icon(Icons.chevron_left, size: 30),
                                label: Text(
                                  listName,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              )
                            : IconButton(
                                tooltip: l10n.previousPageTooltip,
                                onPressed: working || onMedicinePage
                                    ? null
                                    : () => changePage(-1),
                                iconSize: 30,
                                style: IconButton.styleFrom(
                                  minimumSize: const Size(56, 48),
                                ),
                                icon: const Icon(Icons.chevron_left),
                              ),
                      ),
                    ),
                    if (onMedicinePage)
                      Expanded(
                        flex: 2,
                        child: Text(
                          '0 · $listName',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else
                      Text('$page / $lastPage'),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: l10n.nextPageTooltip,
                          onPressed: working || page >= lastPage
                              ? null
                              : () => changePage(1),
                          iconSize: 30,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(56, 48),
                          ),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget medicationList(Words w) {
    final drugs = meds!.home;
    if (drugs.isEmpty) {
      return Center(
        child: Text(
          w.pick('No medications to show', '暫無用藥項目', '暂无用药项目'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
      );
    }
    final now = widget.now();
    return ListView.separated(
      key: const PageStorageKey('medication-list'),
      itemCount: drugs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final r = drugs[i];
        return MedicationCard(
          key: ValueKey(r.id),
          reminder: r,
          state: meds!.completed(r, now),
          tap: working ? null : () => takeMedication(r),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final p = preferences.value;
    final hold = p?.getInt('hold') ?? 2;
    return PopScope(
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
                title: Material(
                  color: Theme.of(context).colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(32),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(32),
                    onTap: connected || working || boardBusy
                        ? null
                        : configureBoard,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (boardBusy)
                            boardProgress(18)
                          else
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
                              boardStatus(w),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  if (items != null && !working) ...[
                    if (handsFreeEnabled) ...[
                      handsFreePill(w),
                      const SizedBox(width: 8),
                    ],
                    SettingsButton(
                      label: w.manage,
                      seconds: p?.getBool('lock') == false ? 0 : hold,
                      hint: () => message(
                        w.pick(
                          'Hold Settings for $hold seconds',
                          '按住設定 $hold 秒',
                          '按住设置 $hold 秒',
                        ),
                      ),
                      open: () {
                        stopHandsFree();
                        ScaffoldMessenger.of(context).clearSnackBars();
                        weatherTimer?.cancel();
                        setState(() => managing = true);
                        tickGuardian();
                      },
                    ),
                  ],
                  const SizedBox(width: 12),
                ],
              ),
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (managing) settingsBody(w) else homeBody(w),
              if (captionsEnabled && subtitleReply.isNotEmpty)
                subtitleOverlay(),
              if (showFamily && ModalRoute.isCurrentOf(context) == true)
                if (family.next case final message?)
                  FamilyPopup(
                    key: ValueKey(message.id),
                    message: message,
                    receipt: (key) => family.receipt(message, key),
                    read: () => readFamily(message.text),
                    stop: stopFamily,
                    sos: sos,
                  ),
              if (!managing && (launchingVideo || handoff.isAnimating))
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
  }
}
