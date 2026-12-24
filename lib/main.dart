import 'package:material_ui/material_ui.dart';

import 'theme/aveska_tokens.dart';

void main() {
  runApp(const AveskaApp());
}

class AveskaApp extends StatelessWidget {
  const AveskaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aveska',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: const Scaffold(body: Center(child: Text('Aveska'))),
    );
  }
}
