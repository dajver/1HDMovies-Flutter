import 'dart:ui';

/// How subtitles look in the player (Settings → Player → Subtitles).
/// Port of iOS `SubtitleStyle`; stored as JSON, decoded tolerantly so a new
/// field added later doesn't reset the others.
enum SubtitleFont {
  standard('Default'),
  rounded('Rounded'),
  serif('Serif'),
  monospaced('Monospaced');

  const SubtitleFont(this.label);
  final String label;

  /// System fonts per platform, first available wins.
  List<String>? get families => switch (this) {
        SubtitleFont.standard => null,
        SubtitleFont.rounded => const ['SF Pro Rounded', '.SF UI Rounded', 'Arial Rounded MT Bold', 'Segoe UI'],
        SubtitleFont.serif => const ['New York', 'Georgia', 'Times New Roman', 'Noto Serif', 'serif'],
        SubtitleFont.monospaced => const ['SF Mono', 'Menlo', 'Consolas', 'Courier New', 'monospace'],
      };
}

enum SubtitleTextColor {
  white('White', Color(0xFFFFFFFF)),
  yellow('Yellow', Color(0xFFFFE633)),
  green('Green', Color(0xFF66FF66)),
  cyan('Cyan', Color(0xFF66F2FF));

  const SubtitleTextColor(this.label, this.color);
  final String label;
  final Color color;
}

enum SubtitleBackground {
  black('Black', Color(0xFF000000)),
  gray('Gray', Color(0xFF555555)),
  white('White', Color(0xFFFFFFFF));

  const SubtitleBackground(this.label, this.color);
  final String label;
  final Color color;
}

class SubtitleStyle {
  final double fontSize;
  final SubtitleFont font;
  final bool bold;
  final SubtitleTextColor textColor;
  final bool outline;
  final SubtitleBackground background;
  final double backgroundOpacity;

  /// Distance from the bottom of the player, in points.
  final double bottomOffset;

  /// Turn subtitles on automatically when a stream has them (English first).
  final bool enabledByDefault;

  static const fontSizeMin = 12.0, fontSizeMax = 40.0;
  static const bottomOffsetMin = 20.0, bottomOffsetMax = 240.0;

  const SubtitleStyle({
    this.fontSize = 18,
    this.font = SubtitleFont.standard,
    this.bold = true,
    this.textColor = SubtitleTextColor.white,
    this.outline = true,
    this.background = SubtitleBackground.black,
    this.backgroundOpacity = 0.6,
    this.bottomOffset = 90,
    this.enabledByDefault = true,
  });

  SubtitleStyle copyWith({
    double? fontSize,
    SubtitleFont? font,
    bool? bold,
    SubtitleTextColor? textColor,
    bool? outline,
    SubtitleBackground? background,
    double? backgroundOpacity,
    double? bottomOffset,
    bool? enabledByDefault,
  }) =>
      SubtitleStyle(
        fontSize: fontSize ?? this.fontSize,
        font: font ?? this.font,
        bold: bold ?? this.bold,
        textColor: textColor ?? this.textColor,
        outline: outline ?? this.outline,
        background: background ?? this.background,
        backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
        bottomOffset: bottomOffset ?? this.bottomOffset,
        enabledByDefault: enabledByDefault ?? this.enabledByDefault,
      );

  Map<String, Object> toJson() => {
        'fontSize': fontSize,
        'design': font.name,
        'bold': bold,
        'textColor': textColor.name,
        'outline': outline,
        'backgroundColor': background.name,
        'backgroundOpacity': backgroundOpacity,
        'bottomOffset': bottomOffset,
        'enabledByDefault': enabledByDefault,
      };

  /// Missing / unknown values fall back to defaults individually.
  factory SubtitleStyle.fromJson(Map<String, dynamic> j) {
    const d = SubtitleStyle();
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    double num_(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    bool bool_(Object? v, bool fallback) => v is bool ? v : fallback;
    return SubtitleStyle(
      fontSize: num_(j['fontSize'], d.fontSize).clamp(fontSizeMin, fontSizeMax),
      font: pick(SubtitleFont.values, j['design'], d.font),
      bold: bool_(j['bold'], d.bold),
      textColor: pick(SubtitleTextColor.values, j['textColor'], d.textColor),
      outline: bool_(j['outline'], d.outline),
      background: pick(SubtitleBackground.values, j['backgroundColor'], d.background),
      backgroundOpacity: num_(j['backgroundOpacity'], d.backgroundOpacity).clamp(0, 1),
      bottomOffset: num_(j['bottomOffset'], d.bottomOffset).clamp(bottomOffsetMin, bottomOffsetMax),
      enabledByDefault: bool_(j['enabledByDefault'], d.enabledByDefault),
    );
  }

  @override
  bool operator ==(Object other) => other is SubtitleStyle && _key == other._key;

  @override
  int get hashCode => _key.hashCode;

  String get _key => toJson().toString();
}
