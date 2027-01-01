import 'models.dart';

/// This year's keynote speaker, as on the website's card (its
/// `src/models/keynote.ts`). The name and time people see come from the day's
/// shared parts (`summit_day_blocks`); this adds what those don't hold.
const keynoteName = 'Festus Ezeli';
const keynoteRoles = ['NBA Champion', 'Philanthropist', 'Mentor'];
const keynoteAbout =
    'A 2015 NBA champion with the Golden State Warriors. When knee injuries '
    'ended his playing career, he started over, and built a life of purpose.';
const keynotePortrait = 'assets/images/story/keynote_portrait.jpg';

/// Who is speaking and when, for the keynote card.
class Keynote {
  const Keynote({required this.speaker, this.time});

  final String speaker;

  /// "9:30 AM". Null until the day has loaded.
  final String? time;

  String get firstName => speaker.split(' ').first;

  /// Whether the portrait, roles and story in the app are this speaker's. If
  /// the database names someone else, only that name shows.
  bool get known => speaker == keynoteName;

  /// Null when the day says there is no speaker yet.
  static Keynote? of(List<DayBlock> blocks) {
    final block = blocks.where((b) => b.id == 'keynote').firstOrNull;
    if (block == null) return const Keynote(speaker: keynoteName);
    if (block.speaker.isEmpty ||
        block.speaker.toLowerCase().contains('announced')) {
      return null;
    }
    return Keynote(
      speaker: block.speaker,
      time: block.timeLabel.split(' – ').first,
    );
  }
}
