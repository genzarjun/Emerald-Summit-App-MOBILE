import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/metrics.dart';
import '../models/models.dart';
import '../models/user_profile.dart';
import '../widgets/metrics_widgets.dart';
import 'expert_approvals_screen.dart';
import 'session_detail_screen.dart';

/// Who the Participants & spectators tab counts.
enum _Who { everyone, participating, spectating }

/// Profile → Metrics (organizers), in two tabs like the website:
/// **Participants & spectators** (people signed up for a track, the roster,
/// who is in no track yet, popular tracks, schools and grades) and
/// **Experts** (stages, who serves where, tracks with no expert). Counts
/// come from `fetch_summit_metrics`, which leaves test accounts out.
class MetricsScreen extends StatefulWidget {
  const MetricsScreen({super.key});

  @override
  State<MetricsScreen> createState() => _MetricsScreenState();
}

class _MetricsScreenState extends State<MetricsScreen> {
  SummitMetrics? _data;
  String? _error;
  bool _expertsTab = false;
  _Who _who = _Who.everyone;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final data = await metricsRepository.fetchSummitMetrics();
      if (mounted) setState(() => _data = data);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = "Couldn't load metrics. Pull down to try again.",
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('Metrics')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Participants & spectators'),
                  ),
                  ButtonSegment(value: true, label: Text('Experts')),
                ],
                selected: {_expertsTab},
                showSelectedIcon: false,
                onSelectionChanged: (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _expertsTab = v.first);
                },
              ),
              const SizedBox(height: 12),
              if (_error != null)
                EmptyMetric(_error!)
              else if (data == null)
                const Padding(
                  padding: EdgeInsets.only(top: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                if (data.testAccountsExcluded > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '${data.testAccountsExcluded} test '
                      '${data.testAccountsExcluded == 1 ? 'account is' : 'accounts are'} '
                      'left out of every number.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ...(_expertsTab ? _experts(data) : _people(data)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---- Participants & spectators -------------------------------------------

  List<Widget> _people(SummitMetrics data) {
    final accounts = [
      for (final p in data.people)
        if (p.role != SummitRole.expert) p,
    ];
    final byId = {for (final p in accounts) p.id: p};
    final allRegs = [
      for (final r in data.registrations)
        if (byId.containsKey(r.userId) && r.type != ParticipationType.expert) r,
    ];
    final regs = [
      for (final r in allRegs)
        if (switch (_who) {
          _Who.everyone => true,
          _Who.participating => r.type == ParticipationType.participant,
          _Who.spectating => r.type == ParticipationType.spectator,
        })
          r,
    ];
    final inTrack = {for (final r in allRegs) r.userId};
    final participating = {
      for (final r in allRegs)
        if (r.type == ParticipationType.participant) r.userId,
    };
    final spectating = {
      for (final r in allRegs)
        if (r.type == ParticipationType.spectator) r.userId,
    };
    final counted = {for (final r in regs) r.userId};
    final people = [for (final id in counted) byId[id]!];
    final schools = {
      for (final p in people)
        if (p.school != noSchoolLabel) p.school,
    };
    final sessions = {for (final s in appState.allSessions) s.id: s};

    // Participant and spectator accounts in no track.
    final students = accounts
        .where(
          (p) =>
              p.role == SummitRole.participant ||
              p.role == SummitRole.parentSpectator,
        )
        .toList();
    final idle = students.where((p) => !inTrack.contains(p.id)).toList();

    final byTrack = countBy([for (final r in regs) (r.sessionId, r.userId)]);
    final disciplineOrder = [for (final d in appState.disciplines) d.name];
    final bySchoolDiscipline = CrossTab.of(
      [
        for (final r in regs)
          (byId[r.userId]!.school, r.disciplineName, r.userId),
      ],
      columns: disciplineOrder,
      lastRow: noSchoolLabel,
    );
    final grades = {for (final p in people) p.grade}.toList()
      ..sort(compareGrades);
    final bySchoolGrade = CrossTab.of(
      [for (final p in people) (p.school, p.grade, p.id)],
      columns: grades,
      lastRow: noSchoolLabel,
    );

    final roster =
        people
            .where(
              (p) =>
                  _search.isEmpty ||
                  p.displayName.toLowerCase().contains(_search) ||
                  p.school.toLowerCase().contains(_search),
            )
            .toList()
          ..sort((a, b) => a.displayName.compareTo(b.displayName));

    return [
      StatTiles(
        stats: [
          ('Signed up for a track', '${inTrack.length}'),
          ('Participating', '${participating.length}'),
          ('Spectating', '${spectating.length}'),
          ('Schools', '${schools.length}'),
        ],
      ),
      const SizedBox(height: 12),
      MetricsFilter<_Who>(
        options: const [
          (_Who.everyone, 'Everyone'),
          (_Who.participating, 'Participating'),
          (_Who.spectating, 'Spectating'),
        ],
        selected: _who,
        onSelected: (w) => setState(() => _who = w),
      ),
      MetricsSection(
        title: 'Who is signed up',
        note: 'Everyone in at least one track. Tap someone to see their day.',
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by name or school',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) =>
                  setState(() => _search = v.trim().toLowerCase()),
            ),
            const SizedBox(height: 8),
            if (roster.isEmpty)
              const EmptyMetric('Nobody matches.')
            else
              for (final p in roster.take(200))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(p.displayName),
                  subtitle: Text(
                    [
                      p.role.label,
                      if (p.school != noSchoolLabel) p.school,
                      if (p.grade != noGradeLabel) 'Grade ${p.grade}',
                      '${allRegs.where((r) => r.userId == p.id).length} tracks',
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showDay(p, allRegs, sessions),
                ),
          ],
        ),
      ),
      MetricsSection(
        title: 'Signed up for the Summit, but not in a track',
        note: 'Accounts that finished sign-up and have not added a track.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final role in [
              SummitRole.participant,
              SummitRole.parentSpectator,
            ])
              Text(
                '${role.label}s: '
                '${idle.where((p) => p.role == role).length} of '
                '${students.where((p) => p.role == role).length}',
              ),
            if (idle.isNotEmpty)
              TextButton(
                onPressed: () => _showWho(idle),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Show who'),
              ),
          ],
        ),
      ),
      MetricsSection(
        title: 'How the numbers add up',
        note:
            'People counts each person once. Person and discipline pairs '
            'count a person once per discipline (the discipline charts add '
            'up to this). Track sign-ups count every track on every day.',
        child: StatTiles(
          stats: [
            ('People', '${counted.length}'),
            (
              'Person and discipline',
              '${{for (final r in regs) '${r.userId}|${r.disciplineId}'}.length}',
            ),
            ('Track sign-ups', '${regs.length}'),
          ],
        ),
      ),
      MetricsSection(
        title: 'Most popular tracks',
        child: BarList(
          rows: [
            for (final (id, n) in byTrack.take(10))
              (sessions[id]?.title ?? 'A removed track', n),
          ],
          total: counted.length,
          emptyText: 'Nobody has added a track yet.',
        ),
      ),
      MetricsSection(
        title: 'Interest by discipline',
        note: 'People in at least one track in each.',
        child: BarList(
          rows: countBy([for (final r in regs) (r.disciplineName, r.userId)]),
          total: counted.length,
          emptyText: 'Nobody has added a track yet.',
        ),
      ),
      if (schools.length > 1) ...[
        MetricsSection(
          title: 'Disciplines by school',
          note:
              'Someone in two Tech tracks counts once under Tech, so a row '
              'total can be less than its cells added up.',
          child: HeatTable(
            table: bySchoolDiscipline,
            cornerLabel: 'School',
            describe: (school, discipline, n) =>
                '$n ${n == 1 ? 'person' : 'people'} from $school in '
                '$discipline',
            emptyText: 'Nobody has added a track yet.',
          ),
        ),
        MetricsSection(
          title: 'Grades by school',
          note: 'People in a track, by school and grade.',
          child: HeatTable(
            table: bySchoolGrade,
            cornerLabel: 'School',
            describe: (school, grade, n) =>
                '$n ${n == 1 ? 'person' : 'people'} from $school'
                '${int.tryParse(grade) != null ? ' in grade $grade' : ' ($grade)'}',
            emptyText: 'Nobody has added a track yet.',
          ),
        ),
      ],
      MetricsSection(
        title: 'People in a track by grade',
        child: BarList(
          rows: countBy([
            for (final p in people) (p.grade, p.id),
          ], compare: compareGrades),
          total: people.length,
          emptyText: 'Nobody has added a track yet.',
        ),
      ),
    ];
  }

  void _showDay(
    MetricsPerson p,
    List<MetricsRegistration> regs,
    Map<String, Session> sessions,
  ) {
    final mine = [
      for (final r in regs)
        if (r.userId == p.id && sessions[r.sessionId] != null)
          (sessions[r.sessionId]!, r.type),
    ]..sort((a, b) => a.$1.startMinutes.compareTo(b.$1.startMinutes));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.displayName, style: theme.textTheme.titleLarge),
                SelectableText(p.email, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 12),
                for (final (s, type) in mine)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.title),
                    subtitle: Text('${s.timeLabel} · ${s.disciplineName}'),
                    trailing: Text(
                      type == ParticipationType.participant
                          ? 'Participating'
                          : 'Spectating',
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      openSession(context, s);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showWho(List<MetricsPerson> people) {
    final sorted = [...people]
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            for (final p in sorted)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(p.displayName),
                subtitle: Text('${p.role.label} · ${p.email}'),
              ),
          ],
        ),
      ),
    );
  }

  // ---- Experts ---------------------------------------------------------------

  List<Widget> _experts(SummitMetrics data) {
    final experts = [
      for (final p in data.people)
        if (p.role == SummitRole.expert) p,
    ]..sort((a, b) => a.displayName.compareTo(b.displayName));
    final expertIds = {for (final e in experts) e.id};
    final expertRegs = [
      for (final r in data.registrations)
        if (r.type == ParticipationType.expert && expertIds.contains(r.userId))
          r,
    ];
    final serving = {for (final r in expertRegs) r.userId};
    final sessions = {for (final s in appState.allSessions) s.id: s};
    int stage(ExpertStage s) => experts.where((e) => e.expertStage == s).length;
    final covered = {for (final r in expertRegs) r.sessionId};
    final noExpert = [
      for (final s in appState.allSessions)
        if (!covered.contains(s.id) &&
            !s.title.toLowerCase().contains('keynote'))
          s,
    ]..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final theme = Theme.of(context);

    return [
      StatTiles(
        stats: [
          ('Expert accounts', '${experts.length}'),
          ('Verified', '${stage(ExpertStage.verified)}'),
          ('Not verified', '${stage(ExpertStage.notVerified)}'),
          ('No BeAMentor yet', '${stage(ExpertStage.noBeamentor)}'),
        ],
      ),
      const SizedBox(height: 8),
      StatTiles(
        stats: [
          ('Serving in a track', '${serving.length}'),
          ('Not in a track yet', '${experts.length - serving.length}'),
        ],
      ),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ExpertApprovalsScreen(),
            ),
          ),
          child: const Text('Open Expert verification'),
        ),
      ),
      MetricsSection(
        title: 'Every expert',
        child: experts.isEmpty
            ? const EmptyMetric('No experts have signed up yet.')
            : Column(
                children: [
                  for (final e in experts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(e.displayName),
                      subtitle: Text(() {
                        final titles = [
                          for (final r in expertRegs)
                            if (r.userId == e.id)
                              sessions[r.sessionId]?.title ?? 'A removed track',
                        ];
                        return titles.isEmpty
                            ? 'Not in a track yet'
                            : titles.join(', ');
                      }()),
                      trailing: Text(
                        switch (e.expertStage) {
                          ExpertStage.verified => 'Verified',
                          ExpertStage.notVerified => 'Not verified',
                          _ => 'No BeAMentor yet',
                        },
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: e.expertStage == ExpertStage.verified
                              ? theme.colorScheme.primary
                              : const Color(0xFFD97706),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
      ),
      MetricsSection(
        title: 'Experts by discipline',
        child: BarList(
          rows: countBy([
            for (final r in expertRegs) (r.disciplineName, r.userId),
          ]),
          total: serving.length,
          emptyText: 'No experts are serving in a track yet.',
        ),
      ),
      MetricsSection(
        title: 'Tracks with no expert yet',
        note: 'Keynotes are left out.',
        child: noExpert.isEmpty
            ? const EmptyMetric('Every track has an expert.')
            : Column(
                children: [
                  for (final s in noExpert)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(s.title),
                      subtitle: Text('${s.disciplineName} · ${s.timeLabel}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openSession(context, s),
                    ),
                ],
              ),
      ),
    ];
  }
}
