import 'dart:convert';

import 'package:flutter/material.dart';

/// Maps a discipline's stored `icon` string (from the `disciplines` table) to a
/// Material [IconData]. We store a key rather than a Flutter object in the DB;
/// admins pick from these when creating a discipline. Unknown keys fall back to
/// a neutral icon so a new key never crashes the catalog.
IconData disciplineIcon(String key) => switch (key) {
  'terminal' => Icons.terminal,
  'precision_manufacturing' => Icons.precision_manufacturing,
  'biotech' => Icons.biotech,
  'rocket_launch' => Icons.rocket_launch,
  'palette' => Icons.palette,
  'functions' => Icons.functions,
  'science' => Icons.science,
  'public' => Icons.public,
  'psychology' => Icons.psychology,
  'music_note' => Icons.music_note,
  'engineering' => Icons.engineering,
  'calculate' => Icons.calculate,
  'gavel' => Icons.gavel,
  'lightbulb' => Icons.lightbulb_outline,
  'trending_up' => Icons.trending_up,
  _ => Icons.category,
};

/// One of the STEAM disciplines at the summit (spec section 04).
class Discipline {
  const Discipline({
    required this.id,
    required this.name,
    required this.tagline,
    required this.icon,
    required this.sessions,
  });

  final String id;
  final String name;
  final String tagline;
  final IconData icon;
  final List<Session> sessions;

  /// Builds a [Discipline] from a `disciplines` row. Its [sessions] are fetched
  /// separately (they live in their own table) and passed in by the repository.
  factory Discipline.fromMap(
    Map<String, dynamic> row, {
    List<Session> sessions = const [],
  }) => Discipline(
    id: row['id'].toString(),
    name: (row['name'] ?? '') as String,
    tagline: (row['tagline'] ?? '') as String,
    icon: disciplineIcon((row['icon'] ?? 'category') as String),
    sessions: sessions,
  );
}

/// One editor-authored content section on a session's "vibrant" page — a titled
/// block of body text. Sessions carry an ordered list of these in the
/// `page_blocks` jsonb column; anyone who can edit the session authors them.
class SessionPageBlock {
  const SessionPageBlock({required this.title, required this.body});

  final String title;
  final String body;

  factory SessionPageBlock.fromMap(Map<String, dynamic> map) =>
      SessionPageBlock(
        title: (map['title'] ?? '') as String,
        body: (map['body'] ?? '') as String,
      );

  Map<String, dynamic> toMap() => {'title': title, 'body': body};

  /// Parses the raw `page_blocks` value (a jsonb list, which some backends hand
  /// back as a decoded [List] and others as a JSON [String]). Anything malformed
  /// yields an empty list so a bad row never crashes the catalog.
  static List<SessionPageBlock> parse(dynamic raw) {
    if (raw == null) return const [];
    List<dynamic> list;
    if (raw is String) {
      if (raw.trim().isEmpty) return const [];
      try {
        list = jsonDecode(raw) as List<dynamic>;
      } catch (_) {
        return const [];
      }
    } else if (raw is List) {
      list = raw;
    } else {
      return const [];
    }
    return [
      for (final e in list)
        if (e is Map) SessionPageBlock.fromMap(e.cast<String, dynamic>()),
    ];
  }
}

/// One admin/manager-authored question a participant must answer when they add a
/// session as a **participant** (e.g. "What is your project name?"). Sessions
/// carry an ordered list in the `participant_questions` jsonb column; answers are
/// stored on the registration keyed by [id], so editing a prompt's text never
/// orphans existing answers.
class SessionQuestion {
  const SessionQuestion({required this.id, required this.prompt});

  final String id;
  final String prompt;

  factory SessionQuestion.fromMap(Map<String, dynamic> map) => SessionQuestion(
    id: (map['id'] ?? '').toString(),
    prompt: (map['prompt'] ?? '') as String,
  );

  Map<String, dynamic> toMap() => {'id': id, 'prompt': prompt};

  /// Parses the raw `participant_questions` value (a jsonb list some backends
  /// hand back as a decoded [List] and others as a JSON [String]). Anything
  /// malformed, or an entry with a blank id/prompt, is dropped so a bad row never
  /// crashes the catalog.
  static List<SessionQuestion> parse(dynamic raw) {
    if (raw == null) return const [];
    List<dynamic> list;
    if (raw is String) {
      if (raw.trim().isEmpty) return const [];
      try {
        list = jsonDecode(raw) as List<dynamic>;
      } catch (_) {
        return const [];
      }
    } else if (raw is List) {
      list = raw;
    } else {
      return const [];
    }
    return [
      for (final e in list)
        if (e is Map) SessionQuestion.fromMap(e.cast<String, dynamic>()),
    ].where((q) => q.id.isNotEmpty && q.prompt.trim().isNotEmpty).toList();
  }
}

/// The app's built-in registration questions, asked of EVERY participant on top
/// of a session's own [SessionQuestion]s. Session editors see them (read-only)
/// in the session editor.
abstract final class DefaultQuestions {
  static const soloOrTeam = 'Are you participating solo, or in a team?';
  static const projectName = 'What is your project name?';
  static const teamCode = "What's your team code?";
  static const unsureNote =
      "Not sure yet whether you'll have a team? Register as solo for now. You "
      'can change your answer later on the track page.';
}

/// The two-letter prefix that starts every team code in a discipline (e.g.
/// TV7KQ4MX for TechVerse). Mirrors `team_code_prefix` in teams_setup.sql, which
/// is what actually issues codes — this is only for display.
String teamCodePrefix(String disciplineId, String disciplineName) {
  const pinned = {
    'techverse': 'TV',
    'ventureverse': 'VV',
    'biosphere': 'BS',
    'novasphere': 'NS',
    'civicverse': 'CV',
    'imaginex': 'IX',
  };
  final fixed = pinned[disciplineId];
  if (fixed != null) return fixed;
  final caps = disciplineName.replaceAll(RegExp('[^A-Z]'), '');
  if (caps.length >= 2) return caps.substring(0, 2);
  final letters = disciplineName.replaceAll(RegExp('[^A-Za-z]'), '');
  if (letters.isEmpty) return 'TM';
  return letters
      .substring(0, letters.length < 2 ? letters.length : 2)
      .toUpperCase()
      .padRight(2, 'X');
}

/// Cleans up a typed team code ("tv 4821" → "TV4821").
String normalizeTeamCode(String code) =>
    code.replaceAll(RegExp(r'\s'), '').toUpperCase();

