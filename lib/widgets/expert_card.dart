import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../backend/repositories.dart';
import '../models/people.dart';
import '../screens/session_detail_screen.dart';
import 'discipline_vibe.dart';
import 'discipline_effects.dart';
import 'report_content_sheet.dart';

/// One expert card, the same everywhere (Experts page, a discipline's Experts
/// tab, track pages), like the website's `ExpertCard`: photo, name, title,
/// company, expertise, the About (six lines, then See more / See less in
/// place), and "Serving as an expert in" with each track as a tile. A small
/// LinkedIn icon in the top right corner opens their LinkedIn when they
/// attached it. There is no profile popup: the card is the whole profile.
/// Report is at the bottom of everyone's card but your own.
class ExpertCard extends StatelessWidget {
  const ExpertCard({super.key, required this.expert, required this.accent});

  final PublicExpert expert;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = expert;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExpertPhoto(expert: e, accent: accent, size: 64),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: e.linkedInUrl != null ? 28 : 0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              e.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (e.title != null)
                              Text(
                                e.title!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            if (e.company != null)
                              Text(
                                e.company!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: muted,
                              ),
                            if (e.expertise != null) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: .14),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  e.expertise!,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: accent,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (e.bio != null) ...[
                  const SizedBox(height: 12),
                  _ExpertAbout(bio: e.bio!, accent: accent),
                ],
                if (e.tracks.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Serving as an expert in',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  for (final t in e.tracks) ExpertTrackTile(track: t),
                ],
                if (e.id != appState.profile?.id)
                  ReportButton(
                    name: e.name,
                    title: "Report ${e.name}'s profile",
                    target: ReportTarget.expert(e.id),
                  ),
              ],
            ),
          ),
          if (e.linkedInUrl != null)
            Positioned(
              top: 6,
              right: 6,
              child: IconButton(
                tooltip: '${e.name} on LinkedIn',
                visualDensity: VisualDensity.compact,
                onPressed: () => launchUrl(
                  Uri.parse(e.linkedInUrl!),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const LinkedInIcon(size: 20),
              ),
            ),
        ],
      ),
    );
  }
}

/// The About, six lines, then See more / See less in place when longer.
class _ExpertAbout extends StatefulWidget {
  const _ExpertAbout({required this.bio, required this.accent});
  final String bio;
  final Color accent;

  @override
  State<_ExpertAbout> createState() => _ExpertAboutState();
}

class _ExpertAboutState extends State<_ExpertAbout> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.bio, style: style),
          maxLines: 6,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('About', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              widget.bio,
              style: style,
              maxLines: _open ? null : 6,
              overflow: _open ? null : TextOverflow.ellipsis,
            ),
            if (long)
              TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  foregroundColor: widget.accent,
                ),
                onPressed: () => setState(() => _open = !_open),
                child: Text(_open ? 'See less' : 'See more'),
              ),
          ],
        );
      },
    );
  }
}

/// A track an expert serves in, as a tile: the discipline's icon in its
/// color, the track name, the discipline under it, and an arrow. Opens the
/// track.
class ExpertTrackTile extends StatelessWidget {
  const ExpertTrackTile({super.key, required this.track});
  final ExpertTrack track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final discipline = appState.disciplines
        .where((d) => d.id == track.disciplineId)
        .firstOrNull;
    final vibe = DisciplineVibe.forKey(
      track.disciplineId,
      name: discipline?.name ?? '',
    );
    final session = appState.allSessions
        .where((s) => s.id == track.id)
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: session == null
              ? null
              : () => openSession(context, session, from: context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: vibe.background,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  // The discipline's 3D world in miniature, never an icon.
                  child: ExcludeSemantics(
                    child: DisciplineWorld(vibe: vibe, focus: Alignment.center),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (discipline != null)
                        Text(
                          discipline.name,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An expert's photo, or their initials on the accent color.
class ExpertPhoto extends StatelessWidget {
  const ExpertPhoto({
    super.key,
    required this.expert,
    required this.accent,
    this.size = 64,
  });

  final PublicExpert expert;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * .19);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .18),
        borderRadius: radius,
      ),
      alignment: Alignment.center,
      child: Text(
        expert.initials,
        style: TextStyle(
          color: accent,
          fontWeight: FontWeight.w700,
          fontSize: size * .3,
        ),
      ),
    );
    final url = expert.photoUrl;
    if (url == null) return fallback;
    return ClipRRect(
      borderRadius: radius,
      child: CachedNetworkImage(
        imageUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        placeholder: (_, _) => fallback,
        errorWidget: (_, _, _) => fallback,
      ),
    );
  }
}

/// LinkedIn's "in" mark in its blue.
class LinkedInIcon extends StatelessWidget {
  const LinkedInIcon({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF0A66C2),
        borderRadius: BorderRadius.circular(size * .18),
      ),
      alignment: Alignment.center,
      child: Text(
        'in',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * .58,
          height: 1,
        ),
      ),
    );
  }
}

/// A list of expert cards with the loading and empty states the website uses.
class ExpertList extends StatelessWidget {
  const ExpertList({
    super.key,
    required this.experts,
    required this.accent,
    required this.emptyText,
    this.error = false,
  });

  /// Null while loading.
  final List<PublicExpert>? experts;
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
        "Couldn't load the experts. Check your connection and try "
        'again.',
        style: muted,
      );
    }
    final list = experts;
    if (list == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (list.isEmpty) return Text(emptyText, style: muted);
    return Column(
      children: [
        for (final e in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ExpertCard(expert: e, accent: accent),
          ),
      ],
    );
  }
}
