import 'package:material_ui/material_ui.dart';
import 'medications.dart';
import 'medication_alert.dart';
import 'words.dart';

class MedicationCard extends StatelessWidget {
  const MedicationCard({
    super.key,
    required this.reminder,
    required this.state,
    required this.tap,
  });
  final MedicationReminder reminder;
  final CheckIn? state;
  final VoidCallback? tap;

  @override
  Widget build(BuildContext context) {
    final w = Words(context), theme = Theme.of(context);
    final done = state != null;
    final dose = reminder.dosageNote.isEmpty
        ? w.pick('Dose not entered', '未填用量', '未填用量')
        : RegExp(r'^\d').hasMatch(reminder.dosageNote)
        ? w.pick(
            reminder.dosageNote,
            '每次 ${reminder.dosageNote}',
            '每次 ${reminder.dosageNote}',
          )
        : reminder.dosageNote;
    final label = done
        ? checkInLabel(w, state!)
        : w.pick('Tap to mark taken', '服藥後點此確認', '服药后点此确认');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: done ? null : tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reminder.name,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${reminder.clock} · $dose',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    state == CheckIn.skipped
                        ? Icons.skip_next
                        : done
                        ? Icons.check_circle
                        : Icons.touch_app_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
