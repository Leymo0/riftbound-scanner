import 'package:flutter/material.dart';

import 'model.dart';
import 'pack_page.dart';
import 'scanner.dart';
import 'sfx.dart';
import 'theme.dart';

enum SessionMode { add, rescan, pack }

/// The cards scanned in one session, in scan order.
class SessionCtl extends ChangeNotifier {
  final List<Scan> items = [];
  GridLayout layout = const GridLayout(1, 1);
  Scan? rescanTarget;

  int get pending => items.where((s) => s.pending).length;

  Map<String, int> counts() {
    final m = <String, int>{};
    for (final s in items) {
      final c = s.card;
      if (c != null) bump(m, c.key, s.qty);
    }
    return m;
  }

  int get goodTotal => sumCounts(counts());

  void clear() {
    items.clear();
    rescanTarget = null;
    notifyListeners();
  }

  void ping() => notifyListeners();

  void shot(Scan s) {
    final target = rescanTarget;
    if (target != null) {
      // Rescan one card in place.
      rescanTarget = null;
      target.photoPath = s.photoPath;
      target.result = null;
      target.removed = false;
      notifyListeners();
      ScanService.instance.recognize(s.photoPath, frame: s.frame).then((r) {
        target.result = r.first;
        if (r.first.card == null) {
          Sfx.error();
        } else {
          Sfx.pop();
        }
        notifyListeners();
      });
      return;
    }
    final l = layout;
    s.gridRows = l.rows;
    s.gridCols = l.cols;
    items.add(s);
    notifyListeners();
    ScanService.instance.recognize(s.photoPath, rows: l.rows, cols: l.cols, frame: s.frame).then((results) {
      final i = items.indexOf(s);
      if (l.cells == 1) {
        s.result = results.first;
      } else if (i >= 0) {
        items.removeAt(i);
        final cells = [
          for (final r in results)
            ScanService.instance.newScan(s.photoPath)
              ..result = r
              ..qty = 1
        ];
        items.insertAll(i, cells);
      }
      final found = results.where((r) => r.card != null).length;
      if (found == 0) {
        Sfx.error();
      } else {
        Sfx.pop();
      }
      notifyListeners();
    });
  }
}

/// Kept while switching tabs.
final SessionCtl bulkSession = SessionCtl();

/// Scan screen used for adding to a bulk (tab), rescanning a bulk, and opening a pack.
class ScanSession extends StatefulWidget {
  final AppState app;
  final SessionMode mode;
  final SessionCtl? ctl;
  final Bulk? bulk; // rescan target
  final int packSize;
  const ScanSession({super.key, required this.app, this.mode = SessionMode.add, this.ctl, this.bulk, this.packSize = 13});
  @override
  State<ScanSession> createState() => _ScanSessionState();
}

class _ScanSessionState extends State<ScanSession> {
  AppState get app => widget.app;
  late final SessionCtl ctl = widget.ctl ?? SessionCtl();
  final ScrollController _scroll = ScrollController();
  int _lastLen = 0;
  bool _askedTokenSlot = false;

  @override
  void initState() {
    super.initState();
    ctl.addListener(_changed);
    _lastLen = ctl.items.length;
  }

