import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Visual tokens mirroring the SwiftUI iOS app (dark appearance).
class Ios {
  // System colors (dark mode).
  static const red = Color(0xFFFF453A);
  static const blue = Color(0xFF0A84FF);
  static const green = Color(0xFF30D158);
  static const gray = Color(0xFF8E8E93);
  static const glass = Color(0xFF1C1C1E);

  /// SwiftUI `Color.gray.opacity(x)`.
  static Color grayA(double opacity) => gray.withValues(alpha: opacity);

  // Dynamic Type sizes (Large, the default) with SF Pro's tracking.
  static const title = TextStyle(fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 0.36, color: Colors.white);
  static const title2 = TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: -0.26, color: Colors.white);
  static const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.45, color: Colors.white);
  static const headline = TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.43, color: Colors.white);
  static const body = TextStyle(fontSize: 17, letterSpacing: -0.43, color: Colors.white);
  static const subheadline = TextStyle(fontSize: 15, letterSpacing: -0.23, color: Colors.white);
  static const caption = TextStyle(fontSize: 12, letterSpacing: 0, color: Colors.white);
  static const caption2 = TextStyle(fontSize: 11, letterSpacing: 0.06, color: Colors.white);

  /// iPad / Mac / wide desktop window ≈ SwiftUI's `.regular` size class.
  static bool isRegular(BuildContext context) => MediaQuery.sizeOf(context).width >= 700;

  static double cardWidth(BuildContext c) => isRegular(c) ? 180 : 140;
  static double cardHeight(BuildContext c) => isRegular(c) ? 260 : 200;
  /// Poster grids (Favorites, Search, catalogues) use fixed-size cards so they
  /// don't stretch when the window resizes — the column count adapts instead.
  /// Wide: same size as dashboard cards. Narrow: fits 3 columns on a phone.
  static double gridCardWidth(BuildContext c) => isRegular(c) ? 180 : 112;
  static double gridCardHeight(BuildContext c) => isRegular(c) ? 260 : 160;
  static double gridSpacing(BuildContext c) => isRegular(c) ? 16 : 12;

  /// Room under a poster for the 4pt gap + two caption lines + one caption2
  /// line, scaled with the user's text size (Dynamic Type / font scale).
  static double cardTextHeight(BuildContext c) => MediaQuery.textScalerOf(c).scale(56) + 4;
}

/// One entry of an iOS context menu / action sheet.
class IosAction {
  final String label;
  final VoidCallback onTap;
  final bool destructive;
  const IosAction(this.label, this.onTap, {this.destructive = false});
}

