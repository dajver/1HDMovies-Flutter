import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../data/storage.dart';
import '../ui/ios_style.dart';
import '../widgets/movie_widgets.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: iosNavBar(context, title: 'Favorites'),
      body: ListenableBuilder(
        listenable: FavoritesStore.instance,
        builder: (context, _) {
          final items = FavoritesStore.instance.items;
          if (items.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.heart_slash, size: 50, color: Ios.gray),
                  const SizedBox(height: 8),
                  Text('No favorites yet', style: Ios.body.copyWith(color: Ios.gray)),
                ],
              ),
            );
          }
          return PosterGrid(movies: items);
        },
      ),
    );
  }
}
