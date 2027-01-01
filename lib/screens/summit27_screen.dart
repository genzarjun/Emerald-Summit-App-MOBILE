import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/keynote.dart';
import '../models/models.dart';
import '../models/people.dart';
import '../theme.dart';
import '../widgets/expert_card.dart';
import '../widgets/home_about_sections.dart';
import '../widgets/story_cards.dart';
import '../widgets/summit_logo.dart';
import '../widgets/team_card.dart';
import 'web_story_screen.dart';

/// The Summit's date, from the backend once it has loaded.
String get _date =>
    formatDayLong(appState.summitStatus.date ?? DateTime(2027, 1, 23));

/// The Summit '27 date line, as the website shows it. The hours come from the
/// day's shared times, and are left out until those load.
String get summit27DateLine => [
  _date,
  ?summitHours(appState.dayBlocks),
  'Emerald High School, Dublin, CA',
].join(' · ');

/// Whether the intro already played since the app started.
bool _introPlayed = false;

/// Opens Summit '27. The first time per launch, an intro plays over the
/// blurred screen behind (website `Summit27Intro.tsx`).
///
/// [tab]: 0 Keynote, 1 Sponsors, 2 Experts, 3 Team.
void openSummit27(BuildContext context, {int tab = 0}) {
  HapticFeedback.selectionClick();
  final still = MediaQuery.disableAnimationsOf(context);
  final intro = !_introPlayed && !still;
  _introPlayed = true;
  Navigator.of(context).push(
    intro
        ? PageRouteBuilder<void>(
            opaque: false,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: const Duration(milliseconds: 220),
            pageBuilder: (_, _, _) =>
                Summit27Screen(intro: true, initialTab: tab),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
          )
        : MaterialPageRoute<void>(
            builder: (_) => Summit27Screen(initialTab: tab),
          ),
  );
}

/// Home's Summit '27 section (the bottom bar is full): a header that opens
/// the page, a tile for each of its four parts, and EAF over the years. The
/// Keynote tile goes straight to the speaker's page.
class Summit27Card extends StatelessWidget {
  const Summit27Card({super.key});

