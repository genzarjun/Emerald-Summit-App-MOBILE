import 'metrics.dart';
import 'models.dart';
import 'user_profile.dart';

/// How one track ticked on Pick your tracks at sign-up is joined.
class TrackJoin {
  const TrackJoin(this.session, this.type, {this.choice = false, this.block});

  final Session session;
  final ParticipationType type;

  /// Whether to show the Participate or Spectate switch.
  final bool choice;

  /// Why Participate is greyed out on the switch, or null.
  final String? block;
}

/// Whether [role] chooses between participating and spectating for each
/// track. Spectators only watch; experts serve.
bool choosesHowToJoin(SummitRole? role) =>
    role != SummitRole.parentSpectator && role != SummitRole.expert;

/// Why nobody can participate in [s], or null.
String? participateBlock(Session s) {
  if (s.spectateOnly) return 'This track is spectate only.';
  if (s.participationClosed) {
    return 'Sign-up to participate has closed. You can spectate.';
  }
  return null;
}

/// How each of the [picked] tracks is joined, in the order they were ticked.
/// Experts serve in them and spectators spectate. Everyone else starts on
/// participating, or what they switched a track to ([choices]); where nobody
/// can participate it is spectating, with the reason. Where an 8th grader
/// can't, it is spectating with no switch, so Participate isn't shown. [cap] is the
/// participation cap (null = none) and [participating] how many tracks they
/// already participate in; past it, the rest are spectated.
///
/// The website follows the same rules (`src/models/pickTracks.ts`), and
/// register_for_session enforces them all again.
List<TrackJoin> trackJoins(
  Iterable<Session> picked, {
  required SummitRole? role,
  Map<String, ParticipationType> choices = const {},
  String? grade,
  int? cap,
  int participating = 0,
}) {
  final middleSchool = participationGradeBlock(grade, false) != null;
  var count = participating;
  final joins = <TrackJoin>[];
  for (final s in picked) {
    if (!choosesHowToJoin(role)) {
      joins.add(
        TrackJoin(
          s,
          role == SummitRole.expert
              ? ParticipationType.expert
              : ParticipationType.spectator,
        ),
      );
      continue;
    }
    var block = participateBlock(s);
    if (participationGradeBlock(grade, s.allowEighthGraders) != null ||
        (middleSchool && block != null)) {
      joins.add(TrackJoin(s, ParticipationType.spectator));
      continue;
    }
    if (block == null && cap != null && count >= cap) {
      block =
          'You can participate in up to $cap tracks for now. You can '
          'spectate this one.';
    }
    final type = block != null
        ? ParticipationType.spectator
        : choices[s.id] ?? ParticipationType.participant;
    if (type == ParticipationType.participant) count++;
    joins.add(TrackJoin(s, type, choice: true, block: block));
  }
  return joins;
}