  @override
  void dispose() {
    ctl.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (ctl.items.length > _lastLen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });
    }
    _lastLen = ctl.items.length;
    if (widget.mode == SessionMode.pack && !_askedTokenSlot && ctl.pending == 0 && ctl.goodTotal >= widget.packSize) {
      _askedTokenSlot = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _tokenSlot());
    }
  }

  Future<void> _tokenSlot() async {
    final scanIt = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Last slot: token or rune'),
        content: const Text('Was it a special-art (or foil) rune or token? Plain runes and tokens aren\'t added.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plain — reveal now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Special — scan it')),
        ],
      ),
    );
    if (!mounted) return;
    if (scanIt != true) _reveal();
  }

  Future<void> _pickLayout() async {
    final l = await pickLayout(context, ctl.layout);
    if (l != null) {
      ctl.layout = l;
      ctl.ping();
    }
  }

  Future<void> _pickBulk() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Add scanned cards to', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          for (final b in app.bulks)
            ListTile(
              leading: Icon(b.id == app.scanBulk ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: P.accent),
              title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${b.total} cards'),
              onTap: () => Navigator.pop(ctx, b.id),
            ),
          ListTile(
            leading: const Icon(Icons.add_circle, color: P.accent2),
            title: const Text('New bulk'),
            onTap: () => Navigator.pop(ctx, '+'),
          ),
        ]),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == '+') {
      final name = await askText(context, 'New bulk', hint: 'e.g. Booster box 1');
      if (name == null || name.isEmpty) return;
      app.scanBulk = app.addBulk(name).id;
    } else {
      app.scanBulk = picked;
    }
    app.changed();
  }

  void _add() {
    final b = app.bulk(app.scanBulk ?? '') ?? app.bulks.first;
    final m = ctl.counts();
    if (m.isEmpty) return;
    app.addToBulk(b, m);
    Sfx.chime();
    ctl.items.removeWhere((s) => !s.pending);
    ctl.ping();
    toast(context, 'Added ${sumCounts(m)} to ${b.name}');
  }

  Future<void> _compare() async {
    final b = widget.bulk!;
    if (ctl.pending > 0) {
      toast(context, 'Still reading ${ctl.pending}…');
      return;
    }
    final scanned = ctl.counts();
    final d = app.diffBulk(b, scanned);
    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _DiffSheet(app: app, bulk: b, diff: d, scannedTotal: sumCounts(scanned)),
    );
    if (apply == true && mounted) {
      app.replaceBulk(b, scanned);
      Sfx.chime();
      Navigator.pop(context);
      toast(context, '${b.name} updated');
    }
  }

  void _reveal() {
    if (ctl.pending > 0) {
      toast(context, 'Still reading ${ctl.pending}…');
      return;
    }
    final cards = [
      for (final s in ctl.items)
        if (s.card != null)
          for (var i = 0; i < s.qty; i++) s.card!
    ];
    if (cards.isEmpty) {
      toast(context, 'Scan the pack\'s cards first');
      return;
    }
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PackRevealPage(app: app, cards: cards)));
  }

  String get _title => switch (widget.mode) {
        SessionMode.add => 'Scan',
        SessionMode.rescan => 'Rescan ${widget.bulk?.name ?? ''}',
        SessionMode.pack => 'Open a pack',
      };

  @override
  Widget build(BuildContext context) {
    final target = app.bulk(app.scanBulk ?? '') ?? app.bulks.first;
    final good = ctl.goodTotal;
    final rescanIdx = ctl.rescanTarget == null ? -1 : ctl.items.indexOf(ctl.rescanTarget!);
    final header = Padding(
      padding: EdgeInsets.fromLTRB(widget.mode == SessionMode.add ? 18 : 4, 6, 8, 4),
      child: Row(children: [
        if (widget.mode != SessionMode.add) const BackButton(),
        Flexible(
          child: Text(_title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: widget.mode == SessionMode.add ? 26 : 20, fontWeight: FontWeight.w900)),
        ),
        if (widget.mode == SessionMode.add && const String.fromEnvironment('BUILD').isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(left: 8, top: 6),
            child: Text('build ${String.fromEnvironment('BUILD')}', style: TextStyle(color: P.sub, fontSize: 12)),
          ),
        if (widget.mode == SessionMode.pack) ...[
          const SizedBox(width: 8),
          Tag('$good/${widget.packSize}', good >= widget.packSize ? P.green : P.accent),
        ],
        const Spacer(),
        IconButton(
          tooltip: 'Sounds',
          onPressed: () {
            app.sound = !app.sound;
            Sfx.enabled = app.sound;
            app.changed();
            Sfx.pop();
          },
          icon: Icon(app.sound ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: P.sub),
        ),
        ActionChip(
          avatar: LayoutDiagram(ctl.layout, height: 18),
          label: Text(ctl.layout.label, style: const TextStyle(fontWeight: FontWeight.w800)),
          onPressed: _pickLayout,
        ),
        if (widget.mode == SessionMode.add)
          IconButton(
            tooltip: 'Open a pack',
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => Scaffold(body: Bg(child: ScanSession(app: app, mode: SessionMode.pack))))),
            icon: const Icon(Icons.card_giftcard_rounded, color: P.accent2),
          ),
      ]),
    );

    Widget bar;
    switch (widget.mode) {
      case SessionMode.add:
        bar = Row(children: [
          IconButton.filledTonal(
            tooltip: 'Clear',
            onPressed: ctl.items.isEmpty
                ? null
                : () async {
                    if (await confirm(context, 'Clear scans?', 'Scanned cards not added yet will be dropped.')) {
                      ctl.clear();
                    }
                  },
            icon: const Icon(Icons.delete_sweep),
          ),
          const SizedBox(width: 8),
          ActionChip(
            avatar: const Icon(Icons.inventory_2, size: 18, color: P.accent),
            label: Text(target.name, overflow: TextOverflow.ellipsis),
            onPressed: _pickBulk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: good == 0 ? null : _add,
              child: Text(good == 0 ? 'Add to bulk' : 'Add $good', overflow: TextOverflow.ellipsis),
            ),
          ),
        ]);
      case SessionMode.rescan:
        bar = FilledButton.icon(
          onPressed: ctl.items.isEmpty ? null : _compare,
          icon: const Icon(Icons.compare_arrows),
          label: Text('Compare $good with ${widget.bulk?.name ?? ''}', overflow: TextOverflow.ellipsis),
        );
      case SessionMode.pack:
        bar = FilledButton.icon(
          onPressed: good == 0 ? null : _reveal,
          icon: const Icon(Icons.auto_awesome),
          label: Text('Reveal $good card${good == 1 ? '' : 's'}'),
        );
    }

    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        header,
        Expanded(
          flex: ctl.layout.cells > 1 ? 3 : 1, // bigger camera for grids
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: CameraBox(
              onShot: ctl.shot,
              pending: ctl.pending,
              layout: ctl.rescanTarget != null ? const GridLayout(1, 1) : ctl.layout,
              highRes: ctl.layout.cells > 1,
              banner: rescanIdx >= 0 ? 'Rescanning card #${rescanIdx + 1}' : null,
              hint: ctl.layout.cells > 1 && ctl.rescanTarget == null
                  ? 'Move close so the cards fill the outlines · tap'
                  : 'One card in the frame · tap anywhere',
            ),
          ),
        ),
        Expanded(
          flex: ctl.layout.cells > 1 ? 2 : 1,
          child: ctl.items.isEmpty
              ? Center(
                  child: Text(
                      widget.mode == SessionMode.pack
                          ? 'Scan each card from the pack (${widget.packSize}).\nPlain runes and tokens don\'t count.'
                          : 'Scanned cards appear here in scan order.\nUse − / + for stacked copies, Wrong to rescan one.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: P.sub)))
              : GridView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.38,
                  ),
                  itemCount: ctl.items.length,
                  itemBuilder: (_, i) => _SessionTile(
                    key: ValueKey(ctl.items[i].id),
                    s: ctl.items[i],
                    index: i + 1,
                    rescanning: ctl.rescanTarget == ctl.items[i],
                    onMinus: () {
                      final s = ctl.items[i];
                      if (s.qty > 0) s.qty--;
                      ctl.ping();
                    },
                    onPlus: () {
                      final s = ctl.items[i];
                      s.qty++;
                      s.removed = false;
                      ctl.ping();
                    },
                    onWrong: () {
                      final s = ctl.items[i];
                      if (ctl.rescanTarget == s) {
                        ctl.rescanTarget = null;
                      } else {
                        s.removed = true;
                        ctl.rescanTarget = s;
                        Sfx.error();
                      }
                      ctl.ping();
                    },
                  ),
                ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(12, 2, 12, 10), child: bar),
      ]),
    );
  }
}

