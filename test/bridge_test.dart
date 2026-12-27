import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:songguo/src/rust/api.dart';
import 'package:songguo/src/rust/frb_generated.dart';

void main() {
  setUpAll(() => RustLib.init());
  tearDownAll(RustLib.dispose);

  test('Rust catalog and artwork describe the same six titles', () async {
    final tokens = jsonDecode(
      File('assets/sg3/sg3-tokens.json').readAsStringSync(),
    );
    final titles = tokens['art']['titles'] as List;
    final hits = await searchCatalog(query: '');
    expect(hits.map((item) => item.title), titles);
    for (final hit in hits) {
      expect(titles[hit.poster], hit.title);
    }
  });

  test('native bridge handles compound filters and zero hits', () async {
    final hits = await searchCatalog(query: '海 电影');
    expect(hits.single.id, 'stars');
    expect(await searchCatalog(query: '无此内容'), isEmpty);
  });
}