/// What a participant chose for the built-in project question.
enum ProjectAction {
  /// Working alone; [ProjectChoice.projectName] is their project.
  solo,

  /// Starting a team; [ProjectChoice.projectName] names it and a code is issued.
  createTeam,

  /// Joining a teammate's team by [ProjectChoice.teamCode].
  joinTeam,

  /// (Editing only) staying on the current team, optionally renaming its
  /// project to [ProjectChoice.projectName].
  stayOnTeam,
}

/// A participant's answer to the built-in solo/team question, sent along with a
/// registration (or a later edit of it).
class ProjectChoice {
  const ProjectChoice.solo(String this.projectName)
    : action = ProjectAction.solo,
      teamCode = null;
  const ProjectChoice.createTeam(String this.projectName)
    : action = ProjectAction.createTeam,
      teamCode = null;
  const ProjectChoice.joinTeam(String this.teamCode)
    : action = ProjectAction.joinTeam,
      projectName = null;
  const ProjectChoice.stayOnTeam([this.projectName])
    : action = ProjectAction.stayOnTeam,
      teamCode = null;

  final ProjectAction action;
  final String? projectName;
  final String? teamCode;

  /// The `p_project_mode` value the backend RPCs take.
  String get modeId => switch (action) {
    ProjectAction.solo => 'solo',
    ProjectAction.createTeam => 'create',
    ProjectAction.joinTeam => 'join',
    ProjectAction.stayOnTeam => 'stay',
  };
}

/// Session rooms are shown when this is true (turned back on Dec 19, 2026,
/// like the website): the track page shows the room, lists show it or "Room
/// TBD", and only organizers can change a track's room.
const bool kSessionRoomsEnabled = true;

/// The default team size limit for a session (editors can change it).
const int kDefaultMaxTeamSize = 4;

/// The largest team size limit an editor can choose.
const int kLargestTeamSizeLimit = 8;

/// The team size limit meaning "no teams allowed, only solos".
const int kSoloOnlyTeamSize = 1;

/// One person on a team, as their teammates see them.
class TeamMember {
  const TeamMember({
    required this.id,
    required this.name,
    this.isOwner = false,
  });

  final String id;
  final String name;

  /// The team's owner — its creator until they hand it over.
  final bool isOwner;

  factory TeamMember.fromMap(Map<String, dynamic> map) => TeamMember(
    id: map['id'].toString(),
    name: (map['name'] ?? '') as String,
    isOwner: (map['is_owner'] ?? false) as bool,
  );
}

/// The signed-in participant's project for one session — what the session page
/// shows them (and the team code they share with teammates).
class MyProject {
  const MyProject({
    required this.isTeam,
    required this.projectName,
    this.teamCode,
    this.members = const [],
    this.isOwner = false,
    this.maxTeamSize = kDefaultMaxTeamSize,
  });

  /// True for a team project, false for solo.
  final bool isTeam;
  final String projectName;
  final String? teamCode;

  /// Everyone on the team (including the caller), in the order they joined.
  final List<TeamMember> members;

  /// True when the caller owns their team. An owner leaving a team that still
  /// has other members must pick a new owner first.
  final bool isOwner;

  /// The session's team size limit ([kSoloOnlyTeamSize] = solo only).
  final int maxTeamSize;

  /// False when the session is solo only.
  bool get teamsAllowed => maxTeamSize >= 2;

  /// The owner's display name, if known.
  String? get ownerName {
    for (final m in members) {
      if (m.isOwner) return m.name;
    }
    return null;
  }

  /// True when leaving would need a new owner: the caller owns a team that
  /// still has someone else on it.
  bool get mustHandOff => isTeam && isOwner && members.length > 1;

  bool get isFull => teamsAllowed && members.length >= maxTeamSize;

  /// Parses the `fetch_my_project` result. Null when the user isn't registered
  /// or registered before the team question existed (no answer yet).
  static MyProject? fromMap(Map<String, dynamic>? row) {
    if (row == null) return null;
    final mode = row['mode'] as String?;
    if (mode != 'solo' && mode != 'team') return null;
    final details = row['member_details'] as List?;
    return MyProject(
      isTeam: mode == 'team',
      projectName: (row['project_name'] ?? '') as String,
      teamCode: row['team_code'] as String?,
      isOwner: (row['is_owner'] ?? false) as bool,
      maxTeamSize:
          (row['max_team_size'] as num?)?.toInt() ?? kDefaultMaxTeamSize,
      // `member_details` arrives with the ownership migration; before it, only
      // names are available.
      members: details != null
          ? [
              for (final m in details)
                if (m is Map) TeamMember.fromMap(m.cast<String, dynamic>()),
            ]
          : [
              for (final m in (row['members'] as List?) ?? const [])
                TeamMember(id: '', name: '$m'),
            ],
    );
  }
}

/// Result of looking up a team code before joining.
enum TeamLookupOutcome {
  found,
  full,
  notFound,
  wrongSession,
  teamsNotAllowed,

  /// The team's owner removed the caller, so they can't rejoin it.
  removed,

  /// Too many codes that matched no team in a short time (find_team's cap).
  tooManyTries,
}

class TeamLookup {
  const TeamLookup(
    this.outcome, {
    this.projectName,
    this.memberCount = 0,
    this.maxTeamSize = kDefaultMaxTeamSize,
    this.sessionTitle,
  });

  final TeamLookupOutcome outcome;

  /// The team's project, for the "Is your project name …?" confirmation.
  final String? projectName;
  final int memberCount;
  final int maxTeamSize;

  /// For [TeamLookupOutcome.wrongSession]: the session the code belongs to.
  final String? sessionTitle;

  /// The user-facing reason a code can't be used, or null when [found].
  String? get problem => switch (outcome) {
    TeamLookupOutcome.found => null,
    TeamLookupOutcome.full =>
      '"${projectName ?? 'That team'}" is full ($memberCount of '
          '$maxTeamSize members).',
    TeamLookupOutcome.removed =>
      "The owner of \"${projectName ?? 'that team'}\" removed you from "
          "it, so you can't rejoin with this code.",
    TeamLookupOutcome.teamsNotAllowed =>
      "This track is solo only. Teams are not allowed.",
    TeamLookupOutcome.notFound =>
      "We couldn't find a team with that code. Check it with your teammate.",
    TeamLookupOutcome.tooManyTries =>
      "That's a lot of codes that didn't match. Wait 15 minutes and try "
          'again.',
    TeamLookupOutcome.wrongSession =>
      sessionTitle == null
          ? 'That code is for a different track.'
          : 'That code is for "$sessionTitle", not this track.',
  };
}

