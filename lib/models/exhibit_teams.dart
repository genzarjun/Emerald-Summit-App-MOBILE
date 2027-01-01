import 'models.dart';

// Exhibiting as a team in TechVerse ([Session.teamExhibit]). Someone there
// with a team can add another track at the same time, since a teammate can
// stay at the exhibit. It is the only time conflict a person can override;
// exhibiting solo, the conflict stands. register_for_session enforces it, and
// the bell notes come from the database (supabase/team_exhibit_overlap.sql).
// The words match the website's src/models/exhibitTeams.ts.

/// A stretch of time in minutes of the day: 570 to 630 is 9:30 to 10:30 AM.
typedef Span = ({int start, int end});

/// One person on an exhibit's team, and when another track takes them away.
class ExhibitMember {
  const ExhibitMember({
    required this.name,
    this.isMe = false,
    this.away = const [],
  });

  final String name;
  final bool isMe;
  final List<Span> away;
}

/// The signed-in person's team at one exhibit (`my_exhibit_teams`).
class ExhibitTeam {
  const ExhibitTeam({
    required this.sessionId,
    required this.title,
    required this.projectName,
    this.teamCode,
    this.members = const [],
    this.gaps = const [],
  });

  final String sessionId;
  final String title;
  final String projectName;
  final String? teamCode;

  /// Everyone on the team, the signed-in person first.
  final List<ExhibitMember> members;

  /// When nobody on the team is at the exhibit.
  final List<Span> gaps;

  List<String> get teammates => [
    for (final m in members)
      if (!m.isMe) m.name,
  ];

  /// Reads `my_exhibit_teams`. Anything malformed is left out.
  static List<ExhibitTeam> parse(Object? raw) => [
    if (raw is List)
      for (final t in raw)
        if (t is Map)
          ExhibitTeam(
            sessionId: '${t['session_id'] ?? ''}',
            title: '${t['title'] ?? ''}',
            projectName: '${t['project_name'] ?? ''}',
            teamCode: t['team_code'] as String?,
            members: [
              if (t['members'] case final List members)
                for (final m in members)
                  if (m is Map)
                    ExhibitMember(
                      name: '${m['name'] ?? 'A teammate'}',
                      isMe: m['is_me'] == true,
                      away: _spans(m['away']),
                    ),
            ],
            gaps: _spans(t['gaps']),
          ),
  ];

  static List<Span> _spans(Object? raw) => [
    if (raw is List)
      for (final s in raw)
        if (s case [final num a, final num b] when a < b)
          (start: a.toInt(), end: b.toInt()),
  ];
}

String _clock(int minutes) {
  final h = minutes ~/ 60;
  final m = (minutes % 60).toString().padLeft(2, '0');
  return '${h % 12 == 0 ? 12 : h % 12}:$m ${h >= 12 ? 'PM' : 'AM'}';
}

