import 'dart:convert';

import 'package:http/http.dart' as http;

import 'contacts.dart';
import 'words.dart';

const defaultVoiceUrl = 'https://api.deepseek.com/chat/completions';
const defaultVoiceModel = 'deepseek-chat';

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

String _normalize(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

final _callCommand = RegExp(
  r'^(?:(?:please\s+)?call\s+|(?:請|请)?(?:幫我|帮我)?(?:打電話給|打电话给|打給|打给|致電|致电))\s*(.+)$',
  caseSensitive: false,
);

Person? resolveSpokenContact(
  String text,
  String proposed,
  Iterable<Person> people,
) {
  final phrase = _normalize(
    text,
  ).replaceFirst(RegExp(r'[。！？.!?]+$'), '').trim();
  final explicit = _callCommand.firstMatch(phrase)?[1];
  if (explicit != null) return matchVoiceContact(explicit, people);
  final name = _normalize(proposed);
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
          (p) =>
              query.length >= 2 &&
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

  Future<VoiceIntent> interpret(
    String text,
    Words w, {
    String key = '',
    String url = defaultVoiceUrl,
    String model = defaultVoiceModel,
    bool fallback = true,
  }) async {
    if (key.trim().isNotEmpty) {
      final client = clientFactory();
      try {
        final endpoint = Uri.parse(url.trim());
        if (endpoint.scheme != 'https' ||
            endpoint.host.isEmpty ||
            endpoint.userInfo.isNotEmpty) {
          throw const FormatException('Invalid endpoint');
        }
        final response = await client
            .post(
              endpoint,
              headers: {
                'Authorization': 'Bearer ${key.trim()}',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'model': model,
                'response_format': {'type': 'json_object'},
                'max_tokens': 300,
                'messages': [
                  {
                    'role': 'system',
                    'content':
                        '''Route a single TapCall request. Return only JSON, for example {"action":"call_contact","contact_name":"Ricky","reply":"Calling Ricky."}.
Use call_contact only for a direct request and copy the requested name verbatim. Use trigger_sos for a request for urgent help, tell_time for current time, tell_weather for current weather, otherwise chat. Never claim an action already succeeded or invent weather or time. Always include a short, kind reply in ${w.pick('English', 'Cantonese (Traditional Chinese)', 'Mandarin (Simplified Chinese)')}.''',
                  },
                  {'role': 'user', 'content': text},
                ],
              }),
            )
            .timeout(timeout);
        if (response.statusCode == 200) {
          final envelope = jsonDecode(utf8.decode(response.bodyBytes));
          if (envelope case {
            'choices': [{'message': {'content': String content}}, ...],
          }) {
            return VoiceIntent.parse(jsonDecode(content));
          }
        }
      } on Exception {
        // Credentials, transcripts and provider error bodies stay out of logs.
      } finally {
        client.close();
      }
    }
    if (fallback) return offline(text, w);
    return VoiceIntent(
      VoiceAction.chat,
      w.pick(
        'Online assistant unavailable. Check voice settings.',
        '線上助手暫時無法使用，請檢查設定。',
        '在线助手暂时无法使用，请检查设置。',
      ),
    );
  }

  VoiceIntent offline(String text, Words w) {
    final phrase = text.trim().replaceFirst(RegExp(r'[。！？.!?]+$'), '').trim();
    final name = _callCommand.firstMatch(phrase)?[1]?.trim();
    if (name != null) return VoiceIntent(VoiceAction.callContact, '', name);
    if (RegExp(
      r'^(?:sos|help(?: me)?|(?:我(?:摔倒|跌倒)了?[，, ]*)?(?:救命|幫手|帮手))[啊呀]?$',
      caseSensitive: false,
    ).hasMatch(phrase)) {
      return const VoiceIntent(VoiceAction.triggerSos);
    }
    if (RegExp(r'\btime\b|幾點|几点', caseSensitive: false).hasMatch(phrase)) {
      return const VoiceIntent(VoiceAction.tellTime);
    }
    if (RegExp(r'\bweather\b|天氣|天气', caseSensitive: false).hasMatch(phrase)) {
      return const VoiceIntent(VoiceAction.tellWeather);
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
