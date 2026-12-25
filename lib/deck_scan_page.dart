import 'package:flutter/material.dart';

import 'cards.dart';
import 'model.dart';
import 'pickers.dart';
import 'scanner.dart';
import 'theme.dart';

class _Step {
  final Slot slot;
  final String title;
  final int target;
  final bool optional;
  const _Step(this.slot, this.title, this.target, {this.optional = false});
}

const _steps = [
  _Step(Slot.legend, 'Legend', 1),
  _Step(Slot.main, 'Main deck', 40),
  _Step(Slot.battlefield, 'Battlefields', 3),
  _Step(Slot.side, 'Sideboard', 10, optional: true),
  _Step(Slot.rune, 'Runes', 12, optional: true),
];

/// Scan a whole deck step by step. Pass [existing] to rescan a deck.
class DeckScanPage extends StatefulWidget {
  final AppState app;
  final Deck? existing;
  const DeckScanPage({super.key, required this.app, this.existing});
  @override
  State<DeckScanPage> createState() => _DeckScanPageState();
}

class _DeckScanPageState extends State<DeckScanPage> {
  AppState get app => widget.app;
  late final Deck draft = Deck(newId(), widget.existing?.name ?? 'New deck');
  int step = 0;
  final List<Scan> scans = [];
  final Map<int, (Slot, String)> placed = {};

  int countOf(Slot s) {
    switch (s) {
      case Slot.legend:
        return draft.legend == null ? 0 : 1;
      case Slot.main:
        return draft.mainCount;
      case Slot.battlefield:
        return draft.battlefields.length;
      case Slot.side:
        return draft.sideCount;
      case Slot.rune:
        return draft.runeCount;
      case Slot.neeko:
        return draft.neeko.length;
    }
  }

  void _shot(Scan s) {
    s.onDone = (sc) {
      if (!mounted) return;
      setState(() => _place(sc));
    };
    if (_steps[step].slot == Slot.legend) s.types = const {'Legend'}; // never a champion unit by mistake
    setState(() => scans.insert(0, s));
    ScanService.instance.read(s);
  }

  void _place(Scan s) {
    final c = s.card;
    if (c == null) return;
    final cur = _steps[step].slot;
    final slot = app.placeCard(draft, c, cur == Slot.side ? Slot.side : Slot.main);
    if (slot == null) {
      toast(context, '${c.name}: legend slot already filled');
      return;
    }
    placed[s.id] = (slot, c.key);
    _autoAdvance();
  }

  void _autoAdvance() {
    final st = _steps[step];
    if (countOf(st.slot) >= st.target && step < _steps.length - 1) {
      step++;
      toast(context, '${st.title} done — now ${_steps[step].title}');
    }
  }

  void _unplace(Slot slot, String key) {
    switch (slot) {
      case Slot.legend:
        if (draft.legend == key) draft.legend = null;
        draft.neeko.clear();
      case Slot.main:
        bump(draft.main, key, -1);
      case Slot.battlefield:
        draft.battlefields.remove(key);
      case Slot.side:
        bump(draft.side, key, -1);
      case Slot.rune:
        bump(draft.runes, key, -1);
      case Slot.neeko:
        draft.neeko.remove(key);
    }
  }

  void _wrong(Scan s) {
    setState(() {
      s.removed = true;
      final p = placed.remove(s.id);
      if (p != null) _unplace(p.$1, p.$2);
    });
  }

  Future<void> _addByHand() async {
    final st = _steps[step].slot;
    final types = switch (st) {
      Slot.legend => {'Legend'},
      Slot.battlefield => {'Battlefield'},
      Slot.rune => {'Rune'},
      _ => {'Unit', 'Spell', 'Gear', 'Legend', 'Battlefield', 'Rune'},
    };
    final c = await pickCard(context, app, types: types, title: 'Add to ${_steps[step].title}');
    if (c == null || !mounted) return;
    setState(() {
      app.placeCard(draft, c, st == Slot.side ? Slot.side : Slot.main);
      _autoAdvance();
    });
  }

