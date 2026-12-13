import 'dart:typed_data';
import 'avatar.dart';
import 'contacts.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'ai_voice.dart';
import 'preferences.dart';
import 'words.dart';

enum SpeechCategory { page, utility, assistant, notice }

bool speechCategoryEnabled(SpeechCategory category) =>
    preferences.value?.getBool('speech.${category.name}') ?? true;

String get voiceResponseSpeed =>
    preferences.value?.getString('voiceResponseSpeed') ?? 'balanced';

const profileIcons = {
  'assistant': Icons.auto_awesome_outlined,
  'heart': Icons.favorite_outline_rounded,
  'book': Icons.menu_book_outlined,
  'sun': Icons.wb_sunny_outlined,
  'health': Icons.health_and_safety_outlined,
  'music': Icons.music_note_rounded,
  'chat': Icons.forum_outlined,
  'person': Icons.face_rounded,
};
const profileColors = [
  0xff12796e,
  0xff51488b,
  0xff93621b,
  0xff376985,
  0xff2e7d5b,
  0xffa3485a,
];
const profileLanguages = ['auto', 'en-US', 'zh-HK', 'zh-CN'];

String localSpeechLanguage(Words app) => voiceWords(
  preferences.value?.getString('voiceLanguage') ?? 'auto',
  '',
  app,
).pick('en-US', 'zh-HK', 'zh-CN');

String resolveVoiceLanguage(String? profileLanguage, Words app) =>
    profileLanguage != null && profileLanguage != 'auto'
    ? profileLanguage
    : localSpeechLanguage(app);

