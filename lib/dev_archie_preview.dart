// DEV ONLY, not part of the app: runs Archie's sign-up on the in-memory
// sample backend, so it can be tried for any role without making a real
// account. Pick a role on the first screen (and whether the sign-in gave a
// name); when sign-up ends, or you tap Sign out, you come back to that list.
// "Jump to Pick your tracks" opens that step for any role: for an expert,
// with the area of expertise and job title you type, to see which discipline
// it opens in. An 8th grader can participate in only a few tracks. The
// catalog is the Summit's real six disciplines, not the older demo ones.
//
//   flutter run -t lib/dev_archie_preview.dart
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'backend/auth_service.dart';
import 'backend/sample/sample_backend.dart';
import 'backend/sample/sample_repositories.dart';
import 'backend/sample/sample_store.dart';
import 'backend/service_locator.dart';
import 'models/models.dart';
import 'models/user_profile.dart';
import 'screens/auth/archie_onboarding_screen.dart';
import 'screens/auth/beamentor_screen.dart';
import 'screens/auth/code_of_conduct_screen.dart';
import 'screens/auth/pick_tracks_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SampleStore();
  store.disciplines
    ..clear()
    ..addAll(_summitDisciplines);
  SampleBackend.register(getIt, store: store);
  getIt
    ..unregister<AuthService>()
    ..registerSingleton<AuthService>(_PreviewAuth());
  await appState.loadCatalog();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: EmeraldTheme.light(),
      darkTheme: EmeraldTheme.dark(),
      home: const _Preview(),
    ),
  );
}

/// Shows an expert's LinkedIn button; the photo itself needs the live backend.
class _PreviewAuth extends SampleAuthService implements LinkedInPhoto {
  @override
  bool get supportsLinkedIn => true;
  @override
  bool get hasLinkedIn => false;
  @override
  bool get hasLinkedInPhoto => false;
  @override
  Future<void> connectLinkedIn() async =>
      throw const AuthFailure('LinkedIn needs the live backend.');
  @override
  Future<Uint8List> fetchLinkedInPhoto() async => Uint8List(0);
}

class _Preview extends StatefulWidget {
  const _Preview();

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  int _run = 0;

  /// On: as after Google or Apple, which send the person's name.
  /// Off: as after an emailed code, which sends none.
  bool _nameFromSignIn = true;

  /// A brand-new account. Archie asks for the role first; any [role] but
  /// participant is already ticked, as when it was picked on the website.
  Future<void> _start(SummitRole role) async {
    appState.trackPickPending = false;
    final fresh = UserProfile(
      id: 'archie-preview-${++_run}',
      email: 'preview@example.com',
      fullName: _nameFromSignIn ? 'Maya Chen' : '',
      role: role,
      tracksCodeOfConduct: true,
      tracksBeamentor: true,
    );
    // Seed the sample store so the sign-up's save keeps the server-side
    // flags, and the Code of Conduct shows after it like in the real app.
    await profileRepository.save(fresh);
    appState.profile = fresh;
    setState(() {});
  }

  /// An expert who is past sign-up, Code of Conduct and BeAMentor, with
  /// these answers, straight into Pick your tracks.
  Future<void> _jump(String expertise, String title) async {
    final p = UserProfile.fromMap({
      'id': 'tracks-preview-${++_run}',
      'email': 'preview@example.com',
      'full_name': 'Maya Chen',
      'role': 'expert',
      'onboarded': true,
      'expert_status': 'approved',
      'beamentor_submitted_at': DateTime.now().toIso8601String(),
      'details': {
        'expertise': expertise,
        'title': title,
        'bio': '',
        'linkedin_visible': 'no',
      },
    });
    await profileRepository.save(p);
    appState.profile = p;
    await appState.loadSchedule();
    appState.trackPickPending = true;
    setState(() {});
  }

