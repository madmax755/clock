import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'alarm.dart';
import 'clock.dart';

const navy = Color(0xff131422),
    card = Color(0xff232535),
    peach = Color(0xffffb791),
    ink = Color(0xfffffbf8),
    muted = Color(0xffbcbacd);
ThemeData daybreakTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: peach,
        brightness: Brightness.dark,
      ).copyWith(
        primary: peach,
        onPrimary: const Color(0xff301907),
        surface: navy,
        onSurface: ink,
        onSurfaceVariant: muted,
        surfaceContainer: card,
        surfaceContainerLow: card,
        secondary: peach,
        secondaryContainer: card,
        onSecondaryContainer: ink,
      );
  return ThemeData(
    fontFamily: 'DM Sans',
    colorScheme: scheme,
    scaffoldBackgroundColor: navy,
    appBarTheme: const AppBarTheme(
      backgroundColor: navy,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        fontFamily: 'DM Sans',
        color: ink,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: navy,
      showDragHandle: true,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 56),
        textStyle: const TextStyle(
          fontFamily: 'DM Sans',
          fontWeight: FontWeight.w700,
          fontSize: 17,
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: peach,
      minTileHeight: 60,
      subtitleTextStyle: TextStyle(
        color: muted,
        fontFamily: 'DM Sans',
        fontSize: 14,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        selectedBackgroundColor: peach,
        selectedForegroundColor: navy,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? navy : muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? peach
            : const Color(0xff4b4c5b),
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

bool get apple => Platform.isIOS;

String localeOf(BuildContext context) =>
    Localizations.localeOf(context).toString();
String clockText(BuildContext context, DateTime t) =>
    TimeOfDay.fromDateTime(t).format(context);
String dayLabel(BuildContext context, DateTime t, DateTime now) {
  final d = DateUtils.dateOnly(t);
  if (d == DateUtils.dateOnly(now)) return 'Today';
  if (d == DateTime(now.year, now.month, now.day + 1)) return 'Tomorrow';
  return DateFormat.MMMEd(localeOf(context)).format(t);
}

String countdown(DateTime t, DateTime now) {
  final seconds = t.difference(now).inSeconds;
  if (seconds <= 0) return 'now';
  if (seconds < 60) return 'in ${seconds}s';
  final mins = (seconds / 60).ceil();
  if (mins < 60) return 'in ${mins}m';
  return 'in ${mins ~/ 60}h ${(mins % 60).toString().padLeft(2, '0')}m';
}

String scheduleLabel(BuildContext c, Alarm a) {
  final locale = localeOf(c);
  if (!a.repeating) {
    return a.date == null ? 'Once' : DateFormat.yMMMd(locale).format(a.date!);
  }
  final days = a.days.toList()..sort();
  if (days.length == 7) return 'Every day';
  if (days.join() == '12345') return 'Mon–Fri';
  if (days.join() == '67') return 'Sat, Sun';
  return days
      .map((d) => DateFormat.E(locale).format(DateTime(2024, 1, d)))
      .join(', ');
}

IconData taskIcon(Clock clock, String id) =>
    switch (clock.library.find(id)?.type ?? id) {
      'nfc' => Icons.nfc_rounded,
      'qr' => Icons.qr_code_rounded,
      'barcode' => Icons.barcode_reader,
      'memory' => Icons.grid_view_rounded,
      'math' => Icons.calculate_outlined,
      _ => Icons.touch_app_outlined,
    };

void message(BuildContext context, String text, {SnackBarAction? action}) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }
}

Future<bool> attempt(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
    return true;
  } catch (e) {
    if (context.mounted) message(context, errorText(e));
    return false;
  }
}

Future<T?> panel<T>(BuildContext context, String title, Widget body) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          24 +
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 25,
                letterSpacing: -.8,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            body,
          ],
        ),
      ),
    );
Future<T?> choose<T>(
  BuildContext context,
  String title,
  Map<T, String> items, {
  T? selected,
}) => panel<T>(
  context,
  title,
  Builder(
    builder: (c) => Column(
      children: [
        for (final entry in items.entries)
          ListTile(
            title: Text(entry.value),
            trailing: entry.key == selected
                ? const Icon(Icons.check_circle)
                : null,
            onTap: () => Navigator.pop(c, entry.key),
          ),
      ],
    ),
  ),
);

class Group extends StatelessWidget {
  const Group(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
    color: card,
    borderRadius: BorderRadius.circular(23),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            const Divider(
              height: 1,
              indent: 17,
              endIndent: 17,
              color: Colors.white10,
            ),
          children[i],
        ],
      ],
    ),
  );
}

class Caption extends StatelessWidget {
  const Caption(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(5, 24, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: peach,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.5,
        fontSize: 13,
      ),
    ),
  );
}

