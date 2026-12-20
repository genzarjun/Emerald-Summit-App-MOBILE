import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../backend/repositories.dart';
import '../backend/service_locator.dart';
import '../models/models.dart';
import '../models/people.dart';
import '../widgets/discipline_effects.dart';
import '../widgets/discipline_intros.dart';
import '../widgets/discipline_vibe.dart';
import '../widgets/duotone_icon.dart';
import '../widgets/eighth_grade_badge.dart';
import '../widgets/expert_card.dart';
import '../widgets/team_card.dart';
import 'session_detail_screen.dart';
import 'session_editor_screen.dart';

/// Opens [discipline]'s page with its portal transition and entrance haptic.
/// [from] is the tapped widget's context; the reveal grows from its center.
void openDiscipline(
  BuildContext context,
  Discipline discipline, {
  BuildContext? from,
}) {
  final vibe = DisciplineVibe.of(discipline);
  final size = MediaQuery.sizeOf(context);
  var origin = Offset(size.width / 2, size.height / 2);
  final box = from?.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    origin = box.localToGlobal(box.size.center(Offset.zero));
  }
  vibe.playEntrance();
  Navigator.of(context).push(
    DisciplinePortalRoute<void>(
      origin: origin,
      color: vibe.background,
      builder: (_) => DisciplineScreen(discipline: discipline),
    ),
  );
}

/// Hero tag shared by a discipline's icon badge on Discover and on its page.
String disciplineHeroTag(String id) => 'discipline-badge-$id';

/// Lists the sessions within one discipline, in that discipline's own look:
/// its colors, animated background and a flowing border around the screen.
/// Its sessions are listed under "Tracks" (a track is a session), grouped by
/// start time, and can be filtered by open seats or time of day. Admins and mentors scoped to this discipline also
/// get controls to create and edit sessions. Disciplines can't be deleted
/// from the app, only from the Supabase dashboard.
class DisciplineScreen extends StatefulWidget {
  const DisciplineScreen({super.key, required this.discipline});
  final Discipline discipline;

  @override
  State<DisciplineScreen> createState() => _DisciplineScreenState();
}

/// The session list filters.
enum _Filter { all, open, morning, afternoon }

/// The page's tabs, like the website's discipline page (no counts).
enum _Tab { tracks, experts, team }

