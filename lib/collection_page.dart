import 'package:flutter/material.dart';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'activity_page.dart';
import 'cards.dart';
import 'model.dart';
import 'pacode.dart';
import 'pickers.dart';
import 'prices.dart';
import 'scan_page.dart';
import 'theme.dart';

class _Item {
  final String key;
  final RCard? card;
  int copies = 0, used = 0, shared = 0, addedAt = 0;
  final Set<String> freshIn = {}; // bulk ids where this card is NEW
  final Map<String, int> decks = {};
  _Item(this.key, this.card);
}

class CollectionPage extends StatefulWidget {
  final AppState app;
  const CollectionPage({super.key, required this.app});
  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  AppState get app => widget.app;
  String? bulkId; // null = all bulks
  String q = '';
  final Set<String> types = {};
  final Set<String> domains = {};
  final Set<String> sets = {};
  final Set<String> rarities = {};
  bool champOnly = false;
  final Set<String> costs = {};
  final Set<String> mights = {};
  String sort = 'latest';
  bool desc = true;
  final Map<String, Set<String>> _seen = {}; // NEW markers shown this visit

  static const sorts = {
    'latest': 'Latest added',
    'name': 'Name',
    'number': 'Set & number',
    'cost': 'Cost',
    'might': 'Might',
    'rarity': 'Rarity',
    'copies': 'Copies',
    'price': 'Price',
  };
  static const statList = ['0', '1', '2', '3', '4', '5', '6', '7+'];
  static const rarityRank = {'Common': 0, 'Uncommon': 1, 'Rare': 2, 'Epic': 3, 'Showcase': 4, 'Promo': 5};

  @override
  void dispose() {
    _flushSeen();
    super.dispose();
  }

  void _flushSeen() {
    if (_seen.isEmpty) return;
    final seen = Map<String, Set<String>>.of(_seen);
    _seen.clear();
    Future.microtask(() => app.markSeen(seen));
  }

  static const typeList = ['Unit', 'Spell', 'Gear', 'Legend', 'Battlefield', 'Rune'];
  static const domainList = ['Fury', 'Calm', 'Mind', 'Body', 'Chaos', 'Order', 'Colorless'];
  static const rarityList = ['Common', 'Uncommon', 'Rare', 'Epic', 'Showcase', 'Promo'];

  int get filterCount =>
      types.length + domains.length + sets.length + rarities.length + costs.length + mights.length + (champOnly ? 1 : 0);

  static String _bucket(int v) => v < 0 ? '?' : (v >= 7 ? '7+' : '$v');

  List<Bulk> get shown {
    if (bulkId == null) return app.bulks;
    final b = app.bulk(bulkId!);
    return b == null ? app.bulks : [b];
  }

