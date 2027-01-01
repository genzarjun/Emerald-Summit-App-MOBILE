import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/repositories.dart';
import '../models/people.dart';
import '../screens/discipline_screen.dart';
import '../screens/session_detail_screen.dart';
import 'report_content_sheet.dart';

/// One Summit Team member: photo, name, role and bio, like the website's
/// Team cards. Used on the discipline Team tab and the Summit '27 Team tab.
class TeamCard extends StatefulWidget {
  const TeamCard({
    super.key,
    required this.member,
    required this.accent,
    this.isPreview = false,
  });

  final TeamProfile member;
  final Color accent;

  /// Someone looking at their own card, which has no Report.
  final bool isPreview;

  @override
  State<TeamCard> createState() => _TeamCardState();
}

class _TeamCardState extends State<TeamCard> {
  bool _open = false;

  /// One per link in the bio.
  final List<TapGestureRecognizer> _taps = [];

  void _clearTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clearTaps();
    super.dispose();
  }

  /// Opens the track or discipline [key] names: for a track, Part 1, or Part 2
  /// once Part 1 is full.
  void _follow(String key) {
    final track = teamTrackDestination(key, appState.allSessions);
    if (track != null) return openSession(context, track, from: context);
    final id = teamLinkDiscipline(key, appState.allSessions);
    final discipline = appState.disciplines
        .where((d) => d.id == id)
        .firstOrNull;
    if (discipline != null) openDiscipline(context, discipline, from: context);
  }

  /// The bio, with the tracks and disciplines they lead as links.
  TextSpan _bio() {
    _clearTaps();
    final m = widget.member;
    return TextSpan(
      children: [
        for (final part in teamTextParts(
          m.bio,
          teamMentions(m, appState.allSessions),
        ))
          if (part.key case final key?)
            TextSpan(
              text: part.text,
              recognizer:
                  (_taps..add(
                        TapGestureRecognizer()..onTap = () => _follow(key),
                      ))
                      .last,
              style: TextStyle(
                color: widget.accent,
                decoration: TextDecoration.underline,
                decorationColor: widget.accent.withValues(alpha: .5),
              ),
            )
          else
            TextSpan(text: part.text),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = widget.member;
    const size = 64.0;
    final radius = BorderRadius.circular(14);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: widget.accent.withValues(alpha: .18),
        borderRadius: radius,
      ),
      child: Text(
        m.initials,
        style: theme.textTheme.titleMedium?.copyWith(
          color: widget.accent,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              m.photoUrl == null
                  ? fallback
                  : ClipRRect(
                      borderRadius: radius,
                      child: CachedNetworkImage(
                        imageUrl: m.photoUrl!,
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => fallback,
                        errorWidget: (_, _, _) => fallback,
                      ),
                    ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (m.role.isNotEmpty)
                      Text(
                        m.role,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: widget.accent,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (m.bio.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text.rich(
              _bio(),
              maxLines: _open ? null : 4,
              overflow: _open ? null : TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
            if (m.bio.length > 220)
              TextButton(
                onPressed: () => setState(() => _open = !_open),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: widget.accent,
                ),
                child: Text(_open ? 'See less' : 'See more'),
              ),
          ],
          if (!widget.isPreview)
            ReportButton(
              name: m.name,
              title: "Report ${m.name}'s profile",
              target: ReportTarget.teamMember(m.id),
            ),
        ],
      ),
    );
  }
}

/// A list of [TeamCard]s with loading, empty and error states.
class TeamList extends StatelessWidget {
  const TeamList({
    super.key,
    required this.members,
    required this.accent,
    required this.emptyText,
    this.error = false,
  });

  /// Null while loading.
  final List<TeamProfile>? members;
  final Color accent;
  final String emptyText;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (error) {
      return Text(
        "Couldn't load the team. Check your connection and try "
        'again.',
        style: muted,
      );
    }
    final list = members;
    if (list == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (list.isEmpty) return Text(emptyText, style: muted);
    return Column(
      children: [
        for (final m in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TeamCard(member: m, accent: accent),
          ),
      ],
    );
  }
}
