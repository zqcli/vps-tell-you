import 'package:flutter/material.dart';

/// Semantic colour roles of the Modern Ops Asset Ledger UI (light + dark).
///
/// Pages read colours through `context.palette` rather than hardcoding colours,
/// so both themes stay cohesive. Soft tints (`primarySoft`, `greenSoft`, …)
/// are opaque colours blended over [surface], safe for pill, tile and banner
/// backgrounds.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.primarySoft,
    required this.onPrimarySoft,
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surfaceSubtle,
    required this.border,
    required this.borderStrong,
    required this.fill,
    required this.fill2,
    required this.text,
    required this.text2,
    required this.text3,
    required this.separator,
    required this.green,
    required this.greenSoft,
    required this.amber,
    required this.amberSoft,
    required this.amberSolid,
    required this.red,
    required this.redSoft,
    required this.indigo,
    required this.indigoSoft,
    required this.teal,
    required this.tealSoft,
    required this.heroBg,
    required this.heroBgEnd,
    required this.heroFg,
    required this.heroMuted,
    required this.heroBorder,
    required this.heroSurface,
    required this.heroHairline,
    required this.heroAccent,
    required this.heroBadgeBg,
    required this.heroBadgeFg,
    required this.heroDanger,
    required this.barBg,
    required this.segmentThumb,
    required this.toast,
  });

  /// Brightness this palette was built for.
  final Brightness brightness;

  /// Brand colour: links, selected tab, primary buttons, nav bar actions.
  final Color primary;

  /// Content drawn on top of [primary].
  final Color onPrimary;

  /// Tinted background for tonal buttons / blue pills.
  final Color primarySoft;

  /// Text on [primarySoft].
  final Color onPrimarySoft;

  /// Page canvas behind cards (`--bg`).
  final Color bg;

  /// Elevated card / section background (`--surface`).
  final Color surface;

  /// Slightly different surface for pressed rows and alert backgrounds.
  final Color surface2;

  /// Nested subtle well for input slots, spec tiles and mono address pills.
  final Color surfaceSubtle;

  /// Crisp 1 px card and control border.
  final Color border;

  /// Stronger border for focused inputs and interactive pills.
  final Color borderStrong;

  /// Quiet fill for segmented tracks, controls and neutral backgrounds.
  final Color fill;

  /// Lighter [fill] used for pressed rows and neutral pills.
  final Color fill2;

  /// Primary text.
  final Color text;

  /// Secondary text (subtitles, section headers, values).
  final Color text2;

  /// Tertiary text (placeholders, captions, disabled).
  final Color text3;

  /// Hairline separator colour (0.5 logical px thickness).
  final Color separator;

  /// Success / verified.
  final Color green;

  /// Background for green pills / icon wells.
  final Color greenSoft;

  /// Warning text colour (due in 0–29 days, missing data).
  final Color amber;

  /// Background for amber pills and banners.
  final Color amberSoft;

  /// Saturated amber for dots, progress bars and the favourite star.
  final Color amberSolid;

  /// Danger / overdue.
  final Color red;

  /// Background for red pills.
  final Color redSoft;

  /// Secondary ops accent (snippets, security).
  final Color indigo;

  /// Soft well for [indigo].
  final Color indigoSoft;

  /// Secondary ops accent (SFTP, network tools).
  final Color teal;

  /// Soft well for [teal].
  final Color tealSoft;

  /// Hero card gradient start (airy blue-tinted surface in light, deep slate in dark).
  final Color heroBg;

  /// Hero card gradient end.
  final Color heroBgEnd;

  /// Primary ink on [heroBg].
  final Color heroFg;

  /// Secondary ink on [heroBg].
  final Color heroMuted;

  /// Hairline border around [heroBg].
  final Color heroBorder;

  /// Nested chip / secondary button surface inside [AppHeroCard].
  final Color heroSurface;

  /// Subtle hairline divider inside [AppHeroCard].
  final Color heroHairline;

  /// Highlighted accent ink inside [AppHeroCard] (e.g., converted amount).
  final Color heroAccent;

  /// Soft warning/partial badge background inside [AppHeroCard].
  final Color heroBadgeBg;

  /// Warning/partial badge foreground ink inside [AppHeroCard].
  final Color heroBadgeFg;

  /// Destructive/danger action ink inside [AppHeroCard].
  final Color heroDanger;

  /// Translucent colour of the navigation bar and tab bar.
  final Color barBg;

  /// Thumb colour of the sliding segmented control and selected mini tabs.
  final Color segmentThumb;

  /// Background of toasts / snack bars.
  final Color toast;

  /// Whether this is the dark variant.
  bool get isDark => brightness == Brightness.dark;

  /// Subtle elevation shadow for light cards; transparent in dark mode where
  /// crisp hairline borders establish surface hierarchy.
  List<BoxShadow> get cardShadow => isDark
      ? const []
      : const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
          BoxShadow(
            color: Color(0x050F172A),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ];

  /// Elevated floating shadow for detached chrome (tab bar, hero cards).
  List<BoxShadow> get floatingShadow => isDark
      ? const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ];

  /// The switch green used in both themes.
  static const switchGreen = Color(0xFF10B981);

  static final light = AppPalette(
    brightness: Brightness.light,
    primary: const Color(0xFF2563EB),
    onPrimary: Colors.white,
    primarySoft: const Color(0xFFEFF6FF),
    onPrimarySoft: const Color(0xFF1D4ED8),
    bg: const Color(0xFFF3F5F9),
    surface: Colors.white,
    surface2: const Color(0xFFF8FAFC),
    surfaceSubtle: const Color(0xFFEEF2F7),
    border: const Color(0xFFE2E8F0),
    borderStrong: const Color(0xFFCBD5E1),
    fill: const Color(0xFFE8EDF4),
    fill2: const Color(0xFFF1F5F9),
    text: const Color(0xFF0F172A),
    text2: const Color(0xFF475569),
    text3: const Color(0xFF55657A),
    separator: const Color(0xFFE2E8F0),
    green: const Color(0xFF047857),
    greenSoft: const Color(0xFFECFDF5),
    amber: const Color(0xFFB45309),
    amberSoft: const Color(0xFFFEF3C7),
    amberSolid: const Color(0xFFF59E0B),
    red: const Color(0xFFC81E1E),
    redSoft: const Color(0xFFFEF2F2),
    indigo: const Color(0xFF4F46E5),
    indigoSoft: const Color(0xFFEEF2FF),
    teal: const Color(0xFF0D9488),
    tealSoft: const Color(0xFFF0FDFA),
    heroBg: const Color(0xFFFFFFFF),
    heroBgEnd: const Color(0xFFEBF3FF),
    heroFg: const Color(0xFF0F172A),
    heroMuted: const Color(0xFF475569),
    heroBorder: const Color(0xFFD0E1FA),
    heroSurface: const Color(0xFFDCEAFE),
    heroHairline: const Color(0xFFCBDCF7),
    heroAccent: const Color(0xFF1D4ED8),
    heroBadgeBg: const Color(0xFFFEF3C7),
    heroBadgeFg: const Color(0xFF92400E),
    heroDanger: const Color(0xFFC81E1E),
    barBg: const Color(0xF0FFFFFF),
    segmentThumb: Colors.white,
    toast: const Color(0xF20F172A),
  );

  static final dark = _buildDark();

  static AppPalette _buildDark() {
    const surface = Color(0xFF131B28);
    Color soft(Color c, double a) =>
        Color.alphaBlend(c.withValues(alpha: a), surface);
    return AppPalette(
      brightness: Brightness.dark,
      primary: const Color(0xFF60A5FA),
      onPrimary: const Color(0xFF07162E),
      primarySoft: const Color(0xFF172B4D),
      onPrimarySoft: const Color(0xFF93C5FD),
      bg: const Color(0xFF0B0F17),
      surface: surface,
      surface2: const Color(0xFF192334),
      surfaceSubtle: const Color(0xFF1B2638),
      border: const Color(0xFF233146),
      borderStrong: const Color(0xFF334663),
      fill: const Color(0xFF222E42),
      fill2: const Color(0xFF1B2536),
      text: const Color(0xFFF1F5F9),
      text2: const Color(0xFF94A3B8),
      text3: const Color(0xFF8496B0),
      separator: const Color(0xFF223044),
      green: const Color(0xFF34D399),
      greenSoft: soft(const Color(0xFF34D399), .15),
      amber: const Color(0xFFFBBF24),
      amberSoft: soft(const Color(0xFFF59E0B), .17),
      amberSolid: const Color(0xFFF59E0B),
      red: const Color(0xFFF87171),
      redSoft: soft(const Color(0xFFEF4444), .18),
      indigo: const Color(0xFF818CF8),
      indigoSoft: soft(const Color(0xFF6366F1), .18),
      teal: const Color(0xFF2DD4BF),
      tealSoft: soft(const Color(0xFF14B8A6), .16),
      heroBg: const Color(0xFF152033),
      heroBgEnd: const Color(0xFF1E2E47),
      heroFg: const Color(0xFFF8FAFC),
      heroMuted: const Color(0xFF94A3B8),
      heroBorder: const Color(0xFF2E415E),
      heroSurface: const Color(0xFF25354E),
      heroHairline: const Color(0xFF334869),
      heroAccent: const Color(0xFF93C5FD),
      heroBadgeBg: const Color(0xFF3E3119),
      heroBadgeFg: const Color(0xFFFCD34D),
      heroDanger: const Color(0xFFFCA5A5),
      barBg: const Color(0xF0131B28),
      segmentThumb: const Color(0xFF2A3A52),
      toast: const Color(0xF21E293B),
    );
  }

  /// Palette for [brightness].
  static AppPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// Foreground / background pair for a [AppTone].
  (Color fg, Color bg) tone(AppTone tone) => switch (tone) {
    AppTone.neutral => (text2, fill2),
    AppTone.amber => (amber, amberSoft),
    AppTone.red => (red, redSoft),
    AppTone.green => (green, greenSoft),
    AppTone.blue => (onPrimarySoft, primarySoft),
  };

  @override
  AppPalette copyWith({
    Brightness? brightness,
    Color? primary,
    Color? onPrimary,
    Color? primarySoft,
    Color? onPrimarySoft,
    Color? bg,
    Color? surface,
    Color? surface2,
    Color? surfaceSubtle,
    Color? border,
    Color? borderStrong,
    Color? fill,
    Color? fill2,
    Color? text,
    Color? text2,
    Color? text3,
    Color? separator,
    Color? green,
    Color? greenSoft,
    Color? amber,
    Color? amberSoft,
    Color? amberSolid,
    Color? red,
    Color? redSoft,
    Color? indigo,
    Color? indigoSoft,
    Color? teal,
    Color? tealSoft,
    Color? heroBg,
    Color? heroBgEnd,
    Color? heroFg,
    Color? heroMuted,
    Color? heroBorder,
    Color? heroSurface,
    Color? heroHairline,
    Color? heroAccent,
    Color? heroBadgeBg,
    Color? heroBadgeFg,
    Color? heroDanger,
    Color? barBg,
    Color? segmentThumb,
    Color? toast,
  }) => AppPalette(
    brightness: brightness ?? this.brightness,
    primary: primary ?? this.primary,
    onPrimary: onPrimary ?? this.onPrimary,
    primarySoft: primarySoft ?? this.primarySoft,
    onPrimarySoft: onPrimarySoft ?? this.onPrimarySoft,
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    surface2: surface2 ?? this.surface2,
    surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    fill: fill ?? this.fill,
    fill2: fill2 ?? this.fill2,
    text: text ?? this.text,
    text2: text2 ?? this.text2,
    text3: text3 ?? this.text3,
    separator: separator ?? this.separator,
    green: green ?? this.green,
    greenSoft: greenSoft ?? this.greenSoft,
    amber: amber ?? this.amber,
    amberSoft: amberSoft ?? this.amberSoft,
    amberSolid: amberSolid ?? this.amberSolid,
    red: red ?? this.red,
    redSoft: redSoft ?? this.redSoft,
    indigo: indigo ?? this.indigo,
    indigoSoft: indigoSoft ?? this.indigoSoft,
    teal: teal ?? this.teal,
    tealSoft: tealSoft ?? this.tealSoft,
    heroBg: heroBg ?? this.heroBg,
    heroBgEnd: heroBgEnd ?? this.heroBgEnd,
    heroFg: heroFg ?? this.heroFg,
    heroMuted: heroMuted ?? this.heroMuted,
    heroBorder: heroBorder ?? this.heroBorder,
    heroSurface: heroSurface ?? this.heroSurface,
    heroHairline: heroHairline ?? this.heroHairline,
    heroAccent: heroAccent ?? this.heroAccent,
    heroBadgeBg: heroBadgeBg ?? this.heroBadgeBg,
    heroBadgeFg: heroBadgeFg ?? this.heroBadgeFg,
    heroDanger: heroDanger ?? this.heroDanger,
    barBg: barBg ?? this.barBg,
    segmentThumb: segmentThumb ?? this.segmentThumb,
    toast: toast ?? this.toast,
  );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < .5 ? brightness : other.brightness,
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      primarySoft: l(primarySoft, other.primarySoft),
      onPrimarySoft: l(onPrimarySoft, other.onPrimarySoft),
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surface2: l(surface2, other.surface2),
      surfaceSubtle: l(surfaceSubtle, other.surfaceSubtle),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      fill: l(fill, other.fill),
      fill2: l(fill2, other.fill2),
      text: l(text, other.text),
      text2: l(text2, other.text2),
      text3: l(text3, other.text3),
      separator: l(separator, other.separator),
      green: l(green, other.green),
      greenSoft: l(greenSoft, other.greenSoft),
      amber: l(amber, other.amber),
      amberSoft: l(amberSoft, other.amberSoft),
      amberSolid: l(amberSolid, other.amberSolid),
      red: l(red, other.red),
      redSoft: l(redSoft, other.redSoft),
      indigo: l(indigo, other.indigo),
      indigoSoft: l(indigoSoft, other.indigoSoft),
      teal: l(teal, other.teal),
      tealSoft: l(tealSoft, other.tealSoft),
      heroBg: l(heroBg, other.heroBg),
      heroBgEnd: l(heroBgEnd, other.heroBgEnd),
      heroFg: l(heroFg, other.heroFg),
      heroMuted: l(heroMuted, other.heroMuted),
      heroBorder: l(heroBorder, other.heroBorder),
      heroSurface: l(heroSurface, other.heroSurface),
      heroHairline: l(heroHairline, other.heroHairline),
      heroAccent: l(heroAccent, other.heroAccent),
      heroBadgeBg: l(heroBadgeBg, other.heroBadgeBg),
      heroBadgeFg: l(heroBadgeFg, other.heroBadgeFg),
      heroDanger: l(heroDanger, other.heroDanger),
      barBg: l(barBg, other.barBg),
      segmentThumb: l(segmentThumb, other.segmentThumb),
      toast: l(toast, other.toast),
    );
  }
}

