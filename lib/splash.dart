import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Full-screen monochrome forming-logo splash overlay shown on app launch.
///
/// Mounts [child] immediately underneath so contacts and preferences initialize
/// in parallel with zero extra startup delay, then smoothly dissolves away.
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({
    super.key,
    required this.child,
    this.enabled = true,
  });

  final Widget child;
  final bool enabled;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _done = !widget.enabled;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (widget.enabled) {
      _controller.addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _done = true);
        }
      });
      // Wait until the first Flutter frame is painted and Android's system
      // launch splash has fully cleared, so the entire animation is visible.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (mounted && !_done) _controller.forward();
        });
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;

    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF0B0D10) : const Color(0xFFF5F6F8);
    final fg = dark ? const Color(0xFFFFFFFF) : const Color(0xFF0B0D10);

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;

            // Phase 1 (0.00 - 0.34): Open circular ring sweeps into place.
            final ring = Curves.easeOutCubic.transform(_segment(t, 0.00, 0.34));

            // Phase 2 (0.18 - 0.44): Handset scales & fades in cleanly.
            final handset = Curves.easeOutBack.transform(
              _segment(t, 0.18, 0.44),
            );

            // Phase 3 (0.38 - 0.58): Single sleek fingertip glides in to tap.
            final finger = Curves.easeOutCubic.transform(
              _segment(t, 0.38, 0.58),
            );

            // Phase 4 (0.55 - 0.78): Crisp monochrome tap-ripple + wordmark.
            final ripple = Curves.easeOutQuart.transform(
              _segment(t, 0.55, 0.78),
            );
            final wordmark = Curves.easeOutCubic.transform(
              _segment(t, 0.48, 0.70),
            );

            // Phase 5 (0.78 - 0.90): Brief proud hold on the completed logo.
            // Phase 6 (0.90 - 1.00): Smooth dissolve into Home only after
            // the full forming animation finishes.
            final exit = Curves.easeInCubic.transform(_segment(t, 0.90, 1.00));
            final overlayOpacity = (1.0 - exit).clamp(0.0, 1.0);
            final exitScale = 1.0 + (0.04 * exit);

            return IgnorePointer(
              ignoring: exit > 0.25,
              child: Opacity(
                opacity: overlayOpacity,
                child: ColoredBox(
                  color: bg,
                  child: Center(
                    child: Transform.scale(
                      scale: exitScale,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 152,
                            height: 152,
                            child: CustomPaint(
                              painter: _TapCallLogoPainter(
                                color: fg,
                                background: bg,
                                ringProgress: ring,
                                handsetProgress: handset,
                                fingerProgress: finger,
                                rippleProgress: ripple,
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Opacity(
                            opacity: wordmark.clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, 10 * (1.0 - wordmark)),
                              child: Text(
                                'TapCall',
                                style: TextStyle(
                                  color: fg,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.4,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  static double _segment(double value, double start, double end) {
    if (value <= start) return 0.0;
    if (value >= end) return 1.0;
    return (value - start) / (end - start);
  }
}

/// Vector CustomPainter faithfully animating TapCall Logo Option A:
/// open geometric circular ring + bold stylized handset + single diagonal
/// capsule fingertip with minimalist nail outline + subtle monochrome tap pulse.
class _TapCallLogoPainter extends CustomPainter {
  const _TapCallLogoPainter({
    required this.color,
    required this.background,
    required this.ringProgress,
    required this.handsetProgress,
    required this.fingerProgress,
    required this.rippleProgress,
  });

  final Color color;
  final Color background;
  final double ringProgress;
  final double handsetProgress;
  final double fingerProgress;
  final double rippleProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final center = Offset(size.width / 2, size.height / 2);

    // 1. Subtle monochrome tap-ripple radiating from the fingertip contact point.
    if (rippleProgress > 0.0 && rippleProgress < 1.0) {
      final contact = Offset(
        center.dx + s * 0.055,
        center.dy - s * 0.055,
      );
      final rippleRadius = s * (0.06 + 0.24 * rippleProgress);
      final rippleAlpha = (1.0 - rippleProgress) * 0.32;
      final ripplePaint = Paint()
        ..color = color.withValues(alpha: rippleAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * (0.024 * (1.0 - 0.55 * rippleProgress));
      canvas.drawCircle(contact, rippleRadius, ripplePaint);
    }

    // 2. Open geometric circular ring with clean top-right gap for the finger.
    if (ringProgress > 0.0) {
      final ringRadius = s * 0.385;
      final ringStroke = s * 0.068;
      // Leave an open gap centered around -45 deg (top-right).
      const gapHalf = 0.44; // radians (~25 deg each side)
      const startAngle = -math.pi / 4 + gapHalf;
      const totalSweep = (2 * math.pi) - (gapHalf * 2);

      final ringPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringStroke
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: ringRadius),
        startAngle,
        totalSweep * ringProgress,
        false,
        ringPaint,
      );
    }

    // 3. Bold stylized phone handset in the lower-left interior of the circle.
    if (handsetProgress > 0.0) {
      final clamped = handsetProgress.clamp(0.0, 1.0);
      // Tactile post-tap reaction: crisp enlarge + gentle ringing shake right
      // as the fingertip lands!
      final tapPulse = rippleProgress > 0.0
          ? math.sin(math.min(rippleProgress * 1.8, 1.0) * math.pi)
          : 0.0;
      final tapShake = rippleProgress > 0.0 && rippleProgress < 0.85
          ? math.sin(rippleProgress * math.pi * 6.0) *
                (1.0 - rippleProgress / 0.85) *
                0.15
          : 0.0;
      final scale = (0.72 + (0.28 * handsetProgress)) * (1.0 + 0.13 * tapPulse);
      final handsetCenter = Offset(center.dx - s * 0.05, center.dy + s * 0.05);

      canvas.save();
      canvas.translate(handsetCenter.dx, handsetCenter.dy);
      canvas.scale(scale);
      canvas.rotate(math.pi / 4 + tapShake); // Align + playful ring shake

      final handsetPaint = Paint()
        ..color = color.withValues(alpha: clamped)
        ..style = PaintingStyle.fill;

      // Sculpted classic rounded phone handset silhouette.
      final path = Path()
        ..moveTo(-s * 0.19, -s * 0.055)
        ..cubicTo(
          -s * 0.19,
          -s * 0.125,
          -s * 0.115,
          -s * 0.13,
          -s * 0.088,
          -s * 0.10,
        )
        ..lineTo(-s * 0.065, -s * 0.065)
        ..cubicTo(
          -s * 0.048,
          -s * 0.04,
          -s * 0.052,
          -s * 0.015,
          -s * 0.072,
          0.0,
        )
        ..cubicTo(
          -s * 0.032,
          s * 0.042,
          s * 0.032,
          s * 0.042,
          s * 0.072,
          0.0,
        )
        ..cubicTo(
          s * 0.052,
          -s * 0.015,
          s * 0.048,
          -s * 0.04,
          s * 0.065,
          -s * 0.065,
        )
        ..lineTo(s * 0.088, -s * 0.10)
        ..cubicTo(
          s * 0.115,
          -s * 0.13,
          s * 0.19,
          -s * 0.125,
          s * 0.19,
          -s * 0.055,
        )
        ..cubicTo(
          s * 0.19,
          s * 0.065,
          s * 0.10,
          s * 0.13,
          0.0,
          s * 0.13,
        )
        ..cubicTo(
          -s * 0.10,
          s * 0.13,
          -s * 0.19,
          s * 0.065,
          -s * 0.19,
          -s * 0.055,
        )
        ..close();

      canvas.drawPath(path, handsetPaint);
      canvas.restore();
    }

    // 4. Single sleek capsule fingertip gliding diagonally from top-right to tap.
    if (fingerProgress > 0.0) {
      final slide = (1.0 - fingerProgress) * s * 0.18;
      // Subtle tactile press bounce right as it lands.
      final pressDip = rippleProgress > 0.0
          ? math.sin(math.min(rippleProgress * 2.2, 1.0) * math.pi) * s * 0.014
          : 0.0;

      final anchor = Offset(
        center.dx + s * 0.185 + slide - pressDip,
        center.dy - s * 0.185 - slide + pressDip,
      );

      canvas.save();
      canvas.translate(anchor.dx, anchor.dy);
      canvas.rotate(-math.pi / 4); // Pointing toward bottom-left center

      final fingerLen = s * 0.34;
      final fingerW = s * 0.125;
      final fingerRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: fingerLen,
          height: fingerW,
        ),
        Radius.circular(fingerW / 2),
      );

      // Crisp cutout halo so the finger separates cleanly where it crosses the ring.
      final haloPaint = Paint()
        ..color = background
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.036;
      canvas.drawRRect(fingerRect, haloPaint);

      final fingerPaint = Paint()
        ..color = color.withValues(alpha: fingerProgress.clamp(0.0, 1.0))
        ..style = PaintingStyle.fill;
      canvas.drawRRect(fingerRect, fingerPaint);

      // Minimalist nail detail near the fingertip (left end in rotated space).
      final nailW = fingerW * 0.56;
      final nailLen = fingerW * 0.72;
      final nailRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(-fingerLen / 2 + nailLen * 0.68, 0),
          width: nailLen,
          height: nailW,
        ),
        Radius.circular(nailW / 2),
      );
      final nailStroke = Paint()
        ..color = background.withValues(alpha: fingerProgress.clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.015;
      canvas.drawRRect(nailRect, nailStroke);

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TapCallLogoPainter old) =>
      old.color != color ||
      old.background != background ||
      old.ringProgress != ringProgress ||
      old.handsetProgress != handsetProgress ||
      old.fingerProgress != fingerProgress ||
      old.rippleProgress != rippleProgress;
}
