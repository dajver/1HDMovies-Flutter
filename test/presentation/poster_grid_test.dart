import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_hd_movies/presentation/common/movie_widgets.dart';

import 'fakes.dart';

void main() {
  final movies = [for (var i = 0; i < 30; i++) movie('$i')];

  Future<(int columns, Size card)> layoutAt(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PosterGrid(movies: movies)),
      ),
    );
    final cards = find.byType(MovieCard);
    final first = tester.getRect(cards.at(0));
    var columns = 0;
    for (var i = 0; i < cards.evaluate().length; i++) {
      if (tester.getRect(cards.at(i)).top == first.top) columns++;
    }
    return (columns, first.size);
  }

  testWidgets('cards keep their size while the window resizes; only the column count changes', (tester) async {
    final (c1, s1) = await layoutAt(tester, 900);
    final (c2, s2) = await layoutAt(tester, 1300);
    final (c3, s3) = await layoutAt(tester, 1310);
    expect(s1.width, 180);
    expect(s2.width, 180);
    expect(s3.width, 180);
    expect(c2, greaterThan(c1));
    expect(c3, c2, reason: 'a few extra pixels must not stretch the cards');
  });

  testWidgets('phone width still gets 3 columns of fixed narrow cards', (tester) async {
    final (columns, size) = await layoutAt(tester, 402);
    expect(columns, 3);
    expect(size.width, 112);
  });
}