class _SessionTile extends StatelessWidget {
  final Scan s;
  final int index;
  final bool rescanning;
  final VoidCallback onMinus, onPlus, onWrong;
  const _SessionTile(
      {super.key,
      required this.s,
      required this.index,
      required this.rescanning,
      required this.onMinus,
      required this.onPlus,
      required this.onWrong});

  @override
  Widget build(BuildContext context) {
    final res = s.result;
    final card = res?.card;
    final conf = res?.confidence ?? 0;
    final dim = s.removed || s.qty == 0;
    Widget image;
    if (s.pending) {
      image = Stack(alignment: Alignment.center, children: [
        const CardBack(),
        Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(
              width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)),
          if (s.isGridShot)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${s.gridCols}×${s.gridRows}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            ),
        ]),
      ]);
    } else {
      image = FlipIn(child: CardImage(card, radius: 8, cacheWidth: 200));
    }
    return Opacity(
      opacity: dim && !rescanning ? 0.4 : 1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          Container(
            decoration: rescanning
                ? BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: P.orange, width: 3))
                : null,
            child: image,
          ),
          if (!s.pending) Positioned(left: 3, top: 3, child: Tag('$conf%', confColor(conf))),
          Positioned(right: 3, top: 3, child: Tag('#$index', Colors.black54)),
          if (s.qty > 1 && !dim) Positioned(right: 3, bottom: 3, child: Tag('x${s.qty}', P.ink)),
        ]),
        const SizedBox(height: 3),
        Text(
            rescanning
                ? 'Tap camera to rescan'
                : (s.pending ? 'Reading…' : (s.removed ? 'Removed' : (card?.name ?? 'Not recognised'))),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, height: 1.1, fontWeight: FontWeight.w800)),
        const Spacer(),
        if (!s.pending)
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _mini(Icons.remove, onMinus),
            Text('${s.qty}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            _mini(Icons.add, onPlus),
          ]),
        if (!s.pending)
          SizedBox(
            height: 26,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: rescanning ? P.sub : P.red),
              onPressed: onWrong,
              child: Text(rescanning ? 'Cancel' : 'Wrong',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
  }

  Widget _mini(IconData icon, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 26,
          height: 24,
          decoration: BoxDecoration(color: P.accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 16, color: P.accent),
        ),
      );
}