  /// Someone else who just finished sign-up, straight into Pick your tracks.
  Future<void> _jumpAs(SummitRole role, String grade) async {
    final p = UserProfile.fromMap({
      'id': 'tracks-preview-${++_run}',
      'email': 'preview@example.com',
      'full_name': 'Maya Chen',
      'role': role.id,
      'onboarded': true,
      'details': {
        'school': 'Emerald High School',
        'grade': grade,
        'phone': '9255550100',
      },
    });
    await profileRepository.save(p);
    appState.profile = p;
    await appState.loadSchedule();
    appState.trackPickPending = true;
    setState(() {});
  }

  void _reset() => setState(() => appState.profile = null);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        // Same order as the auth gate, up to the app itself.
        if (appState.profile == null) {
          return _RolePicker(
            onPick: _start,
            onJump: _jump,
            onJumpAs: _jumpAs,
            nameFromSignIn: _nameFromSignIn,
            onNameFromSignIn: (v) => setState(() => _nameFromSignIn = v),
          );
        }
        if (!appState.isOnboarded) {
          return ArchieOnboardingScreen(key: ValueKey(_run));
        }
        if (appState.needsCodeOfConduct) return const CodeOfConductScreen();
        // The demo account has no BeAMentor flag, so send experts through
        // it here; ticking it opens Pick your tracks, as in the real app.
        final p = appState.profile!;
        if (p.role == SummitRole.expert && p.beamentorSubmittedAt == null) {
          return const BeAMentorScreen();
        }
        if (appState.trackPickPending) {
          return const PickTracksScreen();
        }
        return _Done(onRestart: _reset);
      },
    );
  }
}

class _RolePicker extends StatefulWidget {
  const _RolePicker({
    required this.onPick,
    required this.onJump,
    required this.onJumpAs,
    required this.nameFromSignIn,
    required this.onNameFromSignIn,
  });

  final void Function(SummitRole) onPick;
  final void Function(String expertise, String title) onJump;
  final void Function(SummitRole role, String grade) onJumpAs;
  final bool nameFromSignIn;
  final ValueChanged<bool> onNameFromSignIn;

  @override
  State<_RolePicker> createState() => _RolePickerState();
}

class _RolePickerState extends State<_RolePicker> {
  final _expertise = TextEditingController(text: 'Music production');
  final _title = TextEditingController(text: 'Producer');

  static const _examples = [
    ('Music production', 'Producer'),
    ('Robotics, Bioengineering', 'Senior Robotics Engineer'),
    ('Constitutional law', 'Attorney'),
    ('Climate change', 'Research scientist'),
    ('Music and marketing', 'Founder'),
    ('Bioengineering', 'Geneticist'),
    ('Leadership', 'Director'),
  ];

