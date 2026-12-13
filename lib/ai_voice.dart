import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'contacts.dart';
import 'words.dart';

const defaultVoiceUrl = '';
const defaultVoiceModel = '';

final _completeTime = RegExp(r'^(?:现在|現在|依家)?(?:几点|幾點)(?:钟|鐘)?$');

Words voiceWords(String preference, String text, Words app) {
  return switch (preference) {
    'en-US' => const Words.forLocale(Locale('en', 'US')),
    'zh-CN' => const Words.forLocale(Locale('zh', 'CN')),
    'zh-HK' => const Words.forLocale(Locale('zh', 'HK')),
    _ => app,
  };
}

enum VoiceAction { callContact, tellTime, tellWeather, triggerSos, chat }

class VoiceIntent {
  const VoiceIntent(this.action, [this.reply = '', this.contactName = ''])
    : online = false;
  const VoiceIntent._online(this.action, this.reply, [this.contactName = ''])
    : online = true;
  final bool online;
  final VoiceAction action;
  final String reply;
  final String contactName;

  factory VoiceIntent.parse(Object? json) {
    if (json case {
      'action': String action,
      'reply': String reply,
    } when reply.trim().isNotEmpty) {
      final name = json['contact_name'];
      return switch (action) {
        'call_contact' when name is String && name.trim().isNotEmpty =>
          VoiceIntent._online(VoiceAction.callContact, reply, name.trim()),
        'tell_time' => VoiceIntent._online(VoiceAction.tellTime, reply),
        'tell_weather' => VoiceIntent._online(VoiceAction.tellWeather, reply),
        'trigger_sos' => VoiceIntent._online(VoiceAction.triggerSos, reply),
        'chat' => VoiceIntent._online(VoiceAction.chat, reply.trim()),
        _ => throw const FormatException('Unknown intent'),
      };
    }
    throw const FormatException('Incomplete intent');
  }
}

enum VoiceEndpointMode { cloud, lan }

enum VoiceConnectionStatus {
  ok,
  missingConfig,
  invalidUrl,
  unauthorized,
  badModelOrEndpoint,
  rateLimited,
  timeout,
  networkError,
  invalidFormat,
}

class VoiceConnectionResult {
  const VoiceConnectionResult(this.status);
  final VoiceConnectionStatus status;
}

bool validVoiceUrl(String url, VoiceEndpointMode mode) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      uri.hasFragment) {
    return false;
  }
  if (mode == VoiceEndpointMode.cloud) return uri.scheme == 'https';
  if (!{'http', 'https'}.contains(uri.scheme)) return false;
  final host = uri.host;
  if (host == 'localhost' ||
      host == '127.0.0.1' ||
      RegExp(r'^(?:[a-z0-9-]+\.)+local$').hasMatch(host)) {
    return true;
  }
  final parts = host.split('.');
  if (parts.length != 4 ||
      !parts.every(
        (s) =>
            RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(s) && int.parse(s) < 256,
      )) {
    return false;
  }
  final second = int.parse(parts[1]);
  return parts.first == '10' ||
      parts.first == '192' && second == 168 ||
      parts.first == '172' && second >= 16 && second <= 31;
}

