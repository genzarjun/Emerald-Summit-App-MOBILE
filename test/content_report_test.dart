import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:emerald_summit/widgets/expert_card.dart';
import 'package:emerald_summit/widgets/report_content_sheet.dart';
import 'package:emerald_summit/widgets/team_card.dart';

class _Reports extends SampleBugReportsRepository {
  final sent = <(String, String, String, String, String?)>[];
  Object? refuse;

  @override
  Future<int> reportContent({
    required ReportTarget target,
    required ContentReportReason reason,
    String details = '',
    String? personId,
  }) async {
    if (refuse != null) throw refuse!;
    sent.add((target.kind, target.id, reason.code, details, personId));
    return 41;
  }
}

const _expert = PublicExpert(id: 'e1', name: 'Jane Doe', bio: 'I build robots.');
const _member = TeamProfile(
  id: 'lee',
  name: 'Lee Park',
  role: 'Track lead',
  section: TeamSection.eaf,
);

void main() {
  late _Reports reports;

  Future<void> pump(WidgetTester tester, Widget child) async {
    await getIt.reset();
    await configureBackend();
    reports = _Reports();
    getIt.unregister<BugReportsRepository>();
    getIt.registerSingleton<BugReportsRepository>(reports);
    tester.view.physicalSize = const Size(375 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets("an expert's card has no Report", (tester) async {
    await pump(
      tester,
      const ExpertCard(expert: _expert, accent: Colors.green),
    );
    expect(find.text('Report'), findsNothing);
  });

  testWidgets('a Team card can be reported', (tester) async {
    await pump(tester, const TeamCard(member: _member, accent: Colors.green));
    await tapText(tester, 'Report');
    expect(find.text("Report Lee Park's profile"), findsOneWidget);
    expect(find.text('What are you reporting?'), findsNothing);

    await tapText(tester, 'Send report');
    expect(find.text('Please pick a reason.'), findsOneWidget);
    expect(reports.sent, isEmpty);

    await tapText(tester, 'Inappropriate words or photo');
    await tapText(tester, 'Send report');
    expect(reports.sent, [('team_member', 'lee', 'inappropriate', '', null)]);
    expect(find.textContaining('Report #41'), findsOneWidget);
    await tapText(tester, 'Done');
    expect(find.text('Report sent'), findsNothing);
  });

  testWidgets('Something else needs a few words', (tester) async {
    await pump(tester, const TeamCard(member: _member, accent: Colors.green));
    await tapText(tester, 'Report');
    await tapText(tester, 'Something else');
    await tapText(tester, 'Send report');
    expect(find.text('Please tell us what is wrong.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Wrong photo');
    await tapText(tester, 'Send report');
    expect(reports.sent, [('team_member', 'lee', 'other', 'Wrong photo', null)]);
  });

  testWidgets('your own Team card has no Report', (tester) async {
    await pump(
      tester,
      const TeamCard(member: _member, accent: Colors.green, isPreview: true),
    );
    expect(find.text('Report'), findsNothing);
  });

  testWidgets('a project report can name a teammate', (tester) async {
    await pump(
      tester,
      const ReportButton(
        title: 'Report project or teammate',
        target: ReportTarget.project('s1'),
        projectName: 'Solar Rover',
        people: [TeamMember(id: 'u2', name: 'Ben Ortiz')],
      ),
    );
    await tapText(tester, 'Report');
    expect(find.text('The project, "Solar Rover"'), findsOneWidget);
    await tapText(tester, 'Ben Ortiz');
    await tapText(tester, 'Bullying or harassment');
    await tapText(tester, 'Send report');
    expect(reports.sent, [('project', 's1', 'bullying', '', 'u2')]);
  });

  testWidgets('a refusal is shown in words and can be retried', (tester) async {
    await pump(tester, const TeamCard(member: _member, accent: Colors.green));
    reports.refuse = Exception('too_many_reports');
    await tapText(tester, 'Report');
    await tapText(tester, 'False information');
    await tapText(tester, 'Send report');
    expect(find.textContaining("You've sent a lot of reports"), findsOneWidget);
    reports.refuse = null;
    await tapText(tester, 'Send report');
    expect(reports.sent, hasLength(1));
  });
}
