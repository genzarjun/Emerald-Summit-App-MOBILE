import 'package:flutter/material.dart';

import '../app_navigation.dart';
import '../app_state.dart';
import '../data/sample_data.dart';
import '../models/models.dart';
import '../models/pacific_time.dart';
import '../widgets/day_summary.dart';
import '../widgets/discipline_vibe.dart';
import '../widgets/exhibit_overlap.dart';
import 'session_detail_screen.dart';
import 'summit27_screen.dart';

/// "My Day" tab: the user's full personal schedule, tracks they're attending
/// (registered) and tracks they're managing (assigned by an organizer), each
/// labeled with their role and drawn in its verse's colors, like the website.
/// The keynote is on everyone's, marked Required, and can't be taken off.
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
          final items = appState.dayItems;
          if (items.isEmpty) {
            return Center(
              child: appState.dayLoading || appState.dayFailed
                  ? const DayNotLoaded()
                  : const _EmptyPlan(),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              // Room at the end for the floating tab bar.
              padding: EdgeInsets.fromLTRB(
                  16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: _timeline(context, items),
            ),
          );
        },
      ),
    );
  }
}

/// The summary line, then each part of the day in time order with the free
/// time between them. On summit day the current and next ones are tagged, and
/// finished ones move into a collapsed "Past" group at the bottom. With no
/// tracks yet, the required parts are followed by how to add one.
List<Widget> _timeline(BuildContext context, List<DayItem> items) {
  final now = pacificNow();
  final date = appState.summitStatus.date;
  final today = date != null && DateUtils.isSameDay(date, now);
  final nowMinutes = now.hour * 60 + now.minute;
  bool ended(DayItem e) => today && e.endMinutes <= nowMinutes;

  final hasTracks = items.any((e) => e.entry != null);
  final upcoming = items.where((e) => !ended(e)).toList();
  final past = items.where(ended).toList();
  final nextIndex = today
      ? upcoming.indexWhere((e) => e.startMinutes > nowMinutes)
      : -1;

  final out = <Widget>[
    if (hasTracks) ...const [DaySummary(), SizedBox(height: 12)],
  ];
  if (hasTracks && upcoming.isEmpty && past.isNotEmpty) {
    out.add(const Padding(
      padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Text("That's the end of your day. Your tracks are under Past."),
    ));
  }
  // A short track can end while a longer one (a team's exhibit) still runs.
  var busyUntil = 0;
  for (var i = 0; i < upcoming.length; i++) {
    final e = upcoming[i];
    if (i > 0) {
      final gap = e.startMinutes - busyUntil;
      out.add(gap >= 15 ? _FreeTime(minutes: gap) : const SizedBox(height: 12));
    }
    if (e.endMinutes > busyUntil) busyUntil = e.endMinutes;
    final live = today && e.startMinutes <= nowMinutes;
    out.add(_DayItemCard(
      item: e,
      tag: live ? 'Now' : i == nextIndex ? 'Next' : null,
    ));
  }
  if (appState.dayLoading || appState.dayFailed) {
    out.add(const DayNotLoaded());
  } else if (!hasTracks) {
    out.add(const _EmptyPlan());
  } else if (upcoming.isNotEmpty) {
    out
      ..add(const SizedBox(height: 16))
      ..add(const AddTrackButton());
  }
  if (past.isNotEmpty) {
    out.add(const SizedBox(height: 16));
    out.add(_PastGroup(items: past));
  }
  return out;
}

/// The card for a track, or for a required part of the day.
class _DayItemCard extends StatelessWidget {
  const _DayItemCard({required this.item, this.tag});
  final DayItem item;
  final String? tag;

  @override
  Widget build(BuildContext context) => switch (item) {
    DayItem(:final entry?) => _ScheduleCard(entry: entry, tag: tag),
    DayItem(:final block) => _RequiredCard(block: block!, tag: tag),
  };
}

