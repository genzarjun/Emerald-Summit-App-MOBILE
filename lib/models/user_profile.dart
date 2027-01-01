import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'metrics.dart' show gradeLabel;

/// The roles a Summit account can hold. Picked during sign-up; drives which
/// onboarding fields we collect and which management privileges the user gets.
/// Stored as `profiles.role` (the enum `name`, e.g. "volunteer").
///
/// `participant`, `expert`, `parent` are open to anyone. `volunteer` and `admin`
/// are gated: the email must be on the synced `role_allowlist` (from the Google
/// Sheets) or the server forces the account back to `participant`. Volunteers
/// carry a [VolunteerSubtype] plus fine-grained capability flags (all set by the
/// server from the sheet); admins are global.
enum SummitRole { participant, expert, parentSpectator, volunteer, admin }

/// The kind of volunteer, set from the Google Sheet's `subtype` column and
/// stored on `profiles.volunteer_subtype`. Drives the profile badge and the
/// default capability set the enforcement trigger applies:
///   * [eafAmbassador]   — manages a discipline (edits sessions; may post
///     announcements to it).
///   * [parentVolunteer] / [studentVolunteer] — operational help; no content
///     editing by default. Any subtype can be assigned to sessions (for roster
///     + attendance) and can be granted front-desk check-in.
enum VolunteerSubtype { eafAmbassador, parentVolunteer, studentVolunteer }

extension VolunteerSubtypeX on VolunteerSubtype {
  /// Value stored in the database (matches the sheet's `subtype` column).
  String get id => switch (this) {
        VolunteerSubtype.eafAmbassador => 'eaf_ambassador',
        VolunteerSubtype.parentVolunteer => 'parent_volunteer',
        VolunteerSubtype.studentVolunteer => 'student_volunteer',
      };

  String get label => switch (this) {
        VolunteerSubtype.eafAmbassador => 'EAF Ambassador',
        VolunteerSubtype.parentVolunteer => 'Parent volunteer',
        VolunteerSubtype.studentVolunteer => 'Student volunteer',
      };

  /// Parses the stored id, or null for an unknown/absent value.
  static VolunteerSubtype? fromId(String? id) {
    if (id == null) return null;
    for (final s in VolunteerSubtype.values) {
      if (s.id == id) return s;
    }
    return null;
  }
}

/// Where an expert account is in admin review (`profiles.expert_status`).
/// Server-owned: picking Expert makes an account [pending], and only an
/// admin's review moves it on. [declined] means an admin said no; the account
/// is a participant again and is shown a one-time note.
enum ExpertStatus {
  pending,
  approved,
  declined;

  static ExpertStatus? fromId(String? id) {
    for (final s in values) {
      if (s.name == id) return s;
    }
    return null;
  }
}

/// One extra field collected during onboarding for a given role. The [key]
/// is where the answer lands in `profiles.details` (a jsonb bag), so roles
/// can ask for different things without a column per field.
class ProfileField {
  const ProfileField({
    required this.key,
    required this.label,
    this.hint,
    this.hints = const [],
    this.helper,
    this.lines = 1,
    this.required = false,
    this.keyboardType = TextInputType.text,
    this.digitsOnly = false,
    this.schoolPicker = false,
    this.gradePicker = false,
  });

  final String key;
  final String label;
  final String? hint;

  /// Example answers the field's placeholder rotates through. Takes precedence
  /// over [hint] when non-empty.
  final List<String> hints;

  /// Small note shown under the field (e.g. how the answer will be used).
  final String? helper;

  /// Visible text lines; > 1 lets a sentence-length answer (and its example)
  /// wrap instead of scrolling sideways.
  final int lines;
  final bool required;
  final TextInputType keyboardType;

  /// True when only digits may be typed (e.g. a grade).
  final bool digitsOnly;

  /// True for the school question: a dropdown of Tri-Valley high schools
  /// (`schools.dart`) with an "Other" choice that opens a text box.
  final bool schoolPicker;

