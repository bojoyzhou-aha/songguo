import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songguo/src/catalog.dart';
import 'package:songguo/src/rust/api.dart';

const work = SearchHit(
  id: 'coast',
  title: '海岸来信',
  kind: '剧集',
  genre: '悬疑',
  poster: 0,
);

void main() {
  for (final size in [
    const Size(360, 780),
    const Size(960, 540),
    const Size(1920, 1080),
  ]) {
    testWidgets('late results cannot overwrite new search at $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final slow = Completer<List<SearchHit>>();
      Future<List<SearchHit>> search({required String query}) async {
        if (query == '海') return slow.future;
        return query.isEmpty ? [work] : [];
      }

      await tester.pumpWidget(MaterialApp(home: CatalogPage(search: search)));
      await tester.pumpAndSettle();
      expect(find.text('海岸来信'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '海');
      await tester.pump();
      await tester.enterText(find.byType(TextField), '海底');
      await tester.pumpAndSettle();
      slow.complete([work]);
      await tester.pumpAndSettle();
      expect(find.text('海岸来信'), findsNothing);
      expect(find.text('海底'), findsOneWidget);
      expect(find.textContaining('没有找到'), findsOneWidget);
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(find.text('海岸来信'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
