import 'voice_profiles.dart';
import 'dart:async';
import 'dart:math' as math;
import 'avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'contacts.dart';
import 'words.dart';
import 'weather.dart';

IconData _skyIcon(Sky? sky) => switch (sky) {
  Sky.storm => Icons.thunderstorm_outlined,
  Sky.snow || Sky.ice => Icons.ac_unit_rounded,
  Sky.fog || Sky.haze => Icons.foggy,
  Sky.windy => Icons.air_rounded,
  Sky.humid => Icons.water_drop_outlined,
  Sky.partlyCloudy || Sky.cloudy || Sky.overcast => Icons.cloud_outlined,
  Sky.sunny || Sky.mostlyClear || Sky.clear => Icons.wb_sunny_outlined,
  final Sky condition when condition.wet => Icons.umbrella_outlined,
  _ => Icons.thermostat_rounded,
};

extension HomeItemStyle on HomeItem {
  String title(Words w) => switch (this) {
    UtilityItem(action: Utility.voiceAssistant, :final profileId) =>
      findVoiceProfile(profileId)?.name ??
          w.pick('Voice Assistant', '語音助手', '语音助手'),
    Person(:final name) => name,
    UtilityItem(action: Utility.timeWeather) => w.pick(
      'Time & Weather',
      '時間與天氣',
      '时间与天气',
    ),
    UtilityItem(action: Utility.time) => w.pick('Time', '時間', '时间'),
    UtilityItem(action: Utility.weather) => w.pick('Weather', '天氣', '天气'),
    UtilityItem(action: Utility.sos) => 'SOS',
  };

  (IconData, Color) get badge => switch (this) {
    UtilityItem(action: Utility.voiceAssistant) => (
      Icons.mic_none_rounded,
      const Color(0xff51488b),
    ),
    Person() => (Icons.videocam_rounded, const Color(0xff087565)),
    UtilityItem(action: Utility.time) => (
      Icons.schedule_rounded,
      const Color(0xff996013),
    ),
    UtilityItem(action: Utility.weather || Utility.timeWeather) => (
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
    this.sky,
    this.activeStatus,
    required this.onTap,
  });
  final HomeItem item;
  final String? activeStatus;
  final String? weatherReading;
  final Sky? sky;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final (defaultIcon, color) = item.badge;
    final icon = switch (item) {
      UtilityItem(action: Utility.weather || Utility.timeWeather) => _skyIcon(
        sky,
      ),
      _ => defaultIcon,
    };
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(26),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    );
    final profile = item is UtilityItem
        ? findVoiceProfile((item as UtilityItem).profileId)
        : null;
    final photo = switch (item) {
      Person(:final photo) => photo,
      _ => null,
    };
    return Semantics(
      button: true,
      child: Material(
        shape: shape,
        color: activeStatus == null
            ? Theme.of(context).colorScheme.surface
            : Theme.of(context).colorScheme.secondaryContainer,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: .16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, bounds) {
              final wTile = bounds.maxWidth;
              final hTile = bounds.hasBoundedHeight ? bounds.maxHeight : 78.0;
              final limit = math.max(0.0, math.min(hTile - 20, wTile * .42));
              final avatarShape = item is Person
                  ? (item as Person).avatarShape
                  : profile?.avatarShape ?? AvatarShape.circle;
              final size = math
                  .sqrt(
                    .25 *
                        wTile *
                        hTile /
                        (avatarShape == AvatarShape.circle ? math.pi / 4 : 1),
                  )
                  .clamp(math.min(58.0, limit), limit)
                  .toDouble();
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    if (profile != null)
                      VoiceProfileAvatar(profile, size: size)
                    else if (photo == null)
                      IconBadge(icon, color, size: 58)
                    else
                      clipAvatar(
                        avatarShape,
                        size,
                        Image.memory(
                          photo,
                          gaplessPlayback: true,
                          cacheWidth:
                              (size * MediaQuery.devicePixelRatioOf(context))
                                  .round()
                                  .clamp(64, 512),
                          width: size,
                          height: size,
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
                                if (activeStatus != null)
                                  Text(activeStatus!)
                                else if (profile != null)
                                  Text(
                                    w.pick('AI Assistant', 'AI 助手', 'AI 助手'),
                                  ),
                                if (item is Person) Text(w.video),
                                if (item case UtilityItem(
                                  action: Utility.time || Utility.timeWeather,
                                ))
                                  const _Clock(),
                                if (item case UtilityItem(
                                  action: Utility.weather ||
                                      Utility.timeWeather,
                                ))
                                  if (weatherReading != null)
                                    Text(
                                      weatherReading!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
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