  /// True for a participant's grade: a dropdown of 8th to 12th grade, saved
  /// as "8" to "12".
  final bool gradePicker;

  /// Why [value] can't be right for a parent's number or email, or null.
  String? parentProblem(String value) {
    final v = value.trim();
    if (key == 'parent_phone' && v.length != 10) {
      return "Enter your parent or guardian's 10-digit mobile number.";
    }
    if (key == 'parent_email' &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)) {
      return "Enter your parent or guardian's email address.";
    }
    return null;
  }

  /// True for a mobile number field.
  bool get isPhone => keyboardType == TextInputType.phone;

  /// The keyboard to open: the number pad for phone numbers.
  TextInputType get keyboard => isPhone ? TextInputType.number : keyboardType;

  /// What the field lets through as you type or paste: phone numbers keep
  /// digits only, at most 10 ("(925) 555-0100" becomes 9255550100), like the
  /// website.
  List<TextInputFormatter>? get inputFormatters => isPhone
      ? phoneFormatters
      : digitsOnly
          ? [FilteringTextInputFormatter.digitsOnly]
          : null;

  /// The formatters every mobile number field uses.
  static final phoneFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(10),
  ];
}

const _parentNote =
    'Only Summit organizers and the volunteers running your tracks can see it.';

/// Asked right after the grade when a participant is in 8th grade.
const parentFields = [
  ProfileField(
    key: 'parent_name',
    label: "Parent or guardian's name",
    required: true,
    hint: 'Their full name',
    helper: _parentNote,
  ),
  ProfileField(
    key: 'parent_phone',
    label: "Parent or guardian's mobile number",
    required: true,
    hint: 'e.g. 9255550100',
    helper: _parentNote,
    keyboardType: TextInputType.phone,
  ),
  ProfileField(
    key: 'parent_email',
    label: "Parent or guardian's email",
    required: true,
    hint: 'e.g. parent@example.com',
    helper: _parentNote,
    keyboardType: TextInputType.emailAddress,
  ),
];

/// [fields], plus [parentFields] after the grade when the [grade] given is
/// 8th. Website: `askedFields` in `src/models/profileFields.ts`.
List<ProfileField> askedFields(List<ProfileField> fields, String? grade) => [
  for (final f in fields) ...[
    f,
    if (f.gradePicker && gradeLabel(grade) == '8') ...parentFields,
  ],
];

/// What the form's [answer]s change in someone's saved ones, for
/// `AppState.saveAnswers`: a blank answer takes its field away, and so does
/// not being asked for a parent's details any more.
Map<String, String?> answerChanges(
  List<ProfileField> asked,
  String? Function(String key) answer,
) => {
  for (final f in parentFields) f.key: null,
  for (final f in asked)
    f.key: switch (answer(f.key)?.trim()) {
      final text? when text.isNotEmpty => text,
      _ => null,
    },
};

extension SummitRoleX on SummitRole {
  /// Value stored in the database.
  String get id => name;

  String get label => switch (this) {
        SummitRole.participant => 'Participant',
        SummitRole.expert => 'Expert',
        SummitRole.parentSpectator => 'Spectator',
        SummitRole.volunteer => 'Volunteer',
        SummitRole.admin => 'Organizer',
      };

  String get blurb => switch (this) {
        SummitRole.participant =>
          'Build your schedule and follow your Summit day.',
        SummitRole.expert => 'Evaluate tracks and join panel discussions to '
            'share insights with attendees.',
        SummitRole.parentSpectator => 'Attend tracks and stay in the loop. '
            'Curious minds of all ages are welcome.',
        SummitRole.volunteer => 'Parent and student volunteers.',
        SummitRole.admin => 'Manage the Summit, announcements, and content.',
      };

  IconData get icon => switch (this) {
        SummitRole.participant => Icons.school_outlined,
        SummitRole.expert => Icons.mic_none_outlined,
        SummitRole.parentSpectator => Icons.family_restroom_outlined,
        SummitRole.volunteer => Icons.volunteer_activism_outlined,
        SummitRole.admin => Icons.admin_panel_settings_outlined,
      };

