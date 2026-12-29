import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_hd_movies/presentation/common/ios_style.dart';

void main() {
  testWidgets('menu actions are white, destructive ones red (app primary colour is red)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: const ColorScheme.dark(primary: Ios.red),
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showIosActions(
              context,
              title: 'Movie',
              actions: [
                IosAction('Open Movie', () {}),
                IosAction('Remove from Continue Watching', () {}, destructive: true),
              ],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    Color? colorOf(String text) => tester.renderObject<RenderParagraph>(find.text(text)).text.style?.color;
    expect(colorOf('Open Movie'), Colors.white);
    expect(colorOf('Cancel'), Colors.white);
    expect(colorOf('Remove from Continue Watching'), isNot(Colors.white));
    expect(colorOf('Remove from Continue Watching')!.r, greaterThan(0.8), reason: 'destructive stays red');
  });
}