/// A team-code problem reported by the backend when saving a registration
/// (e.g. the team was deleted between lookup and save).
class TeamCodeException implements Exception {
  const TeamCodeException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Splits a stored 24-hour `HH:mm` time into what the session editor shows:
/// the 12-hour clock text (`h:mm`) and whether it's PM. Tolerates a trailing
/// seconds part (`HH:mm:ss`).
(String, bool) to12HourTime(String hhmm) {
  final parts = hhmm.split(':');
  final h = int.tryParse(parts[0]) ?? 0;
  final m = parts.length > 1 ? parts[1].padLeft(2, '0') : '00';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return ('$h12:$m', h >= 12);
}

/// Converts a typed 12-hour time (`10:30`, `9`, `10:30 pm`) plus the AM/PM
/// choice into the 24-hour `HH:mm` the backend stores, or null when [input]
/// isn't a valid 12-hour time. An "am"/"pm" typed into [input] wins over [pm].
String? to24HourTime(String input, {required bool pm}) {
  final match = RegExp(
    r'^(\d{1,2})(?::([0-5]\d))?\s*(?:([ap])\.?\s*m?\.?)?$',
    caseSensitive: false,
  ).firstMatch(input.trim());
  if (match == null) return null;
  final h = int.parse(match[1]!);
  if (h < 1 || h > 12) return null;
  final m = match[2] ?? '00';
  final isPm = switch (match[3]?.toLowerCase()) {
    'a' => false,
    'p' => true,
    _ => pm,
  };
  final h24 = h % 12 + (isPm ? 12 : 0);
  return '${h24.toString().padLeft(2, '0')}:$m';
}

/// A date and time like "Fri, Jan 15 at 3:00 PM" (local time), adding the year
/// when it isn't the current one.
String formatDeadline(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final year = d.year == DateTime.now().year ? '' : ', ${d.year}';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  final period = d.hour >= 12 ? 'PM' : 'AM';
  return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}$year '
      'at $h:$m $period';
}

/// A single session/activity a participant can add to their day plan.
class Session {
  const Session({
    required this.id,
    required this.disciplineId,
    required this.title,
    required this.disciplineName,
    required this.room,
    this.roomId,
    required this.expertName,
    required this.start,
    required this.end,
    required this.capacity,
    required this.enrolled,
    required this.description,
    this.heroImageUrl,
    this.pageBlocks = const [],
    this.participantQuestions = const [],
    this.maxTeamSize = kDefaultMaxTeamSize,
    this.customProjectPrompt,
    this.participantDeadline,
    this.allowEighthGraders = false,
    this.spectateOnly = false,
    this.askParticipantQuestions = true,
    this.askProjectName = true,
    this.teamExhibit = false,
  });

  /// Builds a [Session] from a `sessions_with_counts` view row. The view carries
  /// the live `enrolled` count and the parent `discipline_name`, so capacity
  /// rules and the display name work without a second query.
  factory Session.fromMap(Map<String, dynamic> row) => Session(
    id: row['id'].toString(),
    disciplineId: (row['discipline_id'] ?? '').toString(),
    title: (row['title'] ?? '') as String,
    disciplineName: (row['discipline_name'] ?? '') as String,
    room: (row['room'] ?? '') as String,
    roomId: row['room_id']?.toString(),
    expertName: (row['expert_name'] ?? '') as String,
    start: (row['start_time'] ?? '00:00') as String,
    end: (row['end_time'] ?? '00:00') as String,
    capacity: (row['capacity'] ?? 0) as int,
    enrolled: (row['enrolled'] as num?)?.toInt() ?? 0,
    description: (row['description'] ?? '') as String,
    heroImageUrl: (row['hero_image_url'] as String?)?.isEmpty ?? true
        ? null
        : row['hero_image_url'] as String?,
    pageBlocks: SessionPageBlock.parse(row['page_blocks']),
    participantQuestions: SessionQuestion.parse(row['participant_questions']),
    maxTeamSize: (row['max_team_size'] as num?)?.toInt() ?? kDefaultMaxTeamSize,
    customProjectPrompt: switch ((row['project_prompt'] as String?)?.trim()) {
      final String p when p.isNotEmpty => p,
      _ => null,
    },
    participantDeadline: switch (row['participant_deadline']) {
      final String d => DateTime.tryParse(d)?.toLocal(),
      _ => null,
    },
    allowEighthGraders: row['allow_eighth_graders'] == true,
    spectateOnly: row['spectate_only'] == true,
    askParticipantQuestions: row['ask_participant_questions'] != false,
    askProjectName: row['ask_project_name'] != false,
    teamExhibit: row['team_exhibit'] == true,
  );

  final String id;

  /// The parent discipline's id (from `sessions.discipline_id`). Drives edit
  /// permission on the detail page via [AppState.canManageDiscipline].
  final String disciplineId;
  final String title;
  final String disciplineName;
  final String room;

  /// The rooms-catalog id this session is tied to (nullable: "Unassigned").
  /// The display string is [room]; [roomId] is the structured link admins set.
  final String? roomId;
  final String expertName;
  final String start; // "HH:mm" 24h
  final String end; // "HH:mm" 24h
  final int capacity;
  final int enrolled;
  final String description;

  /// The session page's hero banner image (a public URL), or null when unset.
  final String? heroImageUrl;

  /// Ordered editor-authored content sections shown on the session page.
  final List<SessionPageBlock> pageBlocks;

  /// Ordered questions a participant must answer when adding this session as a
  /// participant (empty = no questions; participating registers directly).
  final List<SessionQuestion> participantQuestions;

  /// The most people one team may have in this session (set by its editors);
  /// [kSoloOnlyTeamSize] means no teams, only solos.
  final int maxTeamSize;

  /// False when the session is solo only.
  bool get teamsAllowed => maxTeamSize >= 2;

  /// The editors' wording for the built-in project question, or null for the
  /// default ([DefaultQuestions.projectName]).
  final String? customProjectPrompt;

  /// How the built-in project question reads for this session.
  String get projectPrompt =>
      customProjectPrompt ?? DefaultQuestions.projectName;

  /// When registering to participate closes (local time), or null for no
  /// deadline. After it, people can still spectate while seats are left.
  final DateTime? participantDeadline;