  /// Whether this role must be verified against the synced allowlist at sign-up.
  bool get isGated => this == SummitRole.volunteer || this == SummitRole.admin;

  /// When the allowlist could not be read (offline, server error). Not a
  /// refusal, so it does not tell a listed person they are not on it.
  static const allowlistCheckFailedMessage =
      "Couldn't check the list. Try again. If this keeps happening, please "
      'email support@ehsacademics.org.';

  /// What a gated role's sign-up says when the email is not on the allowlist:
  /// what to do next, not just "no". Admins are "organizers" on screen.
  String get notAllowedMessage {
    return 'Your email is not on the list of people allowed to be '
        '$withArticle. Please email support@ehsacademics.org.';
  }

  /// "an expert", "a participant", for the middle of a sentence.
  String get withArticle {
    final name = label.toLowerCase();
    return '${RegExp('^[aeiou]').hasMatch(name) ? 'an' : 'a'} $name';
  }

  /// What a gated role says to an address Apple made to hide the real one,
  /// which can't be matched to the volunteer or organizer list.
  static const hiddenEmailMessage =
      "Apple is hiding your email from us, so we can't check the list. Sign "
      'out, then continue with Google or with the email you gave the Summit '
      'team.';

  /// Role-specific onboarding questions, asked after name + role.
  ///
  /// Kept deliberately minimal: we only collect what the summit actually uses.
  /// Volunteers and admins give a number for day-of coordination (shared in
  /// the volunteer hub); experts give a bio (and optionally a number
  /// we'll only use day-of); parents/spectators may give a school.
  ///
  /// TODO(volunteer-subtypes): tailor these per [VolunteerSubtype] once the
  /// subtype is known at onboarding (deferred — the subtype currently arrives
  /// from the sheet after sign-up).
  /// Shown under the non-volunteer phone fields. True because `profiles` RLS
  /// only lets a user read their own row; the one other reader is the
  /// organizers of sessions they registered for (`fetch_session_roster`).
  static const _phonePrivacyNote = 'Summit organizers will use it to contact '
      'you the day of the Summit. It will never be shown publicly.';

  /// Shown under the volunteer / admin phone fields: the volunteer hub
  /// (`fetch_volunteer_hub`) lists every volunteer's and admin's number for
  /// the rest of the team.
  static const _volunteerPhoneNote = 'Your phone number will be visible to '
      'other volunteers the day of for communication with them.';
  static const _adminPhoneNote = 'Your phone number will be visible to '
      'volunteers and other organizers the day of for communication with them.';

  /// The grade question for student volunteers and EAF ambassadors.
  static const volunteerGradeField = ProfileField(
    key: 'grade',
    label: 'Grade',
    required: true,
    hint: 'e.g. 11',
    helper: _gradeNote,
    keyboardType: TextInputType.number,
    digitsOnly: true,
  );

  static const _gradeNote = 'Goes on your volunteer hours record.';

  /// Shown under a participant's grade.
  static const _studentGradeNote = '8th graders can participate in workshops '
      'and spectate any tracks. Middle schoolers must come with an adult.';

  /// Shown at the top of the Spectator sign-up questions.
  static const spectatorAgesNote = 'Curious minds of all ages are welcome. '
      'Middle schoolers and younger need a parent with them.';

  /// Whether this role must have a mobile number on file. Volunteers and
  /// admins do, because the volunteer hub is how the team reaches them; an
  /// account that onboarded before this was required is asked on sign-in.
  bool get requiresPhone =>
      this == SummitRole.volunteer || this == SummitRole.admin;

  /// The note shown under this role's phone field.
  String get phoneNote => switch (this) {
        SummitRole.volunteer => _volunteerPhoneNote,
        SummitRole.admin => _adminPhoneNote,
        _ => _phonePrivacyNote,
      };

