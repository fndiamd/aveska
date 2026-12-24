import 'package:aveska/theme/app_theme.dart';
import 'package:aveska/theme/aveska_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('themes use the generated tokens', () {
    final light = appTheme(Brightness.light);
    final dark = appTheme(Brightness.dark);
    expect(light.extension<AppColors>(), AppColors.light);
    expect(dark.extension<AppColors>(), AppColors.dark);
    expect(dark.scaffoldBackgroundColor, AppColors.dark.bg);
    expect(light.textTheme.bodyLarge?.fontFamily, fontFamily);
    expect(light.textTheme.headlineMedium?.fontSize, AppText.display);
  });
}
