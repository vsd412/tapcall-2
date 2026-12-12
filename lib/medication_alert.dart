import 'package:material_ui/material_ui.dart';
import 'medications.dart';
import 'contact_tile.dart' show PillIcon;
import 'words.dart';

String checkInLabel(Words w, CheckIn status) => switch (status) {
  CheckIn.taken => w.pick('Taken', '已服藥', '已服药'),
  CheckIn.snoozed => w.pick('Snoozed', '已延後', '已推迟'),
  CheckIn.skipped => w.pick('Skipped', '已跳過', '已跳过'),
  CheckIn.missed => w.pick('Missed', '未確認', '未确认'),
};

class MedicationAlert extends StatefulWidget {
  const MedicationAlert({
    super.key,
    required this.reminder,
    this.live = false,
    required this.respond,
  });
  final MedicationReminder reminder;
  final bool live;
  final Future<void> Function(CheckIn) respond;
  @override
  State<MedicationAlert> createState() => MedicationAlertState();
}

class MedicationAlertState extends State<MedicationAlert> {
  bool saving = false;
  Future<void> choose(CheckIn status) async {
    if (saving || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => saving = true);
    try {
      await widget.respond(status);
      if (mounted) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(Words(context).error)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reminder, w = Words(context);
    final text = Theme.of(context).textTheme;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const PillIcon(size: 76, color: Color(0xff368e78)),
                    Text(
                      TimeOfDay(hour: r.hour, minute: r.minute).format(context),
                      textAlign: TextAlign.center,
                      style: text.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      r.name,
                      textAlign: TextAlign.center,
                      style: text.displaySmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (r.dosageNote.isNotEmpty)
                      Text(
                        r.dosageNote,
                        textAlign: TextAlign.center,
                        style: text.headlineSmall,
                      ),
                    const SizedBox(height: 32),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff006855),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(80),
                        textStyle: text.headlineMedium,
                      ),
                      onPressed: saving ? null : () => choose(CheckIn.taken),
                      child: Text(checkInLabel(w, CheckIn.taken)),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(72),
                        textStyle: text.titleLarge,
                      ),
                      onPressed: saving ? null : () => choose(CheckIn.snoozed),
                      child: Text(
                        w.pick('Remind me in 10 min', '10分鐘後再提醒', '10分钟后再提醒'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(60),
                        textStyle: text.titleLarge,
                      ),
                      onPressed: saving ? null : () => choose(CheckIn.skipped),
                      child: Text(w.pick('Skip this dose', '跳過本次', '跳过本次')),
                    ),
                    if (widget.live)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          w.pick(
                            'Skipping sends an SMS to your caregivers.',
                            '跳過會發送短訊給照護者。',
                            '跳过会发送短信给照护者。',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