  /// True when its editors ticked "Let 8th graders participate"
  /// (`sessions.allow_eighth_graders`). Otherwise only high schoolers can
  /// participate; anyone can spectate.
  final bool allowEighthGraders;

  /// `sessions.spectate_only`: nobody can register to participate (fireside
  /// chats, panels). Spectating and serving as an expert work as usual.
  final bool spectateOnly;

  /// `sessions.ask_participant_questions`: off for tracks like workshops,
  /// where participants register with no questions at all.
  final bool askParticipantQuestions;

  /// `sessions.ask_project_name`: off, solo or team is still asked but not a
  /// project name, and a new team is named after its creator.
  final bool askProjectName;

  /// `sessions.team_exhibit`: TechVerse's two exhibits. Someone here with a
  /// team can also add a track at the same time (models/exhibit_teams.dart).
  final bool teamExhibit;

  /// Whether registering to participate asks anything (the website's
  /// `registrationAsksAnything`): nothing when the questions are off, or on a
  /// solo-only track that asks no project name and has no questions of its own.
  bool get registrationAsksAnything {
    if (!askParticipantQuestions) return false;
    if (!teamsAllowed && !askProjectName && participantQuestions.isEmpty) {
      return false;
    }
    return true;
  }

  /// The open seats as the website shows them: "12 seats left", "1 seat
  /// left", or "Full". Never the total.
  String get seatsLabel => isFull
      ? 'Full'
      : seatsLeft == 1
      ? '1 seat left'
      : '$seatsLeft seats left';

  /// True once the participant deadline has passed.
  bool get participationClosed {
    final deadline = participantDeadline;
    return deadline != null && !DateTime.now().isBefore(deadline);
  }

  /// The room as track lists show it, or "Room TBD" when there is none (or
  /// rooms are locked with [kSessionRoomsEnabled]), like the website.
  String get roomLabel =>
      kSessionRoomsEnabled && room.trim().isNotEmpty ? room : 'Room TBD';

  bool get isFull => enrolled >= capacity;
  int get seatsLeft => capacity - enrolled;

  int get startMinutes => _toMinutes(start);
  int get endMinutes => _toMinutes(end);

  /// True if this session's time block overlaps [other]'s.
  bool overlaps(Session other) =>
      startMinutes < other.endMinutes && other.startMinutes < endMinutes;

  String get timeLabel => '${_display(start)} – ${_display(end)}';

  static int _toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  static String _display(String hhmm) {
    final parts = hhmm.split(':');
    var h = int.parse(parts[0]);
    final m = parts[1];
    final period = h >= 12 ? 'PM' : 'AM';
    h = h % 12;
    if (h == 0) h = 12;
    return '$h:$m $period';
  }
}

/// Announcement feed item (spec section 04 — Announcements).
class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.author,
    required this.audience,
    required this.timeAgo,
    this.pinned = false,
    this.disciplineId,
    this.targetUserId,
    this.createdBy,
    this.createdAt,
    this.editedAt,
    this.attachments = const [],
  });

  final String id;
  final String title;
  final String body;
  final String author;
  final String audience;
  final String timeAgo;
  final bool pinned;

  /// Set once its author edited it (announcement_edits.sql); readers see
  /// "· edited" after the date.
  final DateTime? editedAt;

  /// The project URL in a live build. When set, an attachment is kept only if
  /// it is a public file in the poster's own folder of the
  /// announcement_attachments bucket, so an edited row can't point readers at
  /// another site or make an organizer's delete remove someone else's files.
  static String? storageRoot;

  static bool _trusted(AnnouncementAttachment a, String? poster) {
    final root = storageRoot?.replaceFirst(RegExp(r'/$'), '');
    if (root == null || root.isEmpty) return true;
    final bucket = '$root/storage/v1/object/public/announcement_attachments/';
    if (a.path.contains('..') || a.url != '$bucket${a.path}') return false;
    // Older posts have no poster recorded; nobody but an organizer can change
    // those, so a file in the bucket is enough.
    if (poster == null || poster.isEmpty) return true;
    return a.path.startsWith('$poster/');
  }

  /// [timeAgo] with "· edited" when the post was changed.
  String get whenLabel => editedAt == null
      ? timeAgo
      : (timeAgo.isEmpty ? 'edited' : '$timeAgo · edited');

  /// User id of whoever posted it (null for system notices / sample data).
  final String? createdBy;

  /// When it was posted (local time), for the full date on the detail page.
  final DateTime? createdAt;

  /// Photos and files sent with the announcement (shown on the detail page).
  final List<AnnouncementAttachment> attachments;

  List<AnnouncementAttachment> get photos =>
      attachments.where((a) => a.isImage).toList();
  List<AnnouncementAttachment> get files =>
      attachments.where((a) => !a.isImage).toList();

  /// When set, this announcement targets one discipline — it only reaches users
  /// who have an activity in that discipline (plus admins / its volunteers). Null
  /// means it goes to everyone.
  final String? disciplineId;

  /// When set, this is a PERSONAL announcement for one user (e.g. "you've been
  /// assigned to manage X") — shown only to that user, never in anyone else's
  /// feed. Null for normal broadcast/discipline announcements.
  final String? targetUserId;

  /// Builds an [Announcement] from a backend row (see the repository row
  /// contract). Columns map 1:1 except [timeAgo], derived from `created_at`.
  factory Announcement.fromMap(Map<String, dynamic> row) {
    return Announcement(
      id: row['id'].toString(),
      title: (row['title'] ?? '') as String,
      body: (row['body'] ?? '') as String,
      author: (row['author'] ?? 'Summit') as String,
      audience: (row['audience'] ?? 'Everyone') as String,
      pinned: (row['pinned'] ?? false) as bool,
      timeAgo: _relativeTime(row['created_at'] as String?),
      disciplineId: row['discipline_id'] as String?,
      targetUserId: row['target_user_id'] as String?,
      createdBy: row['created_by'] as String?,
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? '')
          ?.toLocal(),
      editedAt: DateTime.tryParse(row['edited_at'] as String? ?? '')?.toLocal(),
      attachments: [
        for (final a in (row['attachments'] as List? ?? const []))
          if (a is Map) AnnouncementAttachment.fromMap(a.cast()),
      ].where((a) => _trusted(a, row['created_by'] as String?)).toList(),
    );
  }

  static String _relativeTime(String? iso) {
    if (iso == null) return '';
    final then = DateTime.tryParse(iso);
    if (then == null) return '';
    final diff = DateTime.now().difference(then);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}

