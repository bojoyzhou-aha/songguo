import 'package:material_ui/material_ui.dart';
import 'package:songguo/src/catalog.dart';
import 'package:songguo/src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const SongGuoApp());
}

class SongGuoApp extends StatelessWidget {
  const SongGuoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '松果',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xff060910),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xff9acaff),
        onPrimary: Color(0xff060910),
        surface: Color(0xff10192d),
        onSurface: Color(0xfff7faff),
      ),
      focusColor: const Color(0xff203d96),
    ),
    home: const CatalogPage(),
  );
}
