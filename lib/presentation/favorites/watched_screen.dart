import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/ios_style.dart';
import '../common/library_notifiers.dart';
import '../common/movie_widgets.dart';

/// `WatchedView`: favorites marked show-level watched.
class WatchedScreen extends ConsumerWidget {
  const WatchedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(watchedFavoritesProvider);
    return Scaffold(
      appBar: iosNavBar(context, title: 'Watched'),
      body: items.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.eye_slash, size: 50, color: Ios.gray),
                  const SizedBox(height: 8),
                  Text('Nothing watched yet', style: Ios.body.copyWith(color: Ios.gray)),
                ],
              ),
            )
          : PosterGrid(movies: items),
    );
  }
}
