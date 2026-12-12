import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'caregiver.dart' show deviceTools;
import 'words.dart';

class CareAlerts {
  CareAlerts(this.prefs, this.key, this.people);
  final SharedPreferences prefs;
  final String key;
  final Map<String, String> people;
  List<String> get numbers => (prefs.getStringList('care.$key.numbers') ?? [])
      .where(people.containsKey)
      .toSet()
      .toList();
  bool get live =>
      numbers.isNotEmpty && prefs.getBool('care.$key.live') == true;
  Future<void> select(List<String> selected) async {
    // Changing the audience always requires opting in again.
    await setLive(false);
    if (!await prefs.setStringList(
      'care.$key.numbers',
      selected.toSet().toList(),
    )) {
      throw StateError('Failed to save recipients');
    }
  }

  Future<void> setLive(bool value) async {
    if (value &&
        (numbers.isEmpty ||
            await deviceTools.invokeMethod<bool>('allowSms') != true)) {
      throw StateError('SMS permission required');
    }
    if (!await prefs.setBool('care.$key.live', value)) {
      throw StateError('Failed to save SMS mode');
    }
  }

  Future<String?> dispatch(
    String message, {
    DateTime? deadline,
    DateTime? baseline,
    bool practice = false,
  }) async {
    try {
      return await deviceTools.invokeMethod<String>(
        key == 'checkin' ? 'scheduleCareTimeout' : 'sendCareNotice',
        {
          'numbers': numbers,
          'message': message,
          'live': !practice && live,
          'deadline': deadline?.millisecondsSinceEpoch ?? 0,
          'window': baseline?.millisecondsSinceEpoch ?? 0,
        },
      );
    } on MissingPluginException {
      return null;
    }
  }
}

class CareRecipients extends StatefulWidget {
  const CareRecipients({
    super.key,
    required this.alerts,
    required this.changed,
  });
  final CareAlerts alerts;
  final VoidCallback changed;
  @override
  State<CareRecipients> createState() => _CareRecipientsState();
}

class _CareRecipientsState extends State<CareRecipients> {
  bool busy = false;
  Future<void> save(Future<void> Function() change) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await change();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Words(context).pick(
                'Check SMS permission and recipients.',
                '請檢查短訊權限和收件人。',
                '请检查短信权限和收件人。',
              ),
            ),
          ),
        );
      }
    } finally {
      widget.changed();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), a = widget.alerts;
    final selected = a.numbers;
    return Card(
      child: Column(
        children: [
          ExpansionTile(
            title: Text(w.pick('Caregivers', '照護者', '照护者')),
            subtitle: Text(
              a.people.isEmpty
                  ? w.pick(
                      'Add contacts in Settings first.',
                      '請先在設定新增聯絡人。',
                      '请先在设置添加联系人。',
                    )
                  : selected.isEmpty
                  ? w.pick(
                      'Select one or more contacts',
                      '選擇一位或多位聯絡人',
                      '选择一位或多位联系人',
                    )
                  : selected.map((n) => a.people[n]).join(' · '),
            ),
            children: [
              for (final e in a.people.entries)
                CheckboxListTile(
                  title: Text(e.value),
                  subtitle: Text('+${e.key}'),
                  value: selected.contains(e.key),
                  onChanged: busy
                      ? null
                      : (v) => save(
                          () => a.select(
                            v == true
                                ? [...selected, e.key]
                                : selected.where((n) => n != e.key).toList(),
                          ),
                        ),
                ),
            ],
          ),
          SwitchListTile(
            title: Text(w.pick('Send real SMS', '發送真實短訊', '发送真实短信')),
            subtitle: Text(
              a.live
                  ? w.pick(
                      'Carrier charges may apply.',
                      '可能收取短訊費用。',
                      '可能收取短信费用。',
                    )
                  : w.pick(
                      'Simulation only. No messages sent.',
                      '只作模擬，不會發送短訊。',
                      '仅模拟，不会发送短信。',
                    ),
            ),
            value: a.live,
            onChanged: busy || selected.isEmpty
                ? null
                : (v) => save(() => a.setLive(v)),
          ),
        ],
      ),
    );
  }
}
