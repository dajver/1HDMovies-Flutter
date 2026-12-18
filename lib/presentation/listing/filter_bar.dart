import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/filter.dart';
import '../common/focusable.dart';
import '../common/ios_style.dart';

/// Horizontal filter chips (`FilterBarView`): Genre · Country · Year · Sort,
/// plus a reset button once anything is set.
class FilterBar extends StatelessWidget {
  final FilterOptions filters;
  final ValueChanged<FilterOptions> onChanged;
  const FilterBar({super.key, required this.filters, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final f = filters;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          _FilterChip(
            title: 'Genre',
            value: f.genre,
            options: FilterData.genres,
            onSelected: (v) => onChanged(f.copyWith(genre: v)),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            title: 'Country',
            value: f.country,
            options: FilterData.countries,
            onSelected: (v) => onChanged(f.copyWith(country: v)),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            title: 'Year',
            value: f.year,
            options: FilterData.years,
            onSelected: (v) => onChanged(f.copyWith(year: v)),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            title: 'Sort',
            value: f.sort == FilterSort.defaultSort ? '' : f.sort.label,
            options: [for (final s in FilterSort.values) s.label],
            includeAll: false,
            selectedOverride: f.sort.label,
            onSelected: (v) => onChanged(f.copyWith(sort: FilterSort.values.firstWhere((s) => s.label == v))),
          ),
          if (!f.isEmpty) ...[
            const SizedBox(width: 8),
            IosFocusable(
              onTap: () => onChanged(const FilterOptions()),
              builder: (_, highlighted) => FocusRing(
                highlighted: highlighted,
                circle: true,
                child: Icon(CupertinoIcons.xmark_circle_fill, color: highlighted ? Colors.white : Ios.gray, size: 22),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String title;

  /// Chosen value, '' when unset (chip shows [title] in gray).
  final String value;
  final List<String> options;
  final ValueChanged<String> onSelected;

  /// Adds an "All" entry that clears the value.
  final bool includeAll;

  /// Which entry gets the checkmark (defaults to [value]).
  final String? selectedOverride;

  const _FilterChip({
    required this.title,
    required this.value,
    required this.options,
    required this.onSelected,
    this.includeAll = true,
    this.selectedOverride,
  });

  Future<void> _open(BuildContext context) async {
    // '' stands for "All" (clears the filter).
    final picked = await showIosPicker<String>(
      context,
      options: [if (includeAll) ('', 'All'), for (final o in options) (o, o)],
      selected: selectedOverride ?? value,
    );
    if (picked != null) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    final set = value.isNotEmpty;
    return IosFocusable(
      onTap: () => _open(context),
      builder: (_, highlighted) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: set ? Ios.red.withValues(alpha: highlighted ? 1 : 0.8) : Ios.grayA(highlighted ? 0.45 : 0.2),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(set ? value : title, maxLines: 1, style: Ios.caption.copyWith(color: set ? Colors.white : Ios.gray)),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_down, size: 9, color: set ? Colors.white : Ios.gray),
          ],
        ),
      ),
    );
  }
}
