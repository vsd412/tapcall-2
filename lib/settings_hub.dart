import 'package:material_ui/material_ui.dart';
import 'contact_tile.dart';
import 'preferences.dart';
import 'fall_monitor.dart';
import 'words.dart';
import 'voice_profiles.dart';

enum SettingsSection {
  tiles(Icons.dashboard_customize_outlined, 0xff12796e),
  lock(Icons.lock_outline, 0xff93621b),
  appearance(Icons.contrast_rounded, 0xff74609a),
  speech(Icons.record_voice_over_outlined, 0xff41729a),
  board(Icons.bluetooth, 0xff327b93),
  sos(Icons.health_and_safety_outlined, 0xffbd4242),
  permissions(Icons.verified_user_outlined, 0xff376985),
  weather(Icons.wb_sunny_outlined, 0xff96721c),
  feedbackEvents(Icons.tune_rounded, 0xff41729a),
  voiceAssistant(Icons.mic_none_rounded, 0xff51488b),
  fall(Icons.sensors, 0xff13765e),
  checkIn(Icons.favorite_outline_rounded, 0xff087565),
  family(Icons.family_restroom, 0xff176c60),
  medications(Icons.medication_rounded, 0xff04775e);

  const SettingsSection(this.icon, this.tint);
  final IconData icon;
  final int tint;
  String title(Words w) => switch (this) {
    family => w.pick('Family & caregiver mode', '家人與照護者模式', '家人与照护者模式'),
    feedbackEvents => w.pick('Spoken Feedback Items', '語音提示項目', '语音提示项目'),
    voiceAssistant => w.pick('LLM AI Assistant', 'LLM AI 助手', 'LLM AI 助手'),
    tiles => w.pick('Contacts & Home Buttons', '聯絡人與主畫面按鍵', '联系人与主屏按键'),
    lock => w.pick('Elderly Lock', '長輩防誤觸鎖', '老人防误触锁'),
    appearance => w.pick('Appearance & Language', '外觀與語言', '外观与语言'),
    speech => w.pick('Voice Assistant', '語音助手', '语音助手'),
    board => w.pick('Call Stand & Call Controls', '通話底座與通話控制', '通话底座与通话控制'),
    sos => w.pick('SOS Emergency', 'SOS 緊急呼叫', 'SOS 紧急呼叫'),
    permissions => w.pick('Permissions', '權限管理', '权限管理'),
    fall => w.pick('Fall Detection (Experimental)', '跌倒偵測（實驗）', '摔倒检测（实验）'),
    medications => w.pick('Medication Reminders', '服藥提醒', '吃药提醒'),
    checkIn => w.pick('Daily Check-In', '平安簽到與守護', '平安签到与守护'),
    weather => w.pick('Time & Weather', '時間與天氣', '时间与天气'),
  };
}

String connectionLabel(Words w, bool connected) => connected
    ? w.pick('Stand connected', '底座已連線', '底座已连接')
    : w.pick('Stand offline', '底座未連線', '底座未连接');

class SettingsHub extends StatelessWidget {
  const SettingsHub({
    super.key,
    required this.count,
    required this.boardStatus,
    required this.sosName,
    required this.open,
    required this.checkInStatus,
  });
  final String checkInStatus;
  final int count;
  final String boardStatus;
  final String? sosName;
  final ValueChanged<SettingsSection> open;

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = preferences.value!;
    final on = w.pick('On', '已開啟', '已开启'), off = w.pick('Off', '已關閉', '已关闭');
    final seconds = p.getInt('hold') ?? 2;
    String status(SettingsSection section) => switch (section) {
      SettingsSection.family => w.pick('Pair phones', '手機配對', '手机配对'),
      SettingsSection.feedbackEvents => '',
      SettingsSection.voiceAssistant => w.pick('Experimental', '實驗功能', '实验功能'),
      SettingsSection.medications => w.pick('Experimental', '實驗功能', '实验功能'),
      SettingsSection.checkIn => checkInStatus,
      SettingsSection.tiles => w.pick(
        count == 1 ? '1 button' : '$count buttons',
        '$count 個按鍵',
        '$count 个按键',
      ),
      SettingsSection.lock =>
        p.getBool('lock') == false
            ? off
            : w.pick(
                '$on · ${seconds}s',
                '$on · $seconds 秒',
                '$on · $seconds 秒',
              ),
      SettingsSection.appearance => [
        w.pick('Follow system', '跟隨系統', '跟随系统'),
        w.pick('Light', '淺色', '浅色'),
        w.pick('Dark', '深色', '深色'),
      ][p.getInt('theme') ?? 0],
      SettingsSection.speech => w.pick(
        'Assistant ${voiceCommandsEnabled ? on : off} · LLM ${llmEnabled ? on : off} · Speech ${p.getBool('speech') == false ? off : on}',
        '助手${voiceCommandsEnabled ? on : off} · LLM ${llmEnabled ? on : off} · 播報${p.getBool('speech') == false ? off : on}',
        '助手${voiceCommandsEnabled ? on : off} · LLM ${llmEnabled ? on : off} · 播报${p.getBool('speech') == false ? off : on}',
      ),
      SettingsSection.board => boardStatus,
      SettingsSection.sos =>
        sosName ?? w.pick('No contact selected', '未選擇聯絡人', '未选择联系人'),
      SettingsSection.permissions => w.pick(
        'Manage Android access',
        '管理 Android 權限',
        '管理 Android 权限',
      ),
      SettingsSection.fall => (p.carriedEnabled || p.standEnabled) ? on : off,
      SettingsSection.weather =>
        p.getBool('localWeather') == true
            ? w.pick('Approximate location', '大約位置', '大致位置')
            : w.pick('Hong Kong weather', '香港天氣', '香港天气'),
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final section in SettingsSection.values.where(
          (s) =>
              s != SettingsSection.voiceAssistant &&
              s != SettingsSection.feedbackEvents,
        ))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                minVerticalPadding: 12,
                leading: IconBadge(section.icon, Color(section.tint)),
                title: Text(
                  section.title(w),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: section == SettingsSection.checkIn
                    ? Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Badge(
                            label: Text(w.pick('Experimental', '實驗功能', '实验功能')),
                          ),
                          Text(status(section)),
                        ],
                      )
                    : Text(status(section)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(section),
              ),
            ),
          ),
      ],
    );
  }
}
