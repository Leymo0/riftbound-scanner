import 'package:flutter/material.dart';

import 'cards.dart';
import 'model.dart';
import 'prices.dart';
import 'theme.dart';

/// Pick which bulks a deck takes cards from. Tap order = priority (1, 2, 3...).
Future<List<String>?> pickSources(BuildContext context, AppState app, List<String> current,
    {String title = 'Choose which bulk(s) this deck takes cards from'}) {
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
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.5),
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
            const SizedBox(height: 6),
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
    var res = widget.app.db.search(q, types: widget.types, limit: 60);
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
