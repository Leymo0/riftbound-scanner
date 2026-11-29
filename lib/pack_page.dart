import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'cards.dart';
import 'model.dart';
import 'sfx.dart';
import 'theme.dart';

/// Pack opening: reveal the cards one by one, then sort them into bulks.
class PackRevealPage extends StatefulWidget {
  final AppState app;
  final List<RCard> cards;
  const PackRevealPage({super.key, required this.app, required this.cards});
  @override
  State<PackRevealPage> createState() => _PackRevealPageState();
}

class _PackRevealPageState extends State<PackRevealPage> {
  AppState get app => widget.app;
  late final List<RCard> cards = [
    ...widget.cards.where((c) => !c.isShiny),
    ...widget.cards.where((c) => c.isShiny), // best pulls last
  ];
  int shown = 0; // cards revealed so far
  bool assigning = false;
  final Set<int> selected = {};
  final Map<int, String> assigned = {}; // card index -> bulk id
  late final List<GlobalKey> cardKeys = List.generate(cards.length, (_) => GlobalKey());
  final Map<String, GlobalKey> bulkKeys = {};

  void _next() {
    if (shown >= cards.length) {
      setState(() => assigning = true);
      return;
    }
    final c = cards[shown];
    if (c.isShiny) {
      Sfx.sparkle();
    } else {
      Sfx.flip();
    }
    setState(() => shown++);
  }

  void _skip() {
    Sfx.flip();
    setState(() {
      shown = cards.length;
      assigning = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Bg(child: SafeArea(child: assigning ? _assign() : _reveal())),
    );
  }

  /* ---------------- reveal ---------------- */

  Widget _reveal() {
    final current = shown == 0 ? null : cards[shown - 1];
    final left = cards.length - shown;
    return Column(children: [
      Row(children: [
        const CloseButton(),
        const Text('Your pack', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const Spacer(),
        Tag('$shown/${cards.length}', P.accent),
        TextButton(onPressed: _skip, child: const Text('Skip')),
      ]),
      Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _next,
          child: Center(
            child: SizedBox(
              width: 250,
              child: Stack(clipBehavior: Clip.none, children: [
                // remaining stack
                for (var i = math.min(left, 4); i > 0; i--)
                  Transform.translate(
                    offset: Offset(i * 4.0, i * 5.0),
                    child: const Opacity(opacity: 0.7, child: CardBack()),
                  ),
                if (current == null)
                  const CardBack()
                else
                  _Glow(
                    key: ValueKey(shown),
                    on: current.isShiny,
                    child: FlipIn(child: CardImage(current, radius: 16, cacheWidth: 600)),
                  ),
              ]),
            ),
          ),
        ),
      ),
      if (current != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(children: [
            Text(current.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            Text('${current.rarity}${current.variant.isNotEmpty ? ' · ${current.variant}' : ''}',
                style: TextStyle(color: current.isShiny ? P.orange : P.sub, fontWeight: FontWeight.w700)),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Text(left == 0 ? 'Tap to sort your cards' : 'Tap to reveal',
            style: const TextStyle(color: P.sub, fontWeight: FontWeight.w700)),
      ),
    ]);
  }

  /* ---------------- assign to bulks ---------------- */

  Future<void> _newBulk() async {
    final n = await askText(context, 'New bulk', hint: 'e.g. Trade binder');
    if (n == null || n.isEmpty) return;
    app.addBulk(n);
    setState(() {});
  }

  void _sendTo(Bulk b) {
    if (selected.isEmpty) {
      toast(context, 'Tap cards to select them first');
      return;
    }
    final idx = selected.toList()..sort();
    _fly(idx, bulkKeys[b.id]);
    Sfx.whoosh();
    setState(() {
      for (final i in idx) {
        assigned[i] = b.id;
      }
      selected.clear();
    });
  }

  void _fly(List<int> idx, GlobalKey? target) {
    final overlay = Overlay.of(context);
    final tBox = target?.currentContext?.findRenderObject() as RenderBox?;
    if (tBox == null) return;
    final to = tBox.localToGlobal(tBox.size.center(Offset.zero));
    for (var n = 0; n < idx.length; n++) {
      final box = cardKeys[idx[n]].currentContext?.findRenderObject() as RenderBox?;
      if (box == null) continue;
      final from = box.localToGlobal(Offset.zero);
      late OverlayEntry e;
      e = OverlayEntry(
        builder: (_) => _Flyer(
          card: cards[idx[n]],
          from: from,
          size: box.size,
          to: to,
          delayMs: n * 45,
          onDone: () => e.remove(),
        ),
      );
      overlay.insert(e);
    }
  }

  void _finish() {
    final byBulk = <String, Map<String, int>>{};
    assigned.forEach((i, b) => bump(byBulk.putIfAbsent(b, () => {}), cards[i].key, 1));
    byBulk.forEach((id, m) {
      final b = app.bulk(id);
      if (b != null) app.addToBulk(b, m, kind: 'pack');
    });
    Sfx.chime();
    Navigator.pop(context);
    toast(context, 'Pack added — ${assigned.length} cards');
  }

  Widget _assign() {
    final left = cards.length - assigned.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const CloseButton(),
        const Expanded(child: Text('Sort your cards', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
        TextButton(
          onPressed: () => setState(() {
            selected
              ..clear()
              ..addAll([
                for (var i = 0; i < cards.length; i++)
                  if (!assigned.containsKey(i)) i
              ]);
            if (selected.isEmpty) selected.addAll(List.generate(cards.length, (i) => i));
          }),
          child: Text(left > 0 ? 'Select $left left' : 'Select all'),
        ),
      ]),
      const Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 6),
        child: Text('Tap cards to select, then tap a bulk below to send them there.',
            style: TextStyle(color: P.sub, fontSize: 13)),
      ),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 10,
            crossAxisSpacing: 8,
            childAspectRatio: 0.58,
          ),
          itemCount: cards.length,
          itemBuilder: (_, i) {
            final sel = selected.contains(i);
            final b = assigned[i] == null ? null : app.bulk(assigned[i]!);
            return GestureDetector(
              onTap: () => setState(() => sel ? selected.remove(i) : selected.add(i)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AnimatedScale(
                  scale: sel ? 0.94 : 1,
                  duration: const Duration(milliseconds: 120),
                  child: Stack(children: [
                    Container(
                      key: cardKeys[i],
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: sel ? P.accent : Colors.transparent, width: 3),
                      ),
                      child: Opacity(opacity: b != null && !sel ? 0.45 : 1, child: CardImage(cards[i], radius: 8)),
                    ),
                    if (sel)
                      const Positioned(
                          right: 4, top: 4, child: Icon(Icons.check_circle, color: P.accent, size: 22)),
                    if (cards[i].isShiny) const Positioned(left: 4, top: 4, child: Icon(Icons.auto_awesome, color: P.yellow, size: 18)),
                  ]),
                ),
                const SizedBox(height: 3),
                if (b != null)
                  Center(child: Tag(b.name, P.green))
                else
                  Text(cards[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
              ]),
            );
          },
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: Color(0x1A324B7A), blurRadius: 16, offset: Offset(0, -4))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 64,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final b in app.bulks)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _BulkTarget(
                    key: bulkKeys.putIfAbsent(b.id, () => GlobalKey()),
                    name: b.name,
                    count: assigned.values.where((x) => x == b.id).length,
                    active: selected.isNotEmpty,
                    onTap: () => _sendTo(b),
                  ),
                ),
              _BulkTarget(name: 'New bulk', icon: Icons.add, active: true, onTap: _newBulk),
            ]),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: left == 0 ? _finish : null,
            icon: const Icon(Icons.check),
            label: Text(left == 0 ? 'Done — add ${cards.length} cards' : '$left card${left == 1 ? '' : 's'} still to sort'),
          ),
        ]),
      ),
    ]);
  }
}