/// What a [AppNotification] is about.
enum NotificationKind {
  /// A new post in News for you ("Priya Shah posted to TechVerse").
  announcement,

  /// A personal note ("You have been assigned to manage …").
  notice,

  /// A session you're in starts within the hour.
  reminder;

  static NotificationKind parse(Object? raw) => switch (raw) {
    'announcement' => NotificationKind.announcement,
    'reminder' => NotificationKind.reminder,
    _ => NotificationKind.notice,
  };
}

/// One row of the bell's Notifications list (the `notifications` table): a
/// short note about the signed-in person, separate from News. Tapping one opens
/// the post ([announcementId]) or the session ([sessionId]) it's about.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.announcementId,
    this.sessionId,
    this.createdAt,
    this.readAt,
  });

  final String id;
  final NotificationKind kind;
  final String title;
  final String body;
  final String? announcementId;
  final String? sessionId;
  final DateTime? createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  /// The bell's stamp, like the website's `notificationStamp`: "just now",
  /// "5m ago" or "3h ago" while the note is from today (the calendar day, in
  /// the phone's time zone), then "Thu, Nov 12" this year and "Nov 12, 2025"
  /// for another year.
  String get timeAgo => notificationStamp(createdAt, DateTime.now());

  /// "Thursday, November 12, 2026 at 9:05 AM", shown on long-press.
  String get fullTime => notificationFullTime(createdAt);

  AppNotification markedRead(DateTime at) => AppNotification(
    id: id,
    kind: kind,
    title: title,
    body: body,
    announcementId: announcementId,
    sessionId: sessionId,
    createdAt: createdAt,
    readAt: readAt ?? at,
  );

  factory AppNotification.fromMap(Map<String, dynamic> row) => AppNotification(
    id: row['id'].toString(),
    kind: NotificationKind.parse(row['kind']),
    title: (row['title'] ?? '') as String,
    body: (row['body'] ?? '') as String,
    announcementId: row['announcement_id']?.toString(),
    sessionId: row['session_id']?.toString(),
    createdAt: DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal(),
    readAt: DateTime.tryParse(row['read_at'] as String? ?? '')?.toLocal(),
  );
}

/// A photo or file sent with an announcement. The bytes live in the public
/// `announcement_attachments` Storage bucket; the row's `attachments` jsonb
/// holds one of these per file ({url, path, name, type, size}).
class AnnouncementAttachment {
  const AnnouncementAttachment({
    required this.url,
    required this.path,
    required this.name,
    required this.contentType,
    this.size = 0,
  });

  /// Public URL of the stored file.
  final String url;

  /// Storage object key (used to remove it when the announcement is deleted).
  final String path;

  /// Original file name, shown in the UI.
  final String name;

  /// MIME type, e.g. `image/jpeg` or `application/pdf`.
  final String contentType;

  /// Size in bytes (0 when unknown).
  final int size;

  bool get isImage => contentType.startsWith('image/');

  /// "1.2 MB" / "340 KB", or '' when unknown.
  String get sizeLabel => formatFileSize(size);

  factory AnnouncementAttachment.fromMap(Map<String, dynamic> m) =>
      AnnouncementAttachment(
        url: (m['url'] ?? '') as String,
        path: (m['path'] ?? '') as String,
        name: (m['name'] ?? 'Attachment') as String,
        contentType: (m['type'] ?? 'application/octet-stream') as String,
        size: (m['size'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toMap() => {
    'url': url,
    'path': path,
    'name': name,
    'type': contentType,
    'size': size,
  };
}

/// "1.2 MB" / "340 KB" / "12 B", or '' for 0.
String formatFileSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// MIME type for a file name, from its extension. Falls back to
/// `application/octet-stream`.
String contentTypeForFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt' => 'text/plain',
    'csv' => 'text/csv',
    'zip' => 'application/zip',
    'mp4' => 'video/mp4',
    'mov' => 'video/quicktime',
    _ => 'application/octet-stream',
  };
}

/// A photo shown in the app (e.g. the dashboard slideshow). The bytes live in a
/// public Supabase Storage bucket; every file in the bucket is a photo. The
/// repository lists the bucket and resolves each file to a public URL, so photos
/// are managed by uploading/deleting files — no build or table needed.
class GalleryPhoto {
  const GalleryPhoto({required this.id, required this.imageUrl});

  /// Stable identifier — the file name within its bucket.
  final String id;

  /// Fully-resolved, publicly-readable image URL. The repository turns a storage
  /// file into this before constructing the model, so app code (and the
  /// [Image.network] that loads it) stays backend-agnostic.
  final String imageUrl;
}

/// How a person joined a session (stored on `registrations.participation_type`).
/// "Managing" is NOT one of these — it lives in `session_volunteers` — so a
/// schedule entry is either managing OR carries one of these.
enum ParticipationType { participant, spectator, expert }

extension ParticipationTypeX on ParticipationType {
  /// Value stored in the database.
  String get id => switch (this) {
    ParticipationType.participant => 'participant',
    ParticipationType.spectator => 'spectator',
    ParticipationType.expert => 'expert',
  };

  /// The short label for a schedule/roster chip.
  String get chipLabel => switch (this) {
    ParticipationType.participant => 'Participating',
    ParticipationType.spectator => 'Spectating',
    ParticipationType.expert => 'Expert',
  };

  /// First-person status line for the session page.
  String get statusLabel => switch (this) {
    ParticipationType.participant => "You're participating in this track.",
    ParticipationType.spectator => "You're spectating this track.",
    ParticipationType.expert => "You're serving as an expert here.",
  };

  /// Parses the stored id, defaulting to [ParticipationType.participant] for an
  /// unknown/absent value (matches the DB column default).
  static ParticipationType fromId(String? id) {
    for (final t in ParticipationType.values) {
      if (t.id == id) return t;
    }
    return ParticipationType.participant;
  }
}

/// One entry on a user's personal schedule: a [session] plus the role they play
/// in it — [managing] (assigned by an admin, or self-assigned by an admin, to
/// run it) or the [participationType] they registered under. Managing takes
/// precedence when both are true.
class ScheduleEntry {
  const ScheduleEntry({
    required this.session,
    required this.managing,
    this.participationType,
  });

  final Session session;
  final bool managing;

  /// How the user registered, when not [managing]. Null for a pure managing
  /// entry (they haven't also registered).
  final ParticipationType? participationType;