  Future<void> _finish() async {
    if (scans.any((s) => s.pending)) {
      toast(context, 'Still reading ${scans.where((s) => s.pending).length} card(s)…');
      return;
    }
    final ex = widget.existing;
    String name = draft.name;
    if (ex == null) {
      final legend = draft.legend == null ? null : app.card(draft.legend!);
      final suggested = legend == null ? 'New deck' : '${legend.name.split(',').first} deck';
      final n = await askText(context, 'Name this deck', initial: suggested);
      if (n == null || !mounted) return;
      name = n.isEmpty ? suggested : n;
    }
    final art = List<Art>.of(ex?.artOrder ?? Art.values);
    final src = await pickSources(context, app, ex?.sources ?? const [], art: art);
    if (src == null || !mounted) return;
    if (ex != null) {
      ex
        ..legend = draft.legend
        ..champion = (draft.main.containsKey(ex.champion) ? ex.champion : null);
      ex.main
        ..clear()
        ..addAll(draft.main);
      ex.battlefields
        ..clear()
        ..addAll(draft.battlefields);
      ex.runes
        ..clear()
        ..addAll(draft.runes);
      ex.side
        ..clear()
        ..addAll(draft.side);
      ex.neeko
        ..clear()
        ..addAll(draft.neeko);
      ex.sources
        ..clear()
        ..addAll(src);
      ex.setArtOrder(art);
      app.changed();
      Navigator.pop(context, ex);
    } else {
      final d = Deck(draft.id, name,
          legend: draft.legend,
          main: draft.main,
          battlefields: draft.battlefields,
          runes: draft.runes,
          side: draft.side,
          neeko: draft.neeko,
          sources: src,
          artOrder: art);
      final opts = app.championOptions(d);
      if (opts.length == 1) d.champion = opts.first;
      app.addDeck(d);
      Navigator.pop(context, d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _steps[step];
    final pending = scans.where((s) => s.pending).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Scan a deck' : 'Rescan ${widget.existing!.name}'),
        actions: [
          TextButton.icon(onPressed: _finish, icon: const Icon(Icons.check), label: const Text('Finish')),
        ],
      ),
      body: Bg(
        child: SafeArea(
          top: false,
          child: Column(children: [
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${_steps[i].title} ${countOf(_steps[i].slot)}/${_steps[i].target}'),
                        selected: i == step,
                        avatar: countOf(_steps[i].slot) >= _steps[i].target
                            ? const Icon(Icons.check_circle, size: 18, color: P.green)
                            : null,
                        onSelected: (_) => setState(() => step = i),
                      ),
                    ),
                  if (draft.neeko.isNotEmpty || app.hasNeeko(draft))
                    Chip(label: Text('Neeko legends ${draft.neeko.length}/3')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
              child: Row(children: [
                Expanded(
                  child: Text(
                    'Scanning: ${st.title}${st.optional ? ' (optional)' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                TextButton(onPressed: _addByHand, child: const Text('Add by name')),
                if (step < _steps.length - 1)
                  FilledButton.tonal(
                    onPressed: () => setState(() => step++),
                    child: Text(countOf(st.slot) >= st.target ? 'Next' : 'Skip'),
                  ),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: CameraBox(
                  onShot: _shot,
                  pending: pending,
                  hint: 'Legends, battlefields and runes go to their slots by themselves',
                ),
              ),
            ),
            SizedBox(
              height: 206,
              child: scans.isEmpty
                  ? const Center(child: Text('Tap the camera to scan each card', style: TextStyle(color: P.sub)))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                      scrollDirection: Axis.horizontal,
                      itemCount: scans.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, i) {
                        final s = scans[i];
                        final p = placed[s.id];
                        return ScanTile(s,
                            key: ValueKey(s.id),
                            badge: p == null ? null : slotTitles[p.$1]!.split(' ').first,
                            onWrong: () => _wrong(s));
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
