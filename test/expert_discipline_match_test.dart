import 'package:emerald_summit/models/expert_discipline_match.dart';
import 'package:flutter_test/flutter_test.dart';

String? pick({String? expertise, String? title, String? bio}) =>
    matchExpertDiscipline(
      expertise: expertise,
      title: title,
      bio: bio,
    ).disciplineId;

void main() {
  test('clear areas of expertise land in their discipline', () {
    const cases = {
      'Music': 'imaginex',
      'Music production': 'imaginex',
      'Theatre': 'imaginex',
      'Musical theater': 'imaginex',
      'Drama & Improv': 'imaginex',
      'Graphic design': 'imaginex',
      'Creative writing, poetry': 'imaginex',
      'Robotics': 'techverse',
      'Software engineering': 'techverse',
      'Machine learning / AI': 'techverse',
      'Civil engineering': 'techverse',
      'Product design': 'techverse',
      'CAD and 3D printing': 'techverse',
      'Genetics': 'biosphere',
      'Clinical psychology': 'biosphere',
      'Public health': 'biosphere',
      'Neuroscience': 'biosphere',
      'Astrophysics': 'novasphere',
      'Climate change and sustainability': 'novasphere',
      'Organic chemistry': 'novasphere',
      'Marine biology': 'novasphere',
      'Constitutional law': 'civicverse',
      'Public policy': 'civicverse',
      'Political science': 'civicverse',
      'Entrepreneurship': 'ventureverse',
      'Digital marketing': 'ventureverse',
      'Startups and venture capital': 'ventureverse',
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      expect(pick(expertise: key), value, reason: key);
    }
  });

  test('a phrase uses up the words inside it', () {
    // Music, not engineering.
    expect(pick(expertise: 'Sound engineer'), 'imaginex');
    // Not art.
    expect(pick(expertise: 'State of the art robotics'), 'techverse');
    expect(pick(expertise: 'Martial arts'), isNull);
    // Genetics, not software.
    expect(pick(expertise: 'Drug development'), 'biosphere');
    // Not acting, not drama.
    expect(pick(expertise: 'Acting director of operations'), isNull);
    // Cybersecurity, not an actor.
    expect(pick(expertise: 'Threat actor research'), 'techverse');
    // AI is not "art".
    expect(pick(expertise: 'Artificial intelligence'), 'techverse');
    // Literature reviews are not literature.
    expect(pick(expertise: 'Literature review methods'), isNull);
  });

  test('words that fit several disciplines decide nothing', () {
    for (final vague in [
      'Design',
      'Science',
      'Research',
      'Data',
      'Leadership',
      'Consulting',
      'Education',
      'Operations',
      'Director',
    ]) {
      final m = matchExpertDiscipline(expertise: vague);
      expect(m.found, isFalse, reason: vague);
      expect(m.candidates, isEmpty, reason: vague);
    }
  });

  test('answers that fit two disciplines ask, with both offered', () {
    final m = matchExpertDiscipline(expertise: 'Music and marketing');
    expect(m.found, isFalse);
    expect(m.candidates, ['ventureverse', 'imaginex']);

    expect(matchExpertDiscipline(expertise: 'Bioengineering').candidates, [
      'techverse',
      'biosphere',
    ]);
    expect(matchExpertDiscipline(expertise: 'Game design').candidates, [
      'techverse',
      'imaginex',
    ]);
    expect(matchExpertDiscipline(expertise: 'Music therapy').candidates, [
      'biosphere',
      'imaginex',
    ]);
  });

  test('a later answer can narrow a pair, never overrule the expertise', () {
    // The hint on the expertise field: robotics and bioengineering. The job
    // title settles it.
    expect(
      matchExpertDiscipline(
        expertise: 'Robotics, Bioengineering',
        title: 'Senior Robotics Engineer',
      ).disciplineId,
      'techverse',
    );
    // The expertise picks ImagineX; a startup in the bio does not move it.
    expect(
      pick(
        expertise: 'Graphic design',
        bio: 'I build brand identities for startups',
      ),
      'imaginex',
    );
    // Two different disciplines named in one answer always ask, whatever
    // the job title says.
    expect(
      matchExpertDiscipline(
        expertise: 'Music and marketing',
        title: 'Founder',
      ).candidates,
      ['ventureverse', 'imaginex'],
    );
    final narrowed = matchExpertDiscipline(
      expertise: 'Bioengineering',
      title: 'Geneticist',
    );
    expect(narrowed.disciplineId, 'biosphere');
    expect(narrowed.fields, ['expertise', 'title']);
    // A pair the title contradicts stays a pair.
    expect(
      matchExpertDiscipline(
        expertise: 'Game design',
        title: 'Attorney',
      ).candidates,
      ['techverse', 'imaginex'],
    );
  });

  test(
    'falls back to the job title, then the bio, when expertise says nothing',
    () {
      final byTitle = matchExpertDiscipline(
        expertise: 'Leadership',
        title: 'Trial attorney',
      );
      expect(byTitle.disciplineId, 'civicverse');
      expect(byTitle.fields, ['title']);

      final byBio = matchExpertDiscipline(
        expertise: 'Mentoring',
        title: 'Director',
        bio: 'I am a biology researcher studying how coral reefs recover',
      );
      // Biology alone fits BioSphere and NovaSphere.
      expect(byBio.candidates, ['biosphere', 'novasphere']);
      expect(byBio.fields, ['bio']);

      expect(matchExpertDiscipline().found, isFalse);
      expect(matchExpertDiscipline().candidates, isEmpty);
    },
  );

  test('the bio hints from sign-up land where they should', () {
    expect(
      pick(
        bio:
            'I am a robotics engineer who designs warehouse automation systems',
      ),
      'techverse',
    );
    expect(
      pick(
        bio: 'I am a software developer who builds apps for local nonprofits',
      ),
      'techverse',
    );
    expect(
      pick(bio: 'I am a civil engineer who plans bike-friendly city streets'),
      'techverse',
    );
    // Graphic design and startups: two disciplines, so it asks.
    expect(
      matchExpertDiscipline(
        bio:
            'I am a freelance graphic designer who builds brand identities '
            'for startups',
      ).candidates,
      ['ventureverse', 'imaginex'],
    );
  });

  test('only disciplines in the catalog are offered', () {
    final m = matchExpertDiscipline(expertise: 'Music').within(['techverse']);
    expect(m.found, isFalse);
    expect(m.candidates, isEmpty);

    final pair = matchExpertDiscipline(expertise: 'Music and marketing')
        .within(['imaginex', 'techverse']);
    expect(pair.disciplineId, 'imaginex');
  });
}
