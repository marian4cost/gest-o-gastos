import 'package:flutter/material.dart';

const neoMint = Color(0xff75e2c0);
const neoViolet = Color(0xffa7a0ff);
const neoRose = Color(0xfff08caa);

enum NeoSymbol {
  home,
  activity,
  wallet,
  profile,
  eye,
  eyeOff,
  add,
  back,
  arrowRight,
  settings,
  download,
  upload,
  trash,
  check,
  chart,
  card,
  calendar,
  search,
  filter,
  moon,
  sun,
  sound,
  vibration,
  edit,
  shield,
  photo,
  bank,
  investment,
}

class NeoIcon extends StatelessWidget {
  const NeoIcon(this.symbol, {super.key, this.size = 24, this.color});
  final NeoSymbol symbol;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _IconPainter(
        symbol,
        color ?? IconTheme.of(context).color ?? neoMint,
      ),
    ),
  );
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.symbol, this.color);
  final NeoSymbol symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    void line(double x, double y, double a, double b) =>
        canvas.drawLine(Offset(x, y), Offset(a, b), stroke);
    void circle(double x, double y, double radius) =>
        canvas.drawCircle(Offset(x, y), radius, stroke);
    void box(double x, double y, double w, double h, double r) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          stroke,
        );
    switch (symbol) {
      case NeoSymbol.home:
        path.moveTo(3, 10);
        path.lineTo(12, 3);
        path.lineTo(21, 10);
        path.lineTo(21, 20);
        path.lineTo(15, 20);
        path.lineTo(15, 14);
        path.lineTo(9, 14);
        path.lineTo(9, 20);
        path.lineTo(3, 20);
        path.close();
        canvas.drawPath(path, stroke);
        line(9, 9, 15, 9);
      case NeoSymbol.activity:
        line(3, 7, 20, 7);
        line(16, 3, 20, 7);
        line(16, 11, 20, 7);
        line(21, 17, 4, 17);
        line(8, 13, 4, 17);
        line(8, 21, 4, 17);
      case NeoSymbol.wallet:
        box(3, 5, 18, 15, 4);
        box(14, 10, 8, 6, 2);
        circle(17, 13, .6);
        line(6, 5, 17, 2);
      case NeoSymbol.card:
        box(2, 5, 20, 15, 4);
        line(3, 10, 21, 10);
        line(6, 16, 10, 16);
        line(16, 16, 18, 16);
      case NeoSymbol.profile:
        circle(12, 7, 4);
        path.moveTo(4, 21);
        path.cubicTo(4, 12, 20, 12, 20, 21);
        canvas.drawPath(path, stroke);
      case NeoSymbol.eye:
      case NeoSymbol.eyeOff:
        path.moveTo(2, 12);
        path.cubicTo(7, 4, 17, 4, 22, 12);
        path.cubicTo(17, 20, 7, 20, 2, 12);
        canvas.drawPath(path, stroke);
        circle(12, 12, 3);
        if (symbol == NeoSymbol.eyeOff) line(3, 3, 21, 21);
      case NeoSymbol.add:
        line(12, 4, 12, 20);
        line(4, 12, 20, 12);
      case NeoSymbol.back:
        line(15, 5, 8, 12);
        line(8, 12, 15, 19);
      case NeoSymbol.arrowRight:
        line(9, 5, 16, 12);
        line(16, 12, 9, 19);
      case NeoSymbol.download:
      case NeoSymbol.upload:
        final up = symbol == NeoSymbol.upload;
        line(12, 3, 12, 15);
        line(7, up ? 8 : 10, 12, up ? 3 : 15);
        line(17, up ? 8 : 10, 12, up ? 3 : 15);
        path.moveTo(3, 16);
        path.lineTo(3, 21);
        path.lineTo(21, 21);
        path.lineTo(21, 16);
        canvas.drawPath(path, stroke);
      case NeoSymbol.trash:
        box(6, 7, 12, 15, 3);
        line(4, 7, 20, 7);
        line(9, 3, 15, 3);
        line(10, 11, 10, 17);
        line(14, 11, 14, 17);
      case NeoSymbol.check:
        path.moveTo(4, 12);
        path.lineTo(9, 17);
        path.lineTo(20, 6);
        canvas.drawPath(path, stroke);
      case NeoSymbol.chart:
      case NeoSymbol.investment:
        path.moveTo(3, 17);
        path.lineTo(9, 11);
        path.lineTo(13, 14);
        path.lineTo(21, 5);
        canvas.drawPath(path, stroke);
        line(15, 5, 21, 5);
        line(21, 5, 21, 11);
        line(3, 22, 21, 22);
      case NeoSymbol.calendar:
        box(3, 5, 18, 17, 4);
        line(3, 11, 21, 11);
        line(7, 2, 7, 7);
        line(17, 2, 17, 7);
        line(8, 16, 10, 16);
        line(14, 16, 16, 16);
      case NeoSymbol.search:
        circle(10, 10, 7);
        line(15.5, 15.5, 22, 22);
      case NeoSymbol.filter:
      case NeoSymbol.settings:
        for (final y in [5.0, 12.0, 19.0]) {
          final x = y == 12 ? 15.0 : 8.0;
          line(3, y, x - 3, y);
          line(x + 3, y, 21, y);
          circle(x, y, 2.8);
        }
      case NeoSymbol.moon:
        path.moveTo(19, 16);
        path.cubicTo(8, 20, 4, 8, 11, 3);
        path.cubicTo(-2, 4, 1, 24, 16, 21);
        path.lineTo(19, 16);
        canvas.drawPath(path, stroke);
      case NeoSymbol.sun:
        circle(12, 12, 4);
        line(12, 1, 12, 4);
        line(12, 20, 12, 23);
        line(1, 12, 4, 12);
        line(20, 12, 23, 12);
        line(4, 4, 6, 6);
        line(18, 18, 20, 20);
        line(4, 20, 6, 18);
        line(18, 6, 20, 4);
      case NeoSymbol.sound:
        path.moveTo(3, 9);
        path.lineTo(7, 9);
        path.lineTo(12, 4);
        path.lineTo(12, 20);
        path.lineTo(7, 15);
        path.lineTo(3, 15);
        path.close();
        canvas.drawPath(path, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(8, 4, 14, 16),
          -1.0,
          2.0,
          false,
          stroke,
        );
      case NeoSymbol.vibration:
        box(7, 3, 10, 18, 3);
        line(3, 7, 2, 12);
        line(2, 12, 3, 17);
        line(21, 7, 22, 12);
        line(22, 12, 21, 17);
      case NeoSymbol.edit:
        path.moveTo(4, 16);
        path.lineTo(16, 4);
        path.lineTo(20, 8);
        path.lineTo(8, 20);
        path.lineTo(3, 21);
        path.close();
        canvas.drawPath(path, stroke);
        line(13, 7, 17, 11);
      case NeoSymbol.shield:
        path.moveTo(12, 2);
        path.lineTo(21, 6);
        path.cubicTo(22, 16, 17, 21, 12, 23);
        path.cubicTo(7, 21, 2, 16, 3, 6);
        path.close();
        canvas.drawPath(path, stroke);
        line(8, 12, 11, 15);
        line(11, 15, 17, 9);
      case NeoSymbol.photo:
        box(2, 3, 20, 18, 4);
        circle(8, 9, 2);
        path.moveTo(3, 18);
        path.lineTo(10, 12);
        path.lineTo(14, 16);
        path.lineTo(18, 12);
        path.lineTo(21, 15);
        canvas.drawPath(path, stroke);
      case NeoSymbol.bank:
        path.moveTo(2, 8);
        path.lineTo(12, 2);
        path.lineTo(22, 8);
        path.close();
        canvas.drawPath(path, stroke);
        line(3, 21, 21, 21);
        line(6, 11, 6, 18);
        line(12, 11, 12, 18);
        line(18, 11, 18, 18);
    }
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.symbol != symbol || old.color != color;
}

