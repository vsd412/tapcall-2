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
    this.slot,
  });
  final MedicationReminder reminder;
  final CheckIn? state;
  final VoidCallback? tap;
  final int? slot;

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
        : w.pick('Tap to mark taken', '按一下記錄已服藥', '点击记录已服药');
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
          child: Row(
            children: [
              if (slot != null) ...[
                CircleAvatar(
                  radius: 19,
                  child: Text(
                    '$slot',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final details = Column(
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
                    );
                    if (!bounds.hasBoundedHeight) return details;
                    return FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SizedBox(width: bounds.maxWidth, child: details),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
