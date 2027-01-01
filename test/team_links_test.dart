import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:flutter_test/flutter_test.dart';

Session _s(String id, String title, String start, {int enrolled = 0}) =>
    Session(
      id: id,
      title: title,
      description: '',
      start: start,
      end: '16:00',
      room: '',
      expertName: '',
      disciplineId: 'techverse',
      disciplineName: 'TechVerse',
      capacity: 10,
      enrolled: enrolled,
    );

TeamProfile _member(List<String> links) => TeamProfile(
  id: 'm1',
  name: 'Sam Lee',
  role: 'Lead',
  section: TeamSection.ambassadors,
  leadsSection: false,
  affiliations: links,
);

void main() {
  final parts = [
    _s('pd-1', 'Product Design (Part 1)', '11:00'),
    _s('pd-2', 'Product Design (Part 2)', '14:00'),
    _s('ai', 'AI Playground', '12:00'),
  ];

  List<(String, String?)> read(String bio, List<String> links) => [
    for (final p in teamTextParts(bio, teamMentions(_member(links), parts)))
      (p.text, p.key),
  ];

  test('a bio links the tracks they lead and keeps every character', () {
    expect(
      read('I lead the Product Design track, and more!', ['product-design']),
      [
        ('I lead the ', null),
        ('Product Design track', 'product-design'),
        (', and more!', null),
      ],
    );
    expect(read('See TechVerse Engineering.', ['techverse-engineering'])[1], (
      'TechVerse Engineering',
      'techverse-engineering',
    ));
  });

  test('a track they do not lead, or half a word, is not a link', () {
    expect(read('AI Playground is fun.', ['product-design']), [
      ('AI Playground is fun.', null),
    ]);
    expect(read('I study epigenetics.', ['genetics']), [
      ('I study epigenetics.', null),
    ]);
  });

  test(
    'a track picked exactly: its Part, or any of theirs by the plain name',
    () {
      final links = ['session:pd-1', 'session:pd-2'];
      expect(read('Product Design (Part 2)', links), [
        ('Product Design (Part 2)', 'session:pd-2'),
      ]);
      expect(read('product design', links), [
        ('product design', 'session:pd-1+pd-2'),
      ]);
    },
  );

  test('the link opens Part 1, or Part 2 once Part 1 is full', () {
    expect(teamTrackDestination('product-design', parts)?.id, 'pd-1');
    final full = [
      _s('pd-1', 'Product Design (Part 1)', '11:00', enrolled: 10),
      parts[1],
    ];
    expect(teamTrackDestination('session:pd-1+pd-2', full)?.id, 'pd-2');
  });
}