class _DisciplineScreenState extends State<DisciplineScreen>
    with TickerProviderStateMixin {
  late final DisciplineVibe _vibe = DisciplineVibe.of(widget.discipline);

  /// Pours the border in once the portal has opened.
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  /// Fades the session list in; replayed quickly when the filter changes.
  late final AnimationController _list = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  final _scroll = ScrollController();

  /// Whether the discipline's opening is playing over the page.
  bool? _opening;

  /// Room above the title for the discipline's world.
  static const double _worldRoom = 190;
  final _titleShown = ValueNotifier(false);

  _Filter _filter = _Filter.all;
  _Tab _tab = _Tab.tracks;
  double _swipe = 0;

  /// Experts and Team for the other tabs, loaded the first time each opens.
  /// Null while loading.
  List<PublicExpert>? _experts;
  bool _expertsError = false;
  List<TeamProfile>? _team;
  bool _teamError = false;
  bool _expertsAsked = false;
  bool _teamAsked = false;

  void _setTab(_Tab t) {
    if (t == _tab) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = t);
    _list.forward(from: 0);
    if (t == _Tab.experts && !_expertsAsked) _loadExperts();
    if (t == _Tab.team && !_teamAsked) _loadTeam();
  }

  Future<void> _loadExperts() async {
    _expertsAsked = true;
    setState(() => _expertsError = false);
    try {
      final all = await peopleRepository.publicExperts();
      if (!mounted) return;
      final id = widget.discipline.id;
      setState(
        () => _experts = [
          for (final e in all)
            if (e.tracks.any((t) => t.disciplineId == id)) e,
        ],
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _expertsError = true;
        _expertsAsked = false;
      });
    }
  }

  Future<void> _loadTeam() async {
    _teamAsked = true;
    setState(() => _teamError = false);
    try {
      final all = await peopleRepository.publicTeam();
      if (!mounted) return;
      setState(
        () => _team = teamForDiscipline(
          all,
          widget.discipline.id,
          appState.allSessions,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _teamError = true;
        _teamAsked = false;
      });
    }
  }

  /// Organizers: changes the discipline's description (its tagline).
  Future<void> _editDescription(Discipline d) async {
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _TaglineDialog(initial: d.tagline),
    );
    if (saved == null || saved == d.tagline || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await peopleRepository.updateDisciplineTagline(d.id, saved);
      await appState.loadCatalog();
      messenger.showSnackBar(
        const SnackBar(content: Text('Description saved.')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't save the description. Try again."),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _titleShown.value = _scroll.offset > 120);
    Future<void>.delayed(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      _intro.forward();
      _list.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _opening ??= introDue(context, widget.discipline.id, _vibe);
  }

  @override
  void dispose() {
    _intro.dispose();
    _list.dispose();
    _scroll.dispose();
    _titleShown.dispose();
    super.dispose();
  }

  void _setFilter(_Filter f) {
    if (f == _filter) return;
    HapticFeedback.selectionClick();
    setState(() => _filter = f);
    _list.forward(from: 0);
  }

  bool _matches(Session s) {
    return switch (_filter) {
      _Filter.all => true,
      _Filter.open => !s.isFull,
      _Filter.morning => s.startMinutes < 12 * 60,
      _Filter.afternoon => s.startMinutes >= 12 * 60,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _vibe.theme,
      child: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          // Resolve the latest version from the live catalog so session lists
          // and enrolled counts stay fresh after adds/removes/edits; fall back
          // to the one we were handed if it's no longer in the catalog.
          final current = appState.disciplines.firstWhere(
            (d) => d.id == widget.discipline.id,
            orElse: () => widget.discipline,
          );
          final canManage = appState.canManageDiscipline(current.id);
          return _buildPage(context, current, canManage);
        },
      ),
    );
  }

  Widget _buildPage(BuildContext context, Discipline d, bool canManage) {
    final topInset = MediaQuery.paddingOf(context).top;
    final sessions = [...d.sessions]
      ..sort((a, b) {
        final byTime = a.startMinutes.compareTo(b.startMinutes);
        return byTime != 0 ? byTime : a.title.compareTo(b.title);
      });
    final shown = sessions.where(_matches).toList();

    // Group by start time, the way event listings do.
    final groups = <String, List<Session>>{};
    for (final s in shown) {
      groups.putIfAbsent(s.timeLabel.split(' – ').first, () => []).add(s);
    }

    final fade = CurvedAnimation(parent: _list, curve: Curves.easeOutCubic);
    final still = MediaQuery.disableAnimationsOf(context);
    Widget faded(Widget child) =>
        still ? child : FadeTransition(opacity: fade, child: child);

    final slivers = <Widget>[
      if (_tab == _Tab.tracks)
        for (final MapEntry(key: time, value: group) in groups.entries) ...[
          SliverToBoxAdapter(
            child: faded(_TimeHeader(label: time, vibe: _vibe)),
          ),
          for (final s in group)
            SliverToBoxAdapter(
              child: faded(
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: _SessionCard(
                    session: s,
                    discipline: d,
                    vibe: _vibe,
                    canManage: canManage,
                  ),
                ),
              ),
            ),
        ],
    ];

    return Scaffold(
      backgroundColor: _vibe.background,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: ValueListenableBuilder<bool>(
          valueListenable: _titleShown,
          builder: (context, shown, _) => AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: Text(d.name),
          ),
        ),
        flexibleSpace: ValueListenableBuilder<bool>(
          valueListenable: _titleShown,
          builder: (context, shown, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            color: shown
                ? _vibe.background.withValues(alpha: .94)
                : Colors.transparent,
          ),
        ),
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              heroTag: 'fab-new-session',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SessionEditorScreen(discipline: d),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('New track'),
            )
          : null,
      body: Stack(
        children: [
          Positioned.fill(child: AmbientMotif(vibe: _vibe)),
          // The discipline's world above the title. It rises and dims as
          // the page scrolls, like the website's.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + kToolbarHeight + _worldRoom + 10,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scroll,
                builder: (context, child) {
                  final o = _scroll.hasClients ? _scroll.offset : 0.0;
                  return Transform.translate(
                    offset: Offset(0, -o * .55),
                    child: Opacity(
                      opacity: (1 - o / 280).clamp(0.0, 1.0),
                      child: child,
                    ),
                  );
                },
                child: DisciplineWorld(vibe: _vibe),
              ),
            ),
          ),
          CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: _Header(
                  discipline: d,
                  vibe: _vibe,
                  onEdit: appState.isAdmin ? () => _editDescription(d) : null,
                  // The status bar height read above the Scaffold, which
                  // rewrites the insets its body sees.
                  top: topInset + kToolbarHeight + 8 + _worldRoom,
                ),
              ),
              SliverToBoxAdapter(
                child: _TabBar(tab: _tab, vibe: _vibe, onTab: _setTab),
              ),
              if (_tab == _Tab.experts)
                SliverToBoxAdapter(
                  child: faded(
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: ExpertList(
                        experts: _experts,
                        accent: _vibe.accent,
                        error: _expertsError,
                        emptyText: 'Expert profiles coming soon, stay tuned!',
                      ),
                    ),
                  ),
                ),
              if (_tab == _Tab.team)
                SliverToBoxAdapter(
                  child: faded(
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                      child: TeamList(
                        members: _team,
                        accent: _vibe.accent,
                        error: _teamError,
                        emptyText:
                            'The team leading ${d.name} will show up here soon.',
                      ),
                    ),
                  ),
                ),
              if (_tab == _Tab.tracks) ...[
                SliverToBoxAdapter(
                  child: _FilterBar(filter: _filter, onFilter: _setFilter),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TRACKS',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: _vibe.textDim,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.6,
                              ),
                        ),
                        if (appState.isEighthGradeParticipant) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Tracks marked "${EighthGradeBadge.label}" are '
                            'the ones you can participate in. You can spectate '
                            'any of them.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: _vibe.textDim),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (sessions.isEmpty)
                  const SliverToBoxAdapter(
                    child: _EmptyNote('No tracks in this discipline yet.'),
                  )
                else if (shown.isEmpty)
                  const SliverToBoxAdapter(
                    child: _EmptyNote('No tracks match this filter.'),
                  ),
              ],
              ...slivers,
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 96 + MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: FlowingBorder(vibe: _vibe, intro: _intro),
            ),
          ),
          // Swipe back from the left edge (the portal route has no built-in
          // back gesture).
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 24,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _swipe = 0,
              onHorizontalDragUpdate: (e) => _swipe += e.delta.dx,
              onHorizontalDragEnd: (e) {
                if (_swipe > 70 || (e.primaryVelocity ?? 0) > 500) {
                  Navigator.of(context).maybePop();
                }
              },
            ),
          ),
          if (_opening == true)
            Positioned.fill(
              child: DisciplineIntro(
                disciplineId: widget.discipline.id,
                vibe: _vibe,
                onDone: () {
                  if (mounted) setState(() => _opening = false);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.discipline,
    required this.vibe,
    required this.top,
    this.onEdit,
  });
  final Discipline discipline;
  final DisciplineVibe vibe;

  /// Organizers only: opens Edit description.
  final VoidCallback? onEdit;

  /// Space above the badge so it clears the status bar and back button.
  final double top;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = discipline;
    final topics = d.tagline
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .join('  ·  ');

    return Padding(
      padding: EdgeInsets.fromLTRB(24, top, 24, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.name,
            style: theme.textTheme.displaySmall?.copyWith(
              color: vibe.text,
              fontWeight: FontWeight.w800,
              letterSpacing: -.6,
              height: 1.05,
            ),
          ),
          if (topics.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              topics,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: vibe.textDim,
                height: 1.45,
              ),
            ),
          ],
          if (onEdit != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton.icon(
                onPressed: onEdit,
                style: TextButton.styleFrom(
                  foregroundColor: vibe.accent,
                  padding: EdgeInsets.zero,
                ),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit description'),
              ),
            ),
        ],
      ),
    );
  }
}

