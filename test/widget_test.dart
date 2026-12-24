import 'package:aveska/main.dart';
import 'package:aveska/theme/aveska_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('app starts with token theme', (tester) async {
    await tester.pumpWidget(const AveskaApp());

    expect(find.text('Aveska'), findsOneWidget);
    final context = tester.element(find.text('Aveska'));
    expect(Theme.of(context).extension<AppColors>(), AppColors.light);
  });

  test('dark theme uses dark tokens', () {
    final theme = buildTheme(Brightness.dark);
    expect(theme.extension<AppColors>(), AppColors.dark);
    expect(theme.scaffoldBackgroundColor, AppColors.dark.bg);
  });
}