  List<ProfileField> get onboardingFields => switch (this) {
        SummitRole.participant => const [
            ProfileField(
                key: 'school',
                label: 'School',
                required: true,
                schoolPicker: true),
            ProfileField(
                key: 'grade',
                label: 'Grade',
                required: true,
                helper: _studentGradeNote,
                gradePicker: true),
            ProfileField(
                key: 'phone',
                label: 'Mobile number (optional)',
                helper: _phonePrivacyNote,
                keyboardType: TextInputType.phone),
          ],
        SummitRole.volunteer => const [
            ProfileField(
                key: 'phone',
                label: 'Mobile number',
                required: true,
                hint: 'For day-of coordination',
                helper: _volunteerPhoneNote,
                keyboardType: TextInputType.phone),
          ],
        SummitRole.expert => const [
            ProfileField(
                key: 'title',
                label: 'Job title',
                required: true,
                hint: 'e.g. Senior Robotics Engineer'),
            ProfileField(
                key: 'company',
                label: 'Company or organization',
                required: true,
                hint: 'e.g. Lawrence Livermore National Laboratory'),
            ProfileField(
                key: 'expertise',
                label: 'Area of expertise',
                required: true,
                hint: 'e.g. Robotics, Bioengineering'),
            ProfileField(
                key: 'bio',
                label: 'Bio',
                required: true,
                lines: 4,
                hints: [
                  'I am a freelance graphic designer who builds brand identities for startups',
                  'I am a robotics engineer who designs warehouse automation systems',
                  'I am a biology researcher studying how coral reefs recover from bleaching',
                  'I am a software developer who builds apps for local nonprofits',
                  'I am a civil engineer who plans bike-friendly city streets',
                ]),
            ProfileField(
                key: 'phone',
                label: 'Mobile number (optional)',
                helper: _phonePrivacyNote,
                keyboardType: TextInputType.phone),
          ],
        SummitRole.parentSpectator => const [
            ProfileField(
                key: 'school',
                label: 'School',
                required: true,
                helper: "For a parent, your student's school.",
                schoolPicker: true),
          ],
        SummitRole.admin => const [
            ProfileField(
                key: 'phone',
                label: 'Mobile number',
                required: true,
                hint: 'For day-of coordination',
                helper: _adminPhoneNote,
                keyboardType: TextInputType.phone),
            ProfileField(
                key: 'grade',
                label: 'Grade (optional)',
                hint: 'e.g. 12',
                helper: _gradeNote,
                keyboardType: TextInputType.number,
                digitsOnly: true),
          ],
      };

  static SummitRole fromId(String? id) => SummitRole.values.firstWhere(
        (r) => r.name == id,
        orElse: () => SummitRole.participant,
      );
}

/// A user's app-facing profile — mirrors a row in the `profiles` table. Bound
/// to the auth account (and therefore the email) by [id], so it follows the
/// user across devices and across a future switch from OTP to Google sign-in.
class UserProfile {
  UserProfile({
    required this.id,
    required this.email,
    this.fullName = '',
    this.role = SummitRole.participant,
    this.onboarded = false,
    this.volunteerHours = 0,
    this.volunteerSubtype,
    this.canEditSessions = false,
    this.canPostAnnouncements = false,
    this.canCheckInFrontDesk = false,
    this.expertStatus,
    this.expertQueueSeenAt,
    this.pushEnabled = true,
    this.emailUpdates = true,
    this.codeOfConductVersion,
    this.photoConsent,
    this.tracksCodeOfConduct = false,
    this.beamentorSubmittedAt,
    this.beamentorVerifiedAt,
    this.tracksBeamentor = false,
    List<String>? managedDisciplines,
    Map<String, dynamic>? details,
  })  : managedDisciplines = managedDisciplines ?? const [],
        details = details ?? <String, dynamic>{};

  final String id;
  final String email;
  String fullName;
  SummitRole role;
  bool onboarded;

