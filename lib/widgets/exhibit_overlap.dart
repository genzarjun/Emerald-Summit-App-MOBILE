import 'package:flutter/material.dart';

import '../models/exhibit_teams.dart';

/// Warns someone exhibiting as a team before they add a track at the same
/// time. It is the only time conflict a person can override, so it says what
/// to sort out with their team first. True when they add it anyway.
Future<bool> showAwayWarning(
  BuildContext context,
  List<AwayWarning> warnings,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final dim = theme.colorScheme.onSurfaceVariant;
      return AlertDialog(
        scrollable: true,
        title: const Text("You'll be away from your exhibit"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, w) in warnings.indexed) ...[
              if (i > 0) const Divider(height: 28),
              Text(w.overlap, style: TextStyle(color: dim)),
              const SizedBox(height: 12),
              Text(w.ask, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (w.gap != null) ...[
                const SizedBox(height: 12),
                GapNote(w.gap!),
              ],
              if (w.told != null) ...[
                const SizedBox(height: 12),
                Text(
                  w.told!,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add it anyway'),
          ),
        ],
      );
    },
  );
  return ok == true;
}

/// A time with nobody at the exhibit.
class GapNote extends StatelessWidget {
  const GapNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xFFFEF3C7) : const Color(0xFF451A03);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: .5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.warning_amber_rounded, size: 18, color: ink),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// On the exhibit: who on the team is away, and when. Nothing while everyone
/// is there.
class WhoIsAway extends StatelessWidget {
  const WhoIsAway({super.key, required this.team});
  final ExhibitTeam team;

  @override
  Widget build(BuildContext context) {
    final away = team.members.where((m) => m.away.isNotEmpty).toList();
    if (away.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return _Box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.groups_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Away from your exhibit',
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final m in away)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text('${m.isMe ? 'You' : m.name}: ${spansLabel(m.away)}'),
            ),
          const SizedBox(height: 6),
          if (team.gaps.isEmpty)
            const Text(
              'Please make sure at least one of you is at your exhibit the '
              "whole time. If it's left completely unattended, it will be "
              'taken down.',
            )
          else
            GapNote(
              'As of now, nobody on your team will be at your exhibit from '
              '${spansLabel(team.gaps)}. Decide together who can stay: an '
              'exhibit left completely unattended will be taken down.',
            ),
        ],
      ),
    );
  }
}

/// On the other track: that it takes the person away from their team's
/// exhibit.
class DuringYourExhibit extends StatelessWidget {
  const DuringYourExhibit({super.key, required this.team});
  final ExhibitTeam team;

  @override
  Widget build(BuildContext context) => _Box(
    child: Text(
      'This is during "${team.title}", where your team is exhibiting '
      '"${team.projectName}". Please make sure a teammate is there while '
      "you're away. If your exhibit is left completely unattended, it will "
      'be taken down.',
    ),
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: .18),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: theme.textTheme.bodyMedium,
        child: child,
      ),
    );
  }
}