  @override
  void dispose() {
    _expertise.dispose();
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onPick = widget.onPick;
    final nameFromSignIn = widget.nameFromSignIn;
    final onNameFromSignIn = widget.onNameFromSignIn;
    return Scaffold(
      appBar: AppBar(title: const Text('Archie sign-up preview')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Signed in with Google or Apple'),
            subtitle: const Text(
              'Fills in the name. Off is an emailed code, which has no name.',
            ),
            value: nameFromSignIn,
            onChanged: onNameFromSignIn,
          ),
          const SizedBox(height: 8),
          for (final r in SummitRole.values)
            Card(
              child: ListTile(
                title: Text(r.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onPick(r),
              ),
            ),
          const SizedBox(height: 24),
          Text(
            'Jump to Pick your tracks',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (label, role, grade) in const [
                ('Participant', SummitRole.participant, '11'),
                ('Participant, 8th grade', SummitRole.participant, '8'),
                ('Volunteer', SummitRole.volunteer, ''),
                ('Spectator', SummitRole.parentSpectator, ''),
                ('Organizer', SummitRole.admin, ''),
              ])
                ActionChip(
                  label: Text(label),
                  onPressed: () => widget.onJumpAs(role, grade),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'As an expert in',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (e, t) in _examples)
                ActionChip(
                  label: Text(e),
                  onPressed: () => setState(() {
                    _expertise.text = e;
                    _title.text = t;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _expertise,
            decoration: const InputDecoration(
              labelText: 'Area of expertise',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Job title',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => widget.onJump(_expertise.text, _title.text),
            child: const Text('Open Pick your tracks'),
          ),
        ],
      ),
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.onRestart});

  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final p = appState.profile!;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Signed up as ${p.role.label}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'The real app opens Home here.\n${p.fullName} · ${p.details}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onRestart,
                child: const Text('Try another role'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Session _track(
  String id,
  String disciplineId,
  String disciplineName,
  String title,
  String start,
  String end,
  int capacity,
) => Session(
  id: id,
  disciplineId: disciplineId,
  title: title,
  disciplineName: disciplineName,
  room: '',
  expertName: '',
  start: start,
  end: end,
  capacity: capacity,
  enrolled: 0,
  description: _descriptions[title] ?? '',
  spectateOnly: title.contains('Fireside') || title.contains('Panel'),
  allowEighthGraders: title.contains('Workshop') || title.contains('Exhibits'),
);

/// The tracks' published descriptions (copied Dec 22, 2026), for Details.
const _descriptions = <String, String>{
  'Product Design (Part 1)': 'Students turn real-world problems they have noticed into solutions using critical thinking and user-focused ideas. First, they learn how to communicate with people and run interviews to identify real challenges in their community. They then work with teammates, analyze their findings, and prototype their solutions. By the end of the workshop, they will be able to present their prototypes, get feedback from industry experts, and network.',
  'Computer Science Exhibits': 'Students display a computer science project for the general public and experts to review.\n\nThis track is different from Computer Science Presentations, where students present their project to experts.',
  'Computer Science Presentations (Part 1)': 'Students present computer science projects they have been working on and get detailed feedback from experts.',
  'Engineering Exhibits': 'Students display a finished or in-progress product they have worked on throughout the year, either as part of an engineering class or on their own, for the general public and experts to review.\n\nThis track is different from Engineering Presentations, where students actively present to a panel of judges.',
  'Engineering Presentations (Part 1)': 'Students present an engineering project they have been working on, individually or in a group, in an engineering class or outside of school, to a panel of experts in the field. The experts offer feedback and networking opportunities.',
  'Engineering Fireside Chat': 'A fireside chat with the Engineering experts during the morning break, in the Engineering Presentations room.',
  'Computer Science Fireside Chat': 'A fireside chat with the Computer Science experts during the morning break, in the Computer Science Presentations room.',
  'Engineering Presentations (Part 2)': 'Students present an engineering project they have been working on, individually or in a group, in an engineering class or outside of school, to a panel of experts in the field. The experts offer feedback and networking opportunities.',
  'Product Design (Part 2)': 'Students turn real-world problems they have noticed into solutions using critical thinking and user-focused ideas. First, they learn how to communicate with people and run interviews to identify real challenges in their community. They then work with teammates, analyze their findings, and prototype their solutions. By the end of the workshop, they will be able to present their prototypes, get feedback from industry experts, and network.',
  'Computer Science Presentations (Part 2)': 'Students present computer science projects they have been working on and get detailed feedback from experts.',
  'CADathon Workshop': "Students present and reflect on their CAD journey throughout high school, including the techniques they have learned, their favorite projects, and more. CAD experts give advice on which CAD projects or certifications to pursue next based on each student's interests.",
  'AI Playground': 'An interactive workshop alongside experts on prompt engineering, the ethics of using AI, AI tools and what each one specializes in, and new advancements in AI. Students then use what they learned in a scenario task that the experts judge and give feedback on. If time allows, there is a panel discussion where students can ask the experts questions.',
  'Entrepreneurship Shark Tank (Part 1)':
      'Students pitch a business idea to experts, solo or with a team.',
  'VentureVerse Fireside Chat': 'A fireside chat with the VentureVerse experts during the morning break, in the Shark Tank room.',
  'Entrepreneurship Shark Tank (Part 2)':
      'Students pitch a business idea to experts, solo or with a team.',
  'Marketing': "Students learn basic marketing techniques, management channels, and other business terms used in marketing. They are then given a prompt and come up with a pitch on how they plan to promote and solve the problem they were given. Judges, playing the business's board members, evaluate each proposal to see which best fits the criteria.",
  'Presentations (Part 1)': 'Students present their own finished or unfinished projects on any biomedical topic, get feedback from a panel of experts, and have a chance to network with them.',
  'BioSphere Fireside Chat': 'A fireside chat with the BioSphere experts during the morning break, in the BioSphere Presentations room.',
  'Presentations (Part 2)': 'Students present their own finished or unfinished projects on any biomedical topic, get feedback from a panel of experts, and have a chance to network with them.',
  'Health Science': 'An introduction to the fields and careers within healthcare. Through hands-on activities and sessions with a guest speaker, students learn what health science practitioners do and the impact they have on community well-being.',
  'Genetics': 'Students explore genes, traits, and molecular biology, and how genetics connects to real-world fields such as medicine, forensics, and agriculture. The session also covers recent advancements in genetics.',
  'Psychology': 'Students explore the science behind human behaviors and emotions, and how psychology applies to workplaces, the justice system, mental health, and daily life. Through interactive activities, workshops, and expert speakers, they gain a better understanding of psychology and how to apply it to the world around them.',
  'Core Sciences Presentations and Exhibits (Part 1)': 'Students display finished or unfinished projects related to math, biology, chemistry, physics, and more. They have the opportunity to present to experts and get feedback on their work.',
  'NovaSphere Fireside Chat': 'A fireside chat with the NovaSphere experts during the morning break, in the Core Sciences room.',
  'Core Sciences Presentations and Exhibits (Part 2)': 'Students display finished or unfinished projects related to math, biology, chemistry, physics, and more. They have the opportunity to present to experts and get feedback on their work.',
  'Climate Change & Sustainability Presentations': 'This track raises awareness of extreme heat in Bay Area communities due to climate change. Students learn how rising temperatures and heat events can affect public health, biodiversity, and the environment, especially in urban heat islands. They then apply this by designing and creating a climate-resilient neighborhood, with the goal of reducing heat and creating a more sustainable community.',
  'Law and Rights Seminar': 'A mini-seminar on the rights of American citizens. It focuses on some lesser-known elements of the Constitution and justice system and the power they give to the common citizen.\n\nAfter the seminar, students can present any finished or unfinished projects related to law, rights, government, or civics and get feedback from experts.',
  'CivicVerse Fireside Chat': 'A 15-minute fireside chat with the CivicVerse experts right after the Law and Rights Seminar, in the same room.',
  'Mock Trial': 'The EHS Mock Trial team hosts a short, easy-to-follow model of a mock trial to teach the audience more about the justice system.',
  'Civic Engagement Panel': 'A panel discussion on ways to get civically involved. It covers things like early voter registration, community service, and other opportunities for high schoolers, and how these translate to civic engagement as an adult.',
  'Civic Deliberative Poll': 'A Deliberative Poll on a civic question. It runs 70 minutes: a 5-minute pre-poll, 15 minutes of questions for the experts, 30 minutes of discussion, 15 minutes to analyze and present the results, and a 5-minute post-poll.',
  'Art and Literature Gallery (Part 1)':
      'Students showcase their work and share their ideas in a gallery.',
  'Arts and Literature Fireside Chat': 'A fireside chat with the arts and literature experts during the morning break, in the Art and Literature Gallery room.',
  'Art and Literature Gallery (Part 2)':
      'Students showcase their work and share their ideas in a gallery.',
  'Drama and Improv Fireside Chat': 'A fireside chat with the drama and improv experts after lunch, before the Drama and Improv Workshop in the same room.',
  'Drama and Improv Workshop': 'The drama club board and members lead an improv workshop or a short performance.',
  'Music Performance': 'Students perform for audiences and experts to get feedback, and promote the different aspects of music and performing arts.',
};

/// The Summit's real disciplines and tracks (copied Dec 20, 2026), so the
/// preview shows the same six worlds as the app. Nobody has a seat yet.
final _summitDisciplines = <Discipline>[
  Discipline(
    id: 'techverse',
    name: 'TechVerse',
    tagline: 'Computer Science Exhibits, AI Playground, Engineering Exhibits, CADathon, Product Design',
    icon: Icons.terminal,
    sessions: [
      _track(
        'p1',
        'techverse',
        'TechVerse',
        'Product Design (Part 1)',
        '09:30',
        '10:30',
        36,
      ),
      _track(
        'p2',
        'techverse',
        'TechVerse',
        'Computer Science Exhibits',
        '09:30',
        '12:00',
        30,
      ),
      _track(
        'p3',
        'techverse',
        'TechVerse',
        'Computer Science Presentations (Part 1)',
        '09:30',
        '10:30',
        30,
      ),
      _track(
        'p4',
        'techverse',
        'TechVerse',
        'Engineering Exhibits',
        '09:30',
        '12:00',
        40,
      ),
      _track(
        'p5',
        'techverse',
        'TechVerse',
        'Engineering Presentations (Part 1)',
        '09:30',
        '10:30',
        30,
      ),
      _track(
        'p6',
        'techverse',
        'TechVerse',
        'Engineering Fireside Chat',
        '10:30',
        '11:00',
        35,
      ),
      _track(
        'p7',
        'techverse',
        'TechVerse',
        'Computer Science Fireside Chat',
        '10:30',
        '11:00',
        36,
      ),
      _track(
        'p8',
        'techverse',
        'TechVerse',
        'Engineering Presentations (Part 2)',
        '11:00',
        '12:00',
        30,
      ),
      _track(
        'p9',
        'techverse',
        'TechVerse',
        'Product Design (Part 2)',
        '11:00',
        '12:00',
        36,
      ),
      _track(
        'p10',
        'techverse',
        'TechVerse',
        'Computer Science Presentations (Part 2)',
        '11:00',
        '12:00',
        30,
      ),
      _track(
        'p11',
        'techverse',
        'TechVerse',
        'CADathon Workshop',
        '12:45',
        '14:15',
        35,
      ),
      _track(
        'p12',
        'techverse',
        'TechVerse',
        'AI Playground',
        '12:45',
        '14:15',
        30,
      ),
    ],
  ),
  Discipline(
    id: 'ventureverse',
    name: 'VentureVerse',
    tagline: 'Entrepreneurship & Marketing',
    icon: Icons.trending_up,
    sessions: [
      _track(
        'p13',
        'ventureverse',
        'VentureVerse',
        'Entrepreneurship Shark Tank (Part 1)',
        '09:30',
        '10:30',
        30,
      ),
      _track(
        'p14',
        'ventureverse',
        'VentureVerse',
        'VentureVerse Fireside Chat',
        '10:30',
        '11:00',
        136,
      ),
      _track(
        'p15',
        'ventureverse',
        'VentureVerse',
        'Entrepreneurship Shark Tank (Part 2)',
        '11:00',
        '12:00',
        30,
      ),
      _track(
        'p16',
        'ventureverse',
        'VentureVerse',
        'Marketing',
        '12:45',
        '14:15',
        35,
      ),
    ],
  ),
  Discipline(
    id: 'biosphere',
    name: 'BioSphere',
    tagline: 'Psychology, Genetics, Health Sciences, Presentations',
    icon: Icons.biotech,
    sessions: [
      _track(
        'p17',
        'biosphere',
        'BioSphere',
        'Presentations (Part 1)',
        '09:30',
        '10:30',
        15,
      ),
      _track(
        'p18',
        'biosphere',
        'BioSphere',
        'BioSphere Fireside Chat',
        '10:30',
        '11:00',
        33,
      ),
      _track(
        'p19',
        'biosphere',
        'BioSphere',
        'Presentations (Part 2)',
        '11:00',
        '12:00',
        15,
      ),
      _track(
        'p20',
        'biosphere',
        'BioSphere',
        'Health Science',
        '12:45',
        '13:30',
        30,
      ),
      _track('p21', 'biosphere', 'BioSphere', 'Genetics', '13:30', '14:15', 30),
      _track(
        'p22',
        'biosphere',
        'BioSphere',
        'Psychology',
        '14:15',
        '15:00',
        30,
      ),
    ],
  ),
  Discipline(
    id: 'novasphere',
    name: 'NovaSphere',
    tagline: 'Core Sciences, Climate Change & Sustainability',
    icon: Icons.public,
    sessions: [
      _track(
        'p23',
        'novasphere',
        'NovaSphere',
        'Core Sciences Presentations and Exhibits (Part 1)',
        '09:30',
        '10:30',
        30,
      ),
      _track(
        'p24',
        'novasphere',
        'NovaSphere',
        'NovaSphere Fireside Chat',
        '10:30',
        '11:00',
        35,
      ),
      _track(
        'p25',
        'novasphere',
        'NovaSphere',
        'Core Sciences Presentations and Exhibits (Part 2)',
        '11:00',
        '12:00',
        30,
      ),
      _track(
        'p26',
        'novasphere',
        'NovaSphere',
        'Climate Change & Sustainability Presentations',
        '12:45',
        '13:45',
        35,
      ),
    ],
  ),
  Discipline(
    id: 'civicverse',
    name: 'CivicVerse',
    tagline: 'Mock Trial, Government Policy & Rights',
    icon: Icons.gavel,
    sessions: [
      _track(
        'p27',
        'civicverse',
        'CivicVerse',
        'Law and Rights Seminar',
        '09:30',
        '10:30',
        30,
      ),
      _track(
        'p28',
        'civicverse',
        'CivicVerse',
        'CivicVerse Fireside Chat',
        '10:30',
        '10:45',
        36,
      ),
      _track(
        'p29',
        'civicverse',
        'CivicVerse',
        'Mock Trial',
        '11:00',
        '11:30',
        36,
      ),
      _track(
        'p30',
        'civicverse',
        'CivicVerse',
        'Civic Engagement Panel',
        '11:30',
        '12:00',
        30,
      ),
      _track(
        'p31',
        'civicverse',
        'CivicVerse',
        'Civic Deliberative Poll',
        '12:45',
        '14:00',
        10,
      ),
    ],
  ),
  Discipline(
    id: 'imaginex',
    name: 'ImagineX',
    tagline: 'Arts, Literature, Music, Drama & Improv',
    icon: Icons.palette,
    sessions: [
      _track(
        'p32',
        'imaginex',
        'ImagineX',
        'Art and Literature Gallery (Part 1)',
        '09:30',
        '10:30',
        30,
      ),
      _track(
        'p33',
        'imaginex',
        'ImagineX',
        'Arts and Literature Fireside Chat',
        '10:30',
        '11:00',
        34,
      ),
      _track(
        'p34',
        'imaginex',
        'ImagineX',
        'Art and Literature Gallery (Part 2)',
        '11:00',
        '12:00',
        30,
      ),
      _track(
        'p35',
        'imaginex',
        'ImagineX',
        'Drama and Improv Fireside Chat',
        '12:45',
        '13:15',
        34,
      ),
      _track(
        'p36',
        'imaginex',
        'ImagineX',
        'Drama and Improv Workshop',
        '13:15',
        '14:15',
        30,
      ),
      _track(
        'p37',
        'imaginex',
        'ImagineX',
        'Music Performance',
        '14:15',
        '15:00',
        30,
      ),
    ],
  ),
];
