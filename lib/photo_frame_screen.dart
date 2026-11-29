import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'photo_frame.dart';
import 'words.dart';

class PhotoFrameScreen extends StatefulWidget {
  const PhotoFrameScreen({
    super.key,
    required this.store,
    required this.wake,
    required this.refreshWeather,
    this.weather,
  });
  final PhotoFrameStore store;
  final VoidCallback wake;
  final Future<void> Function() refreshWeather;
  final String? weather;

  @override
  State<PhotoFrameScreen> createState() => _PhotoFrameScreenState();
}

class _PhotoFrameScreenState extends State<PhotoFrameScreen> {
  late final album = widget.store.photos;
  FamilyPhoto? current;
  Timer? clock, slides, weather;
  DateTime now = DateTime.now();

  @override
  void initState() {
    super.initState();
    advance();
    if (album.isNotEmpty) {
      slides = Timer.periodic(
        Duration(seconds: widget.store.slideSeconds),
        (_) => setState(advance),
      );
    }
    tick();
    if (widget.store.showWeather) {
      widget.refreshWeather();
      weather = Timer.periodic(
        const Duration(minutes: 30),
        (_) => widget.refreshWeather(),
      );
    }
  }

  void advance() {
    final start = current == null ? 0 : album.indexOf(current!) + 1;
    current = null;
    for (var i = 0; i < album.length; i++) {
      final candidate = album[(start + i) % album.length];
      if (candidate.available) {
        current = candidate;
        break;
      }
    }
  }

  void tick() {
    now = DateTime.now();
    final elapsed = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
    );
    clock = Timer(const Duration(minutes: 1) - elapsed, () => setState(tick));
  }

  @override
  void dispose() {
    clock?.cancel();
    slides?.cancel();
    weather?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = current;
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    const backdrop = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-.8, -.72),
          radius: 1.75,
          colors: [Color(0xff395c63), Color(0xff1a343f), Color(0xff101b29)],
        ),
      ),
    );
    return Material(
      color: Colors.black,
      child: Semantics(
        button: true,
        hint: Words(context).pick('Return to Home', '返回主畫面', '返回主屏'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.wake,
          child: Stack(
            fit: StackFit.expand,
            children: [
              backdrop,
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 850),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: photo == null
                    ? null
                    : Image.file(
                        File(photo.path),
                        key: ValueKey(photo.id),
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => backdrop,
                      ),
              ),
              if (photo != null)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Color(0xbb000000),
                        Color(0xe8000000),
                      ],
                      stops: [0, .62, 1],
                    ),
                  ),
                ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Align(
                    alignment: photo == null
                        ? Alignment.center
                        : Alignment.bottomLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: photo == null
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.start,
                        children: [
                          Text(
                            time,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 112,
                              height: 1.05,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -4,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatFullDate(now),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                            ),
                          ),
                          if (widget.store.showWeather &&
                              widget.weather != null)
                            Container(
                              margin: const EdgeInsets.only(top: 16),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xff293c44),
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.thermostat,
                                    size: 21,
                                    color: Colors.white,
                                  ),
                                  Text(
                                    widget.weather!,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (photo != null && photo.caption.isNotEmpty)
                            Container(
                              constraints: const BoxConstraints(maxWidth: 350),
                              padding: const EdgeInsets.only(top: 16),
                              child: Text(
                                photo.caption,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                ),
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
        ),
      ),
    );
  }
}
