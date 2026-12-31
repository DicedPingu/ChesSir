import 'package:material_ui/material_ui.dart';

import 'game/test_log.dart';
import 'ui/menu_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = TestLog();
  await log.load();
  runApp(ChesSirApp(log: log));
}

class ChesSirApp extends StatelessWidget {
  const ChesSirApp({super.key, required this.log});

  final TestLog log;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ChesSir',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: MenuScreen(log: log),
  );
}
