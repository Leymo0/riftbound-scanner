import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cards.dart';
import 'model.dart';
import 'pacode.dart';
import 'pickers.dart';
import 'theme.dart';

class _Item {
  final String key;
  final RCard? card;
  int copies = 0, used = 0, shared = 0;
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

  static const typeList = ['Unit', 'Spell', 'Gear', 'Legend', 'Battlefield', 'Rune'];
  static const domainList = ['Fury', 'Calm', 'Mind', 'Body', 'Chaos', 'Order', 'Colorless'];
  static const rarityList = ['Common', 'Uncommon', 'Rare', 'Epic', 'Showcase', 'Promo'];

  int get filterCount =>
      types.length + domains.length + sets.length + rarities.length + (champOnly ? 1 : 0);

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
      return true;
    }).toList();
    list.sort((a, b) {
      final ca = a.card, cb = b.card;
      if (ca == null || cb == null) return a.key.compareTo(b.key);
      final s = setOrder.indexOf(ca.set).compareTo(setOrder.indexOf(cb.set));
      if (s != 0) return s;
      final n = ca.num.compareTo(cb.num);
      return n != 0 ? n : a.key.compareTo(b.key);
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
              leading: const Icon(Icons.edit), title: Text('Rename "${b.name}"'), onTap: () => Navigator.pop(ctx, 'r')),
          ListTile(
              leading: const Icon(Icons.delete_outline, color: P.red),
              title: Text('Delete "${b.name}"'),
              onTap: () => Navigator.pop(ctx, 'd')),
        ]),
      ),
    );
    if (!mounted || act == null) return;
    if (act == 'r') {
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
            const Spacer(),
            PopupMenuButton<String>(
              onSelected: _export,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'codes', child: Text('Copy card list')),
                PopupMenuItem(value: 'pa', child: Text('Copy Piltover Archive code')),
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
                  onSelected: (_) => setState(() => bulkId = null),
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
                      onSelected: (_) => setState(() => bulkId = b.id),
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
                      if ((c?.price ?? -1) >= 0) ...[
                        const SizedBox(height: 6),
                        Text('~\$${c!.price.toStringAsFixed(2)}', style: const TextStyle(color: P.sub)),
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
