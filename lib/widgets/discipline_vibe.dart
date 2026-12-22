import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../theme.dart';
import 'duotone_icon.dart';

/// The animated background each discipline draws behind its content
/// (see [AmbientMotif] in discipline_effects.dart).
enum VibeMotif {
  /// TechVerse: a dot grid with data pulses racing along circuit lanes.
  circuit,

  /// VentureVerse: a chart line climbing to the right, with rising embers.
  ticker,

  /// BioSphere: cells drifting upward, each with a wobbling nucleus.
  cells,

  /// NovaSphere: a twinkling starfield, two orbits and the odd shooting star.
  stars,

  /// CivicVerse: rings spreading out like a gavel strike, between columns.
  ripples,

  /// ImagineX: soft paint blobs drifting and shifting hue.
  paint,
}

/// How the liquid frame around a discipline page moves (see [FlowingBorder]).
class FlowStyle {
  const FlowStyle({
    required this.amplitude,
    required this.depth,
    required this.waves,
    required this.speed,
    required this.spin,
    this.sparks = 0,
    this.heartbeat = false,
  });

  /// Wave height in logical pixels.
  final double amplitude;

  /// How far the calm water line sits in from the screen edge.
  final double depth;

  /// Wave crests around the whole perimeter.
  final double waves;

  /// How fast the crests travel around the edge.
  final double speed;

  /// How fast the colors rotate around the screen (turns per second).
  final double spin;

  /// Bright dots carried along the water line.
  final int sparks;

  /// Swells in a lub-dub rhythm instead of a steady flow.
  final bool heartbeat;
}

/// One step of a discipline's entrance haptic pattern.
enum HapticTap { selection, light, medium, heavy }

/// A discipline's personality: palette, background motif, border flow and
/// the haptic pattern that plays when someone opens it. Looked up by
/// discipline id (falling back to the name), so it needs no database column;
/// a discipline the app doesn't know yet gets the emerald house style.
class DisciplineVibe {
  const DisciplineVibe({
    required this.background,
    required this.surface,
    required this.accent,
    required this.accent2,
    required this.motif,
    required this.flow,
    required this.flowColors,
    required this._entrance,
    this.mark,
    this.brightness = Brightness.dark,
  });

  /// Dark, except the daytime version from [by].
  final Brightness brightness;

  /// Page canvas. Discipline and track pages are always dark: each is its own
  /// little world. Pick your tracks follows the light or dark setting ([by]).
  final Color background;

  /// Cards and raised panels on [background].
  final Color surface;

  /// Main highlight: buttons, meters, selected chips.
  final Color accent;

  /// Second highlight for gradients and small details.
  final Color accent2;

  final VibeMotif motif;
  final FlowStyle flow;

  /// Colors carried around the screen edge by the border flow.
  final List<Color> flowColors;

  /// Pause in milliseconds before each tap of the entrance pattern.
  final List<(int, HapticTap)> _entrance;

  /// The discipline's own two-tone mark. When null, the icon key stored on
  /// the discipline row is drawn instead.
  final DuotoneIconData? mark;

  bool get _day => brightness == Brightness.light;

  Color get text => _day ? const Color(0xFF16211C) : const Color(0xFFF2F5F7);
  Color get textDim => _day ? const Color(0xFF4F5B63) : const Color(0xFFB9C2CC);

  /// The page under the cards: by day the palest tint, so text in [accent]
  /// reads on it.
  Color get page => _day ? surface : background;

  /// Cards on [page].
  Color get card => _day ? Colors.white : surface;

  /// Text and checks on [accent].
  Color get onAccent => _day ? Colors.white : background;

  /// Small highlighted text on [background] or a tint of [accent], where the
  /// daytime accents are too light to read.
  Color get onTint => _day ? text : accent;

  /// Glints and stars in the artwork.
  Color get highlight => _day ? accent : Colors.white;

  /// This discipline in light or dark. The daytime colors are the website's
  /// (`LIGHT` in its `src/models/verseVibes.ts`).
  DisciplineVibe by(Brightness brightness) =>
      brightness == Brightness.dark ? this : _byDay[this] ?? this;