/// iOS `contextMenu` stand-in: an action sheet (long-press on touch,
/// right-click on desktop).
void showIosActions(BuildContext context, {String? title, required List<IosAction> actions}) {
  showCupertinoModalPopup<void>(
    context: context,
    // Normal actions take the theme's primary colour (our red); like an iOS
    // context menu they should be white — only destructive ones are red.
    builder: (ctx) => CupertinoTheme(
      data: CupertinoTheme.of(ctx).copyWith(primaryColor: Colors.white),
      child: CupertinoActionSheet(
        title: title == null ? null : Text(title),
        actions: [
          for (final a in actions)
            CupertinoActionSheetAction(
              isDestructiveAction: a.destructive,
              onPressed: () {
                Navigator.pop(ctx);
                a.onTap();
              },
              child: Text(a.label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    ),
  );
}

/// SwiftUI `Menu` / `.menu` Picker: a dropdown anchored under [anchor] with a
/// checkmark on the selected entry. Returns the picked value, or null.
Future<T?> showIosPicker<T>(
  BuildContext anchor, {
  required List<(T, String)> options,
  required T? selected,
}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(anchor).context.findRenderObject()! as RenderBox;
  final origin = box.localToGlobal(Offset(0, box.size.height + 4), ancestor: overlay);
  return showMenu<T>(
    context: anchor,
    color: Ios.glass,
    constraints: const BoxConstraints(maxHeight: 420, minWidth: 180),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    position: RelativeRect.fromLTRB(origin.dx, origin.dy, overlay.size.width - origin.dx, 0),
    items: [
      for (final (value, label) in options)
        PopupMenuItem<T>(
          value: value,
          height: 40,
          child: Row(children: [
            Expanded(child: Text(label, style: Ios.body)),
            if (value == selected) const Icon(CupertinoIcons.checkmark, size: 16, color: Colors.white),
          ]),
        ),
    ],
  );
}

/// "now", "5 min. ago", "3 hr. ago", "yesterday", "4 days ago".
String relativeTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes} min. ago';
  if (d.inDays < 1) return '${d.inHours} hr. ago';
  if (d.inDays == 1) return 'yesterday';
  return '${d.inDays} days ago';
}

/// SwiftUI `ProgressView()`.
class Spinner extends StatelessWidget {
  final double radius;
  const Spinner({super.key, this.radius = 12});

  @override
  Widget build(BuildContext context) => CupertinoActivityIndicator(radius: radius, color: Colors.white70);
}

/// Pushes with the iOS slide transition (and swipe-back) on every platform.
Future<T?> pushIos<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(CupertinoPageRoute(builder: (_) => page));

/// Inline navigation bar: centered title, round "glass" back button and the
/// trailing toolbar items grouped in a glass capsule (iOS 26 style).
PreferredSizeWidget iosNavBar(BuildContext context, {String title = '', List<Widget> actions = const []}) {
  final canPop = Navigator.of(context).canPop();
  return AppBar(
    backgroundColor: Colors.black,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    elevation: 0,
    centerTitle: true,
    toolbarHeight: 56,
    automaticallyImplyLeading: false,
    leadingWidth: canPop ? 68 : 0,
    leading: canPop
        ? Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Center(
              child: GlassCircleButton(
                icon: CupertinoIcons.chevron_back,
                onTap: () => Navigator.of(context).maybePop(),
              ),
            ),
          )
        : null,
    title: Text(title, style: Ios.headline, maxLines: 1, overflow: TextOverflow.ellipsis),
    actions: [
      if (actions.isNotEmpty)
        Padding(padding: const EdgeInsets.only(right: 16), child: GlassPill(children: actions)),
    ],
  );
}

class GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const GlassCircleButton({super.key, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Ios.glass,
      shape: const CircleBorder(side: BorderSide(color: Colors.white10)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 22)),
      ),
    );
  }
}

class GlassPill extends StatelessWidget {
  final List<Widget> children;
  const GlassPill({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: Ios.glass,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// Icon inside a [GlassPill].
class BarIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final String? tooltip;
  const BarIcon({super.key, required this.icon, required this.onTap, this.color = Colors.white, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final button = InkResponse(
      onTap: onTap,
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Icon(icon, color: color, size: 22),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Section header ("Movies" … "See All").
class SectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onSeeAll;
  const SectionHeader({super.key, required this.title, this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final regular = Ios.isRegular(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(child: Text(title, style: regular ? Ios.title3 : Ios.headline)),
          if (onSeeAll != null)
            GestureDetector(
              onTap: onSeeAll,
              behavior: HitTestBehavior.opaque,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Text('See All',
                    style: (regular ? Ios.body : Ios.caption).copyWith(color: Ios.blue)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded chip used for seasons (`FocusableChip`): red when selected.
class SeasonChip extends StatefulWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const SeasonChip({super.key, required this.text, required this.selected, required this.onTap, this.onLongPress});

  @override
  State<SeasonChip> createState() => _SeasonChipState();
}

class _SeasonChipState extends State<SeasonChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: widget.selected ? Ios.red : Ios.grayA(_hover ? 0.8 : 0.5),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _hover ? Colors.white : Colors.transparent, width: 2),
          ),
          child: Text(widget.text, style: Ios.subheadline),
        ),
      ),
    );
  }
}
