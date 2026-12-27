import 'package:flutter/material.dart';

/// The big buttons on the sign-in screen and in the sign-up questions: a
/// thick bottom edge, and they press down when tapped. The website's are in
/// `src/components/authButton.ts`.
class ChunkyButton extends StatefulWidget {
  /// The green Continue.
  const ChunkyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  }) : icon = null,
       _look = _Look.go;

  /// A white card button (Google, email).
  const ChunkyButton.plain({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  }) : busy = false,
       _look = _Look.plain;

  /// Apple's own colors: black, or white in the dark theme.
  const ChunkyButton.apple({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  }) : busy = false,
       _look = _Look.apple;

  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;

  /// Shows a spinner in place of the label.
  final bool busy;
  final _Look _look;

  static const double height = 58;

  @override
  State<ChunkyButton> createState() => _ChunkyButtonState();
}

enum _Look { go, plain, apple }

class _ChunkyButtonState extends State<ChunkyButton> {
  static const _radius = BorderRadius.all(Radius.circular(16));
  final _states = WidgetStatesController();

  @override
  void initState() {
    super.initState();
    _states.addListener(_pressed);
  }

  bool _down = false;
  void _pressed() {
    final down = _states.value.contains(WidgetState.pressed);
    if (down != _down && mounted) setState(() => _down = down);
  }

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final (face, edge, ink) = switch (widget._look) {
      _Look.go => (
        scheme.primary,
        Color.lerp(scheme.primary, Colors.black, .3)!,
        scheme.onPrimary,
      ),
      _Look.plain => (scheme.surface, scheme.outlineVariant, scheme.onSurface),
      _Look.apple when dark => (
        Colors.white,
        const Color(0xFFA3A3A3),
        Colors.black,
      ),
      _Look.apple => (Colors.black, const Color(0xFF525252), Colors.white),
    };
    final off = widget.onPressed == null;
    return Opacity(
      opacity: off && !widget.busy ? .5 : 1,
      child: SizedBox(
        height: ChunkyButton.height,
        child: Stack(
          children: [
            Positioned.fill(
              top: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(color: edge, borderRadius: _radius),
              ),
            ),
            AnimatedPositioned(
              duration: Duration(milliseconds: _down ? 40 : 110),
              left: 0,
              right: 0,
              top: _down ? 3 : 0,
              bottom: _down ? 1 : 4,
              child: FilledButton(
                statesController: _states,
                onPressed: widget.busy ? null : widget.onPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: face,
                  foregroundColor: ink,
                  disabledBackgroundColor: face,
                  disabledForegroundColor: ink,
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: _radius,
                    side: widget._look == _Look.plain
                        ? BorderSide(color: edge, width: 2)
                        : BorderSide.none,
                  ),
                  textStyle: TextStyle(
                    fontSize: 17,
                    fontWeight: widget._look == _Look.go
                        ? FontWeight.w800
                        : FontWeight.w600,
                  ),
                ),
                child: widget.busy
                    ? SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          color: ink,
                          semanticsLabel: 'One moment',
                        ),
                      )
                    // Large text sizes shrink to fit instead of being cut off.
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.icon != null) ...[
                              ExcludeSemantics(child: widget.icon!),
                              const SizedBox(width: 12),
                            ],
                            Text(widget.label),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
