import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/broadcast.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/announcement_compose_screen.dart';
import 'package:emerald_summit/widgets/broadcast_previews.dart';

class _Fake implements AnnouncementsRepository {
  final posted = <String>[];
  final asked = <String?>[];
  final tests = <String>[];
  bool failReach = false;
  int phones = 7;

  @override
  Future<AnnouncementReview> review({
    required String title,
    required String body,
    String? disciplineId,
    List<String> attachmentNames = const [],
  }) async {
    asked.add(disciplineId);
    if (failReach) throw StateError('offline');
    return AnnouncementReview(
      people: 118,
      emails: 104,
      phones: phones,
      pushTitle: 'Priya Shah posted to everyone',
      pushBody: title,
      subject: title,
      html: '<p>$body</p>',
    );
  }

  @override
  Future<String> emailTest({
    required String title,
    required String body,
    String? disciplineId,
    List<String> attachmentNames = const [],
  }) async {
    tests.add('$title: $body');
    return 'me@x.org';
  }

  @override
  Future<void> create({
    required String title,
    required String body,
    required String author,
    String audience = 'Everyone',
    bool pinned = false,
    String? disciplineId,
    List<AnnouncementAttachment> attachments = const [],
  }) async => posted.add('$title -> $audience');

  @override
  Future<List<Announcement>> fetch() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Fake fake;

  setUp(() async {
    await getIt.reset();
    await configureBackend();
    fake = _Fake();
    getIt
      ..unregister<AnnouncementsRepository>()
      ..registerSingleton<AnnouncementsRepository>(fake);
  });
  tearDown(() => appState.profile = null);

  Future<void> compose(WidgetTester tester, UserProfile profile) async {
    appState.profile = profile;
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const AnnouncementComposeScreen(),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Subject'),
      'Doors open at 9!',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Message'),
      'Use the main entrance.',
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
  }

  UserProfile admin() =>
      UserProfile(id: 'admin-1', email: 'a@b.com', role: SummitRole.admin);

  testWidgets(
    'a post to everyone shows the count and needs its subject typed',
    (tester) async {
      await compose(tester, admin());
      expect(fake.asked, [null]);
      expect(find.text('This will email 104 people'), findsOneWidget);
      expect(find.textContaining('118 people will see it'), findsOneWidget);
      expect(
        find.textContaining('7 people will get a phone notification'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(PushPreview),
          matching: find.text('Priya Shah posted to everyone'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('edit or delete'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Use the main entrance.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(fake.posted, isEmpty);

      await tester.tap(find.text('Post to everyone'));
      await tester.pumpAndSettle();
      final typed = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      final post = find.widgetWithText(FilledButton, 'Post');
      await tester.enterText(typed, 'Doors open');
      await tester.pump();
      expect(tester.widget<FilledButton>(post).onPressed, isNull);
      expect(fake.posted, isEmpty);

      await tester.enterText(typed, 'doors open at 9');
      await tester.pump();
      await tester.tap(post);
      await tester.pumpAndSettle();
      expect(fake.posted, ['Doors open at 9! -> Everyone']);
    },
  );

  testWidgets('the email shows, and a test goes only to yourself', (
    tester,
  ) async {
    await compose(tester, admin());
    expect(find.textContaining('Subject: Doors open at 9!'), findsOneWidget);
    expect(
      tester.widget<EmailHtmlPreview>(find.byType(EmailHtmlPreview)).html,
      '<p>Use the main entrance.</p>',
    );
    await tester.ensureVisible(find.text('Email me a test'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email me a test'));
    await tester.pumpAndSettle();
    expect(fake.tests, ['Doors open at 9!: Use the main entrance.']);
    expect(find.text('Test sent to me@x.org'), findsOneWidget);
    expect(fake.posted, isEmpty);
  });

  testWidgets('says so when no phone would get it', (tester) async {
    fake.phones = 0;
    await compose(tester, admin());
    expect(
      find.textContaining("won't send a phone notification to anyone"),
      findsOneWidget,
    );
  });

  testWidgets('Keep editing posts nothing and keeps the words', (tester) async {
    await compose(tester, admin());
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Doors open at 9!'), findsOneWidget);
    expect(fake.posted, isEmpty);
  });

  testWidgets('no count, no post, until it can be checked', (tester) async {
    fake.failReach = true;
    await compose(tester, admin());
    final post = find.widgetWithText(FilledButton, 'Post to everyone');
    expect(tester.widget<FilledButton>(post).onPressed, isNull);
    fake.failReach = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(post).onPressed, isNotNull);
    expect(fake.posted, isEmpty);
  });
}
