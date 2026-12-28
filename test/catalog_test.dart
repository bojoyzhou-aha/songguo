import 'dart:async';

import 'package:flutter/services.dart';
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

void sizeView(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  for (final size in [
    const Size(360, 780),
    const Size(960, 540),
    const Size(1920, 1080),
  ]) {
    testWidgets('late results cannot overwrite new search at $size', (
      tester,
    ) async {
      sizeView(tester, size);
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

  testWidgets('retry keeps the search term', (tester) async {
    final seen = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: CatalogPage(
          search: ({required query}) async {
            seen.add(query);
            if (seen.length == 2) throw StateError('offline');
            return [work];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '海');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('点击重试'));
    await tester.pumpAndSettle();
    expect(seen, ['', '海', '海']);
    expect(find.text('海岸来信'), findsOneWidget);
  });

  testWidgets('TV grid and keyboard return to the selected example', (
    tester,
  ) async {
    sizeView(tester, const Size(960, 540));
    final items = List.generate(
      6,
      (i) => SearchHit(
        id: 'id$i',
        title: '海岸$i',
        kind: '电影',
        genre: '悬疑',
        poster: i,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: CatalogPage(search: ({required query}) async => items)),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      expect(
        tester.getTopLeft(find.text('海岸$i')).dy,
        tester.getTopLeft(find.text('海岸0')).dy,
      );
    }
    Future<void> key(LogicalKeyboardKey code) async {
      await tester.sendKeyEvent(code);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.arrowDown);
    expect(Focus.of(tester.element(find.text('播放测试'))).hasFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await key(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), '海');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.select);
    expect(find.textContaining('暂无可播放来源'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('海岸5')),
      findsOneWidget,
    );
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(AlertDialog), findsNothing);
    expect(Focus.of(tester.element(find.text('海岸5'))).hasFocus, isTrue);
    expect(find.text('海'), findsOneWidget);
    expect(tester.getBottomLeft(find.text('海岸5')).dy, lessThan(540));
    expect(tester.takeException(), isNull);
  });
}