  /// Whose contact details EAF keeps for future programs, by the privacy
  /// policy. A spectator or volunteer who gave a grade is a student too.
  bool get isStudentOrExpert =>
      role == SummitRole.participant ||
      role == SummitRole.expert ||
      (details['grade']?.toString().trim() ?? '').isNotEmpty;

  /// Per-user app state, stored on the profile row so it follows the account
  /// across devices (was in-memory in AppState before Phase 1).
  double volunteerHours;

  /// The volunteer's subtype (EAF ambassador / parent / student), or null for
  /// non-volunteers. Set by the server from the sheet; read-only here.
  final VolunteerSubtype? volunteerSubtype;

  /// Fine-grained capabilities, all **server-owned** (set by the enforcement
  /// trigger from the Google Sheet; never written back by the app):
  ///   * [canEditSessions]      — create/edit (not delete) sessions in
  ///     [managedDisciplines] (EAF ambassadors by default).
  ///   * [canPostAnnouncements] — post announcements to a managed discipline.
  ///   * [canCheckInFrontDesk]  — mark any attendee arrived at the front desk.
  /// Admins implicitly have all of these regardless of the flags.
  final bool canEditSessions;
  final bool canPostAnnouncements;
  final bool canCheckInFrontDesk;

  /// Admin review of an expert account; null for other roles. Server-owned.
  final ExpertStatus? expertStatus;

  /// Admins: when they last opened Profile. The red badge on the Home avatar
  /// shows while an expert has been waiting for approval since then.
  DateTime? expertQueueSeenAt;

  /// The Push notifications switch in Profile (`profiles.notifications_enabled`).
  /// Off: no pushes to any of this account's phones. The bell and the in-app
  /// banner don't change. Written only through its own update, never by
  /// [toMap].
  bool pushEnabled;

  /// The Email updates switch in Profile (`profiles.email_updates`), shared
  /// with the website. Off: no Send a notification or one-time emails.
  /// Summit announcements, notices, the night-before schedule, sign-in codes and
  /// bug-report copies still arrive. The unsubscribe link in an email turns it
  /// off too.
  /// Written only through its own update, never by [toMap].
  bool emailUpdates;

  /// The Code of Conduct version this account agreed to, or null if it
  /// hasn't (code_of_conduct.sql).
  String? codeOfConductVersion;

  /// The Code of Conduct's photo permission answer: true grants, false does
  /// not, null if not answered (or an expert, whose policy has no question).
  bool? photoConsent;

  /// When the expert ticked "I have submitted my BeAMentor application", and
  /// when an organizer verified it (expert_beamentor.sql). Server-owned.
  DateTime? beamentorSubmittedAt;
  final DateTime? beamentorVerifiedAt;

  /// False when the row has no BeAMentor columns, so nobody is asked.
  final bool tracksBeamentor;

  /// A signed-up expert who still has to tick the BeAMentor box.
  bool get needsBeamentor =>
      role == SummitRole.expert &&
      onboarded &&
      tracksBeamentor &&
      beamentorSubmittedAt == null &&
      beamentorVerifiedAt == null;

  /// An expert who ticked the box and waits for an organizer to verify it.
  bool get awaitingBeamentorVerification =>
      role == SummitRole.expert &&
      tracksBeamentor &&
      beamentorSubmittedAt != null &&
      beamentorVerifiedAt == null;

  /// False when the profile row has no Code of Conduct columns yet (the SQL
  /// not run), so nobody is asked to agree to something that can't be saved.
  final bool tracksCodeOfConduct;

  /// Discipline ids a volunteer may manage, or `['*']` for a volunteer who
  /// manages every discipline. Set by the server (the allowlist enforcement
  /// trigger), read-only from the app's perspective. Empty for other roles.
  final List<String> managedDisciplines;

