import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'alarm.dart';
import 'clock.dart';
import 'design.dart';
import 'home.dart';
import 'ringing.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'DM Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final clock = Clock();
  await clock.start();
  runApp(Daybreak(clock));
}

class Daybreak extends StatefulWidget {
  const Daybreak(this.clock, {super.key});
  final Clock clock;
  @override
  State<Daybreak> createState() => _DaybreakState();
}

class _DaybreakState extends State<Daybreak> with WidgetsBindingObserver {
  Clock get clock => widget.clock;
  final navigator = GlobalKey<NavigatorState>();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  String? active;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    clock.addListener(changed);
    clock.library.addListener(changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) changed();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock.removeListener(changed);
    clock.library.removeListener(changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(clock.refresh());
  }

  void changed() {
    if (!mounted) return;
    final event = clock.status.active.firstOrNull;
    if (active != event?.occurrence) {
      final focused = active;
      active = event?.occurrence;
      if (event != null) {
        FocusManager.instance.primaryFocus?.unfocus();
      } else if (focused != null) {
        final next =
            clock.alarms
                .map((a) => clock.time(a, DateTime.now()))
                .whereType<DateTime>()
                .where((t) => t.isAfter(DateTime.now()))
                .toList()
              ..sort();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final c = navigator.currentContext;
          if (c != null) {
            message(
              c,
              next.isEmpty
                  ? 'No more alarms scheduled'
                  : 'Next alarm · ${dayLabel(c, next.first, DateTime.now())} at ${clockText(c, next.first)}',
            );
          }
        });
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final f = clock.status.active.firstOrNull;
    return MaterialApp(
      title: 'Daybreak',
      navigatorKey: navigator,
      scaffoldMessengerKey: messenger,
      debugShowCheckedModeBanner: false,
      theme: daybreakTheme(),
      supportedLocales: [
        const Locale('en'),
        for (final code in kMaterialSupportedLanguages)
          if (code != 'en') Locale(code),
      ],
      localeListResolutionCallback: (locales, supported) {
        final locale = locales
            ?.where((l) => kMaterialSupportedLanguages.contains(l.languageCode))
            .firstOrNull;
        return locale ?? const Locale('en');
      },
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Home(clock),
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: f != null,
            child: TickerMode(
              enabled: f == null,
              child: Offstage(offstage: f != null, child: child),
            ),
          ),
          if (f != null)
            HeroControllerScope.none(
              child: Navigator(
                key: ValueKey(f.occurrence),
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => ListenableBuilder(
                    listenable: clock,
                    builder: (context, _) {
                      final live =
                          clock.status.active
                              .where((e) => e.occurrence == f.occurrence)
                              .firstOrNull ??
                          f;
                      return Ringing(
                        clock: clock,
                        rule:
                            clock.byId(live.id) ??
                            Alarm(id: live.id, label: 'Alarm'),
                        event: live,
                      );
                    },
                  ),
                ),
              ),
            ),
          if (clock.dim && f == null)
            const IgnorePointer(child: ColoredBox(color: Color(0x55000000))),
        ],
      ),
    );
  }
}
