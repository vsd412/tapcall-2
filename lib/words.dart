import 'package:flutter/widgets.dart';

/// Use the phone's language, including regional Chinese variants.
class Words {
  Words(BuildContext context) : locale = Localizations.localeOf(context);
  const Words.forLocale(this.locale);
  final Locale locale;

  String pick(String en, String traditional, String simplified) {
    if (locale.languageCode != 'zh') return en;
    return locale.scriptCode == 'Hant' ||
            ['HK', 'MO', 'TW'].contains(locale.countryCode)
        ? traditional
        : simplified;
  }

  String lastKnownLocation(int minutes) => minutes < 1
      ? pick('Last known location: ', '最後已知位置：', '最后已知位置：')
      : pick(
          'Last known location ($minutes ${minutes == 1 ? 'minute' : 'minutes'} ago): ',
          '最後已知位置（$minutes 分鐘前）：',
          '最后已知位置（$minutes 分钟前）：',
        );

  String get defaultSosMessage =>
      pick('I need help. Please call me.', '我需要幫助，請致電給我。', '我需要帮助，请给我打电话。');

  String standVisionStatus(bool connected) => connected
      ? pick(
          'Edge AI camera via Call Stand Bluetooth',
          '透過通話底座藍牙接收邊緣 AI 相機訊號',
          '通过通话底座蓝牙接收边缘 AI 相机信号',
        )
      : pick(
          'Call Stand disconnected · Phone camera fallback',
          '通話底座未連線 · 改用手機相機',
          '通话底座未连接 · 改用手机相机',
        );

  String get connectBoard => pick('Connect Call Stand', '連接 通話底座', '连接 通话底座');
  String get disconnectBoard =>
      pick('Disconnect Call Stand', '中斷底座連線', '断开底座连接');
  String get boardConnected =>
      pick('Call Stand connected.', '已連接通話底座。', '已连接通话底座。');
  String get noBoard => pick(
    'No Call Stand found. Power it on and try again.',
    '找不到底座，請開啟電源後重試。',
    '找不到底座，请打开电源后重试。',
  );
  String get boardError => pick(
    'Check Bluetooth and Nearby devices permission, then try again.',
    '請檢查藍牙和附近裝置權限後重試。',
    '请检查蓝牙和附近设备权限后重试。',
  );
  String get photo => pick('Choose photo', '選擇相片', '选择照片');
  String get clearPhoto => pick('Remove', '移除', '移除');
  String get add => pick('Add a person', '新增聯絡人', '添加联系人');
  String get manage => pick('Settings', '設定', '设置');
  String get edit => pick('Edit contact', '編輯聯絡人', '编辑联系人');
  String get name => pick('Name', '姓名', '姓名');
  String get phone => pick('WhatsApp number', 'WhatsApp 號碼', 'WhatsApp 号码');
  String get hint => pick(
    'Hong Kong: 8 digits. Elsewhere: include + and the country code.',
    '香港號碼請輸入八位數字。其他地區請加上 + 和國家代碼。',
    '香港号码请输入八位数字。其他地区请加上 + 和国家代码。',
  );
  String get invalid =>
      pick('Check the name and phone number.', '請檢查姓名和電話號碼。', '请检查姓名和电话号码。');
  String get save => pick('Save', '儲存', '保存');
  String get cancel => pick('Cancel', '取消', '取消');
  String get remove => pick('Remove contact', '移除聯絡人', '移除联系人');
  String get video =>
      pick('WhatsApp video call', 'WhatsApp 視像通話', 'WhatsApp 视频通话');
  String get openChat => pick('Open chat', '開啟對話', '打开聊天');
  String get enable => pick('Allow access', '允許存取', '允许访问');
  String get permission => pick(
    'For one-tap WhatsApp video calls, TapCall needs Contacts permission to find the shortcut and Phone permission to start the call. You can also open the chat and tap the video button yourself.',
    '如要一按即用 WhatsApp 視像通話，TapCall 需要「聯絡人」權限來查找捷徑，以及「電話」權限來撥打電話。你也可以開啟對話，再按視像通話按鈕。',
    '如要一键发起 WhatsApp 视频通话，TapCall 需要“联系人”权限来查找快捷方式，以及“电话”权限来拨打电话。你也可以打开聊天，再点视频通话按钮。',
  );
  String get manual => pick(
    'No direct video shortcut was found for this number. Open the chat and tap the video camera in WhatsApp.',
    '找不到此號碼的視像通話捷徑。請開啟對話，再按 WhatsApp 的視像通話按鈕。',
    '找不到此号码的视频通话快捷方式。请打开聊天，再点 WhatsApp 的视频通话按钮。',
  );
  String get missing => pick(
    'Install and set up WhatsApp to call this person.',
    '請先安裝及設定 WhatsApp。',
    '请先安装并设置 WhatsApp。',
  );
  String get error =>
      pick('Something went wrong. Please try again.', '操作失敗，請重試。', '操作失败，请重试。');
  String get retry => pick('Try again', '重試', '重试');
  String get empty => pick('No contacts yet', '暫未新增聯絡人', '暂未添加联络人');
}
