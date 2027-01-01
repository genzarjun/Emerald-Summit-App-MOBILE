/// Experts and Team profiles as the public pages show them, plus the expert
/// LinkedIn and BeAMentor wording. Ported from the website
/// (`src/services/experts.ts`, `src/models/expertLinkedIn.ts`,
/// `src/models/beamentor.ts`, `src/models/team.ts`, `src/models/teamLinks.ts`)
/// so the two read the same.
library;

import 'models.dart';

String? _text(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

/// One track an expert serves in (from `public_experts` /
/// `session_expert_profiles`).
class ExpertTrack {
  const ExpertTrack({
    required this.id,
    required this.title,
    required this.disciplineId,
  });

  final String id;
  final String title;
  final String disciplineId;

  static List<ExpertTrack> parse(Object? raw) => [
    for (final t in (raw is List ? raw : const []))
      if (t is Map)
        ExpertTrack(
          id: '${t['id']}',
          title: '${t['title'] ?? ''}',
          disciplineId: '${t['discipline'] ?? ''}',
        ),
  ];
}

/// A verified expert's public card: the Experts page, a discipline's Experts
/// tab and a track page all show this.
class PublicExpert {
  const PublicExpert({
    required this.id,
    required this.name,
    this.photoUrl,
    this.title,
    this.company,
    this.expertise,
    this.bio,
    this.linkedInUrl,
    this.tracks = const [],
  });

  final String id;
  final String name;
  final String? photoUrl;
  final String? title;
  final String? company;
  final String? expertise;
  final String? bio;

  /// Only set when the expert chose to attach it, and only a real LinkedIn
  /// profile link.
  final String? linkedInUrl;
  final List<ExpertTrack> tracks;

  /// [photoBase] is the Supabase project URL: only a photo in the public
  /// `expert_photos` bucket is shown.
  factory PublicExpert.fromMap(Map<String, dynamic> r, {String? photoBase}) =>
      PublicExpert(
        id: '${r['id']}',
        name: '${r['name'] ?? ''}'.trim(),
        photoUrl: expertPhotoUrl(r['photo_url'], photoBase),
        title: _text(r['title']),
        company: _text(r['company']),
        expertise: _text(r['expertise']),
        bio: _text(r['bio']),
        linkedInUrl: normalizeLinkedInUrl(_text(r['linkedin_url']) ?? ''),
        tracks: ExpertTrack.parse(r['tracks']),
      );

  /// An expert still waiting for verification sees their own card on a track
  /// they serve in, built from their own profile (the website's
  /// `ownExpertCard`).
  factory PublicExpert.own({
    required String id,
    required String name,
    required Map<String, dynamic> details,
    required List<ExpertTrack> tracks,
    String? photoBase,
  }) => PublicExpert(
    id: id,
    name: name.trim().isEmpty ? 'You' : name.trim(),
    photoUrl: expertPhotoUrl(details['photo_url'], photoBase),
    title: _text(details['title']),
    company: _text(details['company']),
    expertise: _text(details['expertise']),
    bio: _text(details['bio']),
    linkedInUrl: attachedLinkedIn(details),
    tracks: tracks,
  );

  /// "Senior Engineer at Acme", or whichever half is known.
  String? get titleLine => switch ((title, company)) {
    (final String t, final String c) => '$t at $c',
    (final String t, null) => t,
    (null, final String c) => c,
    _ => null,
  };

  String get initials {
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final letters = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }
}

/// A photo URL only when it's in the public `expert_photos` bucket of
/// [base] (the project URL). Null when [base] is unknown or the URL is
/// anything else.
String? expertPhotoUrl(Object? v, String? base) {
  final url = _text(v);
  if (url == null) return null;
  if (base == null || base.isEmpty) {
    return url.contains('/storage/v1/object/public/expert_photos/')
        ? url
        : null;
  }
  final root = base.replaceFirst(RegExp(r'/$'), '');
  return url.startsWith('$root/storage/v1/object/public/expert_photos/')
      ? url
      : null;
}

// ---- LinkedIn ---------------------------------------------------------------

const linkedInVisibleKey = 'linkedin_visible';
const linkedInUrlKey = 'linkedin_url';

/// The wording of the LinkedIn question, for an expert and for an admin
/// editing one (the website's `LINKEDIN_CHOICE` and `LINKEDIN_CHOICE_ADMIN`).
class LinkedInChoiceText {
  const LinkedInChoiceText({
    required this.prompt,
    required this.places,
    required this.yes,
    required this.urlLabel,
  });

  final String prompt;
  final String places;
  final String yes;
  final String urlLabel;

  String get no => 'No, leave it off';
  String get urlHint => 'linkedin.com/in/your-name';
  String get chooseError => 'Please choose whether to attach your LinkedIn.';
  String get urlError =>
      'Paste your LinkedIn profile link, like linkedin.com/in/your-name.';

  static const expert = LinkedInChoiceText(
    prompt:
        'Do you want your LinkedIn attached to your profile so other '
        'people joining the Summit can connect with you?',
    places:
        'Your expert profile will be shown in various places throughout '
        'the site.',
    yes: 'Yes, attach my LinkedIn',
    urlLabel: 'Your LinkedIn profile link',
  );

  static const admin = LinkedInChoiceText(
    prompt:
        'Attach their LinkedIn to their expert profile so other people '
        'joining the Summit can connect with them?',
    places:
        'Their expert profile will be shown in various places throughout '
        'the site.',
    yes: 'Yes, attach their LinkedIn',
    urlLabel: 'Their LinkedIn profile link',
  );
}

/// Shown instead of the question once the expert attached their LinkedIn.
const linkedInAlreadyHeading = 'Your LinkedIn is already on your profile';
const linkedInAlreadyBody =
    'You added it earlier for others to view, so it '
    'will show for this track too.';

/// What an expert is told when they sign up to serve in a track.
String expertTrackNotice(String trackTitle, {bool verified = true}) => verified
    ? 'Your profile will be visible to students on the $trackTitle page, its '
          'discipline page and our Experts page, where we recognize all our '
          'experts.'
    : 'Your profile will be visible to students on the $trackTitle page, its '
          'discipline page and our Experts page once a Summit organizer '
          'verifies your expert profile. Until then, only you can see your '
          'card on the track page.';

/// [expertTrackNotice] for the sign-up step, where several tracks are picked.
String expertTracksNotice({bool verified = true}) => verified
    ? 'Your profile will be visible to students on the pages of the tracks '
          'you pick, their discipline pages and our Experts page, where we '
          'recognize all our experts.'
    : 'Your profile will be visible to students on the pages of the tracks '
          'you pick, their discipline pages and our Experts page once a Summit '
          'organizer verifies your expert profile.';

/// "Only you can see your card…" under an unverified expert's own card.
const ownExpertCardNote =
    'Only you can see your card. It shows to everyone '
    'once a Summit organizer verifies your expert profile.';

/// A LinkedIn profile or company link written out in full
/// ("https://www.linkedin.com/in/x"), or null when [raw] isn't one.
String? normalizeLinkedInUrl(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(
    RegExp(r'^https?://', caseSensitive: false).hasMatch(text)
        ? text
        : 'https://$text',
  );
  if (uri == null || uri.host.isEmpty) return null;
  final host = uri.host.toLowerCase();
  if (host != 'linkedin.com' && !host.endsWith('.linkedin.com')) return null;
  final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  if (!RegExp(
    r'^/(in|pub|company)/[^/]+',
    caseSensitive: false,
  ).hasMatch(path)) {
    return null;
  }
  return 'https://www.linkedin.com$path';
}

/// The expert's saved LinkedIn link when they chose to attach it.
String? attachedLinkedIn(Map<String, dynamic> details) =>
    details[linkedInVisibleKey] == 'yes'
    ? normalizeLinkedInUrl('${details[linkedInUrlKey] ?? ''}')
    : null;

// ---- BeAMentor ---------------------------------------------------------------

/// DUSD's BeAMentor page, from the organizers' step-by-step slides.
const beamentorUrl =
    'https://beamentor.org/linkpages/mentorasp/specialprojects/DUSD/';

/// The organizers' published slides with screenshots of each step.
const beamentorGuideUrl =
    'https://docs.google.com/presentation/d/e/2PACX-1vS0p-Dqo0bWk4kFiCM-GU1aWB1LRQ1KKdniPMGiZ9LeZHtT_LJxnYJa_w9tGwdAHrP5f8Mok0L0DVMe/pub?start=true&loop=true&delayms=3000&slide=id.p';

const beamentorSteps = [
  'Open BeAMentor and enter your email address.',
  'Already have a BeAMentor login? Sign in and check My Activities. If EHS '
      'is listed with a clearance level, you are already cleared.',
  'Otherwise, click Option 1 or Option 2, then click Activities.',
  'Enter your details and submit.',
  "Sign in, go to My Requirements, and upload your photo and a copy of your "
      "driver's license.",
];

const beamentorTiming =
    'Clearance usually takes 2-3 days. Once you are '
    'cleared, EHS shows in My Activities with your clearance level.';

const beamentorCheckbox =
    'I have submitted my BeAMentor application, now or for a past Summit';

const beamentorPastExpert =
    'If you already applied through BeAMentor as an '
    'expert at a past Summit, you do not need to apply again. Skip to the end '
    'and tick the box. Not sure? Sign in to BeAMentor and check that EHS shows '
    'in My Activities.';

/// The banner an expert sees after ticking BeAMentor, while their expert
/// profile waits for an organizer to verify it. Verifying the profile is not
/// BeAMentor clearance, which organizers tick separately and the expert never
/// sees (expert_beamentor_cleared.sql).
const beamentorBannerText =
    'BeAMentor submitted. A Summit organizer will '
    'check your expert profile next. You will get a notification once your '
    'profile is verified.';

/// The banner an approved expert in no track sees.
const expertNoTrackBannerText =
    "You haven't selected a track to serve as an "
    'expert in yet. Please select one that suits your schedule.';

/// Auth user-metadata flags the website also reads, so a closed banner stays
/// closed on every device.
const beamentorBannerDismissedKey = 'beamentor_banner_dismissed';
const expertNoTrackBannerDismissedKey = 'expert_no_track_banner_dismissed';

/// EAF approved the privacy policy on Dec 24, 2026 and it is live on the
/// website (its PRIVACY_DRAFT is false). Turns on the agreement popup, the
/// policy in the sign-in wording, and the link in Profile. Set both back if
/// it is ever a draft again.
const kPrivacyPolicyPublished = true;
const privacyPolicyUrl = '$websiteUrl/privacy';

/// Where an account keeps its agreement to this version of the policy (auth
/// user metadata, shared with the website): the time they agreed. Change the
/// date here and on the website (PRIVACY_AGREEMENT_KEY in its
/// src/models/privacy.ts) only when everyone should be asked again.
const privacyAgreementKey = 'privacy_agreed_2026_12_23';

/// Whether Delete account asks students and experts if EAF may keep their
/// contact details for future programs. On since EAF approved the privacy
/// policy's wording (Dec 26, 2026). The website's switch is
/// FUTURE_PROGRAMS_CHOICE, which also changes the policy; change them together.
const kFutureProgramsChoice = true;
const futureProgramsLabel =
    "I'm interested in future EAF programs. Keep my name and contact details "
    'so EAF can reach me.';

/// What everyone agrees to by using the app. The website says the same
/// (AGREEMENT_EMAILS).
const agreementEmails =
    'to get emails and notifications about your account, your tracks and '
    'Summit announcements';

// ---- Expert verification (organizers) ----------------------------------------

/// One expert in Expert verification (`fetch_expert_dashboard`): only experts
/// who ticked BeAMentor, so each is Verified or Not verified. Separately an
/// organizer can tick BeAMentor cleared, only for their own tracking
/// ([clearedAt], expert_beamentor_cleared.sql).
class ExpertDashboardRow {
  const ExpertDashboardRow({
    required this.userId,
    required this.fullName,
    required this.email,
    required this.details,
    this.requestedAt,
    this.beamentorSubmittedAt,
    this.verifiedAt,
    this.verifiedByName,
    this.clearedAt,
    this.clearedByName,
    this.clearedKnown = false,
  });

  final String userId;
  final String fullName;
  final String email;
  final Map<String, dynamic> details;
  final DateTime? requestedAt;
  final DateTime? beamentorSubmittedAt;
  final DateTime? verifiedAt;
  final String? verifiedByName;

  /// When an organizer ticked BeAMentor cleared; null when not ticked.
  final DateTime? clearedAt;
  final String? clearedByName;

  /// False before expert_beamentor_cleared.sql runs: the tick is hidden.
  final bool clearedKnown;

  bool get verified => verifiedAt != null;
  bool get cleared => clearedAt != null;
  String? get title => _text(details['title']);
  String? get company => _text(details['company']);
  String? get expertise => _text(details['expertise']);
  String? get bio => _text(details['bio']);
  String? get phone => _text(details['phone']);
  String? get photoUrl => _text(details['photo_url']);
  String? get linkedInUrl => attachedLinkedIn(details);

  /// Null for an expert still signing up (no BeAMentor yet), whom the
  /// dashboard leaves out.
  static ExpertDashboardRow? fromMap(Map<String, dynamic> r) {
    DateTime? at(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    final submitted = at(r['beamentor_submitted_at']);
    final verified = at(r['beamentor_verified_at']);
    if (submitted == null && verified == null) return null;
    return ExpertDashboardRow(
      userId: '${r['user_id']}',
      fullName: _text(r['full_name']) ?? '',
      email: _text(r['email']) ?? '',
      details: (r['details'] as Map?)?.cast<String, dynamic>() ?? const {},
      requestedAt: at(r['requested_at']),
      beamentorSubmittedAt: submitted,
      verifiedAt: verified,
      verifiedByName: _text(r['verified_by_name']),
      clearedAt: at(r['beamentor_cleared_at']),
      clearedByName: _text(r['cleared_by_name']),
      clearedKnown: r.containsKey('beamentor_cleared_at'),
    );
  }
}

/// What saving an expert's tracks did (`admin_set_expert_tracks`, or one
/// `register_for_session` per track at sign-up).
enum ExpertTracksOutcome {
  saved,
  conflict,
  full,
  managing,
  onTeam,
  notExpert,
  trackNotFound,
  error;

  static ExpertTracksOutcome parse(Object? raw) => switch (raw) {
    'saved' || 'ok' => saved,
    'conflict' => conflict,
    'full' => full,
    'managing' => managing,
    'on_team' => onTeam,
    'not_expert' => notExpert,
    'track_not_found' => trackNotFound,
    _ => error,
  };

  String message(String? trackTitle) {
    final t = trackTitle == null ? 'A track' : '"$trackTitle"';
    return switch (this) {
      saved => 'Saved.',
      conflict => '$t overlaps another track on their day.',
      full => '$t is full.',
      managing => '$t is one they manage.',
      onTeam => '$t has them on a team as a participant.',
      notExpert => 'This account is no longer an expert.',
      trackNotFound => '$t is no longer in the catalog.',
      error => "Couldn't save the tracks. Try again.",
    };
  }
}

class ExpertTracksResult {
  const ExpertTracksResult(this.outcome, [this.trackTitle]);
  final ExpertTracksOutcome outcome;
  final String? trackTitle;
}

// ---- Team profiles ------------------------------------------------------------

/// The Team page's sections, in display order.
enum TeamSection {
  organizers('Event Organizers'),
  developers('Developers'),
  ambassadors('Ambassadors'),
  eaf('EAF Team'),
  parents('Parent Volunteers');

  const TeamSection(this.title);
  final String title;

  static TeamSection parse(Object? raw) => values.firstWhere(
    (s) => s.name == raw,
    orElse: () => TeamSection.ambassadors,
  );
}

/// Where the website lives: Team photos seeded from it are site paths
/// (`/team/<id>.jpg`).
const websiteUrl = 'https://emerald-summit.vercel.app';

/// One Team profile (`public.team_members`, team_accounts.sql).
class TeamProfile {
  const TeamProfile({
    required this.id,
    required this.name,
    required this.role,
    required this.section,
    this.leadsSection = false,
    this.photoUrl,
    this.bio = '',
    this.affiliations = const [],
  });

  final String id;
  final String name;
  final String role;
  final TeamSection section;
  final bool leadsSection;

  /// A full URL (website paths are made absolute).
  final String? photoUrl;
  final String bio;

  /// Link keys: a curated key (`biosphere`, `product-design`…) or
  /// `session:<id>` (`session:<id1>+<id2>` joins several).
  final List<String> affiliations;

  factory TeamProfile.fromMap(Map<String, dynamic> r, {String? photoBase}) {
    var photo = _text(r['photo_url']);
    // Uploaded photos must come from this project's team_photos bucket, the
    // same check expert photos get. Paths starting with / are the website's.
    if (photo != null &&
        !photo.startsWith('/') &&
        photo.contains('/storage/v1/object/public/team_photos/') &&
        photoBase != null &&
        photoBase.isNotEmpty &&
        !photo.startsWith(
          '${photoBase.replaceFirst(RegExp(r'/$'), '')}'
          '/storage/v1/object/public/team_photos/',
        )) {
      photo = null;
    }
    return TeamProfile(
      id: '${r['id']}',
      name: _text(r['name']) ?? '',
      role: _text(r['role']) ?? '',
      section: TeamSection.parse(r['section']),
      leadsSection: r['leads_section'] == true,
      photoUrl: photo == null
          ? null
          : photo.startsWith('/')
          ? '$websiteUrl$photo'
          : photo,
      bio: _text(r['bio']) ?? '',
      affiliations: [
        for (final a in (r['affiliations'] as List? ?? const []))
          if (a is String) a,
      ],
    );
  }

  String get initials {
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final letters = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }
}

/// The disciplines and tracks behind the website's curated link keys
/// (`TEAM_TARGETS` in teamLinks.ts): a discipline lead, or a track matched by
/// words in its title.
class _TeamTarget {
  const _TeamTarget.discipline(this.names, this.discipline)
    : topic = null,
      format = null;
  const _TeamTarget.track(
    this.names,
    this.discipline,
    this.topic, [
    this.format,
  ]);

  /// What a bio calls it.
  final List<String> names;

  final String discipline;
  final RegExp? topic;
  final RegExp? format;

  bool get isDiscipline => topic == null;
}

final Map<String, _TeamTarget> _teamTargets = {
  'engineering-exhibits': _TeamTarget.track(
    ['Engineering Exhibits', 'Engineering Exhibit'],
    'techverse',
    RegExp(r'\b(?:engineering|engg)\b'),
    RegExp(r'\bexhibits?\b'),
  ),
  'computer-science-presentations': _TeamTarget.track(
    [
      'Computer Science Presentations',
      'Comp Sci Presentations',
      'CS Presentations',
    ],
    'techverse',
    RegExp(r'\b(?:computer\s*science|comp\s*sci(?:ence)?|computing|cs)\b'),
    RegExp(r'\bpresentations?\b'),
  ),
  'cadathon': _TeamTarget.track(
    ['CADathon'],
    'techverse',
    RegExp(r'\b(?:cadathon|cad a thon|cad|computer aided design)\b'),
  ),
  'ai-playground': _TeamTarget.track(
    ['AI Playground'],
    'techverse',
    RegExp(r'\b(?:ai|artificial intelligence) playground\b'),
  ),
  'product-design': _TeamTarget.track(
    ['Product Design'],
    'techverse',
    RegExp(r'\bproduct design\b'),
  ),
  'health-sciences': _TeamTarget.track(
    ['Health Sciences'],
    'biosphere',
    RegExp(r'\bhealth sciences?\b'),
  ),
  'genetics': _TeamTarget.track(
    ['Genetics'],
    'biosphere',
    RegExp(r'\bgenetics?\b'),
  ),
  'psychology': _TeamTarget.track(
    ['Psychology'],
    'biosphere',
    RegExp(r'\b(?:psychology|pyschology)\b'),
  ),
  'art-literature': _TeamTarget.track(
    ['Art and Literature', 'Art/Lit', 'Art & Literature', 'Art/Literature'],
    'imaginex',
    RegExp(r'\b(?:art|literature|lit)\b'),
  ),
  'drama': _TeamTarget.track(
    ['Drama and Improv', 'Drama'],
    'imaginex',
    RegExp(r'\b(?:drama|improv|theatre|theater)\b'),
  ),
  'marketing': _TeamTarget.track(
    ['Marketing'],
    'ventureverse',
    RegExp(r'\bmarketing\b'),
  ),
  'biosphere': const _TeamTarget.discipline(['BioSphere'], 'biosphere'),
  'imaginex': const _TeamTarget.discipline(['ImagineX'], 'imaginex'),
  'techverse-engineering': const _TeamTarget.discipline([
    'TechVerse Engineering',
  ], 'techverse'),
};

String _normalize(String t) => t
    .toLowerCase()
    .replaceAll('&', ' and ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

List<String> _sessionIdsOf(String key) => key.startsWith('session:')
    ? key.substring(8).split('+').where((s) => s.isNotEmpty).toList()
    : const [];

/// The catalog tracks a link key names.
List<Session> teamLinkSessions(String key, List<Session> sessions) {
  final target = _teamTargets[key];
  if (target == null) {
    final ids = _sessionIdsOf(key);
    return [for (final id in ids) ...sessions.where((s) => s.id == id)];
  }
  if (target.isDiscipline) return const [];
  return [
    for (final s in sessions)
      if (s.disciplineId == target.discipline)
        if (() {
          final title = _normalize(s.title);
          if (target.format != null &&
              RegExp(r'\b(?:presentations?|exhibits?|workshops?)\b')
                  .hasMatch(title) &&
              !target.format!.hasMatch(title)) {
            return false;
          }
          return target.topic!.hasMatch(title) &&
              (target.format == null || target.format!.hasMatch(title));
        }())
          s,
  ];
}

/// The discipline a link key belongs to, or '' for a track not in the catalog.
String teamLinkDiscipline(String key, List<Session> sessions) {
  final target = _teamTargets[key];
  if (target != null) return target.discipline;
  final found = teamLinkSessions(key, sessions);
  return found.isEmpty ? '' : found.first.disciplineId;
}

bool _isDisciplineLead(String key) => _teamTargets[key]?.isDiscipline ?? false;

/// Where a Team track link opens, never a choice of slots: the earliest of
/// its tracks with a seat left (Part 1, or Part 2 once Part 1 is full), else
/// the earliest (the website's `teamTrackDestination`).
Session? teamTrackDestination(String key, List<Session> sessions) {
  final candidates = [...teamLinkSessions(key, sessions)]
    ..sort((a, b) {
      final t = a.startMinutes.compareTo(b.startMinutes);
      return t != 0 ? t : a.title.compareTo(b.title);
    });
  if (candidates.isEmpty) return null;
  return candidates.firstWhere(
    (s) => !s.isFull,
    orElse: () => candidates.first,
  );
}

/// "Product Design (Part 1)" → "Product Design".
String trackBaseTitle(String title) => title
    .replaceFirst(
      RegExp(r'\s*\((?:part|pt\.?)\s*\d+\)\s*$', caseSensitive: false),
      '',
    )
    .trim();

/// The words in a member's bio that open something, and the link key each one
/// opens: the tracks and disciplines they lead, by any of their names, with or
/// without "track" after it (the website's `teamMentions`).
Map<String, String> teamMentions(TeamProfile member, List<Session> sessions) {
  final out = <String, String>{};
  void add(String words, String key) {
    if (words.isNotEmpty) out.putIfAbsent(words.toLowerCase(), () => key);
  }

  // A track picked exactly: "Product Design (Part 2)" is that Part, "Product
  // Design" the member's Parts.
  final parts = <String, List<String>>{};
  for (final key in member.affiliations) {
    if (_teamTargets.containsKey(key)) continue;
    for (final s in teamLinkSessions(key, sessions)) {
      add(s.title, 'session:${s.id}');
      (parts[trackBaseTitle(s.title).toLowerCase()] ??= []).add(s.id);
    }
  }
  for (final MapEntry(key: title, value: ids) in parts.entries) {
    final key = 'session:${{...ids}.join('+')}';
    add(title, key);
    add('$title track', key);
    // The track's other names lead to the same Parts.
    for (final target in _teamTargets.values) {
      if (target.isDiscipline || target.names.first.toLowerCase() != title) {
        continue;
      }
      for (final name in target.names) {
        add(name, key);
        add('$name track', key);
      }
    }
  }
  for (final key in member.affiliations) {
    final target = _teamTargets[key];
    if (target == null) continue;
    for (final name in target.names) {
      add(name, key);
      if (!target.isDiscipline) add('$name track', key);
    }
  }
  return out;
}

/// [text] in pieces, with the link key for each of [mentions]' words found in
/// it. Every character stays as it was written, the longest words win, and
/// part of a longer word is not a match (the website's `teamTextParts`).
List<({String text, String? key})> teamTextParts(
  String text,
  Map<String, String> mentions,
) {
  if (mentions.isEmpty) return [(text: text, key: null)];
  final words = [...mentions.keys]..sort((a, b) => b.length - a.length);
  final pattern = RegExp(
    '(?<![\\p{L}\\p{N}])(?:${words.map(RegExp.escape).join('|')})'
    '(?![\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  );
  final parts = <({String text, String? key})>[];
  var at = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > at) parts.add((text: text.substring(at, m.start), key: null));
    parts.add((text: m[0]!, key: mentions[m[0]!.toLowerCase()]));
    at = m.end;
  }
  if (at < text.length) parts.add((text: text.substring(at), key: null));
  return parts;
}

/// The people leading in one discipline (the discipline page's Team tab):
/// everyone whose profile names it or one of its tracks, discipline leads
/// first.
List<TeamProfile> teamForDiscipline(
  List<TeamProfile> members,
  String disciplineId,
  List<Session> sessions,
) {
  bool inIt(TeamProfile m) => m.affiliations.any(
    (k) => teamLinkDiscipline(k, sessions) == disciplineId,
  );
  bool leads(TeamProfile m) => m.affiliations.any(
    (k) =>
        _isDisciplineLead(k) && teamLinkDiscipline(k, sessions) == disciplineId,
  );
  final list = members.where(inIt).toList();
  return [...list.where(leads), ...list.where((m) => !leads(m))];
}

/// The Team split into sections in display order: event organizers first,
/// then by discipline in Explore's order, a section's leads first.
List<(TeamSection, List<TeamProfile>)> teamSections(
  List<TeamProfile> members,
  List<String> disciplineOrder,
  List<Session> sessions,
) {
  int rank(TeamProfile m) {
    if (m.affiliations.isEmpty) return -1;
    var best = 1 << 20;
    for (final k in m.affiliations) {
      final i = disciplineOrder.indexOf(teamLinkDiscipline(k, sessions));
      final r = i < 0 ? 1 << 19 : i * 2 + (_isDisciplineLead(k) ? 0 : 1);
      if (r < best) best = r;
    }
    return best;
  }

  // Ties keep the order they came in (Dart's sort isn't stable past 32).
  final order = {for (var i = 0; i < members.length; i++) members[i]: i};
  final sorted = [...members]
    ..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : order[a]!.compareTo(order[b]!);
    });
  return [
    for (final s in TeamSection.values)
      (
        s,
        [
          ...sorted.where((m) => m.section == s && m.leadsSection),
          ...sorted.where((m) => m.section == s && !m.leadsSection),
        ],
      ),
  ];
}

/// The title of the notice a linked Team member gets.
const teamNoticeTitle = "You're on the Summit Team";

/// A Team profile as organizers see it: plus the account linked to it.
class AdminTeamMember {
  const AdminTeamMember({
    required this.profile,
    this.accountName,
    this.accountEmail,
  });

  final TeamProfile profile;
  final String? accountName;
  final String? accountEmail;

  factory AdminTeamMember.fromMap(
    Map<String, dynamic> r, {
    String? photoBase,
  }) => AdminTeamMember(
    profile: TeamProfile.fromMap(r, photoBase: photoBase),
    accountName: _text(r['account_name']),
    accountEmail: _text(r['account_email']),
  );
}