String _clean(String s) => s
    .replaceAllMapped(
      RegExp(r'[！-～]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
    )
    .replaceAll('’', "'")
    .replaceAll(RegExp(r'[。,!?;:、]+'), ' ')
    .trim()
    .replaceFirst(RegExp(r'[啊呀啦呢吗嗎吧喔哦]+$'), '')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');
String _normalize(String s) => _clean(s).toLowerCase();
final _negative = RegExp(
  r"\b(?:don'?t|do not|cancel|stop|not|no|never)\b|不要|别|別|不用|不需要|没有|沒有|取消|不是|唔好|唔使|唔係",
  caseSensitive: false,
);
final _callCommand = RegExp(
  r'^(?:(?:(?:please|help me|i want to) )?(?:video call|call|phone|ring|dial) |(?:請|请)?(?:幫我|帮我|我想)?(?:打[个個]?[电電][話话][給畀给]|找一下|找|视频给|視像畀|打[給给畀]|致[電电]|拨打|联系|叫一下|搵))\s*(.+)$',
  caseSensitive: false,
);
String? _name(String phrase) =>
    _callCommand.firstMatch(phrase)?[1] ??
    RegExp(r'^给(.+?)打个?电话$').firstMatch(phrase)?[1];

Person? resolveSpokenContact(
  String text,
  String proposed,
  Iterable<Person> people,
) {
  final phrase = _normalize(
    text,
  ).replaceFirst(RegExp(r'[。！？.!?]+$'), '').trim();
  if (_negative.hasMatch(phrase)) return null;
  final explicit = _name(phrase);
  if (RegExp(
    r'打|电话|電話|致电|致電|拨|搵|\b(?:call|phone|ring|dial)\b',
  ).hasMatch(phrase)) {
    final mentioned = {
      for (final p in people)
        if (RegExp(
          '(?<![a-z0-9])${RegExp.escape(_normalize(p.name))}(?![a-z0-9])',
        ).hasMatch(phrase))
          p.number: p,
    };
    if (mentioned.isNotEmpty) {
      return mentioned.length == 1 ? mentioned.values.single : null;
    }
  }
  if (explicit != null) return matchVoiceContact(explicit, people);
  final name = _normalize(proposed);
  if (name.isEmpty) return null;
  final mentioned = RegExp('(?<![a-z0-9])${RegExp.escape(name)}(?![a-z0-9])');
  return mentioned.hasMatch(phrase) ? matchVoiceContact(name, people) : null;
}

Person? matchVoiceContact(String name, Iterable<Person> people) {
  final query = _normalize(name);
  if (query.isEmpty) return null;
  final exact = people.where((p) => _normalize(p.name) == query);
  final matches = exact.isNotEmpty
      ? exact
      : people.where(
          (p) => RegExp(r'[一-鿿]').hasMatch(query)
              ? _normalize(p.name).contains(query)
              : query.length >= 2 &&
                    _normalize(
                      p.name,
                    ).split(' ').any((word) => word.startsWith(query)),
        );
  final byNumber = {for (final person in matches) person.number: person};
  return byNumber.length == 1 ? byNumber.values.single : null;
}

class AiVoiceEngine {
  const AiVoiceEngine({
    this.clientFactory = http.Client.new,
    this.timeout = const Duration(seconds: 8),
  });
  final http.Client Function() clientFactory;
  final Duration timeout;

  VoiceIntent _disabledAction(Words w) => VoiceIntent(
    VoiceAction.chat,
    w.pick(
      'Voice dialing and SOS are off. Use the contact or SOS button on Home.',
      '語音致電和求助已關閉。請按主畫面的聯絡人或 SOS 按鍵。',
      '语音拨号和求助已关闭。请按主屏的联系人或 SOS 按钮。',
    ),
  );

  Future<VoiceIntent> interpret(
    String text,
    Words w, {
    List<String> alternatives = const [],
    String key = '',
    String url = defaultVoiceUrl,
    String model = defaultVoiceModel,
    bool fallback = true,
    String personality = '',
    Future<bool> Function()? reserveTurn,
    String? currentTime,
    Future<String> Function(Words)? weatherLookup,
    bool localCommands = true,
    bool externalEnabled = false,
    bool privacyAccepted = false,
    VoiceEndpointMode mode = VoiceEndpointMode.cloud,
  }) async {
    final local = offline(text, w);
    if (local.action == VoiceAction.callContact ||
        local.action == VoiceAction.triggerSos) {
      return localCommands ? local : _disabledAction(w);
    }
    if (_negative.hasMatch(_clean(text)) ||
        local.action == VoiceAction.tellTime && currentTime == null ||
        local.action == VoiceAction.tellWeather && weatherLookup == null ||
        !externalEnabled ||
        !privacyAccepted) {
      return local;
    }
    final result = await _request(
      url,
      model,
      key,
      mode,
      text,
      w,
      personality: personality,
      reserveTurn: reserveTurn,
      alternatives: alternatives,
      answersOnly: !localCommands,
      currentTime: currentTime,
      weatherLookup: local.action == VoiceAction.tellWeather
          ? weatherLookup
          : null,
    );
    final answer = result.$2;
    if (answer != null) {
      if (!localCommands &&
          (answer.action == VoiceAction.callContact ||
              answer.action == VoiceAction.triggerSos)) {
        return _disabledAction(w);
      }
      // Some providers label a personalized answer as chat even with verified facts.
      if (answer.action == VoiceAction.chat) return answer;
      if ((local.action == VoiceAction.tellTime ||
              local.action == VoiceAction.tellWeather) &&
          answer.action != local.action) {
        return local;
      }
      if (answer.action == VoiceAction.tellWeather &&
          local.action != VoiceAction.tellWeather) {
        return const VoiceIntent(VoiceAction.tellWeather);
      }
      if (answer.action == VoiceAction.tellTime && currentTime == null) {
        return const VoiceIntent(VoiceAction.tellTime);
      }
      return answer;
    }
    if (local.action != VoiceAction.chat || (localCommands && fallback)) {
      return local;
    }
    return VoiceIntent(
      VoiceAction.chat,
      w.pick(
        'Online assistant unavailable. Check voice settings.',
        '線上助手暫時無法使用，請檢查設定。',
        '在线助手暂时无法使用，请检查设置。',
      ),
    );
  }

  Future<({VoiceIntent intent, String matchedText, Words words})>
  interpretCandidates(
    List<String> candidates,
    Words w, {
    Iterable<Person> people = const [],
    String language = 'auto',
    String key = '',
    String url = defaultVoiceUrl,
    String model = defaultVoiceModel,
    bool fallback = true,
    String personality = '',
    Future<bool> Function()? reserveTurn,
    String? currentTime,
    Future<String> Function(Words)? weatherLookup,
    bool localCommands = true,
    bool externalEnabled = false,
    bool privacyAccepted = false,
    VoiceEndpointMode mode = VoiceEndpointMode.cloud,
  }) async {
    final texts = candidates
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(5)
        .toList();
    final first = texts.firstOrNull ?? '';
    final initial = voiceWords(language, first, w);
    Future<({VoiceIntent intent, String matchedText, Words words})>
    interpretMatch(String text, Words words) async {
      return (
        intent: await interpret(
          text,
          words,
          alternatives: texts.length > 1
              ? texts.skip(1).take(3).toList()
              : const [],
          key: key,
          url: url,
          model: model,
          fallback: fallback,
          personality: personality,
          reserveTurn: reserveTurn,
          localCommands: localCommands,
          externalEnabled: externalEnabled,
          privacyAccepted: privacyAccepted,
          mode: mode,
          currentTime: currentTime,
          weatherLookup: weatherLookup,
        ),
        matchedText: text,
        words: words,
      );
    }

    ({VoiceIntent intent, String matchedText, Words words})? partial;
    for (final text in texts) {
      final words = voiceWords(language, text, w);
      final intent = offline(text, words);
      if (_negative.hasMatch(_clean(text))) {
        if (text == first) {
          return (intent: intent, matchedText: text, words: words);
        }
        continue;
      }
      final contact = resolveSpokenContact(text, '', people);
      if (!localCommands &&
          (contact != null ||
              intent.action == VoiceAction.callContact ||
              intent.action == VoiceAction.triggerSos)) {
        return (
          intent: _disabledAction(words),
          matchedText: text,
          words: words,
        );
      }
      if (contact != null) {
        return (
          intent: VoiceIntent(VoiceAction.callContact, '', contact.name),
          matchedText: text,
          words: words,
        );
      }
      if (intent.action == VoiceAction.chat) continue;
      final match = (intent: intent, matchedText: text, words: words);
      if (intent.action == VoiceAction.callContact && people.isNotEmpty) {
        partial ??= match;
        continue;
      }
      if (intent.action == VoiceAction.tellTime &&
          !_completeTime.hasMatch(_clean(text))) {
        // Prefer a complete time question to a noisy fragment in the top hypothesis.
        for (final alternative in texts.skip(texts.indexOf(text) + 1)) {
          if (_completeTime.hasMatch(_clean(alternative))) {
            return interpretMatch(
              alternative,
              voiceWords(language, alternative, w),
            );
          }
        }
      }
      if (intent.action == VoiceAction.tellTime ||
          intent.action == VoiceAction.tellWeather) {
        return interpretMatch(text, words);
      }
      return match;
    }
    return partial ?? await interpretMatch(first, initial);
  }

  Future<VoiceConnectionResult> testConnection({
    required String url,
    required String model,
    String key = '',
    VoiceEndpointMode mode = VoiceEndpointMode.cloud,
  }) async => VoiceConnectionResult(
    (await _request(url, model, key, mode, null, null)).$1,
  );

  Future<String?> warmReminder({
    required String url,
    required String model,
    required String key,
    required VoiceEndpointMode mode,
    required String personality,
    required Words words,
    required DateTime now,
    required String? weather,
    required Future<bool> Function() reserveTurn,
  }) async {
    final (_, reply) = await _request(
      url,
      model,
      key,
      mode,
      'Local time: ${now.toIso8601String().substring(0, 16)}.${weather == null ? "" : " Current weather: $weather"}',
      words,
      personality: personality,
      reserveTurn: reserveTurn,
      reminder: true,
    );
    if (reply == null ||
        reply.action != VoiceAction.chat ||
        reply.reply.length > 180 ||
        RegExp(r'\d').hasMatch(reply.reply)) {
      return null;
    }
    return reply.reply;
  }

  // Briefings are speech only. Never route generated content to a device action.
  Future<String?> generateBriefing({
    required String url,
    required String model,
    required String key,
    required VoiceEndpointMode mode,
    required String personality,
    required Words words,
    required DateTime now,
    required num temperature,
    required num humidity,
    String? condition,
    required Future<bool> Function() reserveTurn,
  }) async {
    final (_, reply) = await _request(
      url,
      model,
      key,
      mode,
      'Local time: ${now.toIso8601String().substring(0, 16)}. '
      'Temperature: $temperature C. Relative humidity: $humidity%.'
      '${condition == null ? "" : " Current conditions: $condition."}',
      words,
      personality: personality,
      reserveTurn: reserveTurn,
      briefing: true,
    );
    if (reply == null ||
        reply.action != VoiceAction.chat ||
        reply.reply.length > 480) {
      return null;
    }
    // Reject changed readings and invented numbers before sending text to speech.
    final values = RegExp(r'-?\d+(?:\.\d+)?')
        .allMatches(reply.reply.replaceAll('−', '-'))
        .map((match) => num.tryParse(match[0]!))
        .toList();
    if (values.length != 2 ||
        values[0] != temperature ||
        values[1] != humidity) {
      return null;
    }
    return reply.reply;
  }

  Future<(VoiceConnectionStatus, VoiceIntent?)> _request(
    String url,
    String model,
    String key,
    VoiceEndpointMode mode,
    String? text,
    Words? w, {
    String personality = '',
    Future<bool> Function()? reserveTurn,
    List<String> alternatives = const [],
    String? currentTime,
    Future<String> Function(Words)? weatherLookup,
    bool briefing = false,
    bool reminder = false,
    bool answersOnly = false,
  }) async {
    if (url.trim().isEmpty) return (VoiceConnectionStatus.missingConfig, null);
    if (!validVoiceUrl(url, mode)) {
      return (VoiceConnectionStatus.invalidUrl, null);
    }
    if (model.trim().isEmpty ||
        mode == VoiceEndpointMode.cloud && key.trim().isEmpty) {
      return (VoiceConnectionStatus.missingConfig, null);
    }
    if (reserveTurn != null && !await reserveTurn()) {
      return (VoiceConnectionStatus.rateLimited, null);
    }
    final style = String.fromCharCodes(personality.trim().runes.take(400));
    final persona = style.isEmpty
        ? ''
        : ' Always stay strongly in this character and tone for EVERY reply (including simple time and weather questions), while never inventing time/weather or bypassing safety rules. Persona: ${jsonEncode(style)}';
    final userMessage = text == null
        ? 'Test connection'
        : alternatives.isEmpty
        ? text
        : '$text\n(Speech recognition alternatives: ${alternatives.join(' | ')})';
    final client = clientFactory();
    try {
      final weather = weatherLookup == null
          ? null
          : await weatherLookup(w!).timeout(timeout);
      final facts = [
        if (currentTime != null) 'Verified current device time: $currentTime.',
        if (weather != null) 'Verified current weather: $weather.',
        'Use these verified time and weather facts accurately, and express them naturally in your full persona style (1-2 spoken sentences) in the requested language.',
      ].join(' ');
      final request = http.Request('POST', Uri.parse(url.trim()))
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'application/json',
          if (key.trim().isNotEmpty) 'Authorization': 'Bearer ${key.trim()}',
        })
        ..body = jsonEncode({
          'model': model.trim(),
          'response_format': {'type': 'json_object'},
          'max_tokens': text == null ? 32 : 300,
          'messages': [
            {
              'role': 'system',
              'content': text == null
                  ? 'Return JSON {"action":"chat","reply":"ok"}'
                  : reminder
                  ? 'Return only JSON {"action":"chat","reply":"..."}. In ${w!.pick("English", "spoken Cantonese in traditional Chinese", "Mandarin in simplified Chinese")}, '
                        'add one short, warm, varied comfort tip or greeting for an older adult based on the supplied time and any provided weather. '
                        'The device already reads the facts. Do not repeat them, use digits, guess weather, give medical advice, use emoji or request an action.$persona'
                  : briefing
                  ? 'Return only JSON {"action":"chat","reply":"..."}. '
                        'Greet an older adult warmly in ${w!.pick("English", "spoken Cantonese in traditional Chinese", "Mandarin in simplified Chinese")}. '
                        'Use 2 or 3 short spoken sentences. Greet for the given time of day, '
                        'include the exact Celsius temperature followed by relative humidity as digits, use no other numbers or emoji, '
                        'and offer one practical clothing or comfort tip. '
                        'Do not infer rain from humidity, invent facts, give medical advice or issue commands.$persona'
                  : answersOnly
                  ? 'Return JSON with action (chat, tell_time or tell_weather) and a brief reply in ${w!.pick("English", "Cantonese", "Mandarin")}. Do not initiate or claim to perform calls or SOS. Never invent weather or time. $facts$persona'
                  : 'Return JSON with action (call_contact, tell_time, tell_weather, trigger_sos or chat), contact_name copied from a direct call request, and a brief reply in ${w!.pick("English", "Cantonese", "Mandarin")}. Input comes from speech recognition and may contain homophone typos; infer intended meaning across alternatives. Never invent weather or time. $facts$persona',
            },
            {'role': 'user', 'content': userMessage},
          ],
        });
      final response = await client
          .send(request)
          .then((streamed) async {
            final bytes = <int>[];
            await for (final chunk in streamed.stream) {
              if (bytes.length + chunk.length > 256 * 1024) {
                throw const FormatException('Response too large');
              }
              bytes.addAll(chunk);
            }
            return http.Response.bytes(bytes, streamed.statusCode);
          })
          .timeout(
            (briefing || reminder) && timeout.inSeconds > 5
                ? const Duration(seconds: 5)
                : timeout,
          );
      if (response.statusCode != 200) {
        return (
          switch (response.statusCode) {
            401 || 403 => VoiceConnectionStatus.unauthorized,
            429 => VoiceConnectionStatus.rateLimited,
            400 ||
            404 ||
            405 ||
            422 => VoiceConnectionStatus.badModelOrEndpoint,
            _ => VoiceConnectionStatus.networkError,
          },
          null,
        );
      }
      if (jsonDecode(utf8.decode(response.bodyBytes)) case {
        'choices': [{'message': {'content': String content}}, ...],
      }) {
        final intent = VoiceIntent.parse(jsonDecode(content));
        final fact = switch (intent.action) {
          VoiceAction.tellTime => currentTime,
          VoiceAction.tellWeather => weather,
          _ => null,
        };
        if (fact != null && fact.trim().isEmpty) {
          return (VoiceConnectionStatus.ok, VoiceIntent(intent.action, fact));
        }
        return (VoiceConnectionStatus.ok, intent);
      }
      return (VoiceConnectionStatus.invalidFormat, null);
    } on FormatException {
      return (VoiceConnectionStatus.invalidFormat, null);
    } on TimeoutException {
      return (VoiceConnectionStatus.timeout, null);
    } on Exception {
      return (VoiceConnectionStatus.networkError, null);
    } finally {
      client.close();
    }
  }

  VoiceIntent offline(String text, Words w) {
    final phrase = _clean(text);
    if (_negative.hasMatch(phrase)) {
      return VoiceIntent(
        VoiceAction.chat,
        w.pick('Okay, canceled.', '好嘅，唔會執行。', '好的，不会执行。'),
      );
    }
    final name = _name(phrase)?.trim();
    if (name != null) return VoiceIntent(VoiceAction.callContact, '', name);
    if (phrase.length <= 80 &&
        RegExp(
          r'^help$|救命|幫手|帮手|救我|我摔倒了|我跌倒了|我跌親|紧急求助|緊急求助|\b(?:sos|emergency|help me|i fell)\b',
          caseSensitive: false,
        ).hasMatch(phrase)) {
      return const VoiceIntent(VoiceAction.triggerSos);
    }
    if (RegExp(
      r'\b(?:weather|forecast|temperature|humidity|raining|umbrella)\b|天氣|天气|濕度|湿度|帶傘|带伞|帶遮|冷不冷|热不热|下不下雨|凍唔凍|落唔落雨|气温|氣溫|几度|幾度|下雨|落雨|hot or cold',
      caseSensitive: false,
    ).hasMatch(phrase)) {
      return const VoiceIntent(VoiceAction.tellWeather);
    }
    if (RegExp(
      r'\btime\b|幾點|几点|几时|幾時|几多点|幾多點|多少点|多少點|现在(?:起点|景点|几电|几典)|什么时间|甚麼時間|现在时间|依家時間|报时|報時',
      caseSensitive: false,
    ).hasMatch(phrase)) {
      return const VoiceIntent(VoiceAction.tellTime);
    }
    return VoiceIntent(
      VoiceAction.chat,
      w.pick(
        'I can call a saved contact, tell the time, check the weather or start SOS.',
        '我可以致電聯絡人、報時、查天氣或啟動 SOS。',
        '我可以呼叫联系人、报时、查天气或启动 SOS。',
      ),
    );
  }
}