  String get roleLabel => managing
      ? 'Managing'
      : (participationType ?? ParticipationType.participant).chipLabel;
}

/// A part of the Summit day everyone shares (check-in, the keynote, lunch,
/// closing): a row of `summit_day_blocks` (supabase/summit_day_blocks.sql).
/// The website reads the same rows, so times are changed there, never here.
class DayBlock {
  const DayBlock({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.isBreak = false,
    this.required = false,
    this.speaker = '',
    this.about = '',
  });

  final String id;
  final String title;

  /// `HH:mm`, 24-hour, like [Session.start].
  final String start;
  final String end;

  /// Not an event (check-in, lunch).
  final bool isBreak;

  /// On everyone's day, with no way to take it off (the keynote). Not a
  /// track: no seat, and it never counts toward the participate cap.
  final bool required;

  /// The line under the title; blank shows nothing.
  final String speaker;
  final String about;

  int get startMinutes => Session._toMinutes(start);
  int get endMinutes => Session._toMinutes(end);
  String get timeLabel => '${Session._display(start)} – ${Session._display(end)}';

  factory DayBlock.fromMap(Map<String, dynamic> row) => DayBlock(
    id: row['id'].toString(),
    title: (row['title'] ?? '') as String,
    start: row['start_time'] as String,
    end: row['end_time'] as String,
    isBreak: row['is_break'] == true,
    required: row['required'] == true,
    speaker: ((row['speaker'] ?? '') as String).trim(),
    about: ((row['about'] ?? '') as String).trim(),
  );
}

/// The Summit's hours, "8:30 AM to 4:30 PM": from the start of the first part
/// of the day (check-in) to the end of the last (closing), as on the website.
/// Null until the day has loaded.
String? summitHours(List<DayBlock> blocks) {
  // "HH:mm" sorts as text.
  if (blocks.isEmpty) return null;
  final starts = [for (final b in blocks) b.start]..sort();
  final ends = [for (final b in blocks) b.end]..sort();
  return '${Session._display(starts.first)} to ${Session._display(ends.last)}';
}

/// One thing on a person's day, in time order: a track they have ([entry]) or
/// a required part of the day ([block]).
class DayItem {
  const DayItem.track(ScheduleEntry this.entry) : block = null;
  const DayItem.block(DayBlock this.block) : entry = null;

  final ScheduleEntry? entry;
  final DayBlock? block;

  String get id => entry?.session.id ?? block!.id;
  String get title => entry?.session.title ?? block!.title;
  int get startMinutes => entry?.session.startMinutes ?? block!.startMinutes;
  int get endMinutes => entry?.session.endMinutes ?? block!.endMinutes;
  String get timeLabel => entry?.session.timeLabel ?? block!.timeLabel;
}

/// A room in the admin-managed catalog. Sessions are tied to one of these; the
/// session editor picks from them and volunteers are assigned to the sessions.
class Room {
  const Room({required this.id, required this.name, this.sortOrder = 0});

  final String id;
  final String name;
  final int sortOrder;

  factory Room.fromMap(Map<String, dynamic> row) => Room(
    id: row['id'].toString(),
    name: (row['name'] ?? '') as String,
    sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
  );
}

/// A volunteer as seen by an admin (from `fetch_volunteers` /
/// `fetch_session_volunteers`) — for the assignment picker and assigned list.
class VolunteerRef {
  const VolunteerRef({
    required this.id,
    required this.name,
    required this.email,
    this.subtype,
    this.phone,
    this.role,
  });

  final String id;
  final String name;
  final String email;

  /// Stored subtype id (e.g. 'student_volunteer'), or null.
  final String? subtype;

  /// Mobile number from the volunteer's onboarding answers. Only the volunteer
  /// hub RPC returns it; null elsewhere or when they didn't give one.
  final String? phone;

  /// Account role id ('volunteer' / 'admin'). Only the volunteer hub RPC
  /// returns it, since that's the one list that mixes in admins.
  final String? role;

  bool get isAdmin => role == 'admin';

  /// `id` for the directory RPC, `user_id` for the session-volunteers RPC.
  factory VolunteerRef.fromMap(Map<String, dynamic> row) => VolunteerRef(
    id: (row['id'] ?? row['user_id']).toString(),
    name: (row['full_name'] ?? '') as String,
    email: (row['email'] ?? '') as String,
    subtype: row['subtype'] as String?,
    phone: row['phone'] as String?,
    role: row['role'] as String?,
  );
}

/// One participant on a session's roster (from `fetch_session_roster`), with the
/// attendance state a session-assigned volunteer can toggle.
class RosterEntry {
  const RosterEntry({
    required this.userId,
    required this.name,
    required this.email,
    required this.attended,
    this.participationType = ParticipationType.participant,
    this.answers = const {},
    this.isTeam,
    this.projectName,
    this.teamId,
    this.teamCode,
    this.isTeamOwner = false,
    this.role,
    this.details = const {},
  });

  final String userId;
  final String name;
  final String email;
  final bool attended;

  /// How this person joined the session (participant / spectator / expert).
  final ParticipationType participationType;

  /// The participant's answers to the session's questions, keyed by question id.
  /// Empty for spectators/experts and for sessions with no questions.
  final Map<String, String> answers;

  /// True for a team project, false for solo, null when the participant hasn't
  /// answered the project question (spectators, experts, older registrations).
  final bool? isTeam;

  /// Their project's name (the team's, for a team member).
  final String? projectName;

  /// The team they're on — teammates share it, which is how the roster groups
  /// them. Null for solo participants.
  final String? teamId;
  final String? teamCode;

  /// True for the owner of their team.
  final bool isTeamOwner;

  /// Their account role id (`profiles.role`, e.g. "expert"), for the profile
  /// sheet organizers open from the roster. Null from older backends.
  final String? role;

  /// Their onboarding answers (`profiles.details`: school, grade, phone, bio…),
  /// keyed like [ProfileField.key]. Empty from older backends.
  final Map<String, String> details;

  factory RosterEntry.fromMap(Map<String, dynamic> row) {
    final mode = row['project_mode'] as String?;
    return RosterEntry(
      userId: row['user_id'].toString(),
      name: (row['full_name'] ?? '') as String,
      email: (row['email'] ?? '') as String,
      attended: (row['attended'] ?? false) as bool,
      participationType: ParticipationTypeX.fromId(
        row['participation_type'] as String?,
      ),
      answers: parseAnswers(row['answers']),
      isTeam: switch (mode) {
        'team' => true,
        'solo' => false,
        _ => null,
      },
      projectName: row['project_name'] as String?,
      teamId: row['team_id']?.toString(),
      teamCode: row['team_code'] as String?,
      isTeamOwner: (row['is_team_owner'] ?? false) as bool,
      role: row['role'] as String?,
      details: parseAnswers(row['details']),
    );
  }

