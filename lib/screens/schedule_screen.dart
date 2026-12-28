import 'package:flutter/material.dart';

import '../app_navigation.dart';
import '../app_state.dart';
import '../data/sample_data.dart';
import '../models/models.dart';
import '../widgets/day_summary.dart';
import '../widgets/discipline_vibe.dart';
import '../widgets/exhibit_overlap.dart';
import 'session_detail_screen.dart';

/// "My Day" tab: the user's full personal schedule, tracks they're attending
/// (registered) and tracks they're managing (assigned by an organizer), each
/// labeled with their role and drawn in its verse's colors, like the website.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  @override
  void initState() {
    super.initState();
    // Refresh both halves of the schedule (registrations + assignments) when the
    // tab first opens, so an admin's just-made assignment shows up here too.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    await appState.loadSchedule();
    await appState.loadMyAssignments();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Day'),
        bottom: const _EventBanner(),
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final entries = appState.scheduleEntries;
          if (entries.isEmpty) return const _EmptyPlan();
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              // Room at the end for the floating tab bar.
              padding: EdgeInsets.fromLTRB(
                  16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: _timeline(context, entries),
            ),
          );
        },
      ),
    );
  }
}

/// The summary line, then each session in time order with the free time
/// between them. On summit day the current and next sessions are tagged, and
/// finished ones move into a collapsed "Past" group at the bottom.
List<Widget> _timeline(BuildContext context, List<ScheduleEntry> entries) {
  final now = DateTime.now();
  final date = appState.summitStatus.date;
  final today = date != null && DateUtils.isSameDay(date, now);
  final nowMinutes = now.hour * 60 + now.minute;
  bool ended(ScheduleEntry e) => today && e.session.endMinutes <= nowMinutes;

  final upcoming = entries.where((e) => !ended(e)).toList();
  final past = entries.where(ended).toList();
  final nextIndex = today
      ? upcoming.indexWhere((e) => e.session.startMinutes > nowMinutes)
      : -1;

  final out = <Widget>[const DaySummary(), const SizedBox(height: 12)];
  if (upcoming.isEmpty && past.isNotEmpty) {
    out.add(const Padding(
      padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Text("That's the end of your day. Your tracks are under Past."),
    ));
  }
  // A short track can end while a longer one (a team's exhibit) still runs.
  var busyUntil = 0;
  for (var i = 0; i < upcoming.length; i++) {
    final s = upcoming[i].session;
    if (i > 0) {
      final gap = s.startMinutes - busyUntil;
      out.add(gap >= 15 ? _FreeTime(minutes: gap) : const SizedBox(height: 12));
    }
    if (s.endMinutes > busyUntil) busyUntil = s.endMinutes;
    final live = today && s.startMinutes <= nowMinutes;
    out.add(_ScheduleCard(
      entry: upcoming[i],
      tag: live ? 'Now' : i == nextIndex ? 'Next' : null,
    ));
  }
  if (upcoming.isNotEmpty) {
    out
      ..add(const SizedBox(height: 16))
      ..add(const AddTrackButton());
  }
  if (past.isNotEmpty) {
    out.add(const SizedBox(height: 16));
    out.add(_PastGroup(entries: past));
  }
  return out;
}

/// Sessions that have already ended today, collapsed under "Past".
class _PastGroup extends StatelessWidget {
  const _PastGroup({required this.entries});
  final List<ScheduleEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      // No divider lines above and below the expanded group.
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
        childrenPadding: EdgeInsets.zero,
        title: Text(
          'Past  ·  ${entries.length}',
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Opacity(opacity: .6, child: _ScheduleCard(entry: e)),
            ),
        ],
      ),
    );
  }
}

/// A quiet divider between two sessions saying how long the break is.
class _FreeTime extends StatelessWidget {
  const _FreeTime({required this.minutes});
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 4, 10),
      child: Row(
        children: [
          Icon(Icons.coffee_outlined, size: 16, color: color),
          const SizedBox(width: 8),
          Text(
            '${formatMinutes(minutes)} free',
            style: theme.textTheme.labelMedium?.copyWith(color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Divider(height: 1, color: theme.colorScheme.outlineVariant),
          ),
        ],
      ),
    );
  }
}

class _EventBanner extends StatelessWidget implements PreferredSizeWidget {
  const _EventBanner();

