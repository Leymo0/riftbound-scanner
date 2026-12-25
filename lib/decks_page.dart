import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cards.dart';
import 'deck_builder_page.dart';
import 'deck_scan_page.dart';
import 'model.dart';
import 'pickers.dart';
import 'prices.dart';
import 'theme.dart';

class DecksPage extends StatelessWidget {
  final AppState app;
  const DecksPage({super.key, required this.app});

  Future<void> _new(BuildContext context) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.document_scanner, color: P.accent),
            title: const Text('Scan a deck', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Legend → main 40 → battlefields → sideboard → runes'),
            onTap: () => Navigator.pop(ctx, 'scan'),
          ),
          ListTile(
            leading: const Icon(Icons.paste, color: P.accent2),
            title: const Text('Plan a deck from a code', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Paste a Piltover Archive code, pick bulks, see what you\'re missing and what it costs'),
            onTap: () => Navigator.pop(ctx, 'code'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_note, color: P.sub),
            title: const Text('Empty deck', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: const Text('Add cards by name'),
            onTap: () => Navigator.pop(ctx, 'empty'),
          ),
        ]),
      ),
    );
    if (act == null || !context.mounted) return;
    Deck? d;
    if (act == 'scan') {
      d = await Navigator.push<Deck>(context, MaterialPageRoute(builder: (_) => DeckScanPage(app: app)));
    } else if (act == 'code') {
      d = await _fromCode(context);
    } else {
      final name = await askText(context, 'Deck name', hint: 'e.g. Ahri hold');
      if (name == null || name.isEmpty || !context.mounted) return;
      final art = List<Art>.of(Art.values);
      final src = await pickSources(context, app, const [], art: art);
      if (src == null) return;
      d = Deck(newId(), name, sources: src, artOrder: art);
      app.addDeck(d);
    }
    if (d != null && context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DeckPage(app: app, deckId: d!.id)));
    }
  }

  Future<Deck?> _fromCode(BuildContext context) async {
    final nameCtl = TextEditingController();
    final codeCtl = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = clip?.text?.trim() ?? '';
    if (RegExp(r'^[A-Z2-7]{10,}$').hasMatch(txt)) codeCtl.text = txt;
    if (!context.mounted) return null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import deck code'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nameCtl, decoration: const InputDecoration(hintText: 'Deck name')),
          const SizedBox(height: 10),
          TextField(
            controller: codeCtl,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(hintText: 'Paste the Piltover Archive code'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Next')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return null;
    final (d, err) = app.deckFromCode(codeCtl.text, nameCtl.text.trim().isEmpty ? 'Imported deck' : nameCtl.text.trim());
    if (d == null) {
      toast(context, err ?? 'Couldn\'t read that code');
      return null;
    }
    if (nameCtl.text.trim().isEmpty && d.legend != null) {
      d.name = '${app.nameOf(d.legend!).split(',').first} deck';
    }
    final src = await pickSources(context, app, const [], art: d.artOrder, title: 'Look for its cards in which bulk(s)?');
    if (src == null || !context.mounted) return null;
    d.sources.addAll(src);
    if (src.isNotEmpty && app.decks.isNotEmpty) {
      final shared = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Use shared cards?'),
          content: const Text('If another deck already uses a copy, may this deck count it too? '
              'Turn this off to see what you\'d need to build both decks at the same time.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Only free copies')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Allow shared')),
          ],
        ),
      );
      if (!context.mounted) return null;
      d.allowShared = shared ?? true;
    }
    app.addDeck(d);
    if (err != null) toast(context, err);
    return d;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
            child: Row(children: [
              const Text('Decks', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
              const SizedBox(width: 10),
              Tag('${app.decks.length}', P.accent, solid: false),
            ]),
          ),
          Expanded(
            child: app.decks.isEmpty
                ? const Center(
                    child: Text('No decks yet.\nScan one or paste a Piltover Archive code.',
                        textAlign: TextAlign.center, style: TextStyle(color: P.sub)))
                : ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 100),
                    itemCount: app.decks.length,
                    onReorder: (a, b) {
                      if (b > a) b--;
                      final d = app.decks.removeAt(a);
                      app.decks.insert(b, d);
                      app.changed();
                    },
                    itemBuilder: (ctx, i) {
                      final d = app.decks[i];
                      return Padding(
                        key: ValueKey(d.id),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _DeckTile(app: app, deck: d),
                      );
                    },
                  ),
          ),
        ]),
        Positioned(
          right: 18,
          bottom: 18,
          child: FloatingActionButton.extended(
            onPressed: () => _new(context),
            icon: const Icon(Icons.add),
            label: const Text('New deck', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }
}

class _DeckTile extends StatelessWidget {
  final AppState app;
  final Deck deck;
  const _DeckTile({required this.app, required this.deck});
  @override
  Widget build(BuildContext context) {
    final r = app.reports[deck.id];
    final legend = deck.legend == null ? null : app.card(deck.legend!);
    return Panel(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DeckPage(app: app, deckId: deck.id))),
      child: Row(children: [
        SizedBox(width: 50, child: CardImage(legend, radius: 8, cacheWidth: 150)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                child: Text(deck.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              ),
              DeckStatus(r),
            ]),
            Text(legend?.name ?? 'No legend',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: P.sub, fontSize: 13)),
            const SizedBox(height: 8),
            if (r != null) DeckProgress(r),
            if (r != null && r.missingTotal > 0) ...[
              const SizedBox(height: 4),
              Text('Missing ${r.missingTotal} · ~${Prices.money(app.missingCost(deck))} to finish',
                  style: const TextStyle(color: P.orange, fontSize: 12, fontWeight: FontWeight.w800)),
            ],
          ]),
        ),
      ]),
    );
  }
}

