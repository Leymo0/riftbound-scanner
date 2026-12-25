import 'package:flutter/material.dart';

import 'cards.dart';
import 'model.dart';
import 'prices.dart';
import 'theme.dart';

/// Pick which bulks a deck takes cards from. Tap order = priority (1, 2, 3...).
/// [art] is the deck's version order; the sheet lets you drag it and changes the list in place.
Future<List<String>?> pickSources(BuildContext context, AppState app, List<String> current,
    {List<Art>? art, String title = 'Choose which bulk(s) this deck takes cards from'}) {
  final order = current.where((id) => app.bulk(id) != null).toList();
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Tap in order: free copies come from bulk 1 first, then 2… then copies other decks use are shared.',
                style: TextStyle(color: P.sub, fontSize: 13)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.4),
              child: ListView(shrinkWrap: true, children: [
                for (final b in app.bulks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      onTap: () => set(() {
                        if (order.contains(b.id)) {
                          order.remove(b.id);
                        } else {
                          order.add(b.id);
                        }
                      }),
                      child: Row(children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: order.contains(b.id) ? P.accent : Colors.white,
                            border: Border.all(color: order.contains(b.id) ? P.accent : P.line, width: 2),
                          ),
                          alignment: Alignment.center,
                          child: order.contains(b.id)
                              ? Text('${order.indexOf(b.id) + 1}',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                        Text('${b.total} cards', style: const TextStyle(color: P.sub)),
                      ]),
                    ),
                  ),
              ]),
            ),
            if (art != null) ...[
              const SizedBox(height: 6),
              ArtOrderBar(
                order: art,
                onChanged: (l) => set(() => art
                  ..clear()
                  ..addAll(l)),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, List<String>.of(order)),
              child: Text(order.isEmpty ? 'No bulk (plan only)' : 'Use ${order.length} bulk${order.length == 1 ? '' : 's'}'),
            ),
          ]),
        ),
      ),
    ),
  );
}

const Map<Art, Color> artColors = {
  Art.base: P.sub,
  Art.alt: P.accent2,
  Art.over: P.blue,
  Art.signed: P.orange,
};

/// Drag the four versions into the order a deck should use them. 1 is taken first.
class ArtOrderBar extends StatelessWidget {
  final List<Art> order;
  final Map<Art, int>? used; // copies the deck takes of each version
  final ValueChanged<List<Art>> onChanged;
  const ArtOrderBar({super.key, required this.order, required this.onChanged, this.used});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Text('Which version to use first', style: TextStyle(fontWeight: FontWeight.w800)),
      const Text('Drag to reorder. Every version counts as the same card.',
          style: TextStyle(color: P.sub, fontSize: 12)),
      const SizedBox(height: 8),
      SizedBox(
        // grows with the phone's text size
        height: 54 + MediaQuery.textScalerOf(context).scale(38),
        child: LayoutBuilder(
          builder: (context, box) => ReorderableListView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            padding: EdgeInsets.zero,
            proxyDecorator: (child, _, anim) => ScaleTransition(
              scale: Tween(begin: 1.0, end: 1.08).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
              child: Material(color: Colors.transparent, child: child),
            ),
            onReorder: (a, b) {
              final l = List<Art>.of(order);
              if (b > a) b--;
              l.insert(b, l.removeAt(a));
              onChanged(l);
            },
            children: [
              for (var i = 0; i < order.length; i++)
                ReorderableDragStartListener(
                  key: ValueKey(order[i]),
                  index: i,
                  child: SizedBox(width: box.maxWidth / order.length, child: _tile(order[i], i)),
                ),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _tile(Art a, int i) {
    final c = artColors[a]!;
    final n = used?[a] ?? 0;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: BoxDecoration(
        color: Color.alphaBlend(c.withValues(alpha: 0.12), Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c, width: i == 0 ? 2.5 : 1),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          transitionBuilder: (w, x) => ScaleTransition(scale: x, child: w),
          child: CircleAvatar(
            key: ValueKey(i),
            radius: 11,
            backgroundColor: c,
            child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(artNames[a]!, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
        ),
        if (used != null)
          Text(n == 0 ? '–' : 'uses $n',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: n == 0 ? P.sub : P.ink)),
      ]),
    );
  }
}

/// Text box for card lists that suggests cards for the line being typed. Tap one to fill the line in.
class CardListField extends StatefulWidget {
  final AppState app;
  final TextEditingController controller;
  const CardListField({super.key, required this.app, required this.controller});
  @override
  State<CardListField> createState() => _CardListFieldState();
}

class _CardListFieldState extends State<CardListField> {
  List<RCard> hits = const [];
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    _focus.dispose();
    super.dispose();
  }

  void _update() {
    final v = widget.controller.value;
    final line = lineAt(v.text, v.selection.baseOffset);
    final (_, name) = splitQty(v.text.substring(line.$1, line.$2));
    // a filled-in line ends with its code; nothing left to suggest
    final done = RegExp(r'\([A-Z]{3}-[^)]*\)$').hasMatch(name);
    final next = done || !_focus.hasFocus ? const <RCard>[] : widget.app.db.suggest(name);
    if (mounted) setState(() => hits = next);
  }

