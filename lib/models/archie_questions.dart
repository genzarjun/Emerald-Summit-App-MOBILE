import 'user_profile.dart';

/// What Archie asks at sign-up. The words live in one place for the app and
/// the website: the `archie_questions` table (supabase/archie_questions.sql),
/// edited in Supabase → Table Editor. [builtIn] is the copy used when the
/// table can't be read or a row is missing; the website keeps the same one in
/// `src/models/archieQuestions.ts`.
class ArchieQuestions {
  const ArchieQuestions._(this._words);

  static const builtIn = ArchieQuestions._(_builtInWords);

  /// [rows] by id, over the built-in words. Blank and unknown rows are left out.
  factory ArchieQuestions.from(Map<String, String> rows) => ArchieQuestions._({
    for (final MapEntry(:key, :value) in _builtInWords.entries)
      key: switch (rows[key]?.trim()) {
        final String words when words.isNotEmpty => words,
        _ => value,
      },
  });

  final Map<String, String> _words;

  /// Every question's id, in the table's order.
  static Iterable<String> get ids => _builtInWords.keys;

  String operator [](String id) => _words[id]!;

  String name(SummitRole role) =>
      this[role == SummitRole.expert ? 'name_expert' : 'name'];

  /// "Hi Maya!", in front of the question right after the name.
  String greeting(String firstName) =>
      this['greeting'].replaceAll('{name}', firstName);

  String field(ProfileField f, SummitRole role) {
    final id = switch (f.key) {
      'school' when role == SummitRole.parentSpectator => 'school_spectator',
      'phone' => f.required ? 'phone_required' : 'phone_optional',
      _ => f.key,
    };
    return _words[id] ?? f.label;
  }

  static const _builtInWords = {
    'name':
        "Hi there! Let's get your experience for the Emerald Summit '27 "
        'started. What is your full name?',
    'name_expert':
        'Hi there. Thank you for choosing to serve as an expert for the '
        "Emerald Summit '27. Let's get your experience started. What is your "
        'full name?',
    'greeting': 'Hi {name}!',
    'role': 'How are you joining the Summit?',
    'school': 'Which school do you go to?',
    'school_spectator':
        "Which school is your student at? If you're a student, pick your own.",
    'grade': 'What grade are you in?',
    'parent_name':
        "Since you're in 8th grade, we need a parent or guardian's details. "
        'What is their full name?',
    'parent_phone':
        "What's their mobile number? Organizers use it to reach them about "
        'you.',
    'parent_email': "What's their email address?",
    'phone_required':
        "What's your mobile number? Organizers use it on Summit day.",
    'phone_optional': 'Want to add a mobile number? It is optional.',
    'title': "What's your job title?",
    'company': 'Where do you work?',
    'expertise': "What's your area of expertise?",
    'bio': 'Tell students about yourself. Please enter your bio.',
    'photo':
        'Add a headshot so students can recognize you. You can skip this and '
        "add one later in the 'Edit profile' section.",
  };
}