/// What has already ended today, collapsed under "Past".
class _PastGroup extends StatelessWidget {
  const _PastGroup({required this.items});
  final List<DayItem> items;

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
          'Past  ·  ${items.length}',
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          for (final e in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Opacity(opacity: .6, child: _DayItemCard(item: e)),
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

/// The Summit's date from the backend, or the built-in one until it loads.
String _eventDate() {
  final date = appState.summitStatus.date;
  return date == null ? SampleData.eventDate : formatDay(date);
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
          '${_eventDate()}  ·  ${SampleData.eventVenue}',
          style: TextStyle(
            color: Colors.white.withValues(alpha: .85),
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

/// In place of "no tracks yet" while the day is loading or didn't load, here
/// and on Home.
class DayNotLoaded extends StatelessWidget {
  const DayNotLoaded({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: appState.dayFailed
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Couldn't load your tracks. Check your connection and try "
                  'again.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: appState.reloadDay,
                  child: const Text('Try again'),
                ),
              ],
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}

class _EmptyPlan extends StatelessWidget {
  const _EmptyPlan();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final volunteer = appState.isVolunteer;
    return Padding(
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
    final session = entry.session;
    final vibe =
        DisciplineVibe.forKey(session.disciplineId, name: session.disciplineName);
    // A track at the same time as their team's exhibit: a note on both.
    final myTeam = appState.exhibitTeamFor(session.id);
    final exhibitNotes = [
      if (!entry.managing)
        for (final t in appState.exhibitsMissedFor(session))
          DuringYourExhibit(team: t),
      if (myTeam != null) WhoIsAway(team: myTeam),
    ];
    return _CardShell(
      vibe: vibe,
      tag: tag,
      time: session.timeLabel,
      chip: entry.roleLabel,
      title: session.title,
      line: '${session.disciplineName} · ${session.roomLabel}',
      onTap: () => openSession(context, session, from: context),
      menu: _CardMenu(entry: entry, accent: vibe.accent),
      below: exhibitNotes.isEmpty
          ? null
          : Theme(data: vibe.theme, child: Column(children: exhibitNotes)),
    );
  }
}

/// A required part of the day (the keynote), in the emerald house style. It
/// has no ⋯ menu: nobody can take it off their day. The keynote opens its tab
/// in Summit '27.
class _RequiredCard extends StatelessWidget {
  const _RequiredCard({required this.block, this.tag});
  final DayBlock block;
  final String? tag;

  @override
  Widget build(BuildContext context) {
    final vibe = DisciplineVibe.forKey(block.id);
    return _CardShell(
      vibe: vibe,
      tag: tag,
      time: block.timeLabel,
      chip: 'Required',
      title: block.title,
      line: block.speaker,
      onTap: block.id == 'keynote' ? () => openSummit27(context) : null,
      below: block.about.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                block.about,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: vibe.textDim),
              ),
            ),
    );
  }
}

/// What every My Day card shares: the colors, the accent edge, and the time,
/// chip, title and one line under it.
class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.vibe,
    required this.time,
    required this.chip,
    required this.title,
    required this.line,
    this.tag,
    this.onTap,
    this.menu,
    this.below,
  });

  final DisciplineVibe vibe;
  final String time;
  final String chip;
  final String title;
  final String line;
  final String? tag;
  final VoidCallback? onTap;
  final Widget? menu;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = vibe.accent;
    final radius = BorderRadius.circular(16);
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
            onTap: onTap,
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
                                      time,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(
                                        color: accent,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    _RoleChip(label: chip, accent: accent),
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
                                  title,
                                  style: theme.textTheme.titleMedium
                                      ?.copyWith(color: vibe.text),
                                ),
                                if (line.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    line,
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(color: vibe.textDim),
                                  ),
                                ],
                                ?below,
                              ],
                            ),
                          ),
                          ?menu,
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
  // Already off (a second tap, or the website): toggling would add it back.
  if (!appState.isRegistered(session.id)) return;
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
    if (!appState.isRegistered(session.id)) return;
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
/// Participating, Spectating, or Expert (or Required), in the verse's accent.
class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.label, required this.accent});
  final String label;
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
        label,
        style: theme.textTheme.labelSmall
            ?.copyWith(color: accent, fontWeight: FontWeight.w600),
      ),
    );
  }
}
