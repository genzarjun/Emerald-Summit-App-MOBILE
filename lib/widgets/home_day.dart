import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_navigation.dart';
import '../app_state.dart';
import '../models/models.dart';
import '../models/pacific_time.dart';
import '../screens/discipline_screen.dart';
import '../screens/schedule_screen.dart';
import '../screens/session_detail_screen.dart';
import '../screens/summit27_screen.dart';
import 'discipline_effects.dart';
import 'discipline_vibe.dart';

/// How something is on someone's day, as Home's Up next says it.
String dayKind(DayItem item) {
  final e = item.entry;
  if (e == null) return 'Required';
  if (e.managing) {
    return appState.isAdmin ? 'Managing' : 'Volunteering';
  }
  return switch (e.participationType) {
    ParticipationType.spectator => 'Spectating',
    ParticipationType.expert => 'Expert',
    _ => 'Participating',
  };
}

/// What tapping a part of the day opens: the track's page, or the keynote's tab
/// in Summit '27.
void _openItem(BuildContext context, DayItem item) {
  final entry = item.entry;
  if (entry != null) {
    openSession(context, entry.session, from: context);
  } else if (item.id == 'keynote') {
    openSummit27(context);
  }
}

/// Whether Home shows Up next at [now]: from the day before the Summit
/// (January 22 for Summit '27) on. Never while the Summit date is unset.
bool upNextShownOn(DateTime now) {
  final date = appState.summitStatus.date;
  if (date == null) return false;
  return !now.isBefore(DateTime(date.year, date.month, date.day - 1));
}

/// [AppState.upNext] from the day before the Summit on, so nothing is marked
/// Up next until then.
DayItem? _nextItem() {
  final now = pacificNow();
  return upNextShownOn(now) ? appState.upNext(now) : null;
}

/// Up next, inside the greeting card, for every role (website HomePage):
/// the next track (or the keynote) on the day with its kind, time, place and a time-slot bar.
class HeaderUpNext extends StatefulWidget {
  const HeaderUpNext({super.key});

  @override
  State<HeaderUpNext> createState() => _HeaderUpNextState();
}

class _HeaderUpNextState extends State<HeaderUpNext> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // On Summit day it moves on as tracks start.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        if (!upNextShownOn(pacificNow())) return const SizedBox.shrink();
        final item = _nextItem();
        final hasDay = appState.scheduleEntries.isNotEmpty;
        // Your day below says it is loading, or that it didn't load.
        if (item == null && (appState.dayLoading || appState.dayFailed)) {
          return const SizedBox.shrink();
        }
        const mint = Color(0xFF6EE7B7);
        final label = TextStyle(
          color: mint,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.3,
        );
        final dim = TextStyle(
          color: Colors.white.withValues(alpha: .8),
          fontSize: 13.5,
        );
        const title = TextStyle(
          color: Colors.white,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          height: 1.25,
        );
        Widget body;
        if (item == null) {
          final volunteer = appState.isVolunteer;
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('UP NEXT', style: label),
              const SizedBox(height: 8),
              Text(
                hasDay
                    ? 'That was your last track'
                    : volunteer
                    ? 'No shifts yet'
                    : 'Nothing on your day yet',
                style: title,
              ),
              const SizedBox(height: 4),
              Text(
                hasDay
                    ? 'Every track on your day has started. Thanks for coming '
                          'to the Summit.'
                    : volunteer
                    ? 'An organizer will assign your tracks.'
                    : 'Browse the disciplines to add a track.',
                style: dim,
              ),
            ],
          );
        } else {
          final s = item.entry?.session;
          final starts = {
            for (final b in appState.requiredBlocks) b.startMinutes,
            for (final x in appState.allSessions) x.startMinutes,
          }.toList()..sort();
          final slot = starts.indexOf(item.startMinutes).clamp(0, 1 << 20);
          final place = s == null
              ? item.block!.speaker
              : s.room.trim().isEmpty
              ? s.disciplineName
              : '${s.disciplineName} · ${s.roomLabel}';
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'UP NEXT · ${dayKind(item).toUpperCase()}',
                      style: label,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: mint,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      item.timeLabel.split(' – ').first,
                      style: const TextStyle(
                        color: Color(0xFF0B2E22),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(item.title, style: title),
              if (place.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(place, style: dim),
              ],
              if (starts.length > 1) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    for (var i = 0; i < starts.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: i <= slot
                                ? mint
                                : Colors.white.withValues(alpha: .2),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Time slot ${slot + 1} of ${starts.length}',
                  style: dim.copyWith(fontSize: 12.5),
                ),
              ],
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Material(
            color: Colors.white.withValues(alpha: .14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.white.withValues(alpha: .3)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: item == null
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      _openItem(context, item);
                    },
              child: Padding(padding: const EdgeInsets.all(16), child: body),
            ),
          ),
        );
      },
    );
  }
}

