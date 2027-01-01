import 'dart:math' as math;

import 'models.dart';

/// One track placed on the Summit Schedule, in lanes across the column. The
/// same layout as the website's (`layoutGroups` in `src/models/summitDay.ts`).
class PlacedTrack {
  PlacedTrack(this.session);

  final Session session;

  /// Its first lane, how many it covers, and how many the column has.
  double lane = 0;
  double span = 1;
  int lanes = 1;

  /// A fireside chat lying over an exhibit that runs on behind it.
  bool onTop = false;

  bool _meets(PlacedTrack o) => session.overlaps(o.session);
}

/// Overlapping tracks side by side, each run of them as wide as it needs. One
/// with free lanes to its right covers those too, and a fireside chat also
/// lies over an exhibit going on the whole time.
List<PlacedTrack> _layoutLanes(List<Session> sessions) {
  final sorted = [...sessions]
    ..sort((a, b) {
      final byStart = a.startMinutes.compareTo(b.startMinutes);
      return byStart != 0 ? byStart : b.endMinutes.compareTo(a.endMinutes);
    });
  final out = <PlacedTrack>[];
  var group = <PlacedTrack>[];
  var laneEnds = <int>[];
  var groupEnd = -1;

  void close() {
    final count = laneEnds.length;
    for (final p in group) {
      p.lanes = count;
      var free = count.toDouble();
      for (final o in group) {
        if (o.lane > p.lane && o._meets(p)) free = math.min(free, o.lane);
      }
      p.span = free - p.lane;
    }
    // Only once every span is known, so the exhibit keeps to its own lane.
    for (final p in group.where((p) => p.session.spectateOnly)) {
      var first = 0.0;
      var last = count.toDouble();
      for (final o in group) {
        if (identical(o, p) || o.session.teamExhibit || !o._meets(p)) continue;
        if (o.lane < p.lane) first = math.max(first, o.lane + o.span);
        if (o.lane > p.lane) last = math.min(last, o.lane);
      }
      p.lane = first;
      p.span = last - first;
      p.onTop = group.any(
        (o) =>
            o.session.teamExhibit &&
            o._meets(p) &&
            o.lane < last &&
            first < o.lane + o.span,
      );
    }
    out.addAll(group);
    group = [];
    laneEnds = [];
  }

  for (final s in sorted) {
    if (s.startMinutes >= groupEnd) {
      close();
      groupEnd = s.endMinutes;
    } else {
      groupEnd = math.max(groupEnd, s.endMinutes);
    }
    var lane = laneEnds.indexWhere((end) => end <= s.startMinutes);
    if (lane == -1) {
      lane = laneEnds.length;
      laneEnds.add(s.endMinutes);
    } else {
      laneEnds[lane] = s.endMinutes;
    }
    group.add(PlacedTrack(s)..lane = lane.toDouble());
  }
  close();
  return out;
}

/// The words that put a track in each of a discipline's side-by-side groups:
/// TechVerse's computer science, then engineering. Any other discipline is one
/// group (website `SCHEDULE_GROUPS` in `src/models/trackOrder.ts`).
const _groups = {
  'techverse': [
    ['computer science', 'cyber', 'software', 'coding', 'ai '],
    ['engineering', 'product design', 'cad', 'robot'],
  ],
};

/// [sessions] split into those groups. The longest word found in a title
/// decides, and a title with none of them joins the last.
List<List<Session>> scheduleGroups(
  String disciplineId,
  List<Session> sessions,
) {
  final groups = _groups[disciplineId.toLowerCase()];
  if (groups == null) return [sessions];
  int groupOf(Session s) {
    final title =
        ' ${s.title.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), ' ')} ';
    var best = groups.length - 1;
    var longest = 0;
    for (final (i, words) in groups.indexed) {
      for (final w in words) {
        if (w.length > longest && title.contains(' $w')) {
          best = i;
          longest = w.length;
        }
      }
    }
    return best;
  }

  final byGroup = [for (final _ in groups) <Session>[]];
  for (final s in sessions) {
    byGroup[groupOf(s)].add(s);
  }
  return byGroup;
}

/// One discipline's day: each group keeps its own lanes, side by side.
List<PlacedTrack> layoutSchedule(String disciplineId, List<Session> sessions) {
  final placed = [
    for (final g in scheduleGroups(disciplineId, sessions)) _layoutLanes(g),
  ];
  final widths = [
    for (final g in placed) g.fold(0, (w, p) => math.max(w, p.lanes)),
  ];
  final lanes = widths.fold(0, (sum, w) => sum + w);
  var before = 0;
  for (final (i, group) in placed.indexed) {
    for (final p in group) {
      // A part of the day with fewer tracks at once still fills the width.
      final scale = widths[i] / p.lanes;
      p
        ..lane = before + p.lane * scale
        ..span = p.span * scale
        ..lanes = lanes;
    }
    before += widths[i];
  }
  return [for (final g in placed) ...g];
}
