import 'package:material_ui/material_ui.dart';
import 'contacts.dart';
import 'words.dart';

Widget clipAvatar(AvatarShape shape, double size, Widget child) =>
    shape == AvatarShape.circle
    ? ClipOval(child: child)
    : ClipRRect(borderRadius: BorderRadius.circular(size * .22), child: child);

class AvatarShapeSelector extends StatelessWidget {
  const AvatarShapeSelector(this.shape, this.onChanged, {super.key});
  final AvatarShape shape;
  final ValueChanged<AvatarShape>? onChanged;

  Widget _icon(BuildContext context, AvatarShape value) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      shape: value == AvatarShape.circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: value == AvatarShape.circle
          ? null
          : BorderRadius.circular(5),
      border: Border.all(
        color:
            IconTheme.of(context).color ??
            Theme.of(context).colorScheme.onSurface,
        width: 2.2,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return SegmentedButton<AvatarShape>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: AvatarShape.circle,
          icon: Builder(builder: (c) => _icon(c, AvatarShape.circle)),
          tooltip: w.pick('Round', '圓形', '圆形'),
        ),
        ButtonSegment(
          value: AvatarShape.roundedSquare,
          icon: Builder(builder: (c) => _icon(c, AvatarShape.roundedSquare)),
          tooltip: w.pick('Rounded square', '圓角方形', '圆角方形'),
        ),
      ],
      selected: {shape},
      onSelectionChanged: onChanged == null
          ? null
          : (s) => onChanged!(s.single),
    );
  }
}
