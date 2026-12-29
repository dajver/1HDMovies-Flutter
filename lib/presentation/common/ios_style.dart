import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'focusable.dart';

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
  static const headline = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.43,
    color: Colors.white,
  );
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
/// right-click on desktop, hold OK on a TV remote). Built from focusable rows
/// so it works with a remote; looks like `CupertinoActionSheet`. Normal
/// actions are white, destructive ones red.
void showIosActions(BuildContext context, {String? title, required List<IosAction> actions}) {
  showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) {
      Widget row(
        String label,
        VoidCallback onTap, {
        bool destructive = false,
        bool bold = false,
        bool autofocus = false,
      }) => IosFocusable(
        autofocus: autofocus,
        onTap: () {
          Navigator.pop(ctx);
          onTap();
        },
        builder: (_, highlighted) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 56,
          alignment: Alignment.center,
          color: highlighted ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 20,
              color: destructive ? Ios.red : Colors.white,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      );
      final width = MediaQuery.sizeOf(ctx).width;
      return SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width > 700 ? 420 : width - 16),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: ColoredBox(
                        color: const Color(0xEE2C2C2E),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (title != null)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                child: Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13, color: Ios.gray, fontWeight: FontWeight.w600),
                                ),
                              ),
                            for (var i = 0; i < actions.length; i++) ...[
                              if (i > 0 || title != null) Divider(height: 0.5, thickness: 0.5, color: Ios.grayA(0.4)),
                              row(
                                actions[i].label,
                                actions[i].onTap,
                                destructive: actions[i].destructive,
                                autofocus: i == 0,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: ColoredBox(color: const Color(0xFF2C2C2E), child: row('Cancel', () {}, bold: true)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// SwiftUI `Menu` / `.menu` Picker: a dropdown anchored under [anchor] with a
/// checkmark on the selected entry. Returns the picked value, or null.
Future<T?> showIosPicker<T>(BuildContext anchor, {required List<(T, String)> options, required T? selected}) {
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
          child: Row(
            children: [
              Expanded(child: Text(label, style: Ios.body)),
              if (value == selected) const Icon(CupertinoIcons.checkmark, size: 16, color: Colors.white),
            ],
          ),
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
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: GlassPill(children: actions),
        ),
    ],
  );
}

class GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const GlassCircleButton({super.key, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IosFocusable(
      onTap: onTap,
      builder: (_, highlighted) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: highlighted ? const Color(0xFF48484A) : Ios.glass,
          border: Border.all(color: highlighted ? Colors.white : Colors.white10, width: highlighted ? 2 : 1),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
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
    final button = IosFocusable(
      onTap: onTap,
      builder: (_, highlighted) => FocusRing(
        highlighted: highlighted,
        circle: true,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: color, size: 22),
        ),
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
            IosFocusable(
              onTap: onSeeAll,
              builder: (_, highlighted) => FocusRing(
                highlighted: highlighted,
                radius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text('See All', style: (regular ? Ios.body : Ios.caption).copyWith(color: Ios.blue)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded chip used for seasons (`FocusableChip`): red when selected;
/// highlighted (focus / hover): lighter gray + white border.
class SeasonChip extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;
  const SeasonChip({
    super.key,
    required this.text,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return IosFocusable(
      autofocus: autofocus,
      onTap: onTap,
      onLongPress: onLongPress,
      builder: (_, highlighted) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? Ios.red : Ios.grayA(highlighted ? 0.8 : 0.5),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: highlighted ? Colors.white : Colors.transparent, width: 2),
        ),
        child: Text(text, style: Ios.subheadline),
      ),
    );
  }
}
