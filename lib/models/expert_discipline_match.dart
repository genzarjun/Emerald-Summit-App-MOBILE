/// Which discipline an expert's sign-up answers point to, for opening Pick
/// your tracks in the right place.
///
/// It reads the area of expertise first, then the job title, then the bio
/// (never the company: "Lawrence Livermore National Laboratory" says nothing
/// about the person). Each field is searched for words and phrases that only
/// belong to one discipline ("music", "attorney", "genetics"). Phrases are
/// tried longest first and use up the words they match, so "sound engineer"
/// counts as music, never as "engineer", and "state of the art" is not art.
///
/// Wrong is worse than unknown, so it only names one discipline when the
/// first answer with any match points to exactly one: every phrase found in
/// it shares that discipline ("Robotics, Bioengineering" is TechVerse,
/// because bioengineering fits TechVerse and BioSphere). An answer that names
/// two different disciplines ("Music and marketing") always asks. A phrase
/// that fits two on its own ("bioengineering", "game design") leaves a pair a
/// later answer may narrow ("Bioengineering" with the job title "Robotics
/// engineer" is TechVerse). Words that fit several disciplines ("design",
/// "science", "research", "data", "director") are left out on purpose.
class ExpertDisciplineMatch {
  const ExpertDisciplineMatch({
    this.disciplineId,
    this.candidates = const [],
    this.fields = const [],
  });

  /// The one discipline the answers point to, or null.
  final String? disciplineId;

  /// Every discipline the answers fit, when there is no single one. Empty
  /// when nothing matched.
  final List<String> candidates;

  /// The answers that decided it, in order: `expertise`, `title`, `bio`.
  final List<String> fields;

  bool get found => disciplineId != null;

  /// [disciplineId] or [candidates], limited to the disciplines that exist.
  ExpertDisciplineMatch within(Iterable<String> ids) {
    final known = {for (final id in ids) id.toLowerCase()};
    if (disciplineId != null && known.contains(disciplineId)) return this;
    final left = [
      for (final c in disciplineId == null ? candidates : [disciplineId!])
        if (known.contains(c)) c,
    ];
    return left.length == 1
        ? ExpertDisciplineMatch(disciplineId: left.single, fields: fields)
        : ExpertDisciplineMatch(candidates: left, fields: fields);
  }
}

const _tech = 'techverse';
const _venture = 'ventureverse';
const _bio = 'biosphere';
const _nova = 'novasphere';
const _civic = 'civicverse';
const _imagine = 'imaginex';

