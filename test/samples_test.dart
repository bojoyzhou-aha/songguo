import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songguo/src/playback/samples.dart';

void main() {
  test('probe only lists top-level local MP4 and MKV files', () {
    expect(
      sampleAssets([
        'assets/samples/demo.MKV',
        'assets/sg3/sg3-icon.png',
        'assets/samples/README.txt',
        'assets/samples/sub/demo.mp4',
        'assets/samples/clip.mp4',
        'https://invalid.example/movie.mp4',
      ]),
      ['assets/samples/clip.mp4', 'assets/samples/demo.MKV'],
    );
  });

  testWidgets('probe opens without a player or microphone', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SamplesPage()));
    await tester.pumpAndSettle();
    expect(find.text('本地样片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
