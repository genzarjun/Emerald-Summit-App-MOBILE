import 'package:emerald_summit/models/calendar_layout.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

Session _s(
  String title,
  String start,
  String end, {
  bool chat = false,
  bool exhibit = false,
}) => Session(
  id: title,
  title: title,
  description: '',
  start: start,
  end: end,
  room: '',
  expertName: '',
  capacity: 10,
  enrolled: 0,
  disciplineId: 'techverse',
  disciplineName: 'TechVerse',
  spectateOnly: chat,
  teamExhibit: exhibit,
);

void main() {
  Map<String, PlacedTrack> day(String discipline, List<Session> sessions) => {
    for (final p in layoutSchedule(discipline, sessions)) p.session.title: p,
  };

  test('TechVerse keeps computer science on the left, engineering right', () {
    final placed = day('techverse', [
      _s('Engineering Exhibits', '10:45', '13:00'),
      _s('Computer Science Presentations', '10:45', '11:45'),
      _s('AI Playground', '14:00', '15:00'),
      _s('Product Design (Part 1)', '14:00', '15:00'),
    ]);
    expect(placed['Computer Science Presentations']!.lane, 0);
    expect(placed['Engineering Exhibits']!.lane, 1);
    expect(placed['AI Playground']!.lane, 0);
    expect(placed['Product Design (Part 1)']!.lane, 1);
    expect(placed.values.map((p) => p.lanes), everyElement(2));
  });

  test('other disciplines are one group, as wide as each part needs', () {
    final placed = day('biosphere', [
      _s('Genetics', '10:45', '11:45'),
      _s('Psychology', '10:45', '11:45'),
      _s('Health Sciences', '14:00', '15:00'),
    ]);
    expect((placed['Genetics']!.lane, placed['Psychology']!.lane), (0, 1));
    // Alone at 2:00, so it has the whole width.
    final health = placed['Health Sciences']!;
    expect((health.lane, health.span, health.lanes), (0, 2, 2));
  });

  test('a fireside chat lies over the exhibit running behind it', () {
    final placed = day('biosphere', [
      _s('Exhibits', '10:45', '13:00', exhibit: true),
      _s('Presentations', '10:45', '11:45'),
      _s('Fireside Chat', '11:45', '12:30', chat: true),
    ]);
    final chat = placed['Fireside Chat']!;
    expect(chat.onTop, isTrue);
    expect((chat.lane, chat.span), (0, 2));
    expect(placed['Exhibits']!.onTop, isFalse);
  });

  test('an empty day has nothing on it', () {
    expect(layoutSchedule('techverse', const []), isEmpty);
    expect(layoutSchedule('imaginex', const []), isEmpty);
  });
}
