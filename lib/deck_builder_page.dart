import 'package:flutter/material.dart';

import 'cards.dart';
import 'model.dart';
import 'theme.dart';

/// Build a deck by picking cards out of a bulk. Tap a card to add it, long-press to take one out.
/// "Show not owned cards" also lists cards you don't have in this bulk; ones that are in another
/// bulk get a green outline, and tapping them shows which bulks have them.
class DeckBuilderPage extends StatefulWidget {
  final AppState app;
  final String deckId;
  const DeckBuilderPage({super.key, required this.app, required this.deckId});
  @override
  State<DeckBuilderPage> createState() => _DeckBuilderPageState();
}

class _Entry {
  final String key;
  final RCard? card;
  final int copies; // in the chosen bulk (0 = not owned here)
  final Map<String, int> elsewhere; // other bulk id -> copies of this card
  _Entry(this.key, this.card, this.copies, this.elsewhere);
  bool get owned => copies > 0;
}

class _DeckBuilderPageState extends State<DeckBuilderPage> {
  AppState get app => widget.app;
  String? bulkId;
  bool showNotOwned = false;
  Slot target = Slot.main; // where units/spells/gear go
  String q = '';
  String? type; // null = all
  final Set<String> _announced = {};

  static const typeList = ['Unit', 'Spell', 'Gear', 'Legend', 'Battlefield', 'Rune'];

  @override
  void initState() {
    super.initState();
    final d = app.deck(widget.deckId);
    final firstSource = d?.sources.firstWhere((id) => app.bulk(id) != null, orElse: () => '');
    bulkId = (firstSource != null && firstSource.isNotEmpty)
        ? firstSource
        : (app.bulks.isEmpty ? null : app.bulks.first.id);
  }

  /// bulk id -> card identity -> copies
  Map<String, Map<String, int>> _byIdentity() {
    final out = <String, Map<String, int>>{};
    for (final b in app.bulks) {
      final m = out[b.id] = <String, int>{};
      b.cards.forEach((k, n) {
        if (n > 0) bump(m, app.identityOf(k), n);
      });
    }
    return out;
  }

  List<_Entry> _entries(Bulk? bulk) {
    final ident = _byIdentity();
    Map<String, int> others(String identity) => {
          for (final b in app.bulks)
            if (b.id != bulk?.id && (ident[b.id]?[identity] ?? 0) > 0) b.id: ident[b.id]![identity]!,
        };
    final nq = norm(q);
    bool keep(RCard? c, String key) {
      if (nq.isNotEmpty && !(c?.identity.contains(nq) ?? false) && !key.toLowerCase().contains(q.toLowerCase())) {
        return false;
      }
      if (type != null && c?.type != type) return false;
      return true;
    }

    final list = <_Entry>[];
    final ownedHere = <String>{};
    if (bulk != null) {
      bulk.cards.forEach((k, n) {
        if (n <= 0) return;
        final c = app.card(k);
        ownedHere.add(app.identityOf(k));
        if (keep(c, k)) list.add(_Entry(k, c, n, const {}));
      });
    }
    list.sort((a, b) => _cmp(a.card, b.card, a.key, b.key));
    if (showNotOwned) {
      final seen = <String>{};
      final extra = <_Entry>[];
      for (final c in app.db.all) {
        if (c.type == 'Token' || c.code.isEmpty || c.variant.isNotEmpty || c.isPromo) continue;
        if (ownedHere.contains(c.identity) || !seen.add(c.identity)) continue;
        if (!keep(c, c.key)) continue;
        extra.add(_Entry(c.key, c, 0, others(c.identity)));
      }
      // Cards you own somewhere else come first.
      extra.sort((a, b) {
        final o = (b.elsewhere.isNotEmpty ? 1 : 0).compareTo(a.elsewhere.isNotEmpty ? 1 : 0);
        return o != 0 ? o : _cmp(a.card, b.card, a.key, b.key);
      });
      list.addAll(extra);
    }
    return list;
  }

