import 'dart:ui';
import 'package:material_ui/material_ui.dart';

/// Unified frosted-glass bottom sheet that keeps a calm blurred glimpse of
/// the underlying screen visible at the top instead of covering everything.
Future<T?> showTapCallSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxHeightFactor = 0.78,
  bool dismissible = true,
  bool showDragHandle = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.22),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = animation.drive(
        CurveTween(
          curve: animation.status == AnimationStatus.reverse
              ? Curves.easeInCubic
              : Curves.easeOutCubic,
        ),
      );
      final theme = Theme.of(ctx);
      return LayoutBuilder(
        builder: (_, constraints) => Stack(
          children: [
            _backdrop(ctx, curved, dismissible),
            Align(
              alignment: Alignment.bottomCenter,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.25),
                  end: Offset.zero,
                ).animate(curved),
                child: FadeTransition(
                  opacity: curved,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 640,
                      maxHeight: constraints.maxHeight * maxHeightFactor,
                    ),
                    child: Material(
                      color: theme.colorScheme.surface,
                      elevation: 6,
                      shadowColor: Colors.black.withValues(alpha: 0.2),
                      shape: RoundedRectangleBorder(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                        side: BorderSide(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showDragHandle)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 12,
                                  bottom: 4,
                                ),
                                child: Container(
                                  width: 40,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.outlineVariant,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            Flexible(child: RepaintBoundary(child: child)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Unified frosted-glass dialog carrying the same calm blurred backdrop across
/// every confirmation and picker dialog in TapCall.
Future<T?> showTapCallDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.24),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curved = animation.drive(
        CurveTween(
          curve: animation.status == AnimationStatus.reverse
              ? Curves.easeInCubic
              : Curves.easeOutCubic,
        ),
      );
      return Stack(
        children: [
          _backdrop(ctx, curved, dismissible),
          FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
              child: RepaintBoundary(child: child),
            ),
          ),
        ],
      );
    },
  );
}

final _sheetBlur = ImageFilter.blur(sigmaX: 4.0, sigmaY: 4.0);

Widget _backdrop(
  BuildContext ctx,
  Animation<double> curved,
  bool dismissible,
) => Positioned.fill(
  child: GestureDetector(
    behavior: HitTestBehavior.translucent,
    onTap: dismissible ? () => Navigator.of(ctx).maybePop() : null,
    child: FadeTransition(opacity: curved, child: const _SheetBackdrop()),
  ),
);

class _SheetBackdrop extends StatelessWidget {
  const _SheetBackdrop();
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.expand();
    }
    return RepaintBoundary(
      child: BackdropFilter(filter: _sheetBlur, child: const SizedBox.expand()),
    );
  }
}

class KeyboardInsetPadding extends StatelessWidget {
  const KeyboardInsetPadding({super.key, required this.child, this.bottom = 0});
  final Widget child;
  final double bottom;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      bottom: MediaQuery.viewInsetsOf(context).bottom + bottom,
    ),
    child: child,
  );
}