/// A discipline's mark on a tinted square in its colors. Duotone marks fill
/// their second tone with the palette's second accent.
class DisciplineBadge extends StatelessWidget {
  const DisciplineBadge({
    super.key,
    required this.vibe,
    required this.discipline,
    this.size = 40,
  });
  final DisciplineVibe vibe;
  final Discipline discipline;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Color.lerp(vibe.background, vibe.accent, .18),
        borderRadius: BorderRadius.circular(size * .28),
        border: Border.all(color: vibe.accent.withValues(alpha: .45)),
      ),
      child: switch (vibe.mark) {
        final DuotoneIconData mark => DuotoneIcon(
          mark,
          size: size * .58,
          color: vibe.accent,
          fillColor: vibe.accent2,
          fillOpacity: .4,
        ),
        null => Icon(discipline.icon, size: size * .52, color: vibe.accent),
      },
    );
  }
}

/// A thin bar showing how full a session is.
class _Meter extends StatelessWidget {
  const _Meter({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      // Full width: the card's column hands down loose constraints, which
      // would otherwise shrink the track to the filled part.
      child: SizedBox(
        height: 4,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Positioned.fill(
              child: ColoredBox(color: Colors.white.withValues(alpha: .14)),
            ),
            FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.tab, required this.vibe, required this.onTab});
  final _Tab tab;
  final DisciplineVibe vibe;
  final ValueChanged<_Tab> onTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget item(_Tab t, String label) {
      final on = t == tab;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTab(t),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: on
                    ? vibe.accent.withValues(alpha: .18)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: on ? vibe.accent : vibe.textDim,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: vibe.surface.withValues(alpha: .7),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: .07)),
        ),
        child: Row(
          children: [
            item(_Tab.tracks, 'Tracks'),
            item(_Tab.experts, 'Experts'),
            item(_Tab.team, 'Team'),
          ],
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filter, required this.onFilter});
  final _Filter filter;
  final void Function(_Filter) onFilter;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, bool selected, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
      ),
    );
    return SizedBox(
      height: 60,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
        children: [
          chip('All', filter == _Filter.all, () => onFilter(_Filter.all)),
          chip(
            'Open seats',
            filter == _Filter.open,
            () => onFilter(_Filter.open),
          ),
          chip(
            'Morning',
            filter == _Filter.morning,
            () => onFilter(_Filter.morning),
          ),
          chip(
            'Afternoon',
            filter == _Filter.afternoon,
            () => onFilter(_Filter.afternoon),
          ),
        ],
      ),
    );
  }
}

