import 'package:material_ui/material_ui.dart' hide Text;

import 'lang.dart';
import 'motion.dart';
import 'settings.dart';

abstract final class C {
  static const bg = Color(0xFF0B090E), panel = Color(0xFF17121C), line = Color(0xFF3A2F42);
  static const red = Color(0xFFE1263C), wine = Color(0xFF8D225D), violet = Color(0xFFA855F7);
  static const text = Color(0xFFF4F0F6), gold = Color(0xFFE0B04A), teal = Color(0xFF5FC9B8);
  static Color get dim => Settings.instance.highContrast ? const Color(0xFFE3DCE8) : const Color(0xFFB9AFC0);
  static Color get edge => Settings.instance.highContrast ? const Color(0xFF9A8CA6) : line;
  static const brand = LinearGradient(colors: [violet, wine, red], stops: [0, .52, 1], begin: Alignment.topLeft, end: Alignment.bottomRight);
}

/// The cut-corner shape used across HUNTED.
BeveledRectangleBorder cut([double r = 10, Color? side]) => BeveledRectangleBorder(
    borderRadius: BorderRadius.only(topLeft: Radius.circular(r), bottomRight: Radius.circular(r)),
    side: side == null ? BorderSide.none : BorderSide(color: side));

ThemeData huntedTheme() {
  final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      colorScheme: const ColorScheme.dark(primary: C.red, onPrimary: Colors.white, secondary: C.violet, surface: C.bg, onSurface: C.text, error: Color(0xFFFF6B7A)));
  final label = base.textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.1, fontSize: 15);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    navigationBarTheme: NavigationBarThemeData(iconTheme: WidgetStateProperty.all(const IconThemeData(color: C.text))),
    appBarTheme: AppBarTheme(
        backgroundColor: C.bg, foregroundColor: C.text, elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge!.copyWith(color: C.text, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            minimumSize: const Size(64, 54), shape: cut(), textStyle: label,
            disabledBackgroundColor: const Color(0xFF2A2230), disabledForegroundColor: const Color(0xFF9A90A2))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 54), foregroundColor: C.text, shape: cut(), side: BorderSide(color: C.edge), textStyle: label)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: C.text, minimumSize: const Size(48, 48))),
    inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: C.panel, labelStyle: TextStyle(color: C.dim),
        border: const OutlineInputBorder(borderRadius: BorderRadius.zero),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: C.edge))),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: C.panel, surfaceTintColor: Colors.transparent, clipBehavior: Clip.antiAlias,
        shape: const BeveledRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))), showDragHandle: true, dragHandleColor: C.edge),
    dialogTheme: DialogThemeData(backgroundColor: C.panel, surfaceTintColor: Colors.transparent, shape: cut(18, C.edge)),
    snackBarTheme: SnackBarThemeData(backgroundColor: const Color(0xFF241C2B), contentTextStyle: const TextStyle(color: C.text, fontSize: 15), behavior: SnackBarBehavior.floating, shape: cut(10, C.edge)),
    dividerTheme: DividerThemeData(color: C.edge, space: 1),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.accent, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color? accent;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
      color: C.panel, shape: cut(12, accent ?? C.edge), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)));
}

class Label extends StatelessWidget {
  const Label(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: color ?? C.dim, fontSize: 13, fontWeight: FontWeight.w600));
}

/// A progress bar that glides to its new value. With [from] it starts there instead.
class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.height = 8, this.marks = 0, this.from, this.ms = 600});
  final double value, height;
  final double? from;
  final int marks, ms;
  @override
  Widget build(BuildContext context) => SizedBox(
      height: height,
      child: LayoutBuilder(
          builder: (_, c) => Stack(children: [
                Container(color: const Color(0xFF332A3A)),
                TweenAnimationBuilder<double>(
                    tween: Tween(begin: from, end: value.clamp(0, 1).toDouble()), duration: Duration(milliseconds: still(context) ? 0 : ms), curve: Curves.easeOutCubic,
                    // The colours belong to the whole bar, so progress reveals them.
                    builder: (_, v, _) => ClipRect(clipper: _Part(v), child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [C.violet, C.wine, C.red])), child: SizedBox.expand()))),
                for (var i = 1; i < marks; i++) Positioned(left: c.maxWidth * i / marks - 1, top: 0, bottom: 0, child: Container(width: 2, color: C.panel)),
              ])));
}

class _Part extends CustomClipper<Rect> {
  const _Part(this.v);
  final double v;
  @override
  Rect getClip(Size z) => Rect.fromLTWH(0, 0, z.width * v, z.height);
  @override
  bool shouldReclip(_Part old) => old.v != v;
}

class Busy extends StatelessWidget {
  const Busy({super.key, this.text});
  final String? text;
  @override
  Widget build(BuildContext context) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Reticle(),
        if (text != null) Padding(padding: const EdgeInsets.all(16), child: Text(text!, textAlign: TextAlign.center, style: TextStyle(color: C.dim))),
      ]));
}

class Problem extends StatelessWidget {
  const Problem(this.text, this.retry, {super.key});
  final String text;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off, size: 40, color: C.red),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: retry, child: const Text('TRY AGAIN')),
          ])));
}

String clock(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
Color? hex(String? s) => s == null ? null : Color(int.parse('FF${s.substring(1)}', radix: 16));
void toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m)));
