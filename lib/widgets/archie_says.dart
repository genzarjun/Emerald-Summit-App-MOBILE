import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Archie the dragon with a speech bubble. He hops in and breathes, and his
/// words type themselves out. Used by the sign-in screen and the sign-up
/// questions, so the two read as one conversation. The website's version is
/// `src/components/ArchieSays.tsx`.
class ArchieSays extends StatefulWidget {
  const ArchieSays({
    super.key,
    required this.text,
    this.ready = true,
    this.big = false,
  });

  final String text;

  /// False holds the typing back while the words load.
  final bool ready;

  /// Stands him in the middle with the bubble over his head (the first
  /// sign-in screen). Otherwise he is beside it.
  final bool big;

  @override
  State<ArchieSays> createState() => _ArchieSaysState();
}

class _ArchieSaysState extends State<ArchieSays> with TickerProviderStateMixin {
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  )..forward();
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat(reverse: true);
  late final AnimationController _type = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    if (widget.ready) _startTyping();
  }

  @override
  void didUpdateWidget(ArchieSays old) {
    super.didUpdateWidget(old);
    if (widget.ready && !old.ready) _startTyping();
  }

  void _startTyping() {
    _type.duration = Duration(milliseconds: 18 * widget.text.length + 200);
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (mounted) _type.forward();
    });
  }

  @override
  void dispose() {
    _hop.dispose();
    _breathe.dispose();
    _type.dispose();
    super.dispose();
  }

  Widget _archie(bool still) => AnimatedBuilder(
    animation: Listenable.merge([_hop, _breathe]),
    builder: (context, child) {
      if (still) return child!;
      final h = Curves.elasticOut.transform(_hop.value);
      final b = Curves.easeInOut.transform(_breathe.value);
      return Transform.translate(
        offset: Offset(0, (1 - h) * 24 - b * 3),
        child: Transform.scale(
          scale: .85 + .15 * h + b * .02,
          alignment: Alignment.bottomCenter,
          child: child,
        ),
      );
    },
    child: Image.asset(
      'assets/branding/archie.png',
      width: widget.big ? 168 : 104,
      height: widget.big ? 168 : 104,
      semanticLabel: 'Archie',
    ),
  );

  Widget _words(ThemeData theme, bool still) => AnimatedBuilder(
    animation: _type,
    builder: (context, _) {
      final n = still
          ? widget.text.length
          : (widget.text.length * _type.value).round();
      // Lay out the whole text so the bubble doesn't grow as it types; the
      // rest is drawn clear.
      return Text.rich(
        TextSpan(
          style: theme.textTheme.titleMedium?.copyWith(
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
          children: [
            TextSpan(text: widget.text.substring(0, n)),
            TextSpan(
              text: widget.text.substring(n),
              style: const TextStyle(color: Colors.transparent),
            ),
          ],
        ),
        textAlign: widget.big ? TextAlign.center : TextAlign.start,
        semanticsLabel: widget.text,
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final scheme = theme.colorScheme;
    if (widget.big) {
      return Column(
        children: [
          CustomPaint(
            painter: _BubblePainter(
              fill: scheme.surface,
              line: scheme.outlineVariant,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12 + _tail),
              child: _words(theme, still),
            ),
          ),
          _archie(still),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _archie(still),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 30),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomRight: Radius.circular(18),
                bottomLeft: Radius.circular(4),
              ),
              border: Border.all(color: scheme.outlineVariant, width: 2),
            ),
            child: _words(theme, still),
          ),
        ),
      ],
    );
  }
}

/// How far the bubble's tail hangs under it.
const double _tail = 9;

/// A rounded bubble with its tail pointing down at Archie.
class _BubblePainter extends CustomPainter {
  const _BubblePainter({required this.fill, required this.line});

  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromLTRB(1, 1, size.width - 1, size.height - _tail);
    final x = size.width / 2;
    final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(RRect.fromRectAndRadius(box, const Radius.circular(18))),
      Path()
        ..moveTo(x - 10, box.bottom - 1)
        ..lineTo(x, size.height - 1)
        ..lineTo(x + 10, box.bottom - 1)
        ..close(),
    );
    canvas
      ..drawPath(path, Paint()..color = fill)
      ..drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.fill != fill || old.line != line;
}

/// The clock and battery over Archie's plain background. These screens have no
/// app bar to set it, so it would stay as the screen before left it (white,
/// after a dark app bar).
SystemUiOverlayStyle statusBarOver(ThemeData theme) =>
    theme.brightness == Brightness.dark
    ? SystemUiOverlayStyle.light
    : SystemUiOverlayStyle.dark;