class Hint extends StatelessWidget {
  const Hint(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 9, 6, 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 14.5, color: muted, height: 1.35),
    ),
  );
}

class Digits extends StatelessWidget {
  const Digits(
    this.time, {
    this.size = 94,
    this.weight = FontWeight.w400,
    this.color = ink,
    super.key,
  });
  final DateTime time;
  final double size;
  final FontWeight weight;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final text = clockText(context, time);
    final local = MaterialLocalizations.of(context);
    final period = TimeOfDay.fromDateTime(time).period == DayPeriod.am
        ? local.anteMeridiemAbbreviation
        : local.postMeridiemAbbreviation;
    final split = period.isNotEmpty && text.endsWith(period);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: split
                  ? text.substring(0, text.length - period.length).trimRight()
                  : text,
            ),
            if (split)
              TextSpan(
                text: ' $period',
                style: TextStyle(
                  fontSize: math.max(15, size * .21),
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.4,
                ),
              ),
          ],
        ),
        maxLines: 1,
        semanticsLabel: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: 1.12,
          letterSpacing: -size * .055,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Layered sky and silhouette, drawn in a 390 × 424 design space.
class Sunrise extends CustomPainter {
  const Sunrise(this.hour);
  final int hour;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 390, size.height / 424);
    final sky = Paint();
    final day = hour >= 7 && hour < 18;
    const bounds = Rect.fromLTWH(0, 0, 390, 424);
    sky.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(day ? 0xff242445 : 0xff16172c),
        Color(day ? 0xff494572 : 0xff373964),
        const Color(0xff80577e),
        const Color(0xffff996f),
        const Color(0xffffcc88),
      ],
      stops: const [0, .35, .58, .78, .9],
    ).createShader(bounds);
    canvas.drawRect(bounds, sky);
    final rand = math.Random(10);
    for (int i = 0; i < 78; i++) {
      canvas.drawCircle(
        Offset(rand.nextDouble() * 390, rand.nextDouble() * 218),
        .3 + rand.nextDouble(),
        Paint()
          ..color = Colors.white.withValues(
            alpha: rand.nextDouble() * (day ? .38 : .8),
          ),
      );
    }
    const sun = Offset(195, 343);
    canvas.drawCircle(
      sun,
      110,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xffffeba1), Color(0x00ffa165)],
        ).createShader(Rect.fromCircle(center: sun, radius: 110)),
    );
    canvas.drawCircle(sun, 34, Paint()..color = const Color(0xfffff5bb));
    void ridge(int color, List<int> p) {
      final path = Path()..moveTo(0, 424);
      for (int i = 0; i < p.length; i += 2) {
        path.lineTo(p[i].toDouble(), p[i + 1].toDouble());
      }
      path
        ..lineTo(390, 424)
        ..close();
      canvas.drawPath(path, Paint()..color = Color(color));
    }

    ridge(0xffb46870, [
      0,
      302,
      42,
      285,
      72,
      298,
      87,
      296,
      139,
      333,
      156,
      329,
      187,
      343,
      223,
      332,
      236,
      335,
      285,
      309,
      315,
      316,
      348,
      287,
      390,
      274,
    ]);
    ridge(0xff754964, [
      0,
      272,
      32,
      288,
      58,
      310,
      97,
      322,
      115,
      335,
      164,
      346,
      208,
      359,
      237,
      344,
      280,
      333,
      327,
      309,
      344,
      311,
      390,
      277,
    ]);
    ridge(0xff493555, [
      0,
      298,
      38,
      314,
      75,
      335,
      102,
      345,
      156,
      354,
      188,
      370,
      233,
      359,
      252,
      351,
      288,
      345,
      320,
      334,
      332,
      326,
      359,
      320,
      390,
      308,
    ]);
    ridge(0xff28243e, [
      0,
      320,
      42,
      331,
      87,
      356,
      141,
      375,
      201,
      377,
      246,
      364,
      287,
      362,
      340,
      352,
      390,
      328,
    ]);
    final trees = Path()..moveTo(0, 424);
    for (double x = 0; x < 392; x += 2) {
      final y = 402 - 49 * math.pow((x - 193).abs() / 193, 1.7);
      final h = 6 + rand.nextDouble() * (4 + (404 - y) * .76);
      trees
        ..lineTo(x - h * .18, y.toDouble())
        ..lineTo(x, y - h)
        ..lineTo(x + h * .18, y.toDouble());
    }
    trees
      ..lineTo(390, 425)
      ..lineTo(0, 425)
      ..close();
    canvas.drawPath(trees, Paint()..color = navy);
    canvas.restore();
  }

  @override
  bool shouldRepaint(Sunrise oldDelegate) => oldDelegate.hour != hour;
}
