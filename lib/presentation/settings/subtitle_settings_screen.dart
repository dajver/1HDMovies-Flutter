import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/subtitle_style.dart';
import '../common/focusable.dart';
import '../common/inset_list.dart';
import '../common/ios_style.dart';
import '../common/subtitle_text.dart';
import 'subtitle_settings_view_model.dart';

/// `SubtitleSettingsView`: size, font, colours, background and position with a
/// live preview. Applies to the next player that opens.
class SubtitleSettingsScreen extends ConsumerWidget {
  const SubtitleSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(subtitleStyleProvider);
    final vm = ref.read(subtitleStyleProvider.notifier);
    void set(SubtitleStyle Function(SubtitleStyle) f) => vm.update(f);

    return Scaffold(
      appBar: iosNavBar(context, title: 'Subtitles'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: Ios.isRegular(context) ? 600 : double.infinity),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _Preview(style: s),
              ),
              const SizedBox(height: 16),
              const IosSectionHeader('Behaviour'),
              IosGroup(
                children: [
                  _ToggleRow(
                    'Show subtitles automatically',
                    s.enabledByDefault,
                    (v) => set((s) => s.copyWith(enabledByDefault: v)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const IosSectionHeader('Text'),
              IosGroup(
                children: [
                  _SliderRow(
                    title: 'Size',
                    value: s.fontSize,
                    min: SubtitleStyle.fontSizeMin,
                    max: SubtitleStyle.fontSizeMax,
                    divisions: (SubtitleStyle.fontSizeMax - SubtitleStyle.fontSizeMin).round(),
                    label: '${s.fontSize.round()} pt',
                    onChanged: (v) => set((s) => s.copyWith(fontSize: v.roundToDouble())),
                  ),
                  _PickerRow<SubtitleFont>(
                    title: 'Font',
                    value: s.font,
                    options: [for (final f in SubtitleFont.values) (f, f.label)],
                    onChanged: (v) => set((s) => s.copyWith(font: v)),
                  ),
                  _ToggleRow('Bold', s.bold, (v) => set((s) => s.copyWith(bold: v))),
                  _PickerRow<SubtitleTextColor>(
                    title: 'Color',
                    value: s.textColor,
                    options: [for (final c in SubtitleTextColor.values) (c, c.label)],
                    onChanged: (v) => set((s) => s.copyWith(textColor: v)),
                  ),
                  _ToggleRow('Outline', s.outline, (v) => set((s) => s.copyWith(outline: v))),
                ],
              ),
              const SizedBox(height: 16),
              const IosSectionHeader('Background'),
              IosGroup(
                children: [
                  _PickerRow<SubtitleBackground>(
                    title: 'Color',
                    value: s.background,
                    options: [for (final b in SubtitleBackground.values) (b, b.label)],
                    onChanged: (v) => set((s) => s.copyWith(background: v)),
                  ),
                  _SliderRow(
                    title: 'Opacity',
                    value: s.backgroundOpacity,
                    min: 0,
                    max: 1,
                    divisions: 20,
                    label: s.backgroundOpacity == 0 ? 'None' : '${(s.backgroundOpacity * 100).round()}%',
                    onChanged: (v) => set((s) => s.copyWith(backgroundOpacity: v)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const IosSectionHeader('Position'),
              IosGroup(
                children: [
                  _SliderRow(
                    title: 'Distance from bottom',
                    value: s.bottomOffset,
                    min: SubtitleStyle.bottomOffsetMin,
                    max: SubtitleStyle.bottomOffsetMax,
                    divisions: ((SubtitleStyle.bottomOffsetMax - SubtitleStyle.bottomOffsetMin) / 5).round(),
                    label: '${s.bottomOffset.round()} pt',
                    onChanged: (v) => set((s) => s.copyWith(bottomOffset: v)),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              IosGroup(
                children: [
                  IosRow(
                    onTap: vm.isDefault ? null : vm.reset,
                    child: Text(
                      'Reset to Defaults',
                      style: Ios.body.copyWith(color: vm.isDefault ? Ios.grayA(0.6) : Ios.red),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A dark "video frame" with a sample cue, drawn with the player's style.
class _Preview extends StatelessWidget {
  final SubtitleStyle style;
  const _Preview({required this.style});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF404040), Color(0xFF141414)],
                ),
              ),
            ),
          ),
          const Center(child: Icon(CupertinoIcons.film, size: 44, color: Colors.white12)),
          Positioned(
            left: 8,
            right: 8,
            // The player offset is on a full-screen video; scale it to the preview.
            bottom: (style.bottomOffset * 0.35).clamp(8, 200),
            child: Text(
              ' The quick brown fox \n jumps over the lazy dog ',
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: subtitleTextStyle(style),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _ToggleRow(this.title, this.value, this.onChanged);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Ios.body)),
        CupertinoSwitch(value: value, activeTrackColor: Ios.green, focusColor: Colors.white, onChanged: onChanged),
      ],
    ),
  );
}

class _SliderRow extends StatelessWidget {
  final String title;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String label;
  final ValueChanged<double> onChanged;
  const _SliderRow({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: Ios.body)),
            Text(
              label,
              style: Ios.body.copyWith(color: Ios.gray, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
        // iOS-looking, but focusable: a remote's ← / → adjusts it.
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            activeTrackColor: Ios.blue,
            inactiveTrackColor: Ios.grayA(0.4),
            thumbColor: Colors.white,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13, elevation: 2),
            overlayColor: Colors.white.withValues(alpha: 0.25),
            tickMarkShape: SliderTickMarkShape.noTickMark,
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged),
        ),
      ],
    ),
  );
}

/// SwiftUI `.menu` Picker row: title + current value with ↕ chevrons.
class _PickerRow<T> extends StatelessWidget {
  final String title;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  const _PickerRow({required this.title, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final label = options.firstWhere((o) => o.$1 == value).$2;
    return Builder(
      builder: (anchor) => IosFocusable(
        onTap: () async {
          final picked = await showIosPicker<T>(anchor, options: options, selected: value);
          if (picked != null) onChanged(picked);
        },
        builder: (_, highlighted) => FocusRing(
          highlighted: highlighted,
          radius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Expanded(child: Text(title, style: Ios.body)),
                Text(label, style: Ios.body.copyWith(color: Ios.gray)),
                const SizedBox(width: 4),
                const Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: Ios.gray),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