/// "Ana", "Ana and Ben", "Ana, Ben and Cy".
String listOf(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

/// "9:30 AM to 10:30 AM and 11:00 AM to 12:00 PM".
String spansLabel(List<Span> spans) =>
    listOf([for (final s in spans) '${_clock(s.start)} to ${_clock(s.end)}']);

Span _spanOf(Session s) => (start: s.startMinutes, end: s.endMinutes);

/// The part of [exhibit] that [other] takes someone away for.
Span awaySpan(Session exhibit, Session other) => (
  start: exhibit.startMinutes > other.startMinutes
      ? exhibit.startMinutes
      : other.startMinutes,
  end: exhibit.endMinutes < other.endMinutes
      ? exhibit.endMinutes
      : other.endMinutes,
);

/// The stretches of [whole] when everyone in [away] (one list each) is away.
List<Span> gapsIn(Span whole, List<List<Span>> away) {
  final edges = {
    whole.start,
    whole.end,
    for (final spans in away)
      for (final s in spans) ...[s.start, s.end],
  }.where((t) => t >= whole.start && t <= whole.end).toList()..sort();
  final out = <Span>[];
  for (var i = 0; i + 1 < edges.length; i++) {
    final (from, to) = (edges[i], edges[i + 1]);
    final nobody = away.every(
      (spans) => spans.any((s) => s.start <= from && to <= s.end),
    );
    if (!nobody) continue;
    if (out.isNotEmpty && out.last.end == from) {
      out.last = (start: out.last.start, end: to);
    } else {
      out.add((start: from, end: to));
    }
  }
  return out;
}

/// When nobody would be at [exhibit] if the signed-in person also went to
/// [adding].
List<Span> gapsIfAdded(ExhibitTeam team, Session exhibit, Session adding) =>
    gapsIn(_spanOf(exhibit), [
      for (final m in team.members)
        m.isMe ? [...m.away, awaySpan(exhibit, adding)] : m.away,
    ]);

/// What a track's time means for the signed-in person's day.
sealed class DayOverlap {
  const DayOverlap();
}

/// Nothing overlaps it.
class NoOverlap extends DayOverlap {
  const NoOverlap();
}

/// A time conflict with [by].
class BlockedOverlap extends DayOverlap {
  const BlockedOverlap(this.by);
  final Session by;
}

/// It overlaps, but a team exhibit makes it possible. [during] are their
/// team's exhibits it overlaps. [alongside] are the tracks they could only
/// keep by joining this one, itself an exhibit, with a team.
class ExhibitOverlap extends DayOverlap {
  const ExhibitOverlap({this.during = const [], this.alongside = const []});
  final List<({ExhibitTeam team, Session exhibit})> during;
  final List<Session> alongside;
}

/// How [session]'s time fits [day]. [canTeamUp] is whether the signed-in
/// person could join it with a team at all.
DayOverlap dayOverlap(
  Session session,
  List<ScheduleEntry> day,
  List<ExhibitTeam> teams, {
  required bool canTeamUp,
}) {
  final during = <({ExhibitTeam team, Session exhibit})>[];
  final alongside = <Session>[];
  for (final e in day) {
    final other = e.session;
    if (other.id == session.id || !other.overlaps(session)) continue;
    if (e.managing) return BlockedOverlap(other);
    final exhibiting =
        other.teamExhibit &&
        e.participationType == ParticipationType.participant;
    if (exhibiting) {
      final team = teams.where((t) => t.sessionId == other.id).firstOrNull;
      if (team == null) return BlockedOverlap(other); // there alone
      during.add((team: team, exhibit: other));
    } else if (session.teamExhibit && canTeamUp) {
      alongside.add(other);
    } else {
      return BlockedOverlap(other);
    }
  }
  return during.isEmpty && alongside.isEmpty
      ? const NoOverlap()
      : ExhibitOverlap(during: during, alongside: alongside);
}

/// What the warning says before an overlapping track is added.
class AwayWarning {
  const AwayWarning({
    required this.overlap,
    required this.ask,
    this.gap,
    this.told,
  });

  /// What overlaps with what.
  final String overlap;

  /// What they have to sort out with their team first.
  final String ask;

  /// Set when nobody would be at the exhibit, and when.
  final String? gap;

  /// That their teammates will be notified, or null with no teammates yet.
  final String? told;
}

/// The rule every exhibit warning states.
const _unattended =
    "can't be left completely unattended, or it will be taken down";

/// What the Summit Schedule says about exhibits.
const exhibitNote =
    "If you're exhibiting with a team, you can step away from your exhibit, "
    'but it $_unattended.';

/// Adding [adding] while on [team] at [exhibit].
AwayWarning awayWarning(Session adding, ExhibitTeam team, Session exhibit) {
  final mates = team.teammates;
  final gaps = gapsIfAdded(team, exhibit, adding);
  final when = spansLabel(gaps);
  final code = team.teamCode;
  return AwayWarning(
    overlap:
        '"${adding.title}" is from ${spansLabel([_spanOf(adding)])}, during '
        '"${exhibit.title}", where your team is exhibiting '
        '"${team.projectName}".',
    ask: mates.isEmpty
        ? 'Your exhibit $_unattended. A teammate needs to be there while '
              "you're away."
        : 'Your exhibit $_unattended. Before you add this, please make sure '
              "you've agreed with ${listOf(mates)} on who will be there while "
              "you're away.",
    gap: gaps.isEmpty
        ? null
        : mates.isEmpty
        ? "You're the only one on your team so far, so nobody would be at "
              'your exhibit from $when.'
              '${code == null ? '' : ' Share your team code, $code, so a teammate can join.'}'
        : 'As of now, nobody would be at your exhibit from $when. The rest '
              'of your team has other tracks then too.',
    told: mates.isEmpty
        ? null
        : 'If you add this, ${listOf(mates)} will be notified that '
              "you'll be away, and when.",
  );
}

/// Joining [exhibit] with a team while [alongside] is already on their day.
/// [joining] is whether the team already has someone on it.
AwayWarning joinExhibitWarning(
  Session exhibit,
  List<Session> alongside, {
  required bool joining,
}) {
  final tracks = listOf([
    for (final s in alongside)
      '"${s.title}" from ${spansLabel([_spanOf(s)])}',
  ]);
  return AwayWarning(
    overlap:
        '$tracks ${alongside.length == 1 ? 'is' : 'are'} already on your '
        'day, during "${exhibit.title}".',
    ask:
        "You can keep both because you're exhibiting as a team, but your "
        'exhibit $_unattended. Please make sure a teammate will be there '
        "while you're away.",
    told: joining
        ? "If you add this, your teammates will be notified that you'll be "
              'away, and when.'
        : "Teammates who join will be notified that you'll be away, and "
              'when.',
  );
}

/// Why Solo can't be picked at an exhibit that overlaps [titles], or null.
String? soloBlockedReason(List<String> titles) => titles.isEmpty
    ? null
    : 'You have ${listOf([for (final t in titles) '"$t"'])} at the same '
          'time, so you can only be at this exhibit with a team. To go solo, '
          'take ${titles.length == 1 ? 'it' : 'them'} off your day first.';
