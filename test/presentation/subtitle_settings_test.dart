import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/domain/subtitle_style.dart';
import 'package:one_hd_movies/presentation/settings/subtitle_settings_view_model.dart';

import 'fakes.dart';

void main() {
  test('decoding is tolerant: missing / unknown / out-of-range fields fall back individually', () {
    final s = SubtitleStyle.fromJson({
      'fontSize': 99, // clamped
      'design': 'serif',
      'textColor': 'magenta', // unknown → default
      'backgroundOpacity': 0.25,
      // everything else missing → defaults
    });
    expect(s.fontSize, SubtitleStyle.fontSizeMax);
    expect(s.font, SubtitleFont.serif);
    expect(s.textColor, SubtitleTextColor.white);
    expect(s.backgroundOpacity, 0.25);
    expect(s.bold, isTrue);
    expect(s.enabledByDefault, isTrue);
  });

  test('round-trips through JSON with the iOS key names', () {
    const s = SubtitleStyle(fontSize: 24, font: SubtitleFont.monospaced, bold: false, bottomOffset: 120);
    final json = s.toJson();
    expect(json.keys, containsAll(['fontSize', 'design', 'textColor', 'backgroundColor', 'bottomOffset']));
    expect(SubtitleStyle.fromJson(jsonDecode(jsonEncode(json))), s);
  });

  test('view model saves every change and can reset', () async {
    final c = await makeContainer();
    final vm = c.read(subtitleStyleProvider.notifier);
    expect(vm.isDefault, isTrue);

    vm.update((s) => s.copyWith(fontSize: 30, textColor: SubtitleTextColor.yellow));
    expect(c.read(settingsRepositoryProvider).subtitleStyle().fontSize, 30);
    expect(vm.isDefault, isFalse);

    vm.reset();
    expect(c.read(settingsRepositoryProvider).subtitleStyle(), const SubtitleStyle());
  });
}
