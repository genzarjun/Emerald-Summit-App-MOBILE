import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models/models.dart';

/// The line above the My Day list, like the website's: how many tracks and
/// how much time the user has booked in tracks they registered for, then
/// either the volunteer note or, while a participate cap is set, how many of
/// the capped tracks they participate in.
class DaySummary extends StatelessWidget {
  const DaySummary({super.key});

  // Listens for itself: My Day builds this as a const child, which Flutter
  // skips when only the list around it rebuilds.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: appState,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.colorScheme.onSurfaceVariant;
    final booked = appState.mySessions
        .where((s) => !appState.isManaging(s.id))
        .fold<int>(
          0,
          (sum, s) => sum + (s.endMinutes - s.startMinutes).clamp(0, 24 * 60),
        );
    final count = appState.scheduleEntries.length;
    final cap = appState.maxParticipating;
    final note = appState.isVolunteer
        ? 'Volunteer tracks are assigned by an organizer.'
        : cap != null
            ? 'Participating in ${appState.participatingCount} of $cap tracks. '
                'You can spectate as many as you like.'
            : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              style: theme.textTheme.bodyLarge,
              children: [
                TextSpan(
                  text: '$count ${count == 1 ? 'track' : 'tracks'}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (booked > 0)
                  TextSpan(
                    text: '  ·  ${formatMinutes(booked)} booked',
                    style: TextStyle(color: dim),
                  ),
              ],
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(color: dim),
              ),
            ),
        ],
      ),
    );
  }
}