List<String> parseWakePhrases(String raw) {
  final seen = <String>{};
  return raw
      .split(RegExp(r'[/／,，、;；\r\n]'))
      .map((token) => token.trim().replaceAll(RegExp(r'\s+'), ' '))
      .where((token) => token.isNotEmpty && seen.add(token.toLowerCase()))
      .toList();
}

String formatWakePhrases(String raw) => parseWakePhrases(raw).join(' / ');

({bool triggered, String command}) wakePhraseStatus(
  String text,
  String phrase,
  String name,
  Words w,
) {
  if (const AiVoiceEngine().offline(text, w).action == VoiceAction.triggerSos) {
    return (triggered: true, command: text.trim());
  }
  final phrases = [
    ...parseWakePhrases(phrase),
    if (name.trim().isNotEmpty) name.trim(),
  ]..sort((a, b) => b.length.compareTo(a.length));
  for (final value in phrases) {
    final match = RegExp(
      RegExp.escape(value.trim()),
      caseSensitive: false,
    ).firstMatch(text);
    if (match != null) {
      final rest = text
          .replaceRange(match.start, match.end, '')
          .trim()
          .replaceFirst(
            RegExp(r'^(?:喂|你好|嗨|嘿|hey|hi|ok|okay)?[,，:：。!！?？ ]+'),
            '',
          )
          .replaceFirst(RegExp(r'[,，:：。!！?？ ]+$'), '')
          .trim();
      return (triggered: true, command: rest);
    }
  }
  return (triggered: false, command: '');
}

String filterWakePhrase(String text, String phrase, String name, Words w) =>
    wakePhraseStatus(text, phrase, name, w).command;
