import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/broadcast.dart';
import 'package:emerald_summit/screens/send_notification_screen.dart';
import 'package:emerald_summit/widgets/broadcast_previews.dart';

class _Fake implements BroadcastsRepository {
  final sentIds = <String>[];
  final tests = <BroadcastDraft>[];
  bool failOnce = false;

  @override
  Future<BroadcastStatus> fetchStatus() async =>
      const BroadcastStatus(emailCount: 99, pushEnabled: false);

  @override
  Future<String> sendTest(BroadcastDraft draft) async {
    tests.add(draft);
    return 'me@x.org';
  }

  @override
  Future<BroadcastRecord> send(String id, BroadcastDraft draft) async {
    sentIds.add(id);
    if (failOnce) {
      failOnce = false;
      throw BroadcastException.fromCode(null);
    }
    return BroadcastRecord(
      id: id,
      createdAt: DateTime(2026, 12, 24),
      subject: draft.subject,
      sent: 99,
    );
  }

  @override
  Future<BroadcastRecord> finish(String id) => throw UnimplementedError();
}

void main() {
  late _Fake fake;

  setUp(() async {
    await getIt.reset();
    await configureBackend();
    fake = _Fake();
    getIt
      ..unregister<BroadcastsRepository>()
      ..registerSingleton<BroadcastsRepository>(fake);
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SendNotificationScreen()));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> confirmSend(WidgetTester tester) async {
    await tapText(tester, 'Send to everyone');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Happy holiday',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Send'))
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'happy holidays',
    );
    await tester.pump();
    await tapText(tester, 'Send');
  }

  test('the preview footer is the one the server adds', () {
    final ts = File('supabase/functions/broadcast/render.ts')
        .readAsStringSync();
    expect(ts, contains(broadcastEmailFooter));
    expect(ts, contains(broadcastEmailAddress));
  });

  test('the design is the one the server uses, and so is the template', () {
    final ts = File('supabase/functions/_shared/email.ts').readAsStringSync();
    final template = File('EMAIL_TEMPLATE.html').readAsStringSync();
    for (final part in [emailCardOpen, emailCardFooter, emailCardClose]) {
      expect(ts, contains('`$part`'));
      expect(template, contains(part));
    }
    expect(ts, contains('`$emailCardAddress`'));
    // Pasted as it is, the template gets no second footer or card.
    expect(
      renderBroadcastEmail(template, 'Maya Lee'),
      template
          .replaceAll('{first name}', 'Maya')
          .replaceAll('{unsubscribe}', '#'),
    );
  });

  test('anything less than a whole page goes in the Summit design', () {
    final html = renderBroadcastEmail(
      '<header>Hi {first name}</header>',
      'Maya',
    );
    expect(html, startsWith(emailCardOpen));
    expect(html, contains('<header>Hi Maya</header>'));
    expect('Unsubscribe'.allMatches(html), hasLength(1));
    expect('4101 Dublin Blvd'.allMatches(html), hasLength(1));
    expect(html, endsWith(emailCardClose));
  });

  test('the footer goes inside the body, only when there is no link', () {
    final added = renderBroadcastEmail('<html><body>Hi</BODY></html>', 'Maya');
    expect(added, contains('CA 94568</div></BODY>'));

    final own = renderBroadcastEmail(
      '<p>Hi {first name}, <a href="{unsubscribe}">stop</a></p>',
      'Maya <b> Lee',
    );
    expect(
      own,
      '$emailCardOpen<p>Hi Maya, <a href="#">stop</a></p>'
      '$emailCardAddress$emailCardClose',
    );
    expect(renderBroadcastEmail('<p>{name}</p>', '<b>'), contains('&lt;b&gt;'));
    expect(fillBroadcastName('Hi {first name},', ' '), 'Hi,');
  });

  test('our address is always there, and only once', () {
    for (final html in [
      '<p>Hi</p>',
      '<p>Hi <a href="{unsubscribe}">stop</a></p>',
      '<p>Hi <a href="{unsubscribe}">stop</a> 4101 DUBLIN BLVD</p>',
      '<html><body>Hi</body></html>',
      '<html><body>Hi <a href="{unsubscribe}">stop</a></body></html>',
      '<html>Hi <a href="{unsubscribe}">stop</a> 4101 Dublin Blvd</html>',
    ]) {
      final out = renderBroadcastEmail(html, 'Maya').toLowerCase();
      expect('4101 dublin blvd'.allMatches(out), hasLength(1), reason: html);
    }
  });

  test('typing out the subject: every word, not emoji or punctuation', () {
    expect(
      typedOut('happy holidays first name', 'Happy holidays, {first name}! 🎄'),
      isTrue,
    );
    expect(typedOut('Can’t wait', "Can't wait"), isTrue);
    expect(typedOut('Happy', 'Happy holidays'), isFalse);
    expect(typedOut('', '🎄'), isFalse);
  });

  test('a mistyped placeholder is caught', () {
    for (final bad in ['Hi {first name', 'Hi {first_name}', '{unsub}']) {
      expect(hasBrokenPlaceholder(bad), isTrue, reason: bad);
    }
    for (final good in [
      'Hi {first name}, {Name} {unsubscribe}',
      '<style>p{color:red} .name{margin:0}</style>',
    ]) {
      expect(hasBrokenPlaceholder(good), isFalse, reason: good);
    }
  });

  testWidgets('the caution shows first, in capitals', (tester) async {
    await open(tester);
    expect(find.textContaining('CAUTION: NOTIFICATIONS'), findsOneWidget);
  });

  testWidgets('an email needs a subject and real HTML', (tester) async {
    await open(tester);
    await tapText(tester, 'Preview');
    expect(find.text('Add a subject.'), findsOneWidget);
    await tester.enterText(field('Email subject'), 'Hi');
    await tester.enterText(field('Email HTML'), 'just words');
    await tapText(tester, 'Preview');
    expect(find.textContaining("That isn't HTML"), findsOneWidget);
  });

  testWidgets('preview, test, then send; a retry keeps the same id', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(field('Email subject'), 'Happy holidays');
    await tester.enterText(field('Email HTML'), '<p>Hi</p>');
    await tapText(tester, 'Preview');
    expect(find.byType(EmailHtmlPreview), findsOneWidget);
    expect(find.textContaining('99 people'), findsOneWidget);

    await tapText(tester, 'Email me a test');
    expect(fake.tests, hasLength(1));
    expect(fake.sentIds, isEmpty);

    fake.failOnce = true;
    await confirmSend(tester);
    expect(find.byType(EmailHtmlPreview), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapText(tester, 'Preview');
    await confirmSend(tester);
    expect(fake.sentIds, hasLength(2));
    expect(fake.sentIds.toSet(), hasLength(1));
    // Back on the first page, cleared.
    expect(find.text('Happy holidays'), findsNothing);
  });

  test('a long push is cut between characters, never inside an emoji', () {
    final cut = pushPreviewBody('${'x' * 198}🎉 party on');
    expect(cut, '${'x' * 198}🎉…');
    expect(pushPreviewBody('Hi 🎉\n\nmore'), 'Hi 🎉');
  });

  test('the Sent list counts phones, not bell notes', () {
    BroadcastRecord push(int n) => BroadcastRecord(
      id: 'b',
      createdAt: DateTime(2026, 12, 24),
      pushTitle: 'Hi',
      pushCount: n,
    );
    expect(push(1).summary, 'Push sent to 1 person.');
    expect(push(3).summary, 'Push sent to 3 people.');
  });

  testWidgets('a push previews as typed but cannot be sent while off', (
    tester,
  ) async {
    await open(tester);
    await tapText(tester, 'Push');
    expect(field('Email HTML'), findsNothing);
    await tester.enterText(field('Push title'), 'The app is here');
    await tester.enterText(field('Push message'), 'Get it now');
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(PushPreview),
        matching: find.text('The app is here'),
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Preview');
    final send = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Send to everyone'),
    );
    expect(send.onPressed, isNull);
  });
}