  static const _parts = [
    (Icons.mic_none_rounded, 'Keynote', 'Who opens the day'),
    (Icons.handshake_outlined, 'Sponsors', 'Who makes it happen'),
    (Icons.school_outlined, 'Experts', 'Who gives feedback'),
    (Icons.groups_outlined, 'Team', 'Who runs the Summit'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = dark ? EmeraldTheme.nightHero : EmeraldTheme.deepEmerald;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: base,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => openSummit27(context),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      children: [
                        const SummitLogo(size: 48),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: const Text(
                                  "Summit '27",
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              ListenableBuilder(
                                listenable: appState,
                                builder: (context, _) => Text(
                                  '$_date · Emerald High',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .8),
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (var row = 0; row < 2; row++) ...[
                if (row > 0) const SizedBox(height: 10),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var col = 0; col < 2; col++) ...[
                        if (col > 0) const SizedBox(width: 10),
                        Expanded(
                          child: ListenableBuilder(
                            listenable: appState,
                            builder: (context, _) =>
                                _PartTile(index: row * 2 + col),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const YearsTile(),
            ],
          ),
        ),
      ),
    );
  }
}

class _PartTile extends StatelessWidget {
  const _PartTile({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final (icon, title, line) = Summit27Card._parts[index];
    // Once there is a speaker, the Keynote tile says who and opens their page.
    final keynote = index == 0 ? Keynote.of(appState.dayBlocks) : null;
    return Semantics(
      button: true,
      child: Material(
        color: Colors.white.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          // The page tells one speaker's story, so it opens only for them.
          onTap: () => keynote?.known ?? false
              ? openWebStory(context, WebStory.keynote, from: context)
              : openSummit27(context, tab: index),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: Colors.white, size: 22),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  keynote?.speaker ?? line,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .75),
                    fontSize: 12,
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

/// Summit '27: one big heading with the date line, then Keynote, Sponsors,
/// Experts and Team, with Support EAF under each (website
/// `src/pages/Summit27Page.tsx`).
class Summit27Screen extends StatefulWidget {
  const Summit27Screen({super.key, this.intro = false, this.initialTab = 0});

  /// The section it opens on: 0 Keynote, 1 Sponsors, 2 Experts, 3 Team.
  final int initialTab;

  /// Plays the opening: blur, the logo, the heading rolling in.
  final bool intro;

  @override
  State<Summit27Screen> createState() => _Summit27ScreenState();
}

class _Summit27ScreenState extends State<Summit27Screen>
    with SingleTickerProviderStateMixin {
  static const _tabs = ['Keynote', 'Sponsors', 'Experts', 'Team'];
  late int _tab = widget.initialTab.clamp(0, _tabs.length - 1);

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
    value: widget.intro ? 0 : 1,
  );
  final _logoKey = GlobalKey();

  /// Keeps the page as it is when the intro around it goes, so nothing on it
  /// starts again.
  final _pageKey = GlobalKey();
  Rect? _logoTarget;
  bool _landed = false;

  List<PublicExpert>? _experts;
  bool _expertsError = false;
  List<TeamProfile>? _team;
  bool _teamError = false;

  @override
  void initState() {
    super.initState();
    if (widget.intro) {
      HapticFeedback.mediumImpact();
      _intro.addListener(_onIntroTick);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureLogo();
        _intro.forward();
      });
    }
    _loadExperts();
    _loadTeam();
  }

  void _onIntroTick() {
    // A tap when the logo settles in the middle, and a soft one as it lands.
    if (!_landed && _intro.value >= .42) {
      _landed = true;
      HapticFeedback.lightImpact();
    }
    if (_intro.isCompleted) {
      HapticFeedback.selectionClick();
      _intro.removeListener(_onIntroTick);
    }
  }

  void _measureLogo() {
    final box = _logoKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && mounted) {
      setState(() => _logoTarget = box.localToGlobal(Offset.zero) & box.size);
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Future<void> _loadExperts() async {
    try {
      final list = await peopleRepository.publicExperts();
      if (mounted) setState(() => _experts = list);
    } catch (_) {
      if (mounted) setState(() => _expertsError = true);
    }
  }

  Future<void> _loadTeam() async {
    try {
      final list = await peopleRepository.publicTeam();
      if (mounted) setState(() => _team = list);
    } catch (_) {
      if (mounted) setState(() => _teamError = true);
    }
  }

  Widget _comingSoon(String text) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Coming soon', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// The line under a tab's name, as on the website.
  Widget _lead(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Text(
        text,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.45,
        ),
      ),
    );
  }

  Widget _teamTab() {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    if (_teamError || _team == null) {
      return TeamList(
        members: _team,
        accent: accent,
        error: _teamError,
        emptyText: '',
      );
    }
    final sections = teamSections(_team!, [
      for (final d in appState.disciplines) d.id,
    ], appState.allSessions);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _lead('Meet the students and organizers behind Emerald Summit ’27.'),
        for (final (section, members) in sections) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Text(
              section.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          TeamList(members: members, accent: accent, emptyText: 'Coming soon.'),
        ],
      ],
    );
  }

  Widget _tabBody() => switch (_tab) {
    0 => ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final keynote = Keynote.of(appState.dayBlocks);
        if (keynote == null) {
          return _comingSoon(
            "This year's keynote speaker will be announced soon.",
          );
        }
        // The card's own entrance waits for the intro to clear.
        return AnimatedBuilder(
          animation: _intro,
          builder: (context, _) => KeynoteCard(
            keynote: keynote,
            dateLabel: _date,
            play: _intro.value >= .74,
          ),
        );
      },
    ),
    1 => const SponsorsSection(showTitle: false),
    2 => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _lead(
          'Industry professionals, educators and mentors give their time to '
          'work with students in the tracks. Meet the experts at Emerald '
          'Summit ’27.',
        ),
        ExpertList(
          experts: _experts,
          accent: Theme.of(context).colorScheme.primary,
          error: _expertsError,
          emptyText:
              'Our experts will show up here as they sign up for tracks. '
              'Check back soon.',
        ),
      ],
    ),
    _ => _teamTab(),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = Scaffold(
      key: _pageKey,
      appBar: AppBar(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          0,
          4,
          0,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedBuilder(
                  animation: _intro,
                  builder: (context, _) => _RollingHeading(
                    text: "Summit '27",
                    progress: Interval(
                      .62,
                      1,
                      curve: Curves.easeOut,
                    ).transform(_intro.value),
                    style: theme.textTheme.displaySmall!.copyWith(
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                ListenableBuilder(
                  listenable: appState,
                  builder: (context, _) => Text(
                    summit27DateLine,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                SegmentedButton<int>(
                  segments: [
                    for (var i = 0; i < _tabs.length; i++)
                      ButtonSegment(
                        value: i,
                        // One line always: shrink rather than wrap on
                        // narrow phones or large text.
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_tabs[i], maxLines: 1, softWrap: false),
                        ),
                      ),
                  ],
                  selected: {_tab},
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  onSelectionChanged: (v) {
                    HapticFeedback.selectionClick();
                    setState(() => _tab = v.first);
                  },
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: KeyedSubtree(
              key: ValueKey(_tab),
              child: _tab == 1
                  ? _tabBody()
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _tabBody(),
                    ),
            ),
          ),
          const SizedBox(height: 28),
          AnimatedBuilder(
            animation: _intro,
            builder: (context, child) => Opacity(
              // The logo here stays hidden while the intro's logo flies in.
              opacity: _intro.value >= 1 ? 1 : 0,
              child: child,
            ),
            child: SupportEafSection(logoKey: _logoKey),
          ),
        ],
      ),
    );

    if (!widget.intro) return page;
    return AnimatedBuilder(
      animation: _intro,
      child: page,
      builder: (context, page) {
        final t = _intro.value;
        if (t >= 1) return page!;
        final size = MediaQuery.sizeOf(context);
        final blur =
            Curves.easeOut.transform((t / .2).clamp(0.0, 1.0)) *
            (1 - Curves.easeIn.transform(((t - .7) / .3).clamp(0.0, 1.0)));
        final pageIn = Curves.easeOut.transform(((t - .5) / .25).clamp(0, 1));
        final rise = Curves.easeOutCubic.transform(
          ((t - .12) / .3).clamp(0, 1),
        );
        final fly = Curves.easeInOutCubic.transform(
          ((t - .6) / .32).clamp(0, 1),
        );
        const big = 120.0;
        final center = Rect.fromCenter(
          center: Offset(size.width / 2, size.height * .46),
          width: big,
          height: big,
        );
        final start = center.shift(Offset(0, size.height * .45));
        // The Support EAF logo when it is laid out; otherwise the logo
        // settles beside the heading at the top and fades as the page shows.
        final target =
            _logoTarget ??
            Rect.fromLTWH(
              size.width - 76,
              MediaQuery.paddingOf(context).top + kToolbarHeight + 8,
              52,
              52,
            );
        final logo = Rect.lerp(Rect.lerp(start, center, rise), target, fly)!;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _intro.value = 1,
          child: Stack(
            children: [
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: 22 * blur,
                    sigmaY: 22 * blur,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned.fill(
                child: Opacity(opacity: pageIn, child: page),
              ),
              Positioned.fromRect(
                rect: logo,
                child: Opacity(
                  opacity: _logoTarget == null ? rise * (1 - fly) : rise,
                  // Scaled, not resized: a new size each frame would load the
                  // picture again and leave the circle blank.
                  child: const FittedBox(child: SummitLogo(size: 120)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The heading rolling in letter by letter.
class _RollingHeading extends StatelessWidget {
  const _RollingHeading({
    required this.text,
    required this.progress,
    required this.style,
  });

  final String text;
  final double progress;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (progress >= 1) return Text(text, style: style);
    final chars = text.characters.toList();
    final n = chars.length;
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: ClipRect(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < n; i++)
              Builder(
                builder: (context) {
                  final local = ((progress * (n + 4) - i) / 4).clamp(0.0, 1.0);
                  final e = Curves.easeOutBack.transform(local);
                  return Opacity(
                    opacity: local,
                    child: Transform.translate(
                      offset: Offset(0, (1 - e) * 28),
                      child: Transform.rotate(
                        angle: (1 - e) * math.pi / 14,
                        child: Text(chars[i], style: style),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
