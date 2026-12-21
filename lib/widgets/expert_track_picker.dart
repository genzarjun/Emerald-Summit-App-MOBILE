import 'package:flutter/material.dart';

import '../models/models.dart';

/// Why an expert can't tick [s], or null when they can: a full track they
/// hold no seat in, or (while [conflictsOn]) one at the same time as a track
/// already [picked] or already on the rest of their day ([busy]). [all] is
/// every track that can be picked. Shared by [ExpertTrackPicker] and Pick
/// your tracks.
String? expertTrackBlockedReason(
  Session s, {
  required Set<String> picked,
  required List<Session> all,
  bool conflictsOn = true,
  List<Session> busy = const [],
  Set<String> held = const {},
}) {
  if (picked.contains(s.id)) return null;
  if (s.isFull && !held.contains(s.id)) return 'This track is full.';
  if (!conflictsOn) return null;
  for (final other in all) {
    if (other.id != s.id && picked.contains(other.id) && other.overlaps(s)) {
      return 'Same time as ${other.title}, which you picked.';
    }
  }
  for (final other in busy) {
    if (other.id != s.id && other.overlaps(s)) {
      return 'Same time as ${other.title}, already on your day.';
    }
  }
  return null;
}

/// Every track by discipline with its time and a search box, for picking the
/// tracks an expert serves in (the website's `ExpertTrackPicker`). Full
/// tracks, and while time conflicts are on, tracks overlapping one already
/// ticked or on the rest of the day ([busy]), are greyed out with the reason.
/// [held] are tracks the expert already has a seat in, so a full one stays
/// tickable for them.
class ExpertTrackPicker extends StatefulWidget {
  const ExpertTrackPicker({
    super.key,
    required this.disciplines,
    required this.picked,
    required this.onChanged,
    this.conflictsOn = true,
    this.busy = const [],
    this.held = const {},
  });

  final List<Discipline> disciplines;
  final Set<String> picked;
  final ValueChanged<Set<String>> onChanged;
  final bool conflictsOn;
  final List<Session> busy;
  final Set<String> held;

  @override
  State<ExpertTrackPicker> createState() => _ExpertTrackPickerState();
}

class _ExpertTrackPickerState extends State<ExpertTrackPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final all = [for (final d in widget.disciplines) ...d.sessions];
    final q = _query.trim().toLowerCase();
    final groups = [
      for (final d in widget.disciplines)
        (
          d,
          [
            for (final s in [
              ...d.sessions,
            ]..sort((a, b) => a.startMinutes.compareTo(b.startMinutes)))
              if (q.isEmpty ||
                  s.title.toLowerCase().contains(q) ||
                  d.name.toLowerCase().contains(q))
                s,
          ],
        ),
    ].where((g) => g.$2.isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search tracks',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: 8),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No tracks match that search.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final (d, sessions) in groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 4),
            child: Text(
              d.name,
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.primary,
              ),
            ),
          ),
          for (final s in sessions)
            Builder(
              builder: (context) {
                final reason = expertTrackBlockedReason(
                  s,
                  picked: widget.picked,
                  all: all,
                  conflictsOn: widget.conflictsOn,
                  busy: widget.busy,
                  held: widget.held,
                );
                final on = widget.picked.contains(s.id);
                return CheckboxListTile(
                  value: on,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: reason != null
                      ? null
                      : (v) {
                          final next = {...widget.picked};
                          if (v ?? false) {
                            next.add(s.id);
                          } else {
                            next.remove(s.id);
                          }
                          widget.onChanged(next);
                        },
                  title: Text(s.title),
                  subtitle: Text(
                    reason == null ? s.timeLabel : '${s.timeLabel} · $reason',
                  ),
                );
              },
            ),
        ],
      ],
    );
  }
}