  /// True if this account may manage content in the given discipline (admins:
  /// always; volunteers: only when [canEditSessions] AND scoped to it — or the
  /// `*` wildcard).
  bool canManageDiscipline(String disciplineId) {
    if (role == SummitRole.admin) return true;
    if (role != SummitRole.volunteer || !canEditSessions) return false;
    return managedDisciplines.contains('*') ||
        managedDisciplines.contains(disciplineId);
  }

  /// True if this account may post an announcement targeting the given
  /// discipline (admins: any; volunteers: [canPostAnnouncements] AND scoped).
  bool canPostToDiscipline(String disciplineId) {
    if (role == SummitRole.admin) return true;
    if (role != SummitRole.volunteer || !canPostAnnouncements) return false;
    return managedDisciplines.contains('*') ||
        managedDisciplines.contains(disciplineId);
  }

  /// Student volunteers and EAF ambassadors must give a grade (it goes on the
  /// volunteer hours sheet). Parent volunteers don't; admins may.
  bool get needsGrade =>
      role == SummitRole.volunteer &&
      (volunteerSubtype == VolunteerSubtype.studentVolunteer ||
          volunteerSubtype == VolunteerSubtype.eafAmbassador);

  /// The sign-up fields this account edits on Edit profile: its role's
  /// [SummitRoleX.onboardingFields], plus a required grade for student
  /// volunteers and EAF ambassadors (asked after sign-up, once the subtype is
  /// known).
  List<ProfileField> get formFields => [
    ...role.onboardingFields,
    if (needsGrade) SummitRoleX.volunteerGradeField,
  ];

  /// Role-specific answers (phone, school, bio…) → `profiles.details` jsonb.
  final Map<String, dynamic> details;

  factory UserProfile.fromMap(Map<String, dynamic> row) => UserProfile(
        id: row['id'] as String,
        email: (row['email'] ?? '') as String,
        fullName: (row['full_name'] ?? '') as String,
        role: SummitRoleX.fromId(row['role'] as String?),
        onboarded: (row['onboarded'] ?? false) as bool,
        volunteerHours: (row['volunteer_hours'] as num?)?.toDouble() ?? 0,
        volunteerSubtype:
            VolunteerSubtypeX.fromId(row['volunteer_subtype'] as String?),
        canEditSessions: (row['can_edit_sessions'] ?? false) as bool,
        canPostAnnouncements: (row['can_post_announcements'] ?? false) as bool,
        canCheckInFrontDesk: (row['can_check_in_front_desk'] ?? false) as bool,
        expertStatus: ExpertStatus.fromId(row['expert_status'] as String?),
        expertQueueSeenAt: row['expert_queue_seen_at'] == null
            ? null
            : DateTime.parse(row['expert_queue_seen_at'] as String),
        pushEnabled: (row['notifications_enabled'] ?? true) as bool,
        emailUpdates: (row['email_updates'] ?? true) as bool,
        managedDisciplines:
            (row['managed_disciplines'] as List?)?.cast<String>() ?? const [],
        details: (row['details'] as Map?)?.cast<String, dynamic>() ?? {},
        codeOfConductVersion: row['code_of_conduct_version'] as String?,
        photoConsent: row['photo_consent'] as bool?,
        tracksCodeOfConduct: row.containsKey('code_of_conduct_version'),
        beamentorSubmittedAt: switch (row['beamentor_submitted_at']) {
          final String at => DateTime.tryParse(at)?.toLocal(),
          _ => null,
        },
        beamentorVerifiedAt: switch (row['beamentor_verified_at']) {
          final String at => DateTime.tryParse(at)?.toLocal(),
          _ => null,
        },
        tracksBeamentor: row.containsKey('beamentor_submitted_at'),
      );

  /// Columns the app writes back. Deliberately omits per-user state that has its
  /// own targeted update path (volunteer_hours) and any
  /// role-scope columns the server owns, so a profile save never clobbers them.
  Map<String, dynamic> toMap() => {
        'id': id,
        'email': email,
        'full_name': fullName,
        'role': role.id,
        'details': details,
        'onboarded': onboarded,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
}
