import 'package:material_ui/material_ui.dart';

import 'focusable.dart';
import 'ios_style.dart';

/// SwiftUI `List(.insetGrouped)` building blocks: section header / footer,
/// a rounded group with hairline separators, and a row.

class IosSectionHeader extends StatelessWidget {
  final String text;
  const IosSectionHeader(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Text(text.toUpperCase(), style: Ios.caption.copyWith(color: Ios.gray, fontSize: 13)),
      );
}

class IosSectionFooter extends StatelessWidget {
  final String text;
  const IosSectionFooter(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Text(text, style: Ios.caption.copyWith(color: Ios.gray, fontSize: 13)),
      );
}

class IosGroup extends StatelessWidget {
  final List<Widget> children;
  const IosGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Material(
          color: Ios.grayA(0.15),
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 0.5, thickness: 0.5, indent: 16, color: Ios.grayA(0.3)),
              children[i],
            ],
          ]),
        ),
      );
}

class IosRow extends StatelessWidget {
  final Widget? leading;
  final Widget child;
  final Widget? trailing;
  final VoidCallback? onTap;
  const IosRow({super.key, this.leading, required this.child, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => IosFocusable(
        onTap: onTap,
        builder: (_, highlighted) => FocusRing(
          highlighted: highlighted,
          radius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(child: child),
              ?trailing,
            ]),
          ),
        ),
      );
}