  int _cmp(RCard? a, RCard? b, String ka, String kb) {
    final t = typeList.indexOf(a?.type ?? '').compareTo(typeList.indexOf(b?.type ?? ''));
    if (t != 0) return t;
    final c = (a?.cost ?? 99).compareTo(b?.cost ?? 99);
    if (c != 0) return c;
    return (a?.name ?? ka).compareTo(b?.name ?? kb);
  }

  int _inDeck(Deck d, String identity) {
    var n = 0;
    d.allCards().forEach((k, v) {
      if (app.identityOf(k) == identity) n += v;
    });
    return n;
  }

  void _addTo(Deck d, _Entry e) {
    final c = e.card;
    if (c == null) return;
    final slot = app.placeCard(d, c, target);
    if (slot == null) {
      toast(context, d.legend != null ? 'This deck already has a legend' : 'Can\'t add that card');
      return;
    }
    if (e.owned && bulkId != null && !d.sources.contains(bulkId)) {
      d.sources.add(bulkId!);
      if (_announced.add(bulkId!)) {
        toast(context, '${app.bulk(bulkId!)?.name ?? 'Bulk'} added to this deck\'s bulks');
      }
    }
    app.changed(announce: true);
  }

  /// Takes one copy of the card (any printing) back out of the deck.
  void _removeOne(Deck d, String identity) {
    bool fromMap(Map<String, int> m) {
      final k = m.keys.where((k) => app.identityOf(k) == identity).firstOrNull;
      if (k == null) return false;
      bump(m, k, -1);
      if (m == d.main && !d.main.containsKey(k) && d.champion == k) d.champion = null;
      return true;
    }

    bool fromList(List<String> l) {
      final i = l.indexWhere((k) => app.identityOf(k) == identity);
      if (i < 0) return false;
      l.removeAt(i);
      return true;
    }

    final done = (target == Slot.side ? fromMap(d.side) || fromMap(d.main) : fromMap(d.main) || fromMap(d.side)) ||
        fromMap(d.runes) ||
        fromList(d.battlefields) ||
        fromList(d.neeko);
    if (!done && d.legend != null && app.identityOf(d.legend!) == identity) {
      d.legend = null;
      d.neeko.clear();
    }
    app.changed();
  }