  /// Decodes a jsonb object (a decoded [Map] from some backends, a JSON
  /// [String] from others) into a string map — `answers` (`{questionId:
  /// answer}`) and `details`.
  static Map<String, String> parseAnswers(dynamic raw) {
    if (raw == null) return const {};
    Map<dynamic, dynamic> map;
    if (raw is String) {
      if (raw.trim().isEmpty) return const {};
      try {
        map = jsonDecode(raw) as Map<dynamic, dynamic>;
      } catch (_) {
        return const {};
      }
    } else if (raw is Map) {
      map = raw;
    } else {
      return const {};
    }
    return {for (final e in map.entries) e.key.toString(): '${e.value ?? ''}'};
  }

  RosterEntry copyWith({bool? attended}) => RosterEntry(
    userId: userId,
    name: name,
    email: email,
    attended: attended ?? this.attended,
    participationType: participationType,
    answers: answers,
    isTeam: isTeam,
    projectName: projectName,
    teamId: teamId,
    teamCode: teamCode,
    isTeamOwner: isTeamOwner,
    role: role,
    details: details,
  );
}

/// A summit attendee in the front-desk directory (from
/// `fetch_attendee_directory`), with their arrival state.
class Attendee {
  const Attendee({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.present,
  });

  final String id;
  final String name;
  final String email;
  final String role;
  final bool present;

  factory Attendee.fromMap(Map<String, dynamic> row) => Attendee(
    id: row['id'].toString(),
    name: (row['full_name'] ?? '') as String,
    email: (row['email'] ?? '') as String,
    role: (row['role'] ?? '') as String,
    present: (row['present'] ?? false) as bool,
  );

  Attendee copyWith({bool? present}) => Attendee(
    id: id,
    name: name,
    email: email,
    role: role,
    present: present ?? this.present,
  );
}

/// What a front-desk QR pass encodes: the attendee's user id, a bare UUID
/// (the same payload as the website's QR pass). Returns the normalized id, or
/// null when [raw] isn't one — a URL, a menu code, anything else — so the
/// scanner can reject it without a round trip.
String? parseCheckinPass(String? raw) {
  final s = raw?.trim().toLowerCase() ?? '';
  final uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  return uuid.hasMatch(s) ? s : null;
}

enum ScanCheckinOutcome { checkedIn, alreadyCheckedIn, notFound }

/// The result of scanning an attendee's QR pass at the front desk.
class ScanCheckinResult {
  const ScanCheckinResult({
    required this.outcome,
    required this.attendeeId,
    this.name = '',
    this.email = '',
    this.role = '',
    this.checkedInAt,
  });

  final ScanCheckinOutcome outcome;
  final String attendeeId;
  final String name;
  final String email;
  final String role;

  /// When they arrived: now for a fresh check-in, the original time when they
  /// were already checked in.
  final DateTime? checkedInAt;

  factory ScanCheckinResult.fromMap(
    String attendeeId,
    Map<String, dynamic> row,
  ) {
    final at = row['checked_in_at'];
    return ScanCheckinResult(
      outcome: row['attendee_found'] != true
          ? ScanCheckinOutcome.notFound
          : row['already_checked_in'] == true
          ? ScanCheckinOutcome.alreadyCheckedIn
          : ScanCheckinOutcome.checkedIn,
      attendeeId: attendeeId,
      name: (row['full_name'] ?? '') as String,
      email: (row['email'] ?? '') as String,
      role: (row['role'] ?? '') as String,
      checkedInAt: at == null ? null : DateTime.parse(at as String).toLocal(),
    );
  }
}

/// Checked-in vs total for one group of attendees.
typedef CheckinCount = ({int checkedIn, int total});

/// Live front-desk stats: onboarded accounts per role id (`participant`,
/// `volunteer`, …) and how many of each have checked in.
class CheckinStats {
  const CheckinStats(this.byRole);

  final Map<String, CheckinCount> byRole;

  CheckinCount get everyone => (
    checkedIn: byRole.values.fold(0, (n, c) => n + c.checkedIn),
    total: byRole.values.fold(0, (n, c) => n + c.total),
  );

  CheckinCount get participants =>
      byRole['participant'] ?? (checkedIn: 0, total: 0);

  CheckinCount get volunteers =>
      byRole['volunteer'] ?? (checkedIn: 0, total: 0);

  /// From `fetch_checkin_stats` rows: `{role, total, checked_in}`.
  factory CheckinStats.fromRows(List<Map<String, dynamic>> rows) =>
      CheckinStats({
        for (final r in rows)
          (r['role'] ?? '').toString(): (
            checkedIn: (r['checked_in'] as num?)?.toInt() ?? 0,
            total: (r['total'] as num?)?.toInt() ?? 0,
          ),
      });

  /// Tallied from a directory, for the sample backend.
  factory CheckinStats.fromAttendees(Iterable<Attendee> attendees) {
    final byRole = <String, CheckinCount>{};
    for (final a in attendees) {
      final c = byRole[a.role] ?? (checkedIn: 0, total: 0);
      byRole[a.role] = (
        checkedIn: c.checkedIn + (a.present ? 1 : 0),
        total: c.total + 1,
      );
    }
    return CheckinStats(byRole);
  }
}

/// The signed-in user's own front-desk status, shown on their QR pass.
class MyCheckinStatus {
  const MyCheckinStatus({required this.present, this.checkedInAt});

  final bool present;
  final DateTime? checkedInAt;

  static const notArrived = MyCheckinStatus(present: false);

  factory MyCheckinStatus.fromMap(Map<String, dynamic> row) {
    final at = row['checked_in_at'];
    return MyCheckinStatus(
      present: row['present'] == true,
      checkedInAt: at == null ? null : DateTime.parse(at as String).toLocal(),
    );
  }
}

/// One manual volunteer-hours entry (a row in `volunteer_hour_logs`): when the
/// volunteer started and stopped, and what they did. Summit-day hours aren't
/// stored as logs; they're counted from the sessions the volunteer manages
/// (see [summitDayMinutes]).
class VolunteerHourLog {
  const VolunteerHourLog({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.description,
  });

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final String description;