/// Home's Your day: the keynote and each track on the day with its time, the
/// next one
/// marked Up next, then + Add a track (not for volunteers, whose tracks are
/// assigned).
class YourDayCard extends StatelessWidget {
  const YourDayCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final entries = appState.scheduleEntries;
        final next = _nextItem();
        final volunteer = appState.isVolunteer;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // All the room the button leaves goes to the heading.
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Your day',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (entries.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '${entries.length}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => rootTab.value = kScheduleTabIndex,
                    child: const Text('View schedule'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final item in appState.dayItems)
                _DayRow(item: item, next: item.id == next?.id),
              if (appState.dayLoading || appState.dayFailed)
                const DayNotLoaded()
              else if (entries.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 26,
                  ),
                  decoration: BoxDecoration(
                    color: theme.scaffoldBackgroundColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.calendar_month_outlined,
                        color: scheme.primary,
                        size: 30,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        volunteer ? 'No volunteer shifts yet' : 'No tracks yet',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => rootTab.value = volunteer
                            ? kScheduleTabIndex
                            : kDiscoverTabIndex,
                        child: Text(volunteer ? 'My Day' : 'Explore'),
                      ),
                    ],
                  ),
                )
              else if (!volunteer) ...[
                const SizedBox(height: 6),
                const AddTrackButton(),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.item, required this.next});
  final DayItem item;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = item.entry?.session;
    final vibe = s == null
        ? DisciplineVibe.forKey(item.id)
        : DisciplineVibe.forKey(s.disciplineId, name: s.disciplineName);
    final about = s?.disciplineName ?? item.block!.speaker;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openItem(context, item),
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: vibe.accent, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                SizedBox(
                  // Fits "12:45 PM" on one line, at larger text sizes too.
                  width: MediaQuery.textScalerOf(context).scale(78),
                  child: Text(
                    next ? 'Up next' : item.timeLabel.split(' – ').first,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: next ? theme.colorScheme.primary : null,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        about.isEmpty
                            ? dayKind(item)
                            : '${dayKind(item)} · $about',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Home's Disciplines row: one tile per discipline in its colors with its
/// motif moving behind the name and a two-line tagline, two across. A tile
/// opens the discipline; Explore all disciplines opens Explore.
class DisciplinesRow extends StatelessWidget {
  const DisciplinesRow({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final list = appState.disciplines;
        if (list.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Disciplines',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => rootTab.value = kDiscoverTabIndex,
                    child: const Text('Explore all disciplines'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: GridView.count(
                  // Without this the grid adds the screen's safe-area insets
                  // as padding, leaving empty bands above and below it.
                  padding: EdgeInsets.zero,
                  crossAxisCount: MediaQuery.sizeOf(context).width >= 700
                      ? 3
                      : 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: .95,
                  children: [for (final d in list) _DisciplineTile(d)],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DisciplineTile extends StatelessWidget {
  const _DisciplineTile(this.discipline);
  final Discipline discipline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vibe = DisciplineVibe.of(discipline);
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          openDiscipline(context, discipline, from: context);
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: vibe.background)),
              Positioned.fill(
                bottom: 50,
                child: DisciplineWorld(
                  vibe: vibe,
                  compact: true,
                  focus: const Alignment(0, .1),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [.35, .8],
                      colors: [
                        vibe.background.withValues(alpha: 0),
                        vibe.background.withValues(alpha: .95),
                      ],
                    ),
                    border: Border.all(
                      color: vibe.accent.withValues(alpha: .3),
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      discipline.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: vibe.text,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (discipline.tagline.isNotEmpty)
                      Text(
                        discipline.tagline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: vibe.textDim,
                          height: 1.3,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