  @override
  Size get preferredSize => const Size.fromHeight(28);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '${SampleData.eventDate}  ·  ${SampleData.eventVenue}',
          style: TextStyle(
            color: Colors.white.withValues(alpha: .85),
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _EmptyPlan extends StatelessWidget {
  const _EmptyPlan();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final volunteer = appState.isVolunteer;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_available,
                size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('No tracks on your schedule yet.',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              volunteer
                  ? 'Your tracks will appear here when an organizer assigns '
                      'them.'
                  : 'Explore the disciplines to find tracks and add them to '
                      'your day.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => rootTab.value = kDiscoverTabIndex,
              icon: const Icon(Icons.explore),
              label: const Text('Explore'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The full-width dashed "+ Add a track" button under the last card on My Day
/// (and Home's Your day). It opens the Explore tab.
class AddTrackButton extends StatelessWidget {
  const AddTrackButton({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return CustomPaint(
      painter: _DashedBorderPainter(color: color.withValues(alpha: .45)),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(context).popUntil((r) => r.isFirst);
            rootTab.value = kDiscoverTabIndex;
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add, color: color),
                const SizedBox(width: 8),
                Text(
                  'Add a track',
                  style: TextStyle(
                    color: color,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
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

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    ).deflate(1);
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}

/// One track on My Day, in its verse's own colors (the canvas its Explore
/// card and page use), with a glow of its first flow color, an accent edge,
/// and a ⋯ menu holding Open track and Remove from my day.
class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({required this.entry, this.tag});
  final ScheduleEntry entry;

  /// "Now" or "Next" on summit day; null otherwise.
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = entry.session;
    final vibe =
        DisciplineVibe.forKey(session.disciplineId, name: session.disciplineName);
    final accent = vibe.accent;
    final radius = BorderRadius.circular(16);
    // A track at the same time as their team's exhibit: a note on both.
    final myTeam = appState.exhibitTeamFor(session.id);
    final exhibitNotes = [
      if (!entry.managing)
        for (final t in appState.exhibitsMissedFor(session))
          DuringYourExhibit(team: t),
      if (myTeam != null) WhoIsAway(team: myTeam),
    ];
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: vibe.background,
        gradient: RadialGradient(
          center: Alignment.topLeft,
          radius: 1.6,
          colors: [
            Color.alphaBlend(
                vibe.flowColors.first.withValues(alpha: .22), vibe.background),
            vibe.background,
          ],
          stops: const [0, .6],
        ),
        border: Border.all(
          color: tag != null ? accent : accent.withValues(alpha: .4),
          width: tag != null ? 1.5 : 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => openSession(context, session, from: context),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 4, color: accent),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      session.timeLabel,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                        color: accent,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    _RoleChip(entry: entry, accent: accent),
                                    if (tag != null)
                                      Text(
                                        tag!,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                          color: accent,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  session.title,
                                  style: theme.textTheme.titleMedium
                                      ?.copyWith(color: vibe.text),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${session.disciplineName} · ${session.roomLabel}',
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: vibe.textDim),
                                ),
                                if (exhibitNotes.isNotEmpty)
                                  Theme(
                                    data: vibe.theme,
                                    child: Column(children: exhibitNotes),
                                  ),
                              ],
                            ),
                          ),
                          _CardMenu(entry: entry, accent: accent),
                        ],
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
  }
}

/// The ⋯ chip on a My Day card: Open track, and Remove from my day (red)
/// unless an organizer assigned the track (Managing).
class _CardMenu extends StatelessWidget {
  const _CardMenu({required this.entry, required this.accent});
  final ScheduleEntry entry;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return PopupMenuButton<String>(
      tooltip: 'More options for ${entry.session.title}',
      padding: EdgeInsets.zero,
      onSelected: (v) {
        if (v == 'open') {
          openSession(context, entry.session, from: context);
        } else {
          confirmRemoveFromDay(context, entry.session);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'open',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.arrow_forward),
            title: Text('Open track'),
          ),
        ),
        if (!entry.managing)
          PopupMenuItem(
            value: 'remove',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.remove, color: error),
              title: Text('Remove from my day', style: TextStyle(color: error)),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: accent.withValues(alpha: .14),
          border: Border.all(color: accent.withValues(alpha: .35)),
        ),
        child: Icon(Icons.more_horiz, color: accent, size: 20),
      ),
    );
  }
}

/// Asks "Remove from your day?" and removes [session] on a yes. A team owner
/// with teammates is sent to the track page to pick a new owner first.
Future<void> confirmRemoveFromDay(BuildContext context, Session session) async {
  final messenger = ScaffoldMessenger.of(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Remove from your day?'),
      content: Text(
        '"${session.title}" will come off your schedule. You can add it again '
        'later if seats are left.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep it'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(ctx).colorScheme.error,
            foregroundColor: Theme.of(ctx).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  try {
    if (appState.participationOf(session.id) == ParticipationType.participant) {
      final project = await appState.myProject(session);
      if (project != null && project.mustHandOff) {
        messenger.showSnackBar(const SnackBar(
          content: Text('You own this team. Choose a teammate to take over '
              'before you leave.'),
        ));
        if (context.mounted) openSession(context, session, from: context);
        return;
      }
    }
    final result = await appState.toggle(session);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(result.outcome == AddOutcome.removed
            ? 'Removed "${session.title}" from your day'
            : result.message ?? 'Updated your day'),
      ));
  } catch (_) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text(
            "Couldn't update your day. Check your connection and try again."),
      ));
  }
}

/// A small pill showing the user's role in a scheduled track: Managing,
/// Participating, Spectating, or Expert, in the verse's accent.
class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.entry, required this.accent});
  final ScheduleEntry entry;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        entry.roleLabel,
        style: theme.textTheme.labelSmall
            ?.copyWith(color: accent, fontWeight: FontWeight.w600),
      ),
    );
  }
}