  /// Whole minutes worked (end minus start), never negative.
  int get minutes {
    final m = endedAt.difference(startedAt).inMinutes;
    return m < 0 ? 0 : m;
  }

  factory VolunteerHourLog.fromMap(Map<String, dynamic> row) =>
      VolunteerHourLog(
        id: row['id'].toString(),
        startedAt: DateTime.parse(row['started_at'] as String).toLocal(),
        endedAt: DateTime.parse(row['ended_at'] as String).toLocal(),
        description: (row['description'] ?? '') as String,
      );
}

/// Minutes a volunteer is credited for managing [session] on summit day: its
/// end minus its start, or 0 if the times are out of order.
int summitDayMinutes(Session session) {
  final m = session.endMinutes - session.startMinutes;
  return m < 0 ? 0 : m;
}

/// True once [session] has ended on [date] (the summit day), so its hours
/// count. Always false while the date isn't set.
bool summitSessionCounted(Session session, DateTime? date, DateTime now) =>
    summitTimePassed(session.endMinutes, date, now);

/// True once [minutes] after midnight has come on [date] (the summit day).
/// Always false while the date isn't set.
bool summitTimePassed(int minutes, DateTime? date, DateTime now) {
  if (date == null) return false;
  final end = DateTime(
    date.year,
    date.month,
    date.day,
  ).add(Duration(minutes: minutes));
  return !now.isBefore(end);
}

/// Minutes [sessions] take up on a day. Tracks at the same time (a team at an
/// exhibit can have both) count that time once.
int bookedMinutes(Iterable<Session> sessions) {
  final byStart = sessions.toList()
    ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
  var total = 0;
  var until = 0;
  for (final s in byStart) {
    final from = s.startMinutes > until ? s.startMinutes : until;
    if (s.endMinutes <= from) continue;
    total += s.endMinutes - from;
    until = s.endMinutes;
  }
  return total;
}

/// A length of time as "2 hr 30 min", "45 min", or "3 hr".
String formatMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m min';
  if (m == 0) return '$h hr';
  return '$h hr $m min';
}

/// Minutes as hours with at most two decimals and no trailing zeros:
/// 150 → "2.5", 180 → "3", 100 → "1.67".
String formatHours(int minutes) {
  final s = (minutes / 60).toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// A clock time like "3:05 PM" (local time).
String formatClock(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour >= 12 ? 'PM' : 'AM'}';
}

/// A day like "Sat, Oct 17", adding the year when it isn't the current one.
String formatDay(DateTime d) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final year = d.year == DateTime.now().year ? '' : ', ${d.year}';
  return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}$year';
}

/// The summit date (from `summit_settings`, null until the organizers set it)
/// and whether post-summit feedback is open (after the last session of summit
/// day has ended).
class SummitStatus {
  const SummitStatus({
    this.date,
    this.feedbackOpen = false,
    this.maxParticipating,
    this.scheduleConflictsOn = true,
    this.registrationOpen,
  });

  final DateTime? date;
  final bool feedbackOpen;

  /// How many tracks one person may participate in
  /// (`summit_settings.max_participating`), or null for no cap.
  final int? maxParticipating;

  /// `summit_settings.schedule_conflicts_on`: while true, a track that
  /// overlaps one already on someone's day can't be added.
  final bool scheduleConflictsOn;

  /// `summit_settings.website_registration_open`, or null when unknown.
  /// Pick your tracks says sign-up is not open yet when this is false.
  final bool? registrationOpen;

  static const unknown = SummitStatus();

  factory SummitStatus.fromMap(Map<String, dynamic> row) {
    final d = row['summit_date'] as String?;
    return SummitStatus(
      date: d == null ? null : DateTime.parse(d),
      feedbackOpen: row['feedback_open'] == true,
      maxParticipating: (row['max_participating'] as num?)?.toInt(),
      scheduleConflictsOn: row['schedule_conflicts_on'] != false,
      registrationOpen: switch (row['website_registration_open']) {
        final bool b => b,
        _ => null,
      },
    );
  }
}

/// What an expert's feedback is about.
enum FeedbackKind { app, summit, session }

/// One rating (1 to 5) plus an optional comment from an expert, about the app,
/// the summit overall, or one session they served in ([sessionId]).
class ExpertFeedback {
  const ExpertFeedback({
    required this.kind,
    this.sessionId,
    required this.rating,
    this.comment = '',
  });

  final FeedbackKind kind;
  final String? sessionId;
  final int rating;
  final String comment;

  factory ExpertFeedback.fromMap(Map<String, dynamic> row) => ExpertFeedback(
    kind: FeedbackKind.values.byName(row['kind'] as String),
    sessionId: row['session_id']?.toString(),
    rating: (row['rating'] as num).toInt(),
    comment: (row['comment'] ?? '') as String,
  );

  Map<String, dynamic> toMap() => {
    'kind': kind.name,
    'session_id': sessionId,
    'rating': rating,
    'comment': comment,
  };
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _weekdaysLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _monthsLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// A day in full, like "Saturday, January 23, 2027".
String formatDayLong(DateTime d) =>
    '${_weekdaysLong[d.weekday - 1]}, ${_monthsLong[d.month - 1]} ${d.day}, '
    '${d.year}';

/// A bell note's stamp at [now]; see [AppNotification.timeAgo].
String notificationStamp(DateTime? createdAt, DateTime now) {
  if (createdAt == null) return '';
  final then = createdAt.toLocal();
  final local = now.toLocal();
  final sameDay =
      then.year == local.year &&
      then.month == local.month &&
      then.day == local.day;
  if (sameDay) {
    final minutes = local.difference(then).inMinutes;
    if (minutes < 1) return 'just now';
    if (minutes < 60) return '${minutes}m ago';
    return '${minutes ~/ 60}h ago';
  }
  final monthDay = '${_months[then.month - 1]} ${then.day}';
  return then.year == local.year
      ? '${_weekdays[then.weekday - 1]}, $monthDay'
      : '$monthDay, ${then.year}';
}

/// "Thursday, November 12, 2026 at 9:05 AM" in the phone's time zone.
String notificationFullTime(DateTime? createdAt) {
  if (createdAt == null) return '';
  final t = createdAt.toLocal();
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  final ampm = t.hour < 12 ? 'AM' : 'PM';
  return '${_weekdaysLong[t.weekday - 1]}, ${_monthsLong[t.month - 1]} '
      '${t.day}, ${t.year} at $hour:$minute $ampm';
}
