import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../screens/session_detail_screen.dart';
import 'discipline_effects.dart';
import 'discipline_vibe.dart';

/// A part of the Summit day every student shares, shown as a band across the
/// calendar (website `src/models/summitDay.ts`, from the organizers' Dec 6
/// draft schedule). Change them here when the day is final.
class DayBlock {
  const DayBlock(this.title, this.start, this.end);
  final String title;

  /// Minutes after midnight.
  final int start;
  final int end;
}

const summitDayBlocks = [
  DayBlock('Registration and check-in', 7 * 60 + 30, 8 * 60 + 30),
  DayBlock('Welcome and keynote', 8 * 60 + 30, 9 * 60 + 15),
  DayBlock('Lunch', 12 * 60, 12 * 60 + 45),
  DayBlock('Closing', 15 * 60, 15 * 60 + 30),
];

/// "9:30", no AM/PM (the axis says which).
String clockLabel(int minutes) {
  final h = minutes ~/ 60;
  return '${h % 12 == 0 ? 12 : h % 12}:${(minutes % 60).toString().padLeft(2, '0')}';
}

/// "9 AM" on the hour.
String axisLabel(int minutes) {
  final h = minutes ~/ 60;
  return '${h % 12 == 0 ? 12 : h % 12} ${h >= 12 ? 'PM' : 'AM'}';
}

/// One track placed in a side-by-side lane.
class _Placed {
  _Placed(this.session);
  final Session session;
  int lane = 0;
  int lanes = 1;
}

/// Overlapping tracks sit side by side, each group as wide as it needs.
List<_Placed> _layoutLanes(List<Session> sessions) {
  final sorted = [...sessions]
    ..sort((a, b) {
      final byStart = a.startMinutes.compareTo(b.startMinutes);
      return byStart != 0 ? byStart : b.endMinutes.compareTo(a.endMinutes);
    });
  final placed = <_Placed>[];
  var group = <_Placed>[];
  var groupEnd = -1;
  final laneEnds = <int>[];
  void close() {
    final lanes = laneEnds.length;
    for (final p in group) {
      p.lanes = math.max(lanes, 1);
    }
    group = [];
    laneEnds.clear();
  }

  for (final s in sorted) {
    if (s.startMinutes >= groupEnd && group.isNotEmpty) close();
    final p = _Placed(s);
    var lane = laneEnds.indexWhere((end) => end <= s.startMinutes);
    if (lane == -1) {
      lane = laneEnds.length;
      laneEnds.add(s.endMinutes);
    } else {
      laneEnds[lane] = s.endMinutes;
    }
    p.lane = lane;
    group.add(p);
    placed.add(p);
    groupEnd = math.max(groupEnd, s.endMinutes);
  }
  if (group.isNotEmpty) close();
  return placed;
}

/// The day laid out top to bottom for one discipline at a time (phones),
/// picked from a row of chips, in that discipline's colors with its motif
/// behind. Each track is a block at its time showing its start and name;
/// tapping one opens the track page. The shared parts of the day run across.
/// Website: `src/components/verse/TrackCalendar.tsx`.
class TrackCalendar extends StatefulWidget {
  const TrackCalendar({super.key, required this.disciplines});
  final List<Discipline> disciplines;

  @override
  State<TrackCalendar> createState() => _TrackCalendarState();
}

class _TrackCalendarState extends State<TrackCalendar> {
  String? _pickedId;

  static const _perMinute = 1.7;
  static const _axis = 52.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = widget.disciplines;
    if (list.isEmpty) return const SizedBox.shrink();
    final d = list.firstWhere(
      (x) => x.id == _pickedId,
      orElse: () => list.first,
    );
    final vibe = DisciplineVibe.of(d);

    var first = summitDayBlocks.first.start;
    var last = summitDayBlocks.last.end;
    for (final x in list) {
      for (final s in x.sessions) {
        first = math.min(first, s.startMinutes);
        last = math.max(last, s.endMinutes);
      }
    }
    first = first ~/ 60 * 60;
    last = ((last + 59) ~/ 60) * 60;
    final height = (last - first) * _perMinute;
    double y(int minutes) => (minutes - first) * _perMinute;

    final placed = _layoutLanes(d.sessions);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final x in list)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(x.name),
                    selected: x.id == d.id,
                    showCheckmark: false,
                    selectedColor: DisciplineVibe.of(x).accent
                        .withValues(alpha: .25),
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _pickedId = x.id);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          child: ClipRRect(
            key: ValueKey(d.id),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              color: vibe.background,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DisciplineWorld(vibe: vibe, compact: true),
                  ),
                  Positioned.fill(
                    child: ColoredBox(
                      color: vibe.background.withValues(alpha: .55),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 14, 12, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(
                            left: _axis,
                            bottom: 10,
                          ),
                          child: Text(
                            d.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: vibe.text,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: height,
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final width = box.maxWidth - _axis;
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  for (var m = first; m <= last; m += 60) ...[
                                    Positioned(
                                      left: 0,
                                      width: _axis - 8,
                                      top: y(m) - 7,
                                      child: Text(
                                        axisLabel(m),
                                        textAlign: TextAlign.right,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(color: vibe.textDim),
                                      ),
                                    ),
                                    Positioned(
                                      left: _axis,
                                      right: 0,
                                      top: y(m),
                                      child: Container(
                                        height: 1,
                                        color: Colors.white.withValues(
                                          alpha: .08,
                                        ),
                                      ),
                                    ),
                                  ],
                                  for (final b in summitDayBlocks)
                                    Positioned(
                                      left: _axis,
                                      right: 0,
                                      top: y(b.start),
                                      height: (b.end - b.start) * _perMinute,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: .07,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: .1,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          '${clockLabel(b.start)}  ${b.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(color: vibe.textDim),
                                        ),
                                      ),
                                    ),
                                  for (final p in placed)
                                    Positioned(
                                      left:
                                          _axis + width * p.lane / p.lanes + 2,
                                      width: width / p.lanes - 4,
                                      top: y(p.session.startMinutes) + 1,
                                      height: math.max(
                                        28,
                                        (p.session.endMinutes -
                                                    p.session.startMinutes) *
                                                _perMinute -
                                            2,
                                      ),
                                      child: _Block(
                                        session: p.session,
                                        vibe: vibe,
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.session, required this.vibe});
  final Session session;
  final DisciplineVibe vibe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Color.lerp(vibe.surface, vibe.accent, .18),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          openSession(context, session, from: context);
        },
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: vibe.accent, width: 3)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 5, 6, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                clockLabel(session.startMinutes),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: vibe.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Flexible(
                child: Text(
                  session.title,
                  overflow: TextOverflow.fade,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: vibe.text,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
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