class _BulkTarget extends StatelessWidget {
  final String name;
  final int count;
  final bool active;
  final IconData icon;
  final VoidCallback onTap;
  const _BulkTarget(
      {super.key, required this.name, this.count = 0, required this.active, this.icon = Icons.inventory_2, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? P.accent.withValues(alpha: 0.1) : const Color(0xFFF2F5FB),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          constraints: const BoxConstraints(minWidth: 96),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: active ? P.accent : P.sub),
            Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
            if (count > 0) Text('+$count', style: const TextStyle(color: P.green, fontWeight: FontWeight.w900, fontSize: 11)),
          ]),
        ),
      ),
    );
  }
}

/// A card flying from the grid into a bulk.
class _Flyer extends StatefulWidget {
  final RCard card;
  final Offset from, to;
  final Size size;
  final int delayMs;
  final VoidCallback onDone;
  const _Flyer(
      {required this.card, required this.from, required this.to, required this.size, required this.delayMs, required this.onDone});
  @override
  State<_Flyer> createState() => _FlyerState();
}

class _FlyerState extends State<_Flyer> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) c.forward().whenComplete(widget.onDone);
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: c,
      builder: (_, __) {
        final t = Curves.easeInCubic.transform(c.value);
        final scale = 1 - 0.82 * t;
        final w = widget.size.width * scale, h = widget.size.height * scale;
        final start = widget.from + Offset(widget.size.width / 2, widget.size.height / 2);
        final p = Offset.lerp(start, widget.to, t)! + Offset(0, -90 * math.sin(math.pi * t));
        return Positioned(
          left: p.dx - w / 2,
          top: p.dy - h / 2,
          width: w,
          height: h,
          child: IgnorePointer(
            child: Opacity(
              opacity: (1 - 0.6 * t).clamp(0.0, 1.0),
              child: Transform.rotate(angle: 0.6 * t, child: CardImage(widget.card, radius: 8)),
            ),
          ),
        );
      },
    );
  }
}

/// Soft golden glow that pulses in for shiny cards.
class _Glow extends StatelessWidget {
  final bool on;
  final Widget child;
  const _Glow({super.key, required this.on, required this.child});
  @override
  Widget build(BuildContext context) {
    if (!on) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOut,
      builder: (_, t, ch) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: const Color(0xFFFFD45E).withValues(alpha: 0.75 * t), blurRadius: 40 * t, spreadRadius: 6 * t),
          ],
        ),
        child: ch,
      ),
      child: child,
    );
  }
}
