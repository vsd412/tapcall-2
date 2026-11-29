import 'package:material_ui/material_ui.dart';
import 'board.dart';
import 'words.dart';

class VirtualJoystick extends StatelessWidget {
  const VirtualJoystick({super.key, required this.onAction});
  final ValueChanged<JoystickAction> onAction;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    Widget arrow(JoystickAction action, IconData icon, String label) =>
        IconButton(
          tooltip: label,
          icon: Icon(icon),
          onPressed: () => onAction(action),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Center(
        heightFactor: 1,
        child: Material(
          elevation: 3,
          borderRadius: BorderRadius.circular(24),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              arrow(
                JoystickAction.joyUp,
                Icons.arrow_upward,
                w.pick('Up', '上', '上'),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  arrow(
                    JoystickAction.joyLeft,
                    Icons.arrow_back,
                    w.pick('Previous page', '上一頁', '上一页'),
                  ),
                  FilledButton(
                    onPressed: () => onAction(JoystickAction.joySelect),
                    child: const Text('OK'),
                  ),
                  arrow(
                    JoystickAction.joyRight,
                    Icons.arrow_forward,
                    w.pick('Next page', '下一頁', '下一页'),
                  ),
                ],
              ),
              arrow(
                JoystickAction.joyDown,
                Icons.arrow_downward,
                w.pick('Down', '下', '下'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
