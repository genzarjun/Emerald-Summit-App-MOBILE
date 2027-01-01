import 'package:emerald_summit/app_navigation.dart';
import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/keynote.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/screens/summit27_screen.dart';
import 'package:emerald_summit/screens/web_story_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/story_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DayBlock _keynote(String? speaker) => DayBlock.fromMap({
  'id': 'keynote',
  'title': 'Welcome and keynote',
  'start_time': '09:30',
  'end_time': '10:30',
  'required': true,
  'speaker': speaker,
});

Widget _app(Widget home) =>
    MaterialApp(theme: EmeraldTheme.light(), home: home);

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
  });

  group('the pages', () {
    test("the sky follows the phone's theme, or the time of day", () {
      DateTime at(int hour) => DateTime(2027, 1, 23, hour);
      expect(storySky(ThemeMode.light, at(22)), StorySky.morning);
      expect(storySky(ThemeMode.dark, at(12)), StorySky.night);
      expect(
        [
          for (final h in [6, 7, 11, 16, 19]) storySky(ThemeMode.system, at(h)),
        ],
        [
          StorySky.night,
          StorySky.morning,
          StorySky.day,
          StorySky.evening,
          StorySky.night,
        ],
      );
    });

    test('the address carries the screen and the theme, nothing personal', () {
      final uri = storyUri(
        WebStory.years,
        insets: const EdgeInsets.only(top: 62, bottom: 34),
        theme: ThemeMode.dark,
      );
      expect(uri.scheme, 'https');
      expect(uri.path, '/past-summits');
      expect(uri.queryParameters, {
        'in-app': '1',
        'top': '62',
        'bottom': '34',
        'theme': 'dark',
      });
    });

    test('only its own page opens inside it', () {
      final own = storyUri(
        WebStory.keynote,
        insets: EdgeInsets.zero,
        theme: ThemeMode.system,
      );
      StoryLink link(String address) => storyLink(WebStory.keynote, address);
      expect(link('$own'), StoryLink.stay);
      expect(
        link('${own.resolve('/keynote/flyer.jpg')}'),
        StoryLink.openOutside,
      );
      expect(
        link('https://www.openstreetmap.org/copyright'),
        StoryLink.openOutside,
      );
      for (final address in [
        '${own.resolve('/home')}',
        'https://example.com/keynote',
        'http://${own.host}/keynote',
        'https://me@${own.host}/keynote',
        'javascript:alert(1)',
        'not an address at all %',
      ]) {
        expect(link(address), StoryLink.refuse, reason: address);
      }
    });
  });

  group('the screen', () {
    Future<WebStoryScreenState> open(WidgetTester tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: Text('home'))));
      final context = tester.element(find.text('home'));
      openWebStory(context, WebStory.years);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      return tester.state(find.byType(WebStoryScreen));
    }

    testWidgets("says so when the page can't load, and tries again", (
      tester,
    ) async {
      final story = await open(tester);
      story.onMessage('failed');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Try again'), findsNothing);
      // Once it is drawn, a late failure doesn't cover it.
      story.onMessage('ready');
      story.onMessage('failed');
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Try again'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a photo over the page hides the close button', (tester) async {
      final story = await open(tester);
      story.onMessage('ready');
      await tester.pump(const Duration(seconds: 2));
      double shown() => tester
          .widget<AnimatedOpacity>(
            find
                .ancestor(
                  of: find.byIcon(Icons.close_rounded),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;
      expect(shown(), 1);
      story.onMessage('covered');
      await tester.pump(const Duration(seconds: 1));
      expect(shown(), 0);
      story.onMessage('uncovered');
      await tester.pump(const Duration(seconds: 1));
      expect(shown(), 1);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(WebStoryScreen), findsNothing);
    });

    testWidgets('Explore closes it on the Explore tab', (tester) async {
      rootTab.value = 0;
      final story = await open(tester);
      story.onMessage('something else');
      expect(find.byType(WebStoryScreen), findsOneWidget);
      story.onMessage('explore');
      await tester.pumpAndSettle();
      expect(find.byType(WebStoryScreen), findsNothing);
      expect(rootTab.value, kDiscoverTabIndex);
      rootTab.value = 0;
    });
  });

  group('the keynote', () {
    test('who it is comes from the shared day', () {
      expect(Keynote.of(const [])!.speaker, keynoteName);
      final festus = Keynote.of([_keynote('Festus Ezeli')])!;
      expect(
        (festus.known, festus.time, festus.firstName),
        (true, '9:30 AM', 'Festus'),
      );
      expect(Keynote.of([_keynote('Speaker to be announced')]), isNull);
      expect(Keynote.of([_keynote(null)]), isNull);
      expect(Keynote.of([_keynote('Ada Park')])!.known, isFalse);
    });

    testWidgets('someone else gets only their name, not his portrait', (
      tester,
    ) async {
      for (final (speaker, known) in [
        ('Festus Ezeli', true),
        ('Ada Park', false),
      ]) {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SingleChildScrollView(
                child: KeynoteCard(
                  key: ValueKey(speaker),
                  keynote: Keynote(speaker: speaker, time: '9:30 AM'),
                  dateLabel: 'Saturday, January 23, 2027',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(speaker), findsOneWidget);
        expect(
          find.text('Saturday, January 23, 2027, 9:30 AM'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Portrait of $keynoteName'),
          known ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('Meet '),
          known ? findsOneWidget : findsNothing,
        );
      }
    });
  });

  group("Home's Summit '27 section", () {
    Future<void> home(WidgetTester tester) async {
      tester.view.physicalSize = const Size(402, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await appState.loadCatalog();
      await tester.pumpWidget(
        _app(
          const Scaffold(body: SingleChildScrollView(child: Summit27Card())),
        ),
      );
      await tester.pump();
    }

    for (final (tile, story) in [
      ('Keynote', WebStory.keynote),
      ('EAF over the years', WebStory.years),
    ]) {
      testWidgets('$tile opens its page in one tap', (tester) async {
        await home(tester);
        await tester.tap(find.text(tile));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(
          tester.widget<WebStoryScreen>(find.byType(WebStoryScreen)).story,
          story,
        );
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('the Keynote tile opens Summit 27 until there is a speaker', (
      tester,
    ) async {
      await home(tester);
      appState.dayBlocks = [_keynote('Speaker to be announced')];
      await tester.pumpWidget(
        _app(
          const Scaffold(
            body: SingleChildScrollView(child: Summit27Card(key: Key('again'))),
          ),
        ),
      );
      expect(find.text('Who opens the day'), findsOneWidget);
      await tester.tap(find.text('Keynote'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(WebStoryScreen), findsNothing);
      expect(find.byType(Summit27Screen), findsOneWidget);
      expect(find.text('Coming soon'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets("another speaker's tile doesn't open his page", (tester) async {
      await appState.loadCatalog();
      appState.dayBlocks = [_keynote('Ada Park')];
      await tester.pumpWidget(
        _app(
          const Scaffold(body: SingleChildScrollView(child: Summit27Card())),
        ),
      );
      await tester.tap(find.text('Ada Park'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(WebStoryScreen), findsNothing);
      expect(find.byType(Summit27Screen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('VoiceOver reads all five tiles as buttons', (tester) async {
      await home(tester);
      for (final tile in [
        'Keynote',
        'Sponsors',
        'Experts',
        'Team',
        'EAF over the years',
      ]) {
        expect(
          tester.getSemantics(find.text(tile)),
          isSemantics(isButton: true, hasTapAction: true),
          reason: tile,
        );
      }
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: EmeraldTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 2000),
              textScaler: TextScaler.linear(1.8),
            ),
            child: const Scaffold(
              body: SingleChildScrollView(child: Summit27Card()),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('EAF over the years'), findsOneWidget);
    });
  });
}