class VoiceTonePreset {
  const VoiceTonePreset({
    required this.id,
    required this.name,
    this.voiceName = '',
    this.pitch = 1.0,
    this.rate = 0.92,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final String voiceName;
  final double pitch;
  final double rate;
  final bool builtIn;

  String label(Words w) => switch (id) {
    'preset_clear' => w.pick('Clear & Gentle', '清晰溫和', '清晰温和'),
    'preset_slow' => w.pick('Slow & Easy', '慢速易懂', '慢速易懂'),
    'preset_warm' => w.pick('Warm & Deep', '沉穩渾厚', '沉稳浑厚'),
    'preset_bright' => w.pick('Bright & Lively', '輕快明朗', '轻快明朗'),
    _ => name,
  };

  factory VoiceTonePreset.read(Map data) => VoiceTonePreset(
    id: (data['id'] as String?)?.trim().isNotEmpty == true
        ? data['id'] as String
        : 'tone_${DateTime.now().microsecondsSinceEpoch}',
    name: (data['name'] as String?)?.trim().isNotEmpty == true
        ? data['name'] as String
        : 'Custom Tone',
    voiceName: (data['voiceName'] as String?) ?? '',
    pitch: ((data['pitch'] as num?) ?? 1.0).clamp(0.75, 1.35).toDouble(),
    rate: ((data['rate'] as num?) ?? 0.92).clamp(0.65, 1.25).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'voiceName': voiceName,
    'pitch': pitch,
    'rate': rate,
  };
}

const builtInTonePresets = [
  VoiceTonePreset(
    id: 'preset_clear',
    name: 'Clear & Gentle',
    pitch: 1.0,
    rate: 0.90,
    builtIn: true,
  ),
  VoiceTonePreset(
    id: 'preset_slow',
    name: 'Slow & Easy',
    pitch: 0.95,
    rate: 0.78,
    builtIn: true,
  ),
  VoiceTonePreset(
    id: 'preset_warm',
    name: 'Warm & Deep',
    pitch: 0.85,
    rate: 0.92,
    builtIn: true,
  ),
  VoiceTonePreset(
    id: 'preset_bright',
    name: 'Bright & Lively',
    pitch: 1.12,
    rate: 1.02,
    builtIn: true,
  ),
];

String? _encodedTones;
List<VoiceTonePreset> _customTones = [];
List<VoiceTonePreset> _allTones = [];
void _refreshTones() {
  final encoded = preferences.value?.getString('voiceTonePresets') ?? '[]';
  if (encoded == _encodedTones) return;
  try {
    _customTones = (jsonDecode(encoded) as List)
        .whereType<Map>()
        .map(VoiceTonePreset.read)
        .toList();
  } catch (_) {
    _customTones = [];
  }
  _allTones = [...builtInTonePresets, ..._customTones];
  _encodedTones = encoded;
}

List<VoiceTonePreset> get customTonePresets {
  _refreshTones();
  return [..._customTones];
}

List<VoiceTonePreset> get allTonePresets {
  _refreshTones();
  return [..._allTones];
}

VoiceTonePreset? findTonePreset(String? id) {
  if (id == null || id.isEmpty) return null;
  return allTonePresets.where((t) => t.id == id).firstOrNull;
}

Future<void> saveCustomTonePreset(VoiceTonePreset preset) async {
  final rows = customTonePresets;
  final index = rows.indexWhere((t) => t.id == preset.id);
  if (index < 0) {
    rows.add(preset);
  } else {
    rows[index] = preset;
  }
  await savePreference('voiceTonePresets', jsonEncode(rows));
}

Future<void> deleteCustomTonePreset(String id) async {
  final rows = customTonePresets..removeWhere((t) => t.id == id);
  await savePreference('voiceTonePresets', jsonEncode(rows));
  if (preferences.value?.getString('voiceToneId') == id) {
    await savePreference('voiceToneId', builtInTonePresets.first.id);
    await savePreference('voice', '');
    await savePreference('voicePitch', builtInTonePresets.first.pitch);
    await savePreference('voiceRate', builtInTonePresets.first.rate);
  }
}

Future<void> applySpokenTonePreset(VoiceTonePreset preset) async {
  await Future.wait([
    savePreference('voiceToneId', preset.id),
    savePreference('voice', preset.voiceName),
    savePreference('voicePitch', preset.pitch),
    savePreference('voiceRate', preset.rate),
  ]);
}

class VoiceProfile {
  VoiceProfile({
    required this.id,
    this.name = 'Companion',
    this.icon = 'assistant',
    this.color = 0xff12796e,
    this.photo,
    this.avatarShape = AvatarShape.circle,
    this.personality = '',
    this.mode = VoiceEndpointMode.cloud,
    this.url = '',
    this.model = '',
    this.key = '',
    this.language = 'auto',
    this.toneId = 'preset_clear',
    this.voiceName = '',
    this.pitch = 1.0,
    this.rate = 0.90,
  });
  final String id,
      name,
      icon,
      personality,
      url,
      model,
      key,
      language,
      toneId,
      voiceName;
  final VoiceEndpointMode mode;
  final Uint8List? photo;
  final AvatarShape avatarShape;
  final int color;
  final double pitch, rate;

  factory VoiceProfile.read(Map data) => VoiceProfile(
    id: data['id'],
    name: data['name'] ?? 'Companion',
    icon: profileIcons.containsKey(data['icon']) ? data['icon'] : 'assistant',
    color: data['color'] ?? profileColors.first,
    photo: data['photo'] == null ? null : base64Decode(data['photo']),
    avatarShape: data['avatarShape'] == 'roundedSquare'
        ? AvatarShape.roundedSquare
        : AvatarShape.circle,
    personality: data['personality'] ?? '',
    mode: data['mode'] == 'lan'
        ? VoiceEndpointMode.lan
        : VoiceEndpointMode.cloud,
    url: chatEndpoint(data['url'] ?? ''),
    model: chatModel(data['url'] ?? '', data['model'] ?? ''),
    key: data['key'] ?? '',
    language: profileLanguages.contains(data['language'])
        ? data['language']
        : 'auto',
    toneId: (data['toneId'] as String?) ?? '',
    voiceName: data['voiceName'] ?? '',
    pitch: ((data['pitch'] as num?) ?? 1.0).clamp(0.75, 1.35).toDouble(),
    rate: ((data['rate'] as num?) ?? 0.90).clamp(0.65, 1.25).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (photo != null) 'photo': base64Encode(photo!),
    'avatarShape': avatarShape.name,
    'icon': icon,
    'color': color,
    'personality': personality,
    'mode': mode.name,
    'url': url,
    'model': model,
    'key': key,
    'language': language,
    'toneId': toneId,
    'voiceName': voiceName,
    'pitch': pitch,
    'rate': rate,
  };
}

String? _encodedConnection;
Map<String, dynamic> _decodedConnection = {};
Map<String, dynamic> get voiceConnection {
  final encoded = preferences.value?.getString('voiceConnection') ?? '{}';
  if (encoded != _encodedConnection) {
    try {
      final data = jsonDecode(encoded);
      _decodedConnection = data is Map<String, dynamic> ? data : {};
    } on FormatException {
      _decodedConnection = {};
    }
    _encodedConnection = encoded;
  }
  return {..._decodedConnection};
}

bool get externalVoiceEnabled =>
    voiceConnection['privacyAccepted'] == true &&
    (preferences.value?.getBool('voiceExternalEnabled') ??
        voiceConnection['externalEnabled'] == true);

bool get voiceCommandsEnabled =>
    preferences.value?.getBool('voiceAssistant') == true;
bool get llmEnabled => voiceCommandsEnabled && externalVoiceEnabled;
bool get llmFeedbackEnabled =>
    preferences.value?.getBool('voiceLlmFeedback') ?? true;
VoiceProfile? get activeVoiceProfile {
  if (!llmEnabled) return null;
  final id = preferences.value?.getString('voiceActiveProfileId');
  return id == null || id.isEmpty
      ? voiceProfiles.firstOrNull
      : findVoiceProfile(id);
}

VoiceProfile? get feedbackProfile =>
    llmFeedbackEnabled ? activeVoiceProfile : null;

String? _encodedProfiles;
List<VoiceProfile> _decodedProfiles = [];

List<VoiceProfile> get voiceProfiles {
  final encoded = preferences.value?.getString('voiceProfiles') ?? '[]';
  if (encoded != _encodedProfiles) {
    _decodedProfiles = [];
    try {
      for (final row in (jsonDecode(encoded) as List).whereType<Map>()) {
        try {
          _decodedProfiles.add(VoiceProfile.read(row));
        } catch (_) {
          continue;
        }
      }
    } on FormatException {
      /* Invalid preference. */
    } on TypeError {
      /* Invalid list. */
    }
    _encodedProfiles = encoded;
  }
  return [..._decodedProfiles];
}

Future<void> migrateVoiceProfiles() async {
  final legacy = voiceConnection;
  if (voiceProfiles.isEmpty &&
      [
        legacy['url'],
        legacy['model'],
      ].any((v) => v is String && v.trim().isNotEmpty)) {
    final profile = VoiceProfile.read({
      ...legacy,
      'id': 'legacy',
      'language': preferences.value?.getString('voiceLanguage'),
    });
    await savePreference('voiceProfiles', jsonEncode([profile]));
    await savePreference('voiceActiveProfileId', profile.id);
    await savePreference(
      'voiceConnection',
      jsonEncode(
        {...voiceConnection}
          ..remove('url')
          ..remove('model')
          ..remove('key'),
      ),
    );
  }
}

String _todayKey() =>
    DateTime.now().toLocal().toIso8601String().substring(0, 10);

int get dailyVoiceCount =>
    preferences.value?.getString('voiceDailyDate') == _todayKey()
    ? preferences.value?.getInt('voiceDailyCount') ?? 0
    : 0;

Future<bool> reserveVoiceTurn() async {
  final limit = preferences.value?.getInt('voiceDailyLimit') ?? 30;
  final count = dailyVoiceCount;
  if (limit > 0 && count >= limit) return false;
  await Future.wait([
    savePreference('voiceDailyDate', _todayKey()),
    savePreference('voiceDailyCount', count + 1),
  ]);
  return true;
}

VoiceProfile? findVoiceProfile(String? id) =>
    id == null ? null : voiceProfiles.where((p) => p.id == id).firstOrNull;

class VoiceProfileAvatar extends StatelessWidget {
  const VoiceProfileAvatar(
    this.profile, {
    super.key,
    required this.size,
    this.photoOverride,
    this.shapeOverride,
    this.iconOverride,
    this.colorOverride,
  });
  final VoiceProfile profile;
  final double size;
  final Uint8List? photoOverride;
  final AvatarShape? shapeOverride;
  final String? iconOverride;
  final int? colorOverride;

  @override
  Widget build(BuildContext context) {
    final photo = photoOverride ?? profile.photo;
    final color = Color(colorOverride ?? profile.color);
    return clipAvatar(
      shapeOverride ?? profile.avatarShape,
      size,
      photo != null
          ? Image.memory(
              photo,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(64, 512),
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            )
          : Container(
              width: size,
              height: size,
              color: color.withValues(alpha: 0.14),
              alignment: Alignment.center,
              child: Icon(
                profileIcons[iconOverride ?? profile.icon] ??
                    Icons.auto_awesome_outlined,
                color: color,
                size: size * 0.54,
              ),
            ),
    );
  }
}