  static final Map<DisciplineVibe, DisciplineVibe> _byDay = {
    techVerse: techVerse._light(
      0xFFCDEBF5,
      0xFFF3FAFD,
      0xFF0B7F88,
      0xFF2F5FA8,
      [0xFF119DA4, 0xFF254F93, 0xFF6D9DC5, 0xFF3FBFB8],
    ),
    ventureVerse: ventureVerse._light(
      0xFFFFE0C4,
      0xFFFFF8F0,
      0xFFB84F17,
      0xFFC98A1E,
      [0xFFFFA552, 0xFFE0A43A, 0xFFBA5624, 0xFF7A3A4E],
    ),
    bioSphere: bioSphere._light(
      0xFFE6EEBF,
      0xFFFAFCEC,
      0xFF5F7012,
      0xFF9A7F3C,
      [0xFF8C9C2A, 0xFFB6C454, 0xFFC2A866, 0xFF6E7D1B],
    ),
    novaSphere: novaSphere._light(
      0xFFCDEDD9,
      0xFFF2FBF5,
      0xFF0C7A42,
      0xFFB0605B,
      [0xFF3FB06A, 0xFF329F5B, 0xFF0C8346, 0xFFD19A97],
    ),
    civicVerse: civicVerse._light(
      0xFFEEDDE9,
      0xFFFCF7FA,
      0xFF7E3F6B,
      0xFF93753A,
      [0xFFC2A86B, 0xFF824C71, 0xFF4A2545, 0xFFA86F95],
    ),
    imagineX: imagineX._light(0xFFDCDFF8, 0xFFF7F7FE, 0xFF4F5AA6, 0xFF805D93, [
      0xFFA6B1E1,
      0xFF6F7CC4,
      0xFFB4869F,
      0xFF805D93,
    ]),
    emerald: emerald._light(0xFFD0EEDD, 0xFFF3FBF7, 0xFF0C7A55, 0xFF1E3A6B, [
      0xFF34D399,
      0xFF1E3A6B,
      0xFF14B8A6,
    ]),
  };

  DisciplineVibe _light(
    int background,
    int surface,
    int accent,
    int accent2,
    List<int> flowColors,
  ) => DisciplineVibe(
    brightness: Brightness.light,
    background: Color(background),
    surface: Color(surface),
    accent: Color(accent),
    accent2: Color(accent2),
    motif: motif,
    flow: flow,
    flowColors: [for (final c in flowColors) Color(c)],
    entrance: _entrance,
    mark: mark,
  );

  /// Plays this discipline's entrance haptic (a short tap pattern).
  Future<void> playEntrance() async {
    for (final (pause, tap) in _entrance) {
      if (pause > 0) await Future<void>.delayed(Duration(milliseconds: pause));
      switch (tap) {
        case HapticTap.selection:
          HapticFeedback.selectionClick();
        case HapticTap.light:
          HapticFeedback.lightImpact();
        case HapticTap.medium:
          HapticFeedback.mediumImpact();
        case HapticTap.heavy:
          HapticFeedback.heavyImpact();
      }
    }
  }

  static final Map<DisciplineVibe, ThemeData> _themes = {};