/// Phrase → the disciplines it belongs to. An empty set uses the words up
/// without counting for anything. Written already normalized: lower case,
/// single spaces, no punctuation. A trailing "s" or "es" also matches.
const Map<String, Set<String>> _phrases = {
  // Used up so they don't count for the shorter words inside them.
  'state of the art': {},
  'martial art': {},
  'culinary art': {},
  'liberal art': {},
  'art of': {},
  'scientific literature': {},
  'research literature': {},
  'literature review': {},
  'real estate developer': {},
  'property developer': {},
  'curriculum developer': {},
  'social engineering': {},
  'financial engineering': {},
  'financial health': {},
  'instructional design': {},
  'experimental design': {},
  'medical coding': {},
  'thin film': {},
  'moore s law': {},
  'acting director': {},
  'acting chair': {},
  'acting head': {},
  'bad actor': {},
  'in law': {},
  'business climate': {},
  'political climate': {},
  'environmental design': {},

  // Two disciplines at once.
  'bioengineering': {_bio, _tech},
  'bioengineer': {_bio, _tech},
  'biomedical engineering': {_bio, _tech},
  'biomedical engineer': {_bio, _tech},
  'medical device': {_bio, _tech},
  'medical imaging': {_bio, _tech},
  'health tech': {_bio, _tech},
  'bioinformatics': {_bio, _tech},
  'computational biology': {_bio, _tech},
  'environmental engineering': {_nova, _tech},
  'environmental engineer': {_nova, _tech},
  'materials science': {_nova, _tech},
  'space exploration': {_nova, _tech},
  'game design': {_tech, _imagine},
  'game designer': {_tech, _imagine},
  'ux': {_tech, _imagine},
  'ui ux': {_tech, _imagine},
  'user experience': {_tech, _imagine},
  'interaction design': {_tech, _imagine},
  'web design': {_tech, _imagine},
  'web designer': {_tech, _imagine},
  '3d modeling': {_tech, _imagine},
  'sales engineer': {_tech, _venture},
  'product management': {_tech, _venture},
  'product manager': {_tech, _venture},
  'legal tech': {_civic, _tech},
  'tech policy': {_civic, _tech},
  'technology policy': {_civic, _tech},
  'ai policy': {_civic, _tech},
  'ai ethics': {_civic, _tech},
  'civic tech': {_civic, _tech},
  'health policy': {_bio, _civic},
  'bioethics': {_bio, _civic},
  'environmental policy': {_nova, _civic},
  'environmental law': {_nova, _civic},
  'climate policy': {_nova, _civic},
  'energy policy': {_nova, _civic},
  'biology': {_bio, _nova},
  'biologist': {_bio, _nova},
  'biochemistry': {_bio, _nova},
  'biochemist': {_bio, _nova},
  'economics': {_venture, _civic},
  'economist': {_venture, _civic},
  'journalism': {_imagine, _civic},
  'journalist': {_imagine, _civic},
  'mathematics': {_nova, _tech},
  'mathematician': {_nova, _tech},

  // TechVerse: computer science, AI, engineering, CAD, product design.
  'software': {_tech},
  'developer': {_tech},
  'programmer': {_tech},
  'programming': {_tech},
  'coding': {_tech},
  'computer science': {_tech},
  'computer scientist': {_tech},
  'computer engineering': {_tech},
  'computing': {_tech},
  'cybersecurity': {_tech},
  'cyber security': {_tech},
  'information security': {_tech},
  'data science': {_tech},
  'data scientist': {_tech},
  'data engineer': {_tech},
  'data analyst': {_tech},
  'machine learning': {_tech},
  'deep learning': {_tech},
  'neural network': {_tech},
  'artificial intelligence': {_tech},
  'ai': {_tech},
  'genetic algorithm': {_tech},
  'threat actor': {_tech},
  'robotics': {_tech},
  'robot': {_tech},
  'engineer': {_tech},
  'engineering': {_tech},
  'aerospace': {_tech},
  'aeronautic': {_tech},
  'hardware': {_tech},
  'firmware': {_tech},
  'embedded system': {_tech},
  'electronics': {_tech},
  'semiconductor': {_tech},
  'circuit design': {_tech},
  'chip design': {_tech},
  'cloud computing': {_tech},
  'devops': {_tech},
  'cad': {_tech},
  'cadathon': {_tech},
  'computer aided design': {_tech},
  'solidworks': {_tech},
  'autocad': {_tech},
  '3d printing': {_tech},
  'product design': {_tech},
  'product designer': {_tech},
  'industrial design': {_tech},
  'industrial designer': {_tech},
  'mechanical design': {_tech},
  'ceramic engineering': {_tech},

  // VentureVerse: entrepreneurship and marketing.
  'entrepreneur': {_venture},
  'entrepreneurship': {_venture},
  'entrepreneurial': {_venture},
  'founder': {_venture},
  'cofounder': {_venture},
  'co founder': {_venture},
  'startup': {_venture},
  'start up': {_venture},
  'venture capital': {_venture},
  'venture capitalist': {_venture},
  'angel investor': {_venture},
  'investor': {_venture},
  'marketing': {_venture},
  'marketer': {_venture},
  'advertising': {_venture},
  'branding': {_venture},
  'brand strategy': {_venture},
  'brand manager': {_venture},
  'public relations': {_venture},
  'social media': {_venture},
  'sales': {_venture},
  'business development': {_venture},
  'small business': {_venture},
  'business owner': {_venture},
  'business strategy': {_venture},
  'business administration': {_venture},
  'mba': {_venture},
  'e commerce': {_venture},
  'ecommerce': {_venture},
  'shark tank': {_venture},

  // BioSphere: psychology, genetics, health sciences.
  'psychology': {_bio},
  'psychologist': {_bio},
  'psychiatry': {_bio},
  'psychiatrist': {_bio},
  'psychotherapist': {_bio},
  'therapist': {_bio},
  'therapy': {_bio},
  'mental health': {_bio},
  'behavioral science': {_bio},
  'cognitive science': {_bio},
  'neuroscience': {_bio},
  'neuroscientist': {_bio},
  'genetics': {_bio},
  'geneticist': {_bio},
  'genetic': {_bio},
  'genomics': {_bio},
  'dna': {_bio},
  'crispr': {_bio},
  'drug developer': {_bio},
  'drug development': {_bio},
  'drug discovery': {_bio},
  'biotech': {_bio},
  'biotechnology': {_bio},
  'molecular biology': {_bio},
  'cell biology': {_bio},
  'microbiology': {_bio},
  'microbiologist': {_bio},
  'immunology': {_bio},
  'virology': {_bio},
  'biomedical': {_bio},
  'medicine': {_bio},
  'medical': {_bio},
  'physician': {_bio},
  'surgeon': {_bio},
  'surgery': {_bio},
  'nurse': {_bio},
  'nursing': {_bio},
  'pharmacist': {_bio},
  'pharmacy': {_bio},
  'pharmaceutical': {_bio},
  'pharmacology': {_bio},
  'dentist': {_bio},
  'dental': {_bio},
  'dentistry': {_bio},
  'veterinarian': {_bio},
  'public health': {_bio},
  'epidemiology': {_bio},
  'epidemiologist': {_bio},
  'health science': {_bio},
  'healthcare': {_bio},
  'health care': {_bio},
  'health': {_bio},
  'kinesiology': {_bio},
  'nutrition': {_bio},
  'nutritionist': {_bio},
  'dietitian': {_bio},
  'pediatric': {_bio},
  'pediatrician': {_bio},
  'oncology': {_bio},
  'cardiology': {_bio},
  'radiology': {_bio},
  'clinical': {_bio},
  'anatomy': {_bio},
  'physiology': {_bio},

  // NovaSphere: core sciences, climate change and sustainability.
  'physics': {_nova},
  'physicist': {_nova},
  'astrophysics': {_nova},
  'astrophysicist': {_nova},
  'astronomy': {_nova},
  'astronomer': {_nova},
  'space science': {_nova},
  'planetary science': {_nova},
  'chemistry': {_nova},
  'chemist': {_nova},
  'geology': {_nova},
  'geologist': {_nova},
  'geoscience': {_nova},
  'earth science': {_nova},
  'oceanography': {_nova},
  'oceanographer': {_nova},
  'meteorology': {_nova},
  'meteorologist': {_nova},
  'atmospheric science': {_nova},
  'climate': {_nova},
  'climatologist': {_nova},
  'sustainability': {_nova},
  'sustainable': {_nova},
  'renewable energy': {_nova},
  'renewables': {_nova},
  'clean energy': {_nova},
  'solar energy': {_nova},
  'conservation': {_nova},
  'environmental science': {_nova},
  'environmental scientist': {_nova},
  'environmental': {_nova},
  'ecology': {_nova},
  'ecologist': {_nova},
  'marine biology': {_nova},
  'marine biologist': {_nova},
  'zoology': {_nova},
  'botany': {_nova},
  'wildlife': {_nova},

  // CivicVerse: mock trial, government, policy and rights.
  'law': {_civic},
  'lawyer': {_civic},
  'attorney': {_civic},
  'legal': {_civic},
  'paralegal': {_civic},
  'judicial': {_civic},
  'judiciary': {_civic},
  'litigation': {_civic},
  'litigator': {_civic},
  'prosecutor': {_civic},
  'public defender': {_civic},
  'mock trial': {_civic},
  'courtroom': {_civic},
  'constitutional': {_civic},
  'civil rights': {_civic},
  'civil liberties': {_civic},
  'human rights': {_civic},
  'social justice': {_civic},
  'government': {_civic},
  'public policy': {_civic},
  'policy analyst': {_civic},
  'policy advisor': {_civic},
  'foreign policy': {_civic},
  'public administration': {_civic},
  'political science': {_civic},
  'politics': {_civic},
  'political': {_civic},
  'politician': {_civic},
  'civics': {_civic},
  'civic': {_civic},
  'city council': {_civic},
  'council member': {_civic},
  'mayor': {_civic},
  'legislature': {_civic},
  'legislative': {_civic},
  'legislator': {_civic},
  'senator': {_civic},
  'elected official': {_civic},
  'diplomat': {_civic},
  'diplomacy': {_civic},
  'international relations': {_civic},
  'urban planning': {_civic},
  'city planning': {_civic},
  'city planner': {_civic},
  'law enforcement': {_civic},
  'police': {_civic},

  // ImagineX: arts, literature, music, drama and improv.
  'art': {_imagine},
  'artist': {_imagine},
  'fine art': {_imagine},
  'art director': {_imagine},
  'painting': {_imagine},
  'painter': {_imagine},
  'illustration': {_imagine},
  'illustrator': {_imagine},
  'graphic design': {_imagine},
  'graphic designer': {_imagine},
  'fashion design': {_imagine},
  'fashion designer': {_imagine},
  'interior design': {_imagine},
  'interior designer': {_imagine},
  'set design': {_imagine},
  'costume design': {_imagine},
  'animation': {_imagine},
  'animator': {_imagine},
  'photography': {_imagine},
  'photographer': {_imagine},
  'sculpture': {_imagine},
  'sculptor': {_imagine},
  'ceramics': {_imagine},
  'music': {_imagine},
  'musician': {_imagine},
  'musical': {_imagine},
  'composer': {_imagine},
  'songwriter': {_imagine},
  'singer': {_imagine},
  'vocalist': {_imagine},
  'pianist': {_imagine},
  'piano': {_imagine},
  'guitar': {_imagine},
  'guitarist': {_imagine},
  'violin': {_imagine},
  'violinist': {_imagine},
  'cellist': {_imagine},
  'drummer': {_imagine},
  'orchestra': {_imagine},
  'choir': {_imagine},
  'audio engineer': {_imagine},
  'sound engineer': {_imagine},
  'sound design': {_imagine},
  'theatre': {_imagine},
  'theater': {_imagine},
  'drama': {_imagine},
  'improv': {_imagine},
  'actor': {_imagine},
  'actress': {_imagine},
  'acting coach': {_imagine},
  'playwright': {_imagine},
  'film': {_imagine},
  'filmmaker': {_imagine},
  'filmmaking': {_imagine},
  'cinematographer': {_imagine},
  'screenwriter': {_imagine},
  'screenwriting': {_imagine},
  'dance': {_imagine},
  'dancer': {_imagine},
  'choreographer': {_imagine},
  'choreography': {_imagine},
  'literature': {_imagine},
  'literary': {_imagine},
  'poetry': {_imagine},
  'poet': {_imagine},
  'novelist': {_imagine},
  'creative writing': {_imagine},
  'fiction': {_imagine},
};

