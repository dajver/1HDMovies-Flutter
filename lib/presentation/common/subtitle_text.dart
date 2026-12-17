import 'package:material_ui/material_ui.dart';

import '../../domain/subtitle_style.dart';

/// Text style for subtitle cues — shared by the player and the settings
/// preview so the preview can't drift from what's shown on screen.
TextStyle subtitleTextStyle(SubtitleStyle s) {
  // Outline: black shadows in 8 directions (iOS draws a stroke behind the fill).
  const w = 1.6;
  final outline = [
    for (final (dx, dy) in const [(-w, -w), (0.0, -w), (w, -w), (-w, 0.0), (w, 0.0), (-w, w), (0.0, w), (w, w)])
      Shadow(offset: Offset(dx, dy), color: Colors.black),
  ];
  return TextStyle(
    fontSize: s.fontSize,
    height: 1.25,
    fontWeight: s.bold ? FontWeight.w600 : FontWeight.w400,
    fontFamily: s.font.families?.first,
    fontFamilyFallback: s.font.families?.skip(1).toList(),
    color: s.textColor.color,
    backgroundColor: s.backgroundOpacity > 0 ? s.background.color.withValues(alpha: s.backgroundOpacity) : null,
    shadows: s.outline ? outline : null,
  );
}
