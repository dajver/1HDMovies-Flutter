import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/notifications.dart';
import '../common/focusable.dart';
import '../common/ios_style.dart';
import '../common/movie_widgets.dart';
import '../common/navigation.dart';
import 'notifications_view_model.dart';

/// `NotificationsView`: one row per show with new episodes. Opening the screen
/// marks everything read; pull down (or the refresh button) checks right away.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// Unread when the screen opened — keeps their dots for this visit even
  /// though they're marked read right away.
  late final Set<String> _unreadOnOpen;

  @override
  void initState() {
    super.initState();
    _unreadOnOpen = {
      for (final n in ref.read(notificationsProvider).items)
        if (!n.isRead) n.showLink,
    };
    Future.microtask(() => ref.read(notificationsProvider.notifier).markAllRead());
  }

  Future<void> _check() => ref.read(notificationsProvider.notifier).checkForNewEpisodes(force: true);

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: iosNavBar(
        context,
        title: 'Notifications',
        actions: [
          s.isChecking
              ? const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Spinner(radius: 9))
              : BarIcon(icon: CupertinoIcons.arrow_clockwise, tooltip: 'Check now', onTap: _check),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _check,
        color: Colors.white,
        backgroundColor: Ios.glass,
        child: s.items.isEmpty
            ? ListView(
                children: [
                  SizedBox(
                    height: 500,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(CupertinoIcons.bell_slash, size: 50, color: Ios.gray),
                        const SizedBox(height: 8),
                        Text('No new episodes', style: Ios.body.copyWith(color: Ios.gray)),
                        const SizedBox(height: 4),
                        Text('Pull down to check now', style: Ios.caption.copyWith(color: Ios.grayA(0.7))),
                      ],
                    ),
                  ),
                ],
              )
            : ListView.separated(
                itemCount: s.items.length,
                separatorBuilder: (_, _) => Divider(height: 0.5, thickness: 0.5, color: Ios.grayA(0.3)),
                itemBuilder: (_, i) =>
                    _NotificationRow(notification: s.items[i], showDot: _unreadOnOpen.contains(s.items[i].showLink)),
              ),
      ),
    );
  }
}

class _NotificationRow extends StatelessWidget {
  final ShowNotification notification;
  final bool showDot;
  const _NotificationRow({required this.notification, required this.showDot});

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final latest = [n.latestEpisodeNumber, n.latestEpisodeName].where((p) => p.isNotEmpty).join(' · ');
    return IosFocusable(
      onTap: () => AppRoutes.details(context, n.showLink),
      builder: (_, highlighted) => FocusRing(
        highlighted: highlighted,
        radius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(width: 50, height: 70, child: NetImage(n.showThumbnail)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.showName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Ios.subheadline.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      n.newEpisodeCount == 1 ? '1 new episode' : '${n.newEpisodeCount} new episodes',
                      style: Ios.caption.copyWith(color: Ios.red, fontWeight: FontWeight.w600),
                    ),
                    if (latest.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Latest: $latest',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Ios.caption2.copyWith(color: Colors.white.withValues(alpha: 0.7)),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(relativeTime(n.detectedAt), style: Ios.caption2.copyWith(color: Ios.gray)),
                  ],
                ),
              ),
              if (showDot)
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Ios.red, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
