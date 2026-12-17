import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/subtitle_style.dart';

/// Settings → Subtitles. Saved on every change; read by the player when it opens.
class SubtitleSettingsViewModel extends Notifier<SubtitleStyle> {
  @override
  SubtitleStyle build() => ref.watch(settingsRepositoryProvider).subtitleStyle();

  void update(SubtitleStyle Function(SubtitleStyle) change) {
    state = change(state);
    ref.read(settingsRepositoryProvider).saveSubtitleStyle(state);
  }

  void reset() => update((_) => const SubtitleStyle());

  bool get isDefault => state == const SubtitleStyle();
}

final subtitleStyleProvider = NotifierProvider<SubtitleSettingsViewModel, SubtitleStyle>(SubtitleSettingsViewModel.new);
