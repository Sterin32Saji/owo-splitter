// AP-OWO's look: ink black, solid surfaces, one accent that means "press here" or "this is alive".
import 'package:material_ui/material_ui.dart';

abstract final class C {
  static const bg = Color(0xFF0A0A0D), surface = Color(0xFF131317), raised = Color(0xFF1B1B21), high = Color(0xFF25252D), line = Color(0xFF2C2C36);
  static const text = Color(0xFFF3F3EE), dim = Color(0xFFA8A8B4), faint = Color(0xFF8B8B99);
  static const volt = Color(0xFFD2FF3A), onVolt = Color(0xFF11150A), rec = Color(0xFFFF4D5E), amber = Color(0xFFFFB02E), lilac = Color(0xFFB98CFF);
}

TextStyle display(double size, {Color color = C.text}) => TextStyle(fontFamily: 'SpaceGrotesk', fontSize: size, fontVariations: const [FontVariation('wght', 700)], fontWeight: FontWeight.w700, color: color, height: 1.15);
TextStyle body(double size, {Color color = C.text, int w = 500}) => TextStyle(fontFamily: 'Inter', fontSize: size, fontVariations: [FontVariation('wght', w.toDouble())], fontWeight: FontWeight.values[w ~/ 100 - 1], color: color, height: 1.4);

ThemeData owoTheme() {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(primary: C.volt, onPrimary: C.onVolt, surface: C.surface, onSurface: C.text, error: C.rec, outline: C.line),
    fontFamily: 'Inter',
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(44, 44), shape: shape, textStyle: body(14, w: 700))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44), shape: shape, foregroundColor: C.text, side: const BorderSide(color: C.line), textStyle: body(14, w: 600))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(44, 44), shape: shape, foregroundColor: C.text, textStyle: body(14, w: 600))),
    sliderTheme: const SliderThemeData(trackHeight: 4, activeTrackColor: C.text, inactiveTrackColor: C.high, thumbColor: C.text, overlayColor: Color(0x14FFFFFF), thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7)),
    tooltipTheme: TooltipThemeData(waitDuration: const Duration(milliseconds: 500), textStyle: body(12, color: C.text), decoration: BoxDecoration(color: C.high, borderRadius: BorderRadius.circular(8))),
    popupMenuTheme: PopupMenuThemeData(color: C.raised, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.line))),
    snackBarTheme: SnackBarThemeData(backgroundColor: C.high, contentTextStyle: body(14), behavior: SnackBarBehavior.floating, width: 420, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    dialogTheme: DialogThemeData(backgroundColor: C.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.lit = false});
  final Widget child;
  final bool lit;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: lit ? C.raised : C.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: lit ? C.volt : C.line)),
        child: child,
      );
}

String sizeOf(int bytes) => bytes >= 1 << 30 ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB' : '${(bytes / (1 << 20)).round()} MB';
String timeOf(double s) => s < 90 ? '${s.round()} s' : '${s ~/ 60} min ${(s % 60).round()} s';
String clock(double s) => '${s ~/ 60}:${(s.floor() % 60).toString().padLeft(2, '0')}';
String leftOf(double s) => s < 60 ? 'less than a minute left' : 'about ${(s / 60).round()} min left';
