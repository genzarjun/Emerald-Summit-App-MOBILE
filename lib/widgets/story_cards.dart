import 'package:flutter/material.dart';

import '../models/keynote.dart';
import '../screens/web_story_screen.dart';

// The keynote page's colors (website `src/landing/keynote.css`), the same in
// light and dark.
const _navy = Color(0xFF040C2B);
const _gold = Color(0xFFF9C04C);
const _ink = Color(0xFFF8F5EE);
const _soft = Color(0xFFCFD8E9);
const _mint = Color(0xFF66C89B);
const _mintInk = Color(0xFF02170D);

/// A part of [t], from [from] to [to], eased.
double _part(
  double t,
  double from,
  double to, [
  Curve curve = Curves.easeOutCubic,
]) => curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

/// The keynote speaker's card (website `KeynoteCard.tsx`). The first time it
/// shows, the bridge settles, the portrait rises and the name comes up from
/// behind its own line. [play] holds that back until the card can be seen.
class KeynoteCard extends StatefulWidget {
  const KeynoteCard({
    super.key,
    required this.keynote,
    required this.dateLabel,
    this.play = true,
  });

  final Keynote keynote;
  final String dateLabel;
  final bool play;

  @override
  State<KeynoteCard> createState() => _KeynoteCardState();
}