ThemeData neoTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xff278d77),
    brightness: brightness,
    primary: dark ? neoMint : const Color(0xff096b57),
    secondary: dark ? neoViolet : const Color(0xff6353b7),
    surface: dark ? const Color(0xff1c2027) : const Color(0xfff2f4f7),
    error: dark ? neoRose : const Color(0xffa83155),
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(18),
    borderSide: BorderSide(color: scheme.outlineVariant),
  );
  return ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark
        ? const Color(0xff101217)
        : const Color(0xfffafbfc),
    fontFamily: 'sans-serif',
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: scheme.onSurface,
    ),
    cardTheme: CardThemeData(
      color: scheme.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .25)),
      ),
    ),
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.2,
        color: scheme.onSurface,
      ),
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -.8,
        color: scheme.onSurface,
      ),
      titleLarge: TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      bodyLarge: TextStyle(fontSize: 16, color: scheme.onSurface),
      bodyMedium: TextStyle(fontSize: 14, color: scheme.onSurface),
      bodySmall: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 46),
        shape: const StadiumBorder(),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .5)),
    ),
    dividerColor: scheme.outlineVariant.withValues(alpha: .3),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

class NeoSurface extends StatelessWidget {
  const NeoSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.gradient,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Gradient? gradient;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      gradient: gradient,
      borderRadius: BorderRadius.circular(26),
      border: Border.all(
        color: Theme.of(
          context,
        ).colorScheme.outlineVariant.withValues(alpha: .3),
      ),
    ),
    child: child,
  );
}

class NeoNavigation extends StatelessWidget {
  const NeoNavigation({
    super.key,
    required this.index,
    required this.onSelected,
  });
  final int index;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(18, 8, 18, 10),
      child: Container(
        height: 76,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          color: colors.surface,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: .4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .15),
              blurRadius: 24,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / 4;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  left: width * index + (width - 58) / 2,
                  top: 8,
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(23),
                      gradient: LinearGradient(
                        colors: [
                          colors.primary.withValues(alpha: .26),
                          colors.primary.withValues(alpha: .07),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colors.primary.withValues(alpha: .13),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final (i, label, symbol) in [
                      (0, 'Início', NeoSymbol.home),
                      (1, 'Atividades', NeoSymbol.activity),
                      (2, 'Gastos', NeoSymbol.wallet),
                      (3, 'Perfil', NeoSymbol.profile),
                    ])
                      Expanded(
                        child: Semantics(
                          selected: i == index,
                          button: true,
                          label: label,
                          child: InkWell(
                            onTap: () => onSelected(i),
                            borderRadius: BorderRadius.circular(24),
                            child: ExcludeSemantics(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  NeoIcon(
                                    symbol,
                                    size: 24,
                                    color: i == index
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: i == index
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: i == index
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
