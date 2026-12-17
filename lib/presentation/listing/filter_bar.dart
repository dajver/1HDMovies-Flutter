import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/filter.dart';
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
            GestureDetector(
              onTap: () => onChanged(const FilterOptions()),
              child: const MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Icon(CupertinoIcons.xmark_circle_fill, color: Ios.gray, size: 22),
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
    final box = context.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset(0, box.size.height + 4), ancestor: overlay);
    final selected = selectedOverride ?? value;
    const all = '\u0000all';
    final picked = await showMenu<String>(
      context: context,
      color: Ios.glass,
      constraints: const BoxConstraints(maxHeight: 420, minWidth: 180),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      position: RelativeRect.fromLTRB(origin.dx, origin.dy, overlay.size.width - origin.dx, 0),
      items: [
        if (includeAll) _item(all, 'All', selected.isEmpty),
        for (final o in options) _item(o, o, o == selected),
      ],
    );
    if (picked != null) onSelected(picked == all ? '' : picked);
  }

  PopupMenuItem<String> _item(String value, String label, bool checked) => PopupMenuItem(
        value: value,
        height: 40,
        child: Row(
          children: [
            Expanded(child: Text(label, style: Ios.body)),
            if (checked) const Icon(CupertinoIcons.checkmark, size: 16, color: Colors.white),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final set = value.isNotEmpty;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _open(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: set ? Ios.red.withValues(alpha: 0.8) : Ios.grayA(0.2),
            borderRadius: BorderRadius.circular(20),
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
      ),
    );
  }
}