  void _choose(RCard c) {
    final (text, cursor) = fillLine(widget.controller.text, widget.controller.selection.baseOffset, c);
    widget.controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor));
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      TextField(
        controller: widget.controller,
        focusNode: _focus,
        minLines: 3,
        maxLines: 6,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(hintText: 'Type a card name, or paste a list'),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final c in hits)
            InkWell(
              onTap: () => _choose(c),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  SizedBox(width: 28, child: CardImage(c, radius: 4, cacheWidth: 90)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('${c.code} · ${c.type}${c.variant.isEmpty ? '' : ' · ${c.variant}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: P.sub, fontSize: 12)),
                    ]),
                  ),
                  const Icon(Icons.add_circle, color: P.accent),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// Start and end of the line the cursor is on.
(int, int) lineAt(String text, int cursor) {
  final at = cursor < 0 || cursor > text.length ? text.length : cursor;
  final start = at == 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;
  final end = text.indexOf('\n', at);
  return (start, end < 0 ? text.length : end);
}

/// "3 Defy", "3x Defy" or "Defy x3" -> (3, "Defy").
(int, String) splitQty(String line) {
  final l = line.trim();
  final front = RegExp(r'^(\d+)\s*[xX]?\s+(.*)$').firstMatch(l);
  if (front != null) return (int.parse(front.group(1)!), front.group(2)!);
  final back = RegExp(r'^(.+?)\s+[xX]\s*(\d+)$').firstMatch(l);
  if (back != null) return (int.parse(back.group(2)!), back.group(1)!);
  return (1, l);
}

/// Replaces the current line with the chosen card and moves to a new line.
(String, int) fillLine(String text, int cursor, RCard c) {
  final (start, end) = lineAt(text, cursor);
  final (qty, _) = splitQty(text.substring(start, end));
  final line = '$qty ${c.name} (${c.code})';
  final rest = text.substring(end);
  final out = '${text.substring(0, start)}$line${rest.isEmpty ? '\n' : rest}';
  return (out, start + line.length + 1);
}

/// Search for a card by name. [types] limits the card types offered.
Future<RCard?> pickCard(BuildContext context, AppState app, {Set<String>? types, String title = 'Add a card'}) {
  return showModalBottomSheet<RCard>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _CardSearch(app: app, types: types, title: title),
  );
}

class _CardSearch extends StatefulWidget {
  final AppState app;
  final Set<String>? types;
  final String title;
  const _CardSearch({required this.app, this.types, required this.title});
  @override
  State<_CardSearch> createState() => _CardSearchState();
}

class _CardSearchState extends State<_CardSearch> {
  String q = '';
  bool allPrintings = false;

  @override
  Widget build(BuildContext context) {
    // closest matches first (typos forgiven), then everything else that fits
    final top = widget.app.db.suggest(q, types: widget.types);
    final inTop = {for (final c in top) c.key};
    var res = [
      ...top,
      ...widget.app.db.search(q, types: widget.types, limit: 60).where((c) => !inTop.contains(c.key)),
    ];
    if (!allPrintings) {
      final seen = <String>{};
      res = res.where((c) => seen.add(c.identity)).toList();
    }
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          TextField(
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Card name or code'),
            onChanged: (v) => setState(() => q = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Show every printing (alt arts, promos)'),
            value: allPrintings,
            onChanged: (v) => setState(() => allPrintings = v),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: res.length,
              itemBuilder: (_, i) {
                final c = res[i];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(width: 38, child: CardImage(c, radius: 5, cacheWidth: 120)),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${c.key} · ${c.type}${c.variant.isNotEmpty ? ' · ${c.variant}' : ''}'),
                  onTap: () => Navigator.pop(context, c),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// Shows which decks use a card (from the Shared tag or the card sheet).
void showDecksUsing(BuildContext context, AppState app, String title, Map<String, int> deckCounts) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 0, 18, 16), children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (deckCounts.isEmpty) const Text('No deck uses this card.', style: TextStyle(color: P.sub)),
        for (final e in deckCounts.entries)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.style, color: P.accent),
            title: Text(app.deck(e.key)?.name ?? 'Deleted deck', style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: Text('x${e.value}', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
      ]),
    ),
  );
}

/// "Live TCGplayer prices" switch with a refresh button. Prices are only downloaded when you turn it
/// on or tap refresh.
class LivePriceBar extends StatefulWidget {
  final AppState app;
  const LivePriceBar({super.key, required this.app});
  @override
  State<LivePriceBar> createState() => _LivePriceBarState();
}

class _LivePriceBarState extends State<LivePriceBar> {
  Future<void> _fetch() async {
    setState(() {});
    try {
      final n = await Prices.refresh();
      if (mounted) toast(context, 'Prices updated ($n cards)');
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t get prices — check your internet');
    }
    widget.app.changed();
    if (mounted) setState(() {});
  }

  Future<void> _toggle(bool on) async {
    await Prices.setLive(on);
    widget.app.changed();
    if (mounted) setState(() {});
    if (on) await _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final busy = Prices.busy;
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(children: [
        const Icon(Icons.sell_rounded, size: 18, color: P.accent2),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('Live TCGplayer prices', style: TextStyle(fontWeight: FontWeight.w800)),
            Text(
                busy
                    ? 'Downloading…'
                    : (Prices.live
                        ? (Prices.hasLiveData ? 'Market price · updated ${Prices.updatedLabel}' : 'No prices yet')
                        : 'Off · using the app\'s built-in prices'),
                style: const TextStyle(color: P.sub, fontSize: 12)),
          ]),
        ),
        if (Prices.live)
          busy
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)))
              : IconButton(tooltip: 'Refresh prices', onPressed: _fetch, icon: const Icon(Icons.refresh)),
        Switch(value: Prices.live, onChanged: busy ? null : _toggle),
      ]),
    );
  }
}
