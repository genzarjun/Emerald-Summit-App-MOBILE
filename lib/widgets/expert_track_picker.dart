import 'package:flutter/material.dart';

import '../models/models.dart';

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

  /// Why [s] can't be ticked, or null when it can.
  String? _blocked(Session s, List<Session> all) {
    if (widget.picked.contains(s.id)) return null;
    if (s.isFull && !widget.held.contains(s.id)) return 'This track is full.';
    if (!widget.conflictsOn) return null;
    for (final other in all) {
      if (other.id != s.id &&
          widget.picked.contains(other.id) &&
          other.overlaps(s)) {
        return 'Same time as ${other.title}, which you picked.';
      }
    }
    for (final other in widget.busy) {
      if (other.id != s.id && other.overlaps(s)) {
        return 'Same time as ${other.title}, already on your day.';
      }
    }
    return null;
  }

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
                final reason = _blocked(s, all);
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