class _DiffSheet extends StatelessWidget {
  final AppState app;
  final Bulk bulk;
  final BulkDiff diff;
  final int scannedTotal;
  const _DiffSheet({required this.app, required this.bulk, required this.diff, required this.scannedTotal});

  @override
  Widget build(BuildContext context) {
    Widget list(String title, Map<String, int> m, Color c, String sign) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text('$title (${sumCounts(m)})', style: TextStyle(fontWeight: FontWeight.w900, color: c)),
            ),
            if (m.isEmpty) const Text('None', style: TextStyle(color: P.sub)),
            for (final e in m.entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 30, child: CardImage(app.card(e.key), radius: 4, cacheWidth: 100)),
                title: Text(app.nameOf(e.key), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(e.key),
                trailing: Text('$sign${e.value}', style: TextStyle(color: c, fontWeight: FontWeight.w900)),
              ),
          ],
        );
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Rescan of ${bulk.name}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          Text('Bulk had ${bulk.total} · you scanned $scannedTotal', style: const TextStyle(color: P.sub)),
          Expanded(
            child: diff.same
                ? const Center(child: Text('Everything matches 🎉', style: TextStyle(fontSize: 16)))
                : ListView(children: [
                    list('Missing — in the bulk but not scanned', diff.missing, P.red, '−'),
                    list('Extra — scanned but not in the bulk', diff.extra, P.green, '+'),
                  ]),
          ),
          Row(children: [
            Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep old'))),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: diff.same ? null : () => Navigator.pop(context, true),
                child: const Text('Apply changes'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