class _TimeHeader extends StatelessWidget {
  const _TimeHeader({required this.label, required this.vibe});
  final String label;
  final DisciplineVibe vibe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      child: Row(
        children: [
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              color: vibe.accent,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Divider(
              height: 1,
              color: vibe.accent.withValues(alpha: .22),
            ),
          ),
        ],
      ),
    );
  }
}

/// Warm amber for "only a few seats left" and a soft red for full, both
/// readable on every discipline's dark background.
const _lowSeats = Color(0xFFFFB86B);
const _full = Color(0xFFFF8A8A);

class _SessionCard extends StatefulWidget {
  const _SessionCard({
    required this.session,
    required this.discipline,
    required this.vibe,
    required this.canManage,
  });
  final Session session;
  final Discipline discipline;
  final DisciplineVibe vibe;
  final bool canManage;

  @override
  State<_SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends State<_SessionCard> {
  bool _down = false;

  void _open() {
    HapticFeedback.lightImpact();
    // Grows out of the tapped card over the same world, so the background,
    // motif and border carry on while the list swaps for the session.
    openSession(context, widget.session, from: context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.session;
    final vibe = widget.vibe;
    final registered = appState.isRegistered(s.id);
    final filled = s.capacity == 0 ? 1.0 : s.enrolled / s.capacity;
    final low =
        !s.isFull && s.seatsLeft <= (s.capacity * .2).ceil().clamp(3, 1 << 30);

    final clash = appState.clashFor(s);
    final (status, statusColor) = s.isFull
        ? (s.seatsLabel, _full)
        : s.participationClosed
        ? ('${s.seatsLabel} · spectators only', vibe.textDim)
        : low
        ? (s.seatsLabel, _lowSeats)
        : (s.seatsLabel, vibe.textDim);

    return Semantics(
      button: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: _open,
        child: AnimatedScale(
          scale: _down ? .98 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: Opacity(
            opacity: clash != null ? .55 : 1,
            child: Container(
              decoration: BoxDecoration(
                color: vibe.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: registered
                      ? vibe.accent.withValues(alpha: .7)
                      : Colors.white.withValues(alpha: .07),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2, right: 8),
                          child: Text(
                            s.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: vibe.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (registered)
                        Padding(
                          padding: const EdgeInsets.only(top: 3, right: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check, size: 16, color: vibe.accent),
                              const SizedBox(width: 3),
                              Text(
                                'Added',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: vibe.accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (widget.canManage)
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          tooltip: 'Edit track',
                          visualDensity: VisualDensity.compact,
                          color: vibe.textDim,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SessionEditorScreen(
                                discipline: widget.discipline,
                                session: s,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [
                      s.timeLabel,
                      if (s.roomLabel.isNotEmpty) s.roomLabel,
                    ].join('  ·  '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: vibe.textDim,
                    ),
                  ),
                  if (appState.isEighthGradeParticipant &&
                      s.allowEighthGraders) ...[
                    const SizedBox(height: 8),
                    EighthGradeBadge(color: vibe.accent),
                  ],
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Meter(
                      value: filled,
                      color: s.isFull
                          ? _full
                          : low
                          ? _lowSeats
                          : vibe.accent,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    status,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (clash != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      clashNote,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: vibe.textDim,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    );
  }
}

/// The organizer's description editor. Owns its controller so the field can
/// still rebuild while the dialog animates out.
class _TaglineDialog extends StatefulWidget {
  const _TaglineDialog({required this.initial});

  final String initial;

  @override
  State<_TaglineDialog> createState() => _TaglineDialogState();
}

class _TaglineDialogState extends State<_TaglineDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit description'),
      content: TextField(
        controller: _text,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'What this discipline covers',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_text.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
