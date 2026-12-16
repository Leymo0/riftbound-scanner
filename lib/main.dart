import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cards.dart';
import 'collection_page.dart';
import 'decks_page.dart';
import 'model.dart';
import 'prices.dart';
import 'scan_page.dart';
import 'scanner.dart';
import 'sfx.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ScannerApp());
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Riftbound Scanner',
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: const Loader(),
      );
}

class Loader extends StatefulWidget {
  const Loader({super.key});
  @override
  State<Loader> createState() => _LoaderState();
}

class _LoaderState extends State<Loader> {
  AppState? app;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = await CardDb.load();
      ScanService.instance.db = db;
      final a = AppState(db);
      await a.load();
      await Prices.load();
      Sfx.enabled = a.sound;
      if (mounted) setState(() => app = a);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = app;
    if (a != null) return Shell(app: a);
    return Scaffold(
      body: Bg(
        child: Center(
          child: error != null
              ? Padding(padding: const EdgeInsets.all(24), child: Text('Couldn\'t start: $error'))
              : const Column(mainAxisSize: MainAxisSize.min, children: [
                  CardBack(),
                  SizedBox(height: 16),
                  CircularProgressIndicator(),
                ]),
        ),
      ),
    );
  }
}

class Shell extends StatefulWidget {
  final AppState app;
  const Shell({super.key, required this.app});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  StreamSubscription<FillEvent>? _sub;
  final List<FillEvent> _shown = [];

  @override
  void initState() {
    super.initState();
    _sub = widget.app.fills.listen((e) {
      Sfx.ding();
      setState(() => _shown.add(e));
      Timer(const Duration(milliseconds: 2600), () {
        if (mounted) setState(() => _shown.remove(e));
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return Scaffold(
      body: Bg(
        child: Stack(children: [
          ListenableBuilder(
            listenable: app,
            builder: (ctx, _) => switch (tab) {
              0 => ScanSession(app: app, ctl: bulkSession),
              1 => CollectionPage(app: app),
              _ => DecksPage(app: app),
            },
          ),
          // "Filled to <deck>" notes, top right
          // On the scan tab they sit under the camera header on the left, clear of the recent-scans strip.
          Positioned(
            top: MediaQuery.of(context).padding.top + (tab == 0 ? 64 : 8),
            right: tab == 0 ? null : 10,
            left: tab == 0 ? 12 : null,
            child: IgnorePointer(
              child: Column(crossAxisAlignment: tab == 0 ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
                for (final e in _shown.take(3))
                  TweenAnimationBuilder<double>(
                    key: ObjectKey(e),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 260),
                    builder: (_, t, child) => Opacity(
                      opacity: t,
                      child: Transform.translate(offset: Offset(30 * (1 - t), 0), child: child),
                    ),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      constraints: const BoxConstraints(maxWidth: 240),
                      decoration: BoxDecoration(
                        color: P.green,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))],
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('Filled to ${e.deckName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
                        Text(e.cardName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70, fontSize: 11)),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: app,
        builder: (ctx, _) => NavigationBar(
        selectedIndex: tab,
        backgroundColor: Colors.white,
        indicatorColor: P.accent.withValues(alpha: 0.15),
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.camera_alt_outlined), selectedIcon: Icon(Icons.camera_alt), label: 'Scan'),
          NavigationDestination(
              icon: Badge(
                  isLabelVisible: app.freshCount > 0,
                  label: Text('${app.freshCount}'),
                  child: const Icon(Icons.grid_view_outlined)),
              selectedIcon: const Icon(Icons.grid_view_rounded),
              label: 'Collection'),
          const NavigationDestination(icon: Icon(Icons.style_outlined), selectedIcon: Icon(Icons.style), label: 'Decks'),
        ],
      ),
      ),
    );
  }
}
