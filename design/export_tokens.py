"""Baca token dari index.html, hasilkan tokens.json dan aveska_tokens.dart."""
import os,re,json
HERE=os.path.dirname(os.path.abspath(__file__))
css=open(os.path.join(HERE,'index.html'),encoding='utf-8').read().split('tokens:start')[1].split('tokens:end')[0]
t={}
for g,n,v in re.findall(r'--(\w+)-([\w-]+):([^;}]+)',css):
    m=re.match(r'light-dark\((#\w+),(#\w+)\)',v)
    t.setdefault(g,{})[n]={'light':m[1],'dark':m[2]} if m else float(re.match(r'[\d.]+',v)[0])
json.dump(t,open(os.path.join(HERE,'tokens.json'),'w'),indent=2)
cam=lambda s:re.sub(r'-(\w)',lambda m:m[1].upper(),s)
c=t['color'];names=[cam(k) for k in c];hx=lambda s:'Color(0xFF'+s[1:].upper()+')'
o=["// Dibuat oleh export_tokens.py. Jangan diubah manual.","import 'package:material_ui/material_ui.dart';","","@immutable","class AppColors extends ThemeExtension<AppColors> {","  const AppColors({"]
o+=[f'    required this.{n},' for n in names]+['  });','']+[f'  final Color {n};' for n in names]
for mode in('light','dark'):
    o+=['',f'  static const {mode} = AppColors(']+[f'    {cam(k)}: {hx(v[mode])},' for k,v in c.items()]+['  );']
o+=['','  @override','  AppColors copyWith({']+[f'    Color? {n},' for n in names]+['  }) => AppColors(']+[f'    {n}: {n} ?? this.{n},' for n in names]+['  );']
o+=['','  @override','  AppColors lerp(covariant AppColors? other, double t) {','    if (other == null) return this;','    return AppColors(']+[f'      {n}: Color.lerp({n}, other.{n}, t)!,' for n in names]+['    );','  }','}']
for g,cl in(('space','AppSpace'),('radius','AppRadius'),('text','AppText'),('size','AppSize')):
    o+=['',f'abstract final class {cl} {{']+[f"  static const double {('s' if k[0].isdigit() else '')+cam(k)} = {v:g};" for k,v in t[g].items()]+['}']
o+=['','abstract final class AppMotion {']+[f'  static const {k} = Duration(milliseconds: {v:g});' for k,v in t['motion'].items()]+['}']
o+=['','ThemeData buildTheme(Brightness b) {','  final c = b == Brightness.dark ? AppColors.dark : AppColors.light;','  return ThemeData(','    useMaterial3: true,','    colorScheme: ColorScheme.fromSeed(','      seedColor: c.brand,','      brightness: b,','      primary: c.action,','      onPrimary: c.onAction,','      surface: c.bg,','      onSurface: c.ink,','      error: c.down,','    ),','    scaffoldBackgroundColor: c.bg,','    dividerColor: c.line,','    extensions: [c],','  );','}','']
open(os.path.join(HERE,'..','lib','theme','aveska_tokens.dart'),'w',newline='\n').write('\n'.join(o))