  Future<void> _elsewhere(Deck d, _Entry e) async {
    final add = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 0, 18, 14), children: [
          Row(children: [
            SizedBox(width: 44, child: CardImage(e.card, radius: 6, cacheWidth: 130)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.card?.name ?? e.key, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                Text(
                    e.elsewhere.isEmpty
                        ? 'You don\'t own this card in any bulk'
                        : 'Not in ${app.bulk(bulkId ?? '')?.name ?? 'this bulk'}, but you have it in:',
                    style: const TextStyle(color: P.sub)),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          for (final x in e.elsewhere.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.inventory_2, color: P.green),
              title: Text(app.bulk(x.key)?.name ?? '?', style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Tap to open this bulk'),
              trailing: Tag('x${x.value}', P.green),
              onTap: () => Navigator.pop(ctx, 'bulk:${x.key}'),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'add'),
            icon: const Icon(Icons.add),
            label: Text('Add to ${slotTitles[_slotFor(e.card)]} anyway'),
          ),
        ]),
      ),
    );
    if (add == null || !mounted) return;
    if (add == 'add') {
      _addTo(d, e);
    } else if (add.startsWith('bulk:')) {
      setState(() => bulkId = add.substring(5));
    }
  }

  Slot _slotFor(RCard? c) => switch (c?.type) {
        'Legend' => Slot.legend,
        'Battlefield' => Slot.battlefield,
        'Rune' => Slot.rune,
        _ => target,
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final d = app.deck(widget.deckId);
        if (d == null) return const Scaffold(body: Center(child: Text('Deck deleted')));
        final bulk = bulkId == null ? null : app.bulk(bulkId!);
        final entries = _entries(bulk);
        final bulksSorted = [
          ...d.sources.map(app.bulk).whereType<Bulk>(),
          ...app.bulks.where((b) => !d.sources.contains(b.id)),
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text('Build ${d.name}', overflow: TextOverflow.ellipsis),
          ),
          body: Bg(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  children: [
                    if (app.bulks.isEmpty)
                      const Center(child: Text('No bulks yet — scan some cards first', style: TextStyle(color: P.sub))),
                    for (final b in bulksSorted)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: d.sources.contains(b.id)
                              ? CircleAvatar(
                                  backgroundColor: P.accent,
                                  child: Text('${d.sources.indexOf(b.id) + 1}',
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                                )
                              : null,
                          label: Text('${b.name} · ${b.total}'),
                          selected: bulkId == b.id,
                          onSelected: (_) => setState(() => bulkId = b.id),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards'),
                  onChanged: (v) => setState(() => q = v),
                ),
              ),
              SizedBox(
                height: 46,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                          label: const Text('All'),
                          selected: type == null,
                          onSelected: (_) => setState(() => type = null)),
                    ),
                    for (final t in typeList)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                            label: Text(t),
                            selected: type == t,
                            onSelected: (_) => setState(() => type = type == t ? null : t)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
                child: Row(children: [
                  Expanded(
                    child: SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show not owned cards', style: TextStyle(fontWeight: FontWeight.w800)),
                      value: showNotOwned,
                      onChanged: (v) => setState(() => showNotOwned = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SegmentedButton<Slot>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: Slot.main, label: Text('Main')),
                      ButtonSegment(value: Slot.side, label: Text('Side')),
                    ],
                    selected: {target},
                    onSelectionChanged: (s) => setState(() => target = s.first),
                  ),
                ]),
              ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Text(
                          bulk == null
                              ? 'Pick a bulk'
                              : (showNotOwned ? 'No cards match' : 'No cards match in ${bulk.name}'),
                          style: const TextStyle(color: P.sub),
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.6,
                        ),
                        itemCount: entries.length,
                        itemBuilder: (_, i) => _tile(d, entries[i]),
                      ),
              ),
              _summary(d),
            ]),
          ),
        );
      },
    );
  }

  Widget _tile(Deck d, _Entry e) {
    final identity = e.card?.identity ?? app.identityOf(e.key);
    final inDeck = _inDeck(d, identity);
    final green = !e.owned && e.elsewhere.isNotEmpty;
    return GestureDetector(
      onTap: () => green ? _elsewhere(d, e) : _addTo(d, e),
      onLongPress: inDeck > 0 ? () => _removeOne(d, identity) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          Container(
            padding: green ? const EdgeInsets.all(2) : EdgeInsets.zero,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: green ? Border.all(color: P.green, width: 3) : null,
              boxShadow: const [BoxShadow(color: Color(0x22324B7A), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: Opacity(opacity: e.owned ? 1 : (green ? 0.85 : 0.5), child: CardImage(e.card)),
          ),
          if (e.owned) Positioned(right: 5, top: 5, child: Tag('x${e.copies}', P.ink)),
          if (green) Positioned(left: 5, top: 5, child: Tag('${e.elsewhere.length} other bulk${e.elsewhere.length == 1 ? '' : 's'}', P.green)),
          if (!e.owned && !green) const Positioned(left: 5, top: 5, child: Tag('Not owned', P.sub)),
          if (inDeck > 0)
            Positioned(
              left: 4,
              right: 4,
              bottom: 5,
              child: Center(
                child: Tag('$inDeck in deck', e.owned && inDeck > e.copies ? P.orange : P.accent),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        Text(e.card?.name ?? e.key,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.15)),
      ]),
    );
  }

  Widget _summary(Deck d) {
    final r = app.reports[d.id];
    final missing = r == null ? 0 : r.need.keys.fold(0, (a, k) => a + r.missingOf(k));
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: P.line)),
      ),
      child: Row(children: [
        Expanded(
          child: Wrap(spacing: 6, runSpacing: 4, children: [
            Tag('Legend ${d.legend == null ? 0 : 1}/1', P.accent, solid: false),
            Tag('Main ${d.mainCount}/40', d.mainCount == 40 ? P.green : P.accent, solid: false),
            Tag('BF ${d.battlefields.length}/3', P.accent, solid: false),
            Tag('Runes ${d.runeCount}/12', P.accent, solid: false),
            Tag('Side ${d.sideCount}/10', P.accent, solid: false),
            if (missing > 0) Tag('Missing $missing', P.orange),
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ]),
    );
  }
}