  List<_Item> _items() {
    final m = <String, _Item>{};
    for (final b in shown) {
      final u = app.use[b.id] ?? const {};
      b.cards.forEach((k, n) {
        final it = m.putIfAbsent(k, () => _Item(k, app.card(k)));
        final x = u[k];
        it.copies += n;
        it.addedAt = (b.added[k] ?? 0) > it.addedAt ? b.added[k]! : it.addedAt;
        if (b.fresh.contains(k)) it.freshIn.add(b.id);
        if (x != null) {
          it.used += x.used;
          it.shared += x.shared;
          x.decks.forEach((d, c) => bump(it.decks, d, c));
        }
      });
    }
    final nq = norm(q);
    final list = m.values.where((it) {
      final c = it.card;
      if (nq.isNotEmpty && !(c?.identity.contains(nq) ?? false) && !it.key.toLowerCase().contains(q.toLowerCase())) {
        return false;
      }
      if (c == null) return filterCount == 0;
      if (types.isNotEmpty && !types.contains(c.type)) return false;
      if (champOnly && !c.champ) return false;
      if (domains.isNotEmpty) {
        final ds = c.domains.isEmpty ? ['Colorless'] : c.domains;
        if (!ds.any(domains.contains)) return false;
      }
      if (sets.isNotEmpty && !sets.contains(c.set)) return false;
      if (rarities.isNotEmpty && !rarities.contains(c.rarity)) return false;
      if (costs.isNotEmpty && !costs.contains(_bucket(c.cost))) return false;
      if (mights.isNotEmpty && !mights.contains(_bucket(c.might))) return false;
      return true;
    }).toList();
    int byNumber(_Item a, _Item b) {
      final ca = a.card, cb = b.card;
      if (ca == null || cb == null) return a.key.compareTo(b.key);
      final s = setOrder.indexOf(ca.set).compareTo(setOrder.indexOf(cb.set));
      if (s != 0) return s;
      final n = ca.num.compareTo(cb.num);
      return n != 0 ? n : a.key.compareTo(b.key);
    }

    int stat(int v) => v < 0 ? 999 : v; // unknown last
    int primary(_Item a, _Item b) {
      final ca = a.card, cb = b.card;
      switch (sort) {
        case 'latest':
          return a.addedAt.compareTo(b.addedAt);
        case 'name':
          return (ca?.name ?? a.key).compareTo(cb?.name ?? b.key);
        case 'cost':
          return stat(ca?.cost ?? -1).compareTo(stat(cb?.cost ?? -1));
        case 'might':
          return stat(ca?.might ?? -1).compareTo(stat(cb?.might ?? -1));
        case 'rarity':
          return (rarityRank[ca?.rarity] ?? 9).compareTo(rarityRank[cb?.rarity] ?? 9);
        case 'copies':
          return a.copies.compareTo(b.copies);
        case 'price':
          return Prices.of(ca).compareTo(Prices.of(cb));
        default:
          return byNumber(a, b);
      }
    }

    list.sort((a, b) {
      final p = primary(a, b);
      if (p != 0) return desc ? -p : p;
      return byNumber(a, b);
    });
    return list;
  }

