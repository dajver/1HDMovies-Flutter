import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/ios_style.dart';
import '../common/library_notifiers.dart';
import '../common/movie_widgets.dart';

/// `FavoriteView`. Rebuilds whenever [favoritesProvider] changes.
class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(favoritesProvider);
    return Scaffold(
      appBar: iosNavBar(context, title: 'Favorites'),
      body: items.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.heart_slash, size: 50, color: Ios.gray),
                  const SizedBox(height: 8),
                  Text('No favorites yet', style: Ios.body.copyWith(color: Ios.gray)),
                ],
              ),
            )
          : PosterGrid(movies: items),
    );
  }
}