class _KeynoteCardState extends State<KeynoteCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  void _start() {
    if (!widget.play || _in.value > 0 || _in.isAnimating) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
    } else {
      _in.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(KeynoteCard old) {
    super.didUpdateWidget(old);
    _start();
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  /// Fades in while coming up a little, between [from] and [to].
  Widget _up(double from, double to, Widget child) => AnimatedBuilder(
    animation: _in,
    child: child,
    builder: (context, child) {
      final t = _part(_in.value, from, to);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - t)),
          child: child,
        ),
      );
    },
  );

  void _open(BuildContext from) =>
      openWebStory(context, WebStory.keynote, from: from);

  @override
  Widget build(BuildContext context) {
    final keynote = widget.keynote;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Comes up from behind its own baseline.
        ClipRect(
          child: AnimatedBuilder(
            animation: _in,
            builder: (context, child) => FractionalTranslation(
              translation: Offset(0, 1.05 * (1 - _part(_in.value, .22, .68))),
              child: child,
            ),
            child: Semantics(
              header: true,
              child: Text(
                keynote.speaker,
                style: const TextStyle(
                  color: _ink,
                  fontSize: 42,
                  height: 1.12,
                  letterSpacing: -1.6,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
        if (keynote.known) ...[
          const SizedBox(height: 8),
          _up(
            .42,
            .78,
            Text(
              keynoteRoles.join(', '),
              style: const TextStyle(
                color: _gold,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _up(
            .5,
            .86,
            const Text(
              keynoteAbout,
              style: TextStyle(color: _soft, fontSize: 16, height: 1.45),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _up(
          .56,
          .92,
          Text(
            [widget.dateLabel, ?keynote.time].join(', '),
            style: const TextStyle(
              color: _ink,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        // The page is one speaker's story.
        if (keynote.known) ...[
          const SizedBox(height: 18),
          _up(
            .64,
            1,
            Builder(
              builder: (button) => FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _mint,
                  foregroundColor: _mintInk,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => _open(button),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Text('Meet ${keynote.firstName}')),
                    const SizedBox(width: 8),
                    const Icon(Icons.arrow_forward_rounded, size: 20),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
    final portrait = !keynote.known
        ? null
        : AnimatedBuilder(
            animation: _in,
            builder: (context, child) {
              final t = _part(_in.value, .08, .66);
              return Opacity(
                opacity: _part(_in.value, .08, .3, Curves.easeOut),
                child: FractionalTranslation(
                  translation: Offset(0, .22 * (1 - t)),
                  child: child,
                ),
              );
            },
            child: const _Arch(),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Builder(
        builder: (card) => GestureDetector(
          excludeFromSemantics: true,
          onTap: keynote.known ? () => _open(card) : null,
          child: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: _navy)),
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _in,
                  builder: (context, child) => Transform.scale(
                    scale: 1.18 - .18 * _part(_in.value, 0, 1),
                    child: child,
                  ),
                  child: Image.asset(
                    'assets/images/story/bridge.jpg',
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        _navy.withValues(alpha: .94),
                        _navy.withValues(alpha: .45),
                      ],
                      stops: const [.2, 1],
                    ),
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, box) => box.maxWidth >= 620
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(32, 32, 32, 0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 32),
                                child: words,
                              ),
                            ),
                            if (portrait != null) ...[
                              const SizedBox(width: 32),
                              SizedBox(width: 240, child: portrait),
                            ],
                          ],
                        ),
                      )
                    : Padding(
                        padding: EdgeInsets.fromLTRB(
                          22,
                          26,
                          22,
                          portrait == null ? 26 : 0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            words,
                            if (portrait != null) ...[
                              const SizedBox(height: 26),
                              SizedBox(
                                width: (box.maxWidth * .6).clamp(0, 240),
                                child: portrait,
                              ),
                            ],
                          ],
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

/// The portrait under an arch, with the website's pale ring around it.
class _Arch extends StatelessWidget {
  const _Arch();

  @override
  Widget build(BuildContext context) {
    const round = BorderRadius.vertical(top: Radius.circular(999));
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      decoration: const BoxDecoration(color: _ink, borderRadius: round),
      child: ClipRRect(
        borderRadius: round,
        child: AspectRatio(
          aspectRatio: 824 / 940,
          child: Image.asset(
            keynotePortrait,
            fit: BoxFit.cover,
            semanticLabel: 'Portrait of $keynoteName',
          ),
        ),
      ),
    );
  }
}

/// The way into EAF over the years, a wide tile in Home's Summit '27 section:
/// the school as a plan, which turns into the finished campus as the tile is
/// scrolled up the screen, the way the page itself builds it.
class YearsTile extends StatelessWidget {
  const YearsTile({super.key});

  static const _plan = AssetImage('assets/images/story/years_plan.jpg');
  static const _built = AssetImage('assets/images/story/years_built.jpg');

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final scroll = Scrollable.maybeOf(context)?.position;
    return Builder(
      builder: (card) {
        /// How much of the school is up: none as the card comes in at the
        /// bottom of the screen, all of it just above the middle.
        double built() {
          if (still || scroll == null) return 1;
          final box = card.findRenderObject();
          if (box is! RenderBox || !box.hasSize || !box.attached) return 0;
          final height = MediaQuery.sizeOf(card).height;
          final middle = box.localToGlobal(box.size.center(Offset.zero)).dy;
          return ((height * .86 - middle) / (height * .42)).clamp(0.0, 1.0);
        }

        return Semantics(
          button: true,
          child: Material(
            color: WebStory.years.color,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openWebStory(context, WebStory.years, from: card),
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  children: [
                    const Positioned.fill(
                      child: Image(
                        image: _plan,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                      ),
                    ),
                    Positioned.fill(
                      child: ClipPath(
                        clipper: _BuiltClipper(built, scroll),
                        child: const Image(
                          image: _built,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: CustomPaint(painter: _BuildLine(built, scroll)),
                    ),
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Color(0xF0040F0A), Color(0x00040F0A)],
                            stops: [.08, .72],
                          ),
                        ),
                      ),
                    ),
                    // Large text makes the tile taller.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: (box.maxWidth / 1.9).clamp(164, 320),
                      ),
                      child: const _YearsWords(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _YearsWords extends StatelessWidget {
  const _YearsWords();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 12, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: Alignment.topRight,
          child: ExcludeSemantics(
            child: Text(
              'Map data © OpenStreetMap',
              style: TextStyle(
                color: Colors.white.withValues(alpha: .8),
                fontSize: 10,
                shadows: const [Shadow(blurRadius: 4)],
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    WebStory.years.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      height: 1.15,
                      letterSpacing: -.3,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Walk the campus from 2024 to '27",
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .88),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const DecoratedBox(
              decoration: BoxDecoration(color: _mint, shape: BoxShape.circle),
              child: SizedBox.square(
                dimension: 40,
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: _mintInk,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Where the building has got to: a slanted edge crossing from the left.
double _edge(Size size, double t) =>
    (size.width + size.height * .36) * Curves.easeInOut.transform(t);

class _BuiltClipper extends CustomClipper<Path> {
  _BuiltClipper(this.built, Listenable? scroll) : super(reclip: scroll);

  final double Function() built;

  @override
  Path getClip(Size size) {
    final x = _edge(size, built());
    return Path()
      ..moveTo(0, 0)
      ..lineTo(x - size.height * .36, 0)
      ..lineTo(x, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_BuiltClipper old) => true;
}

/// The bright line at that edge.
class _BuildLine extends CustomPainter {
  _BuildLine(this.built, Listenable? scroll) : super(repaint: scroll);

  final double Function() built;

  @override
  void paint(Canvas canvas, Size size) {
    final t = built();
    if (t <= 0 || t >= 1) return;
    final x = _edge(size, t);
    final top = Offset(x - size.height * .36, 0);
    final bottom = Offset(x, size.height);
    canvas
      ..drawLine(
        top,
        bottom,
        Paint()
          ..color = _mint.withValues(alpha: .7)
          ..strokeWidth = 10
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      )
      ..drawLine(
        top,
        bottom,
        Paint()
          ..color = const Color(0xFFD9FFEC)
          ..strokeWidth = 1.6,
      );
  }

  @override
  bool shouldRepaint(_BuildLine old) => true;
}
