import 'package:material_ui/material_ui.dart';
import 'medications.dart';
import 'contact_tile.dart' show PillIcon;
import 'words.dart';

String checkInLabel(Words w, CheckIn status) => switch (status) {
  CheckIn.taken => w.pick('Taken', '已服藥', '已服药'),
  CheckIn.snoozed => w.pick('Snoozed', '已延後', '已推迟'),
  CheckIn.missed => w.pick('Missed', '未確認', '未确认'),
};

class MedicationAlert extends StatefulWidget {
  const MedicationAlert({
    super.key,
    required this.reminder,
    required this.respond,
  });
  final MedicationReminder reminder;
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

class MedicationChecklist extends StatelessWidget {
  const MedicationChecklist({
    super.key,
    required this.store,
    required this.clock,
    required this.onTaken,
  });
  final Medications store;
  final DateTime Function() clock;
  final ValueChanged<MedicationReminder> onTaken;
  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(w.pick("Today's medications", '今日服藥', '今日服药')),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final now = clock();
            final rows = store.reminders.where((r) => r.enabled);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (rows.isEmpty)
                  Text(w.pick('No reminders today.', '今天沒有提醒。', '今天没有提醒。')),
                for (final r in rows)
                  Card(
                    child: ListTile(
                      minVerticalPadding: 16,
                      title: Text(
                        r.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      subtitle: Text(
                        [
                          TimeOfDay(
                            hour: r.hour,
                            minute: r.minute,
                          ).format(context),
                          if (r.dosageNote.isNotEmpty) r.dosageNote,
                        ].join(' · '),
                      ),
                      trailing: store.taken(r, now)
                          ? Icon(
                              Icons.check_circle,
                              semanticLabel: checkInLabel(w, CheckIn.taken),
                            )
                          : FilledButton(
                              onPressed: () => onTaken(r),
                              child: Text(checkInLabel(w, CheckIn.taken)),
                            ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