/// Longest phrases first, so the long ones use their words up first.
final List<(RegExp, Set<String>)> _patterns = () {
  final keys = _phrases.keys.toList()
    ..sort((a, b) {
      final words = b.split(' ').length.compareTo(a.split(' ').length);
      return words != 0 ? words : b.length.compareTo(a.length);
    });
  return [
    for (final k in keys)
      (
        RegExp('(?<![a-z0-9])${RegExp.escape(k)}(?:s|es)?(?![a-z0-9])'),
        _phrases[k]!,
      ),
  ];
}();

String _normalize(String t) => t
    .toLowerCase()
    .replaceAll('&', ' and ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

/// The disciplines of each phrase found in one answer.
List<Set<String>> _phrasesIn(String? text) {
  var t = ' ${_normalize(text ?? '')} ';
  final found = <Set<String>>[];
  for (final (pattern, ids) in _patterns) {
    if (!pattern.hasMatch(t)) continue;
    if (ids.isNotEmpty) found.add(ids);
    t = t.replaceAll(pattern, ' | ');
  }
  return found;
}

/// The disciplines one answer points to, all of them.
Set<String> disciplinesIn(String? text) => {
  for (final ids in _phrasesIn(text)) ...ids,
};

/// The discipline an expert's sign-up answers point to (see
/// [ExpertDisciplineMatch]).
ExpertDisciplineMatch matchExpertDiscipline({
  String? expertise,
  String? title,
  String? bio,
}) {
  const order = [_tech, _venture, _bio, _nova, _civic, _imagine];
  List<String> sorted(Set<String> ids) => [
    for (final id in order)
      if (ids.contains(id)) id,
  ];
  Set<String>? fit;
  final used = <String>[];
  for (final (field, text) in [
    ('expertise', expertise),
    ('title', title),
    ('bio', bio),
  ]) {
    final phrases = _phrasesIn(text);
    if (phrases.isEmpty) continue;
    // What every phrase in this answer shares.
    final shared = phrases.skip(1).fold({
      ...phrases.first,
    }, (a, b) => a.intersection(b));
    if (fit == null) {
      used.add(field);
      if (shared.isEmpty) {
        // It names two different disciplines: ask.
        return ExpertDisciplineMatch(
          candidates: sorted({for (final p in phrases) ...p}),
          fields: used,
        );
      }
      fit = shared;
    } else {
      // A later answer can narrow a pair down, never widen or contradict it.
      final narrowed = fit.intersection(shared);
      if (narrowed.isEmpty || narrowed.length == fit.length) continue;
      used.add(field);
      fit = narrowed;
    }
    if (fit.length == 1) {
      return ExpertDisciplineMatch(disciplineId: fit.single, fields: used);
    }
  }
  if (fit == null) return const ExpertDisciplineMatch();
  return ExpertDisciplineMatch(candidates: sorted(fit), fields: used);
}