/// Status tones shared by [StatusPill], banners and quick actions.
enum AppTone { neutral, amber, red, green, blue }

/// Colour roles of an [AppIconSquare] and [AppRowIcon].
abstract final class AppTints {
  static const accent = Color(0xFF2563EB);
  static const amber = Color(0xFFF59E0B);
  static const red = Color(0xFFEF4444);
  static const neutral = Color(0xFF8E96A6);
  static const green = Color(0xFF10B981);
  static const indigo = Color(0xFF6366F1);
  static const teal = Color(0xFF14B8A6);
}

/// Text feature list for money / days / counters (`tabular-nums`).
const kTabularFigures = <FontFeature>[FontFeature.tabularFigures()];

/// Monospace style for addresses, fingerprints and commands.
/// Uses the bundled offline DejaVu Sans Mono first for crisp cross-platform parity.
const kMonoTextStyle = TextStyle(
  fontFamily: 'TerminalDejaVu',
  fontFamilyFallback: ['Menlo', 'Roboto Mono', 'RobotoMono', 'monospace'],
);

/// Convenience accessors for the design tokens and typographic scale.
extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ??
      AppPalette.of(Theme.of(this).brightness);

  /// Footnote / helper text under groups.
  TextStyle get footnoteStyle =>
      TextStyle(fontSize: 12.5, height: 1.4, color: palette.text2);

  /// Large numeric KPI figure (monthly cost, live valuation).
  TextStyle get displayMetricStyle => TextStyle(
    fontSize: 30,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    color: palette.text,
    fontFeatures: kTabularFigures,
  );

  /// Section title above grouped cards.
  TextStyle get sectionTitleStyle => TextStyle(
    fontSize: 13,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.15,
    color: palette.text2,
  );

  /// Primary card or row title.
  TextStyle get cardTitleStyle => TextStyle(
    fontSize: 16,
    height: 1.3,
    fontWeight: FontWeight.w600,
    color: palette.text,
  );

  /// Small metadata / secondary caption.
  TextStyle get captionStyle =>
      TextStyle(fontSize: 12.5, height: 1.35, color: palette.text2);

  /// Monospace code / address / fingerprint text.
  TextStyle get monoStyle =>
      kMonoTextStyle.copyWith(fontSize: 13.5, height: 1.35, color: palette.text);
}
