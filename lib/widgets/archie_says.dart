import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Archie the dragon with a speech bubble. He hops in and breathes, and his
/// words type themselves out. Used by the sign-up questions. The website's
/// version is `src/components/ArchieSays.tsx`.
class ArchieSays extends StatefulWidget {
  const ArchieSays({super.key, required this.text, this.ready = true});

  final String text;

  /// False holds the typing back while the words load.
  final bool ready;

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
      width: 104,
      height: 104,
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
        semanticsLabel: widget.text,
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final scheme = theme.colorScheme;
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

/// The clock and battery over Archie's plain background. These screens have no
/// app bar to set it, so it would stay as the screen before left it (white,
/// after a dark app bar).
SystemUiOverlayStyle statusBarOver(ThemeData theme) =>
    theme.brightness == Brightness.dark
    ? SystemUiOverlayStyle.light
    : SystemUiOverlayStyle.dark;