/* ---------------- one deck ---------------- */

class DeckPage extends StatefulWidget {
  final AppState app;
  final String deckId;
  const DeckPage({super.key, required this.app, required this.deckId});
  @override
  State<DeckPage> createState() => _DeckPageState();
}

class _DeckPageState extends State<DeckPage> {
  AppState get app => widget.app;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final d = app.deck(widget.deckId);
        if (d == null) return const Scaffold(body: Center(child: Text('Deck deleted')));
        final r = app.reports[d.id] ?? DeckReport();
        final legend = d.legend == null ? null : app.card(d.legend!);
        final showNeeko = app.hasNeeko(d) || d.neeko.isNotEmpty;
        return Scaffold(
          appBar: AppBar(
            title: Text(d.name),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) => _menu(d, r, v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'sources', child: Text('Choose bulks')),
                  PopupMenuItem(value: 'rescan', child: Text('Rescan deck')),
                  PopupMenuItem(value: 'code', child: Text('Copy deck code')),
                  PopupMenuItem(value: 'atlas', child: Text('Copy for Rift Atlas')),
                  PopupMenuItem(value: 'text', child: Text('Copy as text list')),
                  PopupMenuItem(value: 'missing', child: Text('Copy missing list')),
                  PopupMenuItem(value: 'delete', child: Text('Delete deck')),
                ],
              ),
            ],
          ),
          body: Bg(
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 4, 14, 40), children: [
              _header(d, r, legend),
              const SizedBox(height: 12),
              _champion(d),
              _section(d, r, Slot.legend, d.legend == null ? {} : {d.legend!: 1}, '${d.legend == null ? 0 : 1}/1'),
              if (showNeeko) _section(d, r, Slot.neeko, {for (final k in d.neeko) k: 1}, '${d.neeko.length}/3'),
              _section(d, r, Slot.main, d.main, '${d.mainCount}/40'),
              _section(d, r, Slot.battlefield, {for (final k in d.battlefields) k: 1}, '${d.battlefields.length}/3'),
              _section(d, r, Slot.rune, d.runes, '${d.runeCount}/12'),
              _section(d, r, Slot.side, d.side, '${d.sideCount}/10'),
            ]),
          ),
        );
      },
    );
  }

  Widget _header(Deck d, DeckReport r, RCard? legend) {
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 74, child: CardImage(legend, radius: 10)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(legend?.name ?? 'No legend',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                ),
                DeckStatus(r),
              ]),
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (final dm in legend?.domains ?? const <String>[]) Tag(dm, domainColors[dm] ?? P.sub),
              ]),
              const SizedBox(height: 10),
              DeckProgress(r),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () => _sources(d),
          child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Icon(Icons.inventory_2, size: 18, color: P.sub),
            if (d.sources.isEmpty) const Text('No bulk chosen — tap to choose', style: TextStyle(color: P.sub)),
            for (var i = 0; i < d.sources.length; i++)
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: CircleAvatar(
                  backgroundColor: P.accent,
                  child: Text('${i + 1}',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                ),
                label: Text(app.bulk(d.sources[i])?.name ?? '?'),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        ArtOrderBar(
          order: d.artOrder,
          used: r.artCount,
          onChanged: (l) {
            d.setArtOrder(l);
            app.changed();
          },
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Use shared cards', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(
              d.allowShared
                  ? 'Copies other decks use count for this deck too'
                  : 'Only free copies count — shows what you\'d need to own both decks at once',
              style: const TextStyle(fontSize: 12)),
          value: d.allowShared,
          onChanged: (v) {
            d.allowShared = v;
            app.changed();
          },
        ),
        _money(d, r),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => DeckBuilderPage(app: app, deckId: d.id))),
              icon: const Icon(Icons.inventory_2),
              label: const Text('Add from bulk'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: r.missingTotal > 0 ? P.orange : P.green),
              onPressed: () => _missingSheet(d),
              icon: Icon(r.missingTotal > 0 ? Icons.search : Icons.check_circle),
              label: Text(r.missingTotal > 0 ? 'Missing ${r.missingTotal}' : 'Nothing missing'),
            ),
          ),
        ]),
        if (r.illegalReasons.isNotEmpty || r.illegal.isNotEmpty || r.issues.isNotEmpty) const SizedBox(height: 10),
        for (final s in r.illegalReasons) _issue(Icons.dangerous, P.red, s),
        if (r.illegal.isNotEmpty) _issue(Icons.dangerous, P.red, '${r.illegal.length} illegal card(s) — marked below'),
        for (final s in r.issues) _issue(Icons.circle, P.orange, s),
      ]),
    );
  }

  /// Deck value and what filling the missing cards would cost.
  Widget _money(Deck d, DeckReport r) {
    final all = d.allCards();
    final unpriced = app.unpricedIn(all);
    Widget cell(String label, String value, Color c) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: P.sub, fontSize: 12, fontWeight: FontWeight.w700)),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: c)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        cell('Deck value', '~${Prices.money(app.valueOf(all))}', P.ink),
        cell('To fill missing', r.missingTotal == 0 ? '\$0' : '~${Prices.money(app.missingCost(d))}',
            r.missingTotal == 0 ? P.green : P.orange),
      ]),
      if (unpriced > 0)
        Text('$unpriced card${unpriced == 1 ? '' : 's'} without a price not counted',
            style: const TextStyle(color: P.sub, fontSize: 11)),
      const SizedBox(height: 8),
      LivePriceBar(app: app),
    ]);
  }

  /// Every card the deck still needs, with prices.
  void _missingSheet(Deck d) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: app,
        builder: (ctx, _) {
          final miss = app.missingOf(d);
          final idents = miss.keys.toList()
            ..sort((a, b) => (app.db.best(a)?.name ?? a).compareTo(app.db.best(b)?.name ?? b));
          final total = app.missingCost(d);
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.8,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('What ${d.name} is missing', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                Text(
                    '${sumCounts(miss)} card${sumCounts(miss) == 1 ? '' : 's'} · ~${Prices.money(total)} '
                    'at the cheapest printing · ${d.sources.isEmpty ? 'no bulk chosen' : 'looking in ${d.sources.map((s) => app.bulk(s)?.name ?? '?').join(', ')}'}'
                    '${d.allowShared ? '' : ' · free copies only'}',
                    style: const TextStyle(color: P.sub)),
                const SizedBox(height: 8),
                Expanded(
                  child: idents.isEmpty
                      ? const Center(child: Text('You have everything 🎉', style: TextStyle(fontSize: 16)))
                      : ListView(children: [
                          for (final ident in idents) _missRow(ident, miss[ident]!),
                        ]),
                ),
                if (idents.isNotEmpty)
                  FilledButton.icon(
                    onPressed: () async {
                      final lines = [for (final i in idents) '${miss[i]} ${app.db.best(i)?.name ?? i}'];
                      await Clipboard.setData(ClipboardData(text: lines.join('\n')));
                      if (ctx.mounted) toast(ctx, 'Missing list copied — paste it into TCGplayer Mass Entry');
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy missing list'),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _missRow(String ident, int n) {
    final c = app.db.best(ident);
    final each = app.cheapestOf(ident);
    final owners = <String>[
      for (final b in app.bulks)
        if (b.cards.keys.any((k) => app.identityOf(k) == ident)) b.name
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        SizedBox(width: 40, child: CardImage(c, radius: 5, cacheWidth: 120)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c?.name ?? ident, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(
                each > 0 ? '${Prices.money(each)} each' : 'No price',
                style: const TextStyle(color: P.sub, fontSize: 12)),
            if (owners.isNotEmpty)
              Text('You have it in: ${owners.join(', ')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: P.green, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('x$n', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          if (each > 0) Text(Prices.money(each * n), style: const TextStyle(color: P.orange, fontWeight: FontWeight.w800)),
        ]),
      ]),
    );
  }

  Widget _issue(IconData icon, Color c, String text) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Icon(icon, size: 14, color: c),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
      );

  Widget _champion(Deck d) {
    final champ = d.champion == null ? null : app.card(d.champion!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.all(12),
        onTap: () => _pickChampion(d),
        child: Row(children: [
          SizedBox(width: 44, child: CardImage(champ, radius: 6, cacheWidth: 130)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Chosen champion', style: TextStyle(color: P.sub, fontSize: 12, fontWeight: FontWeight.w700)),
              Text(champ?.name ?? 'Tap to choose', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
            ]),
          ),
          const Icon(Icons.chevron_right, color: P.sub),
        ]),
      ),
    );
  }

  Future<void> _pickChampion(Deck d) async {
    final opts = app.championOptions(d);
    if (opts.isEmpty) {
      toast(context, 'Add your legend\'s champion units to the main deck first');
      return;
    }
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Chosen champion', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          for (final k in opts)
            ListTile(
              leading: SizedBox(width: 36, child: CardImage(app.card(k), radius: 5, cacheWidth: 120)),
              title: Text(app.nameOf(k), style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: d.champion == k ? const Icon(Icons.check_circle, color: P.green) : null,
              onTap: () => Navigator.pop(ctx, k),
            ),
          if (d.champion != null)
            ListTile(
              leading: const Icon(Icons.clear),
              title: const Text('No chosen champion'),
              onTap: () => Navigator.pop(ctx, ''),
            ),
        ]),
      ),
    );
    if (pick == null) return;
    d.champion = pick.isEmpty ? null : pick;
    app.changed();
  }

  Widget _section(Deck d, DeckReport r, Slot slot, Map<String, int> cards, String count) {
    final keys = cards.keys.toList()
      ..sort((a, b) {
        final ca = app.card(a), cb = app.card(b);
        final t = (ca?.type ?? '').compareTo(cb?.type ?? '');
        return t != 0 ? t : app.nameOf(a).compareTo(app.nameOf(b));
      });
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(slotTitles[slot]!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(width: 8),
            Tag(count, P.accent, solid: false),
            const Spacer(),
            TextButton.icon(onPressed: () => _add(d, slot), icon: const Icon(Icons.add, size: 18), label: const Text('Add')),
          ]),
          if (keys.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Empty', style: TextStyle(color: P.sub)),
            ),
          for (final k in keys) _row(d, r, slot, k, cards[k]!),
        ]),
      ),
    );
  }

  Widget _row(Deck d, DeckReport r, Slot slot, String key, int n) {
    final c = app.card(key);
    final ident = app.identityOf(key);
    final illegal = r.illegal['${slot.name}|$key'];
    final missing = r.missingOf(ident);
    final shared = r.sharedWith[ident];
    // the versions this line takes from your bulks; the picture shows the first one
    final picks = r.picks['${slot.name}|$key'] ?? const <String, int>{};
    final arts = <Art, int>{};
    picks.forEach((k, v) => arts[artOf(app.card(k))] = (arts[artOf(app.card(k))] ?? 0) + v);
    final face = picks.isEmpty ? c : app.card(picks.keys.first) ?? c;
    return Container(
      margin: const EdgeInsets.only(bottom: 6, right: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: illegal != null ? P.red.withValues(alpha: 0.06) : null,
      ),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (illegal != null)
            Container(
              width: 20,
              decoration: const BoxDecoration(
                color: P.red,
                borderRadius: BorderRadius.horizontal(left: Radius.circular(12)),
              ),
              alignment: Alignment.center,
              child: const RotatedBox(
                quarterTurns: 3,
                child: Text('ILLEGAL',
                    style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(4),
            child: SizedBox(
              width: 38,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: CardImage(face, key: ValueKey(face?.key), radius: 5, cacheWidth: 120),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c?.name ?? key,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Wrap(spacing: 4, runSpacing: 3, children: [
                if (illegal != null) Tag(illegal, P.red),
                if (missing > 0) Tag('Missing $missing', P.orange),
                if (arts.length > 1 || (arts.isNotEmpty && !arts.containsKey(Art.base)))
                  for (final a in arts.entries) Tag('${a.value} ${artNames[a.key]}', artColors[a.key]!, solid: false),
                if (shared != null && shared.isNotEmpty)
                  Tag('Shared', P.shared, onTap: () {
                    final m = <String, int>{for (final id in shared) id: 1};
                    showDecksUsing(context, app, '${c?.name ?? key} is shared with', m);
                  }),
                if (d.champion == key) const Tag('Champion', P.accent2),
              ]),
            ]),
          ),
          if (slot == Slot.main || slot == Slot.side || slot == Slot.rune)
            IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _bump(d, slot, key, -1),
                icon: const Icon(Icons.remove_circle_outline)),
          Center(
            child: Text('x$n', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
          if (slot == Slot.main || slot == Slot.side || slot == Slot.rune)
            IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _bump(d, slot, key, 1),
                icon: const Icon(Icons.add_circle_outline))
          else
            IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _bump(d, slot, key, -1),
                icon: const Icon(Icons.close)),
        ]),
      ),
    );
  }

  void _bump(Deck d, Slot slot, String key, int delta) {
    switch (slot) {
      case Slot.main:
        bump(d.main, key, delta);
        if (!d.main.containsKey(key) && d.champion == key) d.champion = null;
      case Slot.side:
        bump(d.side, key, delta);
      case Slot.rune:
        bump(d.runes, key, delta);
      case Slot.legend:
        d.legend = null;
        d.neeko.clear();
      case Slot.battlefield:
        d.battlefields.remove(key);
      case Slot.neeko:
        d.neeko.remove(key);
    }
    app.changed();
  }

  Future<void> _add(Deck d, Slot slot) async {
    final types = switch (slot) {
      Slot.legend || Slot.neeko => {'Legend'},
      Slot.battlefield => {'Battlefield'},
      Slot.rune => {'Rune'},
      _ => {'Unit', 'Spell', 'Gear'},
    };
    final c = await pickCard(context, app, types: types, title: 'Add to ${slotTitles[slot]}');
    if (c == null) return;
    switch (slot) {
      case Slot.legend:
        d.legend = c.key;
      case Slot.neeko:
        if (d.neeko.length >= 3) {
          if (mounted) toast(context, 'Up to 3 Neeko legends');
          return;
        }
        d.neeko.add(c.key);
      case Slot.battlefield:
        d.battlefields.add(c.key);
      case Slot.rune:
        bump(d.runes, c.key, 1);
      case Slot.side:
        bump(d.side, c.key, 1);
      case Slot.main:
        bump(d.main, c.key, 1);
    }
    app.changed();
  }

  Future<void> _sources(Deck d) async {
    final art = List<Art>.of(d.artOrder);
    final src = await pickSources(context, app, d.sources, art: art);
    if (src == null) return;
    d.setArtOrder(art);
    d.sources
      ..clear()
      ..addAll(src);
    app.changed(announce: true);
  }

  Future<void> _menu(Deck d, DeckReport r, String v) async {
    switch (v) {
      case 'rename':
        final n = await askText(context, 'Rename deck', initial: d.name);
        if (n != null && n.isNotEmpty) {
          d.name = n;
          app.changed();
        }
      case 'sources':
        await _sources(d);
      case 'rescan':
        if (await confirm(context, 'Rescan ${d.name}?', 'The deck\'s cards are replaced by what you scan.')) {
          if (!mounted) return;
          await Navigator.push(context, MaterialPageRoute(builder: (_) => DeckScanPage(app: app, existing: d)));
        }
      case 'code':
        final code = app.deckCode(d);
        if (code.isEmpty) {
          toast(context, 'Deck is empty');
          return;
        }
        await Clipboard.setData(ClipboardData(text: code));
        if (mounted) toast(context, 'Deck code copied');
      case 'atlas':
        final code = app.deckCode(d);
        if (code.isEmpty) {
          toast(context, 'Deck is empty');
          return;
        }
        await Clipboard.setData(ClipboardData(text: code));
        if (mounted) toast(context, 'Copied — in Rift Atlas, paste it where you import a deck');
      case 'text':
        final t = app.deckText(d);
        if (t.isEmpty) {
          toast(context, 'Deck is empty');
          return;
        }
        await Clipboard.setData(ClipboardData(text: t));
        if (mounted) toast(context, 'Deck list copied as text');
      case 'missing':
        final lines = <String>[];
        r.need.forEach((ident, _) {
          final m = r.missingOf(ident);
          if (m > 0) lines.add('${app.db.best(ident)?.name ?? ident} x$m');
        });
        if (lines.isEmpty) {
          toast(context, 'Nothing missing');
          return;
        }
        lines.sort();
        await Clipboard.setData(ClipboardData(text: lines.join('\n')));
        if (mounted) toast(context, 'Missing list copied (${lines.length} cards)');
      case 'delete':
        if (await confirm(context, 'Delete ${d.name}?', 'Its cards stay in your bulks.', yes: 'Delete')) {
          app.deleteDeck(d);
          if (mounted) Navigator.pop(context);
        }
    }
  }
}
