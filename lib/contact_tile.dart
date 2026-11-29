import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'contacts.dart';
import 'words.dart';

extension HomeItemStyle on HomeItem {
  String title(Words w) => switch (this) {
    Person(:final name) => name,
    UtilityItem(action: Utility.time) => w.pick('Time', '時間', '时间'),
    UtilityItem(action: Utility.weather) => w.pick('Weather', '天氣', '天气'),
    UtilityItem(action: Utility.medications) => w.pick(
      'Medications',
      '今日服藥',
      '今日服药',
    ),
    UtilityItem(action: Utility.sos) => 'SOS',
  };

  (IconData, Color) get badge => switch (this) {
    UtilityItem(action: Utility.medications) => (
      Icons.medication_rounded,
      const Color(0xff04775e),
    ),
    Person() => (Icons.videocam_rounded, const Color(0xff087565)),
    UtilityItem(action: Utility.time) => (
      Icons.schedule_rounded,
      const Color(0xff996013),
    ),
    UtilityItem(action: Utility.weather) => (
      Icons.wb_sunny_outlined,
      const Color(0xff2871a4),
    ),
    UtilityItem(action: Utility.sos) => (
      Icons.sos_rounded,
      const Color(0xffdc2626),
    ),
  };
}

class PillIcon extends StatelessWidget {
  const PillIcon({super.key, required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Center(
      child: Transform.rotate(
        angle: -0.65,
        child: Container(
          width: size * .94,
          height: size * .46,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            border: Border.all(color: color, width: size * .055),
            borderRadius: BorderRadius.circular(size),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: .5,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    ),
  );
}

class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, this.color, {super.key, this.size = 42});
  final IconData icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Color.lerp(color, Colors.white, .52)! : color;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? .23 : .10),
        borderRadius: BorderRadius.circular(size * .32),
      ),
      child: Center(
        child: icon == Icons.medication_rounded
            ? PillIcon(size: size * .6, color: ink)
            : Icon(icon, size: size * .54, color: ink),
      ),
    );
  }
}

class HomeActionTile extends StatelessWidget {
  const HomeActionTile({
    super.key,
    required this.item,
    this.weatherReading,
    this.medicationProgress,
    required this.onTap,
  });
  final HomeItem item;
  final String? weatherReading, medicationProgress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final (icon, color) = item.badge;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(26),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    );
    final photo = switch (item) {
      Person(:final photo) => photo,
      _ => null,
    };
    return Semantics(
      button: true,
      child: Material(
        shape: shape,
        color: Theme.of(context).colorScheme.surface,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: .16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                if (photo == null)
                  IconBadge(icon, color, size: 58)
                else
                  ClipOval(
                    child: Image.memory(
                      photo,
                      width: 58,
                      height: 58,
                      fit: BoxFit.cover,
                    ),
                  ),
                const SizedBox(width: 18),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: bounds.maxWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title(w),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (item case UtilityItem(
                              action: Utility.medications,
                            ))
                              Text(medicationProgress ?? '0 / 0'),
                            if (item is Person) Text(w.video),
                            if (item case UtilityItem(action: Utility.weather))
                              if (weatherReading != null) Text(weatherReading!),
                            if (item case UtilityItem(action: Utility.time))
                              const _Clock(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? timer;
  void schedule() {
    final now = DateTime.now();
    timer = Timer(
      Duration(seconds: 60 - now.second, milliseconds: -now.millisecond),
      () {
        setState(() {});
        schedule();
      },
    );
  }

  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.now(), alwaysUse24HourFormat: true),
  );
}