  Future<void> _bulkMenu(Bulk b) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.document_scanner_outlined, color: P.accent),
              title: Text('Rescan "${b.name}"'),
              subtitle: const Text('Scan the whole bulk again and review the differences'),
              onTap: () => Navigator.pop(ctx, 's')),
          ListTile(
              leading: const Icon(Icons.edit), title: Text('Rename "${b.name}"'), onTap: () => Navigator.pop(ctx, 'r')),
          ListTile(
              leading: const Icon(Icons.delete_outline, color: P.red),
              title: Text('Delete "${b.name}"'),
              onTap: () => Navigator.pop(ctx, 'd')),
        ]),
      ),
    );
    if (!mounted || act == null) return;
    if (act == 's') {
      final ok = await confirm(context, 'Rescan ${b.name}?',
          'Scan every card in this bulk. Before anything changes you\'ll see what\'s missing and what\'s extra.',
          yes: 'Start');
      if (ok && mounted) {
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => Scaffold(body: Bg(child: ScanSession(app: app, mode: SessionMode.rescan, bulk: b)))));
      }
    } else if (act == 'r') {
      final n = await askText(context, 'Rename bulk', initial: b.name);
      if (n != null && n.isNotEmpty) app.renameBulk(b, n);
    } else if (act == 'd') {
      final users = app.decks.where((d) => d.sources.contains(b.id)).map((d) => d.name).toList();
      final ok = await confirm(
          context,
          'Delete ${b.name}?',
          '${b.total} cards will be removed.'
              '${users.isEmpty ? '' : '\nDecks using it: ${users.join(', ')}'}',
          yes: 'Delete');
      if (ok) {
        if (bulkId == b.id) bulkId = null;
        app.deleteBulk(b);
      }
    }
  }

  Future<void> _newBulk() async {
    final n = await askText(context, 'New bulk', hint: 'e.g. Trade binder');
    if (n == null || n.isEmpty) return;
    final b = app.addBulk(n);
    setState(() => bulkId = b.id);
  }

  double _shownValue() {
    final m = <String, int>{};
    for (final b in shown) {
      b.cards.forEach((k, v) => bump(m, k, v));
    }
    return app.valueOf(m);
  }

  /// What each bulk is worth, with the live-price switch.
  void _valueSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: app,
        builder: (ctx, _) {
          var all = 0.0;
          final rows = <Widget>[];
          for (final b in app.bulks) {
            final v = app.valueOf(b.cards);
            all += v;
            final unpriced = app.unpricedIn(b.cards);
            rows.add(ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.inventory_2, color: P.accent),
              title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${b.total} cards${unpriced > 0 ? ' · $unpriced without a price' : ''}'),
              trailing: Text('~${Prices.money(v)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            ));
          }
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Collection value', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                Text('~${Prices.money(all)} in total · market price per copy',
                    style: const TextStyle(color: P.sub)),
                const SizedBox(height: 10),
                LivePriceBar(app: app),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.5),
                  child: ListView(shrinkWrap: true, children: rows),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  void _export(String what) {
    final m = <String, int>{};
    for (final b in shown) {
      b.cards.forEach((k, v) => bump(m, k, v));
    }
    if (m.isEmpty) {
      toast(context, 'Nothing to copy');
      return;
    }
    String text;
    if (what == 'codes') {
      final keys = m.keys.toList()..sort();
      text = keys.map((k) => '$k x${m[k]}').join('\n');
    } else {
      final enc = <String, int>{};
      m.forEach((k, v) {
        final c = app.card(k);
        if (c != null && canEncode(c.code)) bump(enc, c.code, v);
      });
      text = encodeDeck(enc);
    }
    Clipboard.setData(ClipboardData(text: text));
    toast(context, what == 'codes' ? 'Card list copied' : 'Piltover Archive code copied');
  }

  /// Cards in the shown bulks, as (quantity, card) rows sorted by set and number.
  List<(int, RCard?, String)> _exportRows() {
    final m = <String, int>{};
    for (final b in shown) {
      b.cards.forEach((k, v) => bump(m, k, v));
    }
    final rows = <(int, RCard?, String)>[];
    m.forEach((k, v) {
      if (v > 0) rows.add((v, app.card(k), k));
    });
    String code((int, RCard?, String) r) {
      final c = r.$2;
      if (c == null) return r.$3;
      return c.code.isNotEmpty ? c.code : '${c.set}-${c.num.toString().padLeft(3, '0')}';
    }
    rows.sort((a, b) => code(a).compareTo(code(b)));
    return rows;
  }

  String _rowCode((int, RCard?, String) r) {
    final c = r.$2;
    if (c == null) return r.$3;
    return c.code.isNotEmpty ? c.code : '${c.set}-${c.num.toString().padLeft(3, '0')}';
  }

  static String _csvCell(String v) =>
      (v.contains(',') || v.contains('"') || v.contains('\n')) ? '"${v.replaceAll('"', '""')}"' : v;

  String _exportText(String fmt) {
    final rows = _exportRows();
    final b = StringBuffer();
    if (fmt == 'csv') {
      // Piltover Archive reads the full code (e.g. OGN-001) from the Collector Number column.
      b.writeln('Quantity,Name,Collector Number');
      for (final r in rows) {
        b.writeln([r.$1.toString(), r.$2?.name ?? '', _rowCode(r)].map(_csvCell).join(','));
      }
    } else if (fmt == 'code') {
      for (final r in rows) {
        b.writeln('${r.$1} ${_rowCode(r)}');
      }
    } else {
      // By name: merge printings of the same card.
      final byName = <String, int>{};
      for (final r in rows) {
        final n = r.$2?.name ?? r.$3;
        byName[n] = (byName[n] ?? 0) + r.$1;
      }
      final names = byName.keys.toList()..sort();
      for (final n in names) {
        b.writeln('${byName[n]} $n');
      }
    }
    return b.toString();
  }

  Future<void> _shareExport(String fmt) async {
    final text = _exportText(fmt);
    if (text.trim().isEmpty || (fmt == 'csv' && text.split('\n').length <= 2)) {
      toast(context, 'Nothing to export');
      return;
    }
    final scope = bulkId == null ? 'collection' : (app.bulk(bulkId!)?.name ?? 'bulk');
    final safe = scope.replaceAll(RegExp(r'[^A-Za-z0-9 _.-]'), '').trim();
    final ext = fmt == 'csv' ? 'csv' : 'txt';
    final suffix = fmt == 'csv' ? '' : (fmt == 'code' ? ' by code' : ' by name');
    final name = 'Riftbound ${safe.isEmpty ? 'collection' : safe}$suffix.$ext';
    final file = XFile.fromData(utf8.encode(text),
        mimeType: fmt == 'csv' ? 'text/csv' : 'text/plain', name: name);
    try {
      await SharePlus.instance.share(ShareParams(files: [file], fileNameOverrides: [name]));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) toast(context, "Couldn't share a file, so it was copied instead");
    }
  }

  void _exportSheet() {
    final rows = _exportRows();
    if (rows.isEmpty) {
      toast(context, 'Nothing to export');
      return;
    }
    final copies = rows.fold(0, (a, r) => a + r.$1);
    Widget tile(String fmt, IconData icon, String title, String sub) => ListTile(
          leading: Icon(icon, color: P.accent),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(sub, style: const TextStyle(color: P.sub)),
          trailing: IconButton(
            tooltip: 'Copy instead',
            icon: const Icon(Icons.copy, color: P.sub),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _exportText(fmt)));
              Navigator.pop(context);
              toast(context, 'Copied');
            },
          ),
          onTap: () {
            Navigator.pop(context);
            _shareExport(fmt);
          },
        );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Export ${bulkId == null ? 'all bulks' : 'this bulk'}: ${rows.length} lines, $copies cards. '
              'Tap to save or send a file, or use the copy button.',
              style: const TextStyle(color: P.sub),
            ),
          ),
          tile('csv', Icons.table_chart, 'CSV file (best for Piltover Archive)',
              'Quantity, Name, Collector Number (e.g. OGN-001)'),
          tile('code', Icons.tag, 'Text list by card code', 'Lines like "2 OGN-001"'),
          tile('name', Icons.text_fields, 'Text list by name', 'Lines like "2 Blazing Scorcher" (merges alt arts)'),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items();
    final total = shown.fold(0, (a, b) => a + b.total);
    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 6, 0),
          child: Row(children: [
            const Text('Collection', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            const SizedBox(width: 10),
            Tag('$total cards', P.accent, solid: false),
            const SizedBox(width: 6),
            Flexible(
              child: GestureDetector(
                onTap: _valueSheet,
                child: Tag('~${Prices.money(_shownValue())}', P.accent2, solid: false),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Activity',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(app: app))),
              icon: const Icon(Icons.history, color: P.sub),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'import') {
                  _import();
                } else if (v == 'rescan') {
                  final b = bulkId == null ? null : app.bulk(bulkId!);
                  if (b == null) {
                    toast(context, 'Pick a bulk first (long-press it for more)');
                  } else {
                    _bulkMenu(b);
                  }
                } else if (v == 'value') {
                  _valueSheet();
                } else if (v == 'sites') {
                  _exportSheet();
                } else {
                  _export(v);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'import', child: Text('Import cards (code or list)…')),
                PopupMenuItem(value: 'rescan', child: Text('Rescan this bulk…')),
                PopupMenuItem(value: 'codes', child: Text('Copy card list')),
                PopupMenuItem(value: 'pa', child: Text('Copy Piltover Archive code')),
                PopupMenuItem(value: 'sites', child: Text('Export for collection sites…')),
                PopupMenuItem(value: 'value', child: Text('Value & live prices…')),
              ],
            ),
          ]),
        ),
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: bulkId == null,
                  onSelected: (_) {
                    _flushSeen();
                    setState(() => bulkId = null);
                  },
                ),
              ),
              for (final b in app.bulks)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onLongPress: () => _bulkMenu(b),
                    child: ChoiceChip(
                      label: Text('${b.name} · ${b.total}'),
                      selected: bulkId == b.id,
                      onSelected: (_) {
                        _flushSeen();
                        setState(() => bulkId = b.id);
                      },
                    ),
                  ),
                ),
              ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Bulk'), onPressed: _newBulk),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search cards'),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(tooltip: 'Sort', onPressed: _sortSheet, icon: const Icon(Icons.sort)),
            const SizedBox(width: 6),
            Badge(
              isLabelVisible: filterCount > 0,
              label: Text('$filterCount'),
              child: IconButton.filledTonal(onPressed: _filters, icon: const Icon(Icons.tune)),
            ),
          ]),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(total == 0 ? 'No cards yet — scan some!' : 'No cards match',
                      style: const TextStyle(color: P.sub)))
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.56,
                  ),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _tile(items[i]),
                ),
        ),
      ]),
    );
  }

  Widget _tile(_Item it) {
    final allUsed = it.used >= it.copies && it.used > 0;
    for (final b in it.freshIn) {
      _seen.putIfAbsent(b, () => {}).add(it.key);
    }
    return GestureDetector(
      onTap: () => _detail(it.key),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: Color(0x22324B7A), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: CardImage(it.card),
          ),
          if (it.shared > 0)
            Positioned(
                left: 4,
                top: 4,
                child: Tag('${it.shared}/${it.copies} shared', P.shared,
                    onTap: () => showDecksUsing(context, app, app.nameOf(it.key), it.decks))),
          Positioned(right: 4, top: 4, child: Tag('x${it.copies}', P.ink)),
          if (it.freshIn.isNotEmpty)
            const Positioned(right: 4, top: 24, child: Tag('NEW', P.red)),
          if (it.used > 0)
            Positioned(
                left: 4,
                right: 4,
                bottom: 4,
                child: Center(child: Tag('${it.used}/${it.copies} used', allUsed ? P.orange : P.green))),
        ]),
        const SizedBox(height: 4),
        Text(it.card?.name ?? it.key,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.15)),
      ]),
    );
  }

  Future<void> _change(Bulk b, String key, int delta) async {
    final cur = b.cards[key] ?? 0;
    if (delta < 0) {
      final hurt = app.decksHurtByRemoving(b, key);
      if (hurt.isNotEmpty) {
        final ok = await confirm(context, 'Remove a copy?',
            '${app.nameOf(key)} is used by: ${hurt.map((d) => d.name).join(', ')}.\nThey will show it as missing.',
            yes: 'Remove');
        if (!ok) return;
      }
    }
    app.setCount(b, key, cur + delta);
  }

  /// True when most lines of [t] are cards.
  bool _looksLikeCards(String t) {
    if (t.isEmpty) return false;
    final r = app.parseImport(t);
    return r.fromCode || r.cards.length > r.unmatched.length;
  }

  Future<void> _import() async {
    final ctl = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    // only fill in the clipboard when it really is a card list or code
    final pasted = (clip?.text ?? '').trim();
    if (pasted.length < 20000 && _looksLikeCards(pasted)) ctl.text = pasted;
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Add or import cards'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
                'Type a card name and tap a suggestion, one card per line. Put a number first for more copies '
                '("3 Defy"). You can also paste a Piltover Archive code or a TCGplayer list.',
                style: TextStyle(color: P.sub, fontSize: 13)),
            const SizedBox(height: 10),
            CardListField(app: app, controller: ctl),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Read')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final res = app.parseImport(ctl.text);
    if (res.cards.isEmpty) {
      toast(context, res.unmatched.isEmpty ? 'Nothing to import' : 'No cards recognised');
      return;
    }
    var target = (bulkId == null ? null : app.bulk(bulkId!)) ?? app.bulk(app.scanBulk ?? '') ?? app.bulks.first;
    final keys = res.cards.keys.toList()..sort((a, b) => app.nameOf(a).compareTo(app.nameOf(b)));
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.8,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${sumCounts(res.cards)} cards found', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              if (res.unmatched.isNotEmpty)
                Text('${res.unmatched.length} line(s) not recognised — listed at the bottom',
                    style: const TextStyle(color: P.orange, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final k in keys)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: SizedBox(width: 30, child: CardImage(app.card(k), radius: 4, cacheWidth: 100)),
                      title: Text(app.nameOf(k), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(k),
                      trailing: Text('x${res.cards[k]}', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  if (res.unmatched.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.only(top: 12, bottom: 4),
                      child: Text('Not recognised', style: TextStyle(fontWeight: FontWeight.w900, color: P.orange)),
                    ),
                    for (final u in res.unmatched) Text(u, style: const TextStyle(color: P.sub)),
                  ],
                ]),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: DropdownButton<Bulk>(
                    value: target,
                    isExpanded: true,
                    items: [for (final b in app.bulks) DropdownMenuItem(value: b, child: Text(b.name))],
                    onChanged: (b) => set(() => target = b ?? target),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add to bulk')),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    app.addToBulk(target, res.cards);
    toast(context, 'Added ${sumCounts(res.cards)} cards to ${target.name}');
  }

  Future<void> _removeWithReason(String key) async {
    final owners = app.bulks.where((b) => (b.cards[key] ?? 0) > 0).toList();
    if (owners.isEmpty) return;
    var bulk = owners.first;
    var n = 1;
    var reason = 'traded';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Take out ${app.nameOf(key)}'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, children: [
              for (final r in const ['traded', 'sold', 'removed'])
                ChoiceChip(
                  label: Text(r[0].toUpperCase() + r.substring(1)),
                  selected: reason == r,
                  onSelected: (_) => set(() => reason = r),
                ),
            ]),
            const SizedBox(height: 10),
            if (owners.length > 1)
              DropdownButton<Bulk>(
                value: bulk,
                isExpanded: true,
                items: [for (final b in owners) DropdownMenuItem(value: b, child: Text('${b.name} (${b.cards[key]})'))],
                onChanged: (b) => set(() {
                  bulk = b ?? bulk;
                  n = n.clamp(1, bulk.cards[key] ?? 1);
                }),
              ),
            Row(children: [
              const Text('Copies'),
              const Spacer(),
              IconButton(onPressed: n > 1 ? () => set(() => n--) : null, icon: const Icon(Icons.remove_circle_outline)),
              Text('$n', style: const TextStyle(fontWeight: FontWeight.w900)),
              IconButton(
                  onPressed: n < (bulk.cards[key] ?? 0) ? () => set(() => n++) : null,
                  icon: const Icon(Icons.add_circle_outline)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final hurt = app.decksHurtByRemoving(bulk, key);
    if (hurt.isNotEmpty) {
      final go = await confirm(context, 'Used by decks',
          '${app.nameOf(key)} is used by: ${hurt.map((d) => d.name).join(', ')}.\nThey will show it as missing.',
          yes: 'Continue');
      if (!go) return;
    }
    app.setCount(bulk, key, (bulk.cards[key] ?? 0) - n, reason: reason);
  }

  void _sortSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Text('Sort by', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const Spacer(),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.arrow_upward), label: Text('Up')),
                    ButtonSegment(value: true, icon: Icon(Icons.arrow_downward), label: Text('Down')),
                  ],
                  selected: {desc},
                  onSelectionChanged: (v) {
                    set(() => desc = v.first);
                    setState(() {});
                  },
                ),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final e in sorts.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: sort == e.key,
                    onSelected: (_) {
                      set(() {
                        sort = e.key;
                        desc = e.key == 'latest' || e.key == 'copies' || e.key == 'price' || e.key == 'rarity';
                      });
                      setState(() {});
                    },
                  ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  void _detail(String key) {
    final c = app.card(key);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: app,
        builder: (ctx, _) {
          final decks = <String, int>{};
          for (final b in app.bulks) {
            app.use[b.id]?[key]?.decks.forEach((d, n) => bump(decks, d, n));
          }
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 120, child: CardImage(c, cacheWidth: 400)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c?.name ?? key, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text([key, c?.type, c?.rarity, if (c?.variant.isNotEmpty ?? false) c!.variant]
                          .whereType<String>()
                          .join(' · '),
                          style: const TextStyle(color: P.sub)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 4, runSpacing: 4, children: [
                        for (final d in c?.domains ?? const <String>[]) Tag(d, domainColors[d] ?? P.sub),
                        if (c?.champ ?? false) const Tag('Champion', P.accent2),
                      ]),
                      if (Prices.of(c) >= 0) ...[
                        const SizedBox(height: 6),
                        Text('~${Prices.money(Prices.of(c))}${Prices.live ? ' (TCGplayer market)' : ''}',
                            style: const TextStyle(color: P.sub)),
                      ],
                    ]),
                  ),
                ]),
                const SizedBox(height: 16),
                const Text('In your bulks', style: TextStyle(fontWeight: FontWeight.w800)),
                for (final b in app.bulks)
                  Row(children: [
                    Expanded(child: Text(b.name)),
                    if ((app.use[b.id]?[key]?.used ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Tag('${app.use[b.id]![key]!.used} used', P.green, solid: false),
                      ),
                    IconButton(
                        onPressed: (b.cards[key] ?? 0) == 0 ? null : () => _change(b, key, -1),
                        icon: const Icon(Icons.remove_circle_outline)),
                    SizedBox(
                        width: 26,
                        child: Text('${b.cards[key] ?? 0}',
                            textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900))),
                    IconButton(onPressed: () => _change(b, key, 1), icon: const Icon(Icons.add_circle_outline)),
                  ]),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () => _removeWithReason(key),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Traded / sold / removed…'),
                ),
                const SizedBox(height: 10),
                const Text('Used by decks', style: TextStyle(fontWeight: FontWeight.w800)),
                if (decks.isEmpty) const Text('None', style: TextStyle(color: P.sub)),
                for (final e in decks.entries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.style, color: P.accent),
                    title: Text(app.deck(e.key)?.name ?? '?'),
                    trailing: Text('x${e.value}'),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }

  void _filters() {
    final allSets = setOrder.where((s) => app.db.all.any((c) => c.set == s)).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        void flip(Set<String> s, String v) {
          set(() => s.contains(v) ? s.remove(v) : s.add(v));
          setState(() {});
        }

        Widget group(String title, List<String> opts, Set<String> sel) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 6),
                  child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final o in opts)
                    FilterChip(
                      label: Text(o),
                      selected: sel.contains(o),
                      selectedColor: (domainColors[o] ?? P.accent).withValues(alpha: 0.2),
                      onSelected: (_) => flip(sel, o),
                    ),
                ]),
              ],
            );

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Text('Filters', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    set(() {
                      types.clear();
                      domains.clear();
                      sets.clear();
                      rarities.clear();
                      costs.clear();
                      mights.clear();
                      champOnly = false;
                    });
                    setState(() {});
                  },
                  child: const Text('Reset'),
                ),
              ]),
              group('Type', typeList, types),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilterChip(
                  label: const Text('Champions only'),
                  selected: champOnly,
                  onSelected: (v) {
                    set(() => champOnly = v);
                    setState(() {});
                  },
                ),
              ),
              group('Domain', domainList, domains),
              group('Cost', statList, costs),
              group('Might', statList, mights),
              group('Set', allSets, sets),
              group('Rarity', rarityList, rarities),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
            ]),
          ),
        );
      }),
    );
  }
}