  /// A theme in this discipline's colors for its page and sheets.
  ThemeData get theme => _themes.putIfAbsent(this, () {
    final base = _day ? EmeraldTheme.light() : EmeraldTheme.dark();
    final scheme = base.colorScheme.copyWith(
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: Color.lerp(surface, accent, _day ? .18 : .35),
      onPrimaryContainer: text,
      secondary: accent2,
      onSecondary: onAccent,
      secondaryContainer: Color.lerp(surface, accent, _day ? .14 : .28),
      onSecondaryContainer: text,
      tertiary: accent2,
      surface: card,
      onSurface: text,
      onSurfaceVariant: textDim,
      surfaceContainerLowest: _day ? card : background,
      surfaceContainerLow: surface,
      surfaceContainer: Color.lerp(surface, accent, .08),
      surfaceContainerHigh: Color.lerp(surface, accent, .12),
      surfaceContainerHighest: Color.lerp(surface, accent, .16),
      outlineVariant: accent.withValues(alpha: .28),
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: page,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: text,
        systemOverlayStyle: _day
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: onAccent,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      chipTheme: ChipThemeData(
        backgroundColor: card,
        selectedColor: accent,
        side: WidgetStateBorderSide.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? BorderSide.none
              : BorderSide(color: accent.withValues(alpha: .3)),
        ),
        labelStyle: TextStyle(
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected) ? onAccent : text,
          ),
          fontWeight: FontWeight.w600,
        ),
        shape: const StadiumBorder(),
      ),
    );
  });

  /// The personality for [d].
  static DisciplineVibe of(Discipline d) => forKey(d.id, name: d.name);

  /// Looks a personality up by discipline id, then by lower-cased name.
  static DisciplineVibe forKey(String id, {String name = ''}) =>
      _byKey[id.toLowerCase()] ??
      _byKey[name.toLowerCase().replaceAll(' ', '')] ??
      emerald;

  // Palettes come from the summit's discipline color sheet (four swatches
  // each). Accents are the lighter swatches so they read on dark; the page
  // backgrounds are deep shades of each palette's darkest swatch.
  static const techVerse = DisciplineVibe(
    mark: Duotone.circuitry,
    background: Color(0xFF050B18),
    surface: Color(0xFF0E1A31),
    accent: Color(0xFF80DED9),
    accent2: Color(0xFF6D9DC5),
    motif: VibeMotif.circuit,
    flow: FlowStyle(
      amplitude: 9,
      depth: 5,
      waves: 7,
      speed: 1.6,
      spin: .22,
      sparks: 6,
    ),
    flowColors: [
      Color(0xFF119DA4),
      Color(0xFF254F93),
      Color(0xFF6D9DC5),
      Color(0xFF80DED9),
    ],
    // Quick keystrokes.
    entrance: [
      (0, HapticTap.light),
      (55, HapticTap.light),
      (55, HapticTap.selection),
    ],
  );

  static const ventureVerse = DisciplineVibe(
    mark: Duotone.chartLineUp,
    background: Color(0xFF12080D),
    surface: Color(0xFF26141C),
    accent: Color(0xFFFFA552),
    accent2: Color(0xFFFCDE9C),
    motif: VibeMotif.ticker,
    flow: FlowStyle(
      amplitude: 5,
      depth: 4,
      waves: 12,
      speed: 2.4,
      spin: .35,
      sparks: 8,
    ),
    flowColors: [
      Color(0xFFFFA552),
      Color(0xFFFCDE9C),
      Color(0xFFBA5624),
      Color(0xFF381D2A),
    ],
    // Handshake, then the deal lands.
    entrance: [(0, HapticTap.medium), (90, HapticTap.heavy)],
  );

  static const bioSphere = DisciplineVibe(
    mark: Duotone.dna,
    background: Color(0xFF0C0E05),
    surface: Color(0xFF1A1E0C),
    accent: Color(0xFFB6C454),
    accent2: Color(0xFFE6D3A3),
    motif: VibeMotif.cells,
    flow: FlowStyle(
      amplitude: 7,
      depth: 6,
      waves: 5,
      speed: .9,
      spin: .08,
      heartbeat: true,
    ),
    flowColors: [
      Color(0xFFB6C454),
      Color(0xFFD8D174),
      Color(0xFFE6D3A3),
      Color(0xFFF6FEDB),
    ],
    // A heartbeat.
    entrance: [(0, HapticTap.light), (130, HapticTap.medium)],
  );

  static const novaSphere = DisciplineVibe(
    mark: Duotone.planet,
    background: Color(0xFF020C07),
    surface: Color(0xFF0A1D13),
    accent: Color(0xFF8FD5A6),
    accent2: Color(0xFFE5C2C0),
    motif: VibeMotif.stars,
    flow: FlowStyle(
      amplitude: 14,
      depth: 7,
      waves: 3,
      speed: .5,
      spin: .07,
      sparks: 3,
    ),
    flowColors: [
      Color(0xFF8FD5A6),
      Color(0xFF329F5B),
      Color(0xFF0C8346),
      Color(0xFFE5C2C0),
    ],
    // Liftoff, fading as it climbs.
    entrance: [
      (0, HapticTap.heavy),
      (80, HapticTap.medium),
      (90, HapticTap.light),
    ],
  );

  static const civicVerse = DisciplineVibe(
    mark: Duotone.scales,
    background: Color(0xFF0D0412),
    surface: Color(0xFF1E0B25),
    accent: Color(0xFFDCCCA3),
    accent2: Color(0xFF824C71),
    motif: VibeMotif.ripples,
    flow: FlowStyle(amplitude: 3, depth: 4, waves: 4, speed: .6, spin: .05),
    flowColors: [
      Color(0xFFDCCCA3),
      Color(0xFF824C71),
      Color(0xFF4A2545),
      Color(0xFF2B0539),
    ],
    // Two gavel strikes.
    entrance: [(0, HapticTap.heavy), (190, HapticTap.heavy)],
  );

  static const imagineX = DisciplineVibe(
    mark: Duotone.paintBrushBroad,
    background: Color(0xFF0F0A16),
    surface: Color(0xFF1E1729),
    accent: Color(0xFFA6B1E1),
    accent2: Color(0xFFDCD6F7),
    motif: VibeMotif.paint,
    flow: FlowStyle(
      amplitude: 11,
      depth: 6,
      waves: 6,
      speed: 1.2,
      spin: .45,
      sparks: 4,
    ),
    flowColors: [
      Color(0xFFDCD6F7),
      Color(0xFFA6B1E1),
      Color(0xFFB4869F),
      Color(0xFF805D93),
    ],
    // Playful skips.
    entrance: [
      (0, HapticTap.selection),
      (50, HapticTap.light),
      (50, HapticTap.selection),
      (60, HapticTap.medium),
    ],
  );

  /// House style for disciplines added later.
  static const emerald = DisciplineVibe(
    background: Color(0xFF02120C),
    surface: Color(0xFF0B241B),
    accent: EmeraldTheme.mint,
    accent2: EmeraldTheme.nightBlue,
    motif: VibeMotif.ripples,
    flow: FlowStyle(
      amplitude: 6,
      depth: 5,
      waves: 5,
      speed: .9,
      spin: .12,
      sparks: 2,
    ),
    flowColors: [EmeraldTheme.mint, EmeraldTheme.nightBlue, Color(0xFF14B8A6)],
    entrance: [(0, HapticTap.medium)],
  );

  static const Map<String, DisciplineVibe> _byKey = {
    'techverse': techVerse,
    'ventureverse': ventureVerse,
    'biosphere': bioSphere,
    'novasphere': novaSphere,
    'civicverse': civicVerse,
    'imaginex': imagineX,
  };
}
