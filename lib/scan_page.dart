import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  bool legendOnly = false; // next scans can only be legends

  Set<String>? get types => legendOnly ? const {'Legend'} : null;

  /// The card scanned last (newest), if any.
  Scan? get last => items.isEmpty ? null : items.last;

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
      target.choice = 0;
      target.removed = false;
      notifyListeners();
      ScanService.instance.recognize(s.photoPath, frame: s.frame, types: types).then((r) {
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
    ScanService.instance.recognize(s.photoPath, rows: l.rows, cols: l.cols, frame: s.frame, types: types).then((results) {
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
  bool _askedTokenSlot = false;

  @override
  void initState() {
    super.initState();
    ctl.addListener(_changed);
  }

  @override
  void dispose() {
    ctl.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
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

  static const double _feedW = 56; // right-hand strip of recent scans
  static const double _quickH = 48; // quick −1 / +1 / Retake row
  static const double _pickH = 74; // the last scan's top 3 guesses
  final _camKey = GlobalKey<CameraBoxState>();

  /// Small round icon button for the top toolbar.
  Widget _tool(IconData icon, String tip, VoidCallback onTap, {Color color = Colors.white}) => IconButton(
        tooltip: tip,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
        padding: EdgeInsets.zero,
        iconSize: 21,
        icon: Icon(icon, color: color),
      );

  /// The last scan's best guess and runner-ups; tap one to count the scan as that card.
  Widget _pickRow() {
    final s = ctl.last;
    if (s == null || s.pending || s.removed || ctl.rescanTarget == s) return const SizedBox.shrink();
    final opts = s.options;
    if (opts.isEmpty) return const SizedBox.shrink();
    String label(int i) {
      final c = opts[i];
      final v = switch (c.variant) {
        '' => c.isPromo ? 'Promo' : (i == 0 ? 'Best guess' : 'Regular'),
        'Alternate Art' => 'Alt art',
        'Overnumbered' => 'Overnumbered',
        'Signature' => 'Signature',
        _ => c.variant,
      };
      final sameCard = c.identity == opts[0].identity;
      return sameCard ? v : c.name.split(',').first;
    }

    return Row(mainAxisAlignment: MainAxisAlignment.start, children: [
      for (var i = 0; i < opts.length && i < 3; i++)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () {
              s.choice = i;
              HapticFeedback.selectionClick();
              Sfx.tick();
              ctl.ping();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 88,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: s.choice == i ? P.accent : Colors.black54,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: s.choice == i ? Colors.white : Colors.transparent, width: 2),
              ),
              child: Row(children: [
                SizedBox(width: 44, child: CardImage(opts[i], radius: 4, cacheWidth: 120)),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label(i),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 9.5, height: 1.1, fontWeight: FontWeight.w800)),
                    Text(opts[i].key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 8.5)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }

  void _lastMinus() {
    final s = ctl.last;
    if (s == null || s.pending) return;
    if (s.qty > 0) s.qty--;
    HapticFeedback.selectionClick();
    ctl.ping();
  }

  void _lastPlus() {
    final s = ctl.last;
    if (s == null || s.pending) return;
    s.qty++;
    s.removed = false;
    HapticFeedback.selectionClick();
    Sfx.tick();
    ctl.ping();
  }

  void _lastRetake() {
    final s = ctl.last;
    if (s == null || s.pending) return;
    if (ctl.rescanTarget == s) {
      ctl.rescanTarget = null;
      s.removed = false;
    } else {
      s.removed = true;
      ctl.rescanTarget = s;
      Sfx.error();
    }
    ctl.ping();
  }

  /// −1 / count / +1 / Retake for the card scanned last.
  Widget _quickRow() {
    final s = ctl.last;
    if (s == null) return const SizedBox.shrink();
    final busy = s.pending;
    final retaking = ctl.rescanTarget == s;
    final name = busy
        ? 'Reading…'
        : (retaking ? 'Tap the camera to retake' : (s.card?.name ?? 'Not recognised'));
    Widget btn(IconData icon, String label, VoidCallback? onTap, {Color color = Colors.white}) => Material(
          color: Colors.black54,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: busy ? Colors.white38 : color),
                if (label.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Text(label,
                      style: TextStyle(
                          color: busy ? Colors.white38 : color, fontWeight: FontWeight.w900, fontSize: 13)),
                ],
              ]),
            ),
          ),
        );
    return Row(children: [
      Expanded(
        child: Text(name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13, shadows: [Shadow(blurRadius: 6)])),
      ),
      const SizedBox(width: 6),
      btn(Icons.remove, '1', _lastMinus),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text('x${s.qty}',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15, shadows: [Shadow(blurRadius: 6)])),
      ),
      btn(Icons.add, '1', _lastPlus),
      const SizedBox(width: 6),
      btn(retaking ? Icons.close : Icons.replay, retaking ? 'Cancel' : 'Retake', _lastRetake,
          color: retaking ? Colors.white : const Color(0xFFFFB4A8)),
    ]);
  }

  Widget _tileFor(BuildContext context, int i, {bool closeOnWrong = false}) {
    final s = ctl.items[i];
    return _SessionTile(
      key: ValueKey(s.id),
      s: s,
      index: i + 1,
      rescanning: ctl.rescanTarget == s,
      onMinus: () {
        if (s.qty > 0) s.qty--;
        ctl.ping();
      },
      onPlus: () {
        s.qty++;
        s.removed = false;
        ctl.ping();
      },
      onWrong: () {
        if (ctl.rescanTarget == s) {
          ctl.rescanTarget = null;
        } else {
          s.removed = true;
          ctl.rescanTarget = s;
          Sfx.error();
          if (closeOnWrong) Navigator.pop(context); // back to the camera to rescan it
        }
        ctl.ping();
      },
    );
  }

  /// Every card scanned this session, with − / + and Wrong.
  void _openSession() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white.withValues(alpha: 0.94),
      builder: (ctx) => ListenableBuilder(
        listenable: Listenable.merge([ctl, app]),
        builder: (ctx, _) => SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.85,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
              child: Row(children: [
                const Text('This session', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                if (const String.fromEnvironment('BUILD').isNotEmpty) ...[
                  const SizedBox(width: 6),
                  const Text('build ${String.fromEnvironment('BUILD')}', style: TextStyle(color: P.sub, fontSize: 12)),
                ],
                const SizedBox(width: 8),
                Tag('${ctl.goodTotal} cards', P.accent, solid: false),
                if (ctl.pending > 0) ...[const SizedBox(width: 6), Tag('Reading ${ctl.pending}', P.orange)],
              ]),
            ),
            Expanded(
              child: ctl.items.isEmpty
                  ? const Center(child: Text('Nothing scanned yet.', style: TextStyle(color: P.sub)))
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 0.38,
                      ),
                      itemCount: ctl.items.length,
                      itemBuilder: (_, i) => _tileFor(ctx, i, closeOnWrong: true),
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 10), child: _bar()),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _bar() {
    final target = app.bulk(app.scanBulk ?? '') ?? app.bulks.first;
    final good = ctl.goodTotal;
    switch (widget.mode) {
      case SessionMode.add:
        return Row(children: [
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
          Flexible(
            child: ActionChip(
              avatar: const Icon(Icons.inventory_2, size: 18, color: P.accent),
              label: Text(target.name, overflow: TextOverflow.ellipsis),
              backgroundColor: Colors.white,
              onPressed: _pickBulk,
            ),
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
        return FilledButton.icon(
          onPressed: ctl.items.isEmpty ? null : _compare,
          icon: const Icon(Icons.compare_arrows),
          label: Text('Compare $good with ${widget.bulk?.name ?? ''}', overflow: TextOverflow.ellipsis),
        );
      case SessionMode.pack:
        return FilledButton.icon(
          onPressed: good == 0 ? null : _reveal,
          icon: const Icon(Icons.auto_awesome),
          label: Text('Reveal $good card${good == 1 ? '' : 's'}'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final good = ctl.goodTotal;
    final rescanIdx = ctl.rescanTarget == null ? -1 : ctl.items.indexOf(ctl.rescanTarget!);
    final pad = MediaQuery.of(context).padding;
    const headerH = 56.0, barH = 72.0;
    final topH = pad.top + headerH;
    final sessionLabel = switch (widget.mode) {
      SessionMode.add => 'Session',
      SessionMode.rescan => 'Rescan ${widget.bulk?.name ?? ''}',
      SessionMode.pack => 'Pack $good/${widget.packSize}',
    };

    final torchOn = _camKey.currentState?.torch ?? false;
    final header = Container(
      height: topH,
      padding: EdgeInsets.fromLTRB(widget.mode == SessionMode.add ? 10 : 2, pad.top + 4, 10, 4),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000)]),
      ),
      child: Row(children: [
        if (widget.mode != SessionMode.add) const BackButton(color: Colors.white),
        // left: this session
        _Pill(
          onTap: _openSession,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.view_list_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 6),
            Text(sessionLabel,
                maxLines: 1,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
            if (widget.mode != SessionMode.pack) ...[
              const SizedBox(width: 6),
              Tag('$good', good > 0 ? P.accent : Colors.white24),
            ],
          ]),
        ),
        const Spacer(),
        // right: one toolbar with everything else
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(21)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _pickLayout,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: LayoutDiagram(ctl.layout, height: 20),
              ),
            ),
            _tool(Icons.workspace_premium_rounded, ctl.legendOnly ? 'Legends only (on)' : 'Legends only', () {
              ctl.legendOnly = !ctl.legendOnly;
              ctl.ping();
              toast(context, ctl.legendOnly ? 'Legends only: scans will only match legends' : 'Legends only off');
            }, color: ctl.legendOnly ? P.orange : Colors.white),
            _tool(torchOn ? Icons.flashlight_on : Icons.flashlight_off, 'Flash', () async {
              await _camKey.currentState?.toggleTorch();
              if (mounted) setState(() {});
            }, color: torchOn ? P.orange : Colors.white),
            _tool(app.sound ? Icons.volume_up_rounded : Icons.volume_off_rounded, 'Sounds', () {
              app.sound = !app.sound;
              Sfx.enabled = app.sound;
              app.changed();
              Sfx.pop();
            }),
            if (widget.mode == SessionMode.add)
              _tool(Icons.card_giftcard_rounded, 'Open a pack', () {
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => Scaffold(body: Bg(child: ScanSession(app: app, mode: SessionMode.pack)))));
              }),
          ]),
        ),
      ]),
    );

    // Newest first, like a kill feed.
    final recent = ctl.items.reversed.take(6).toList();
    final feed = LayoutBuilder(builder: (ctx, c) {
      final slot = (c.maxHeight / 6).clamp(0.0, 104.0);
      return Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < recent.length; i++)
          SizedBox(
            key: ValueKey(recent[i].id),
            height: slot,
            child: _FeedTile(
              s: recent[i],
              fade: 1 - i * 0.1,
              rescanning: ctl.rescanTarget == recent[i],
              onTap: _openSession,
            ),
          ),
      ]);
    });

    // One bottom panel: last scan's guesses, its −1/+1/Retake, then the bulk bar.
    final panelH = (widget.mode == SessionMode.pack ? 0 : _pickH + _quickH) + barH + pad.bottom;
    final last = ctl.last;
    final panel = Container(
      height: panelH,
      padding: EdgeInsets.fromLTRB(12, 10, 12, pad.bottom + 10),
      decoration: const BoxDecoration(
        color: Color(0xD9101018),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(children: [
        if (widget.mode != SessionMode.pack) ...[
          SizedBox(
            height: _pickH - 10,
            child: last == null
                ? const Center(
                    child: Text('Your last scan shows here — tap a guess to fix it',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 13)))
                : _pickRow(),
          ),
          SizedBox(height: _quickH, child: last == null ? const SizedBox.shrink() : _quickRow()),
        ],
        Expanded(child: Center(child: _bar())),
      ]),
    );

    // The frame is centred on screen: the same margin both sides (the recent-scans strip uses the right one).
    final side = _feedW + 12;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Stack(fit: StackFit.expand, children: [
        CameraBox(
          key: _camKey,
          onShot: ctl.shot,
          pending: ctl.pending,
          fullScreen: true,
          showTorch: false,
          guideInsets: EdgeInsets.fromLTRB(side, topH, side, panelH + 26),
          layout: ctl.rescanTarget != null ? const GridLayout(1, 1) : ctl.layout,
          highRes: ctl.layout.cells > 1,
          banner: rescanIdx >= 0
              ? 'Rescanning card #${rescanIdx + 1}'
              : (ctl.legendOnly ? 'Legends only' : null),
          hint: ctl.items.isEmpty
              ? (widget.mode == SessionMode.pack
                  ? 'Scan each card from the pack (${widget.packSize}) · tap'
                  : (ctl.layout.cells > 1
                      ? 'Move close so the cards fill the outlines · tap'
                      : 'One card in the frame · tap anywhere'))
              : (ctl.layout.cells > 1 && ctl.rescanTarget == null
                  ? 'Fill the outlines · tap'
                  : 'Tap anywhere to scan'),
        ),
        Positioned(left: 0, right: 0, top: 0, child: header),
        Positioned(
          right: 6,
          top: topH + 4,
          bottom: panelH + 8,
          width: _feedW,
          child: Align(alignment: Alignment.topCenter, child: feed),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: panel),
      ]),
    );
  }
}

/// Dark see-through rounded button for the camera overlay.
class _Pill extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  const _Pill({required this.child, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.black45,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: child),
        ),
      );
}

/// One entry in the recent-scans strip. Slides in from the right.
class _FeedTile extends StatelessWidget {
  final Scan s;
  final double fade;
  final bool rescanning;
  final VoidCallback onTap;
  const _FeedTile({required this.s, required this.fade, required this.rescanning, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final card = s.picked;
    final conf = s.result?.confidence ?? 0;
    final dim = s.removed || s.qty == 0;
    Widget img;
    if (s.pending) {
      img = Stack(alignment: Alignment.center, children: [
        const CardBack(),
        const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
      ]);
    } else {
      img = FlipIn(child: CardImage(card, radius: 6, cacheWidth: 140));
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t * fade.clamp(0.4, 1.0),
        child: Transform.translate(offset: Offset(40 * (1 - t), 0), child: child),
      ),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
            border: rescanning ? Border.all(color: P.orange, width: 2) : null,
          ),
          child: Column(children: [
            Expanded(
              child: Opacity(
                opacity: dim ? 0.4 : 1,
                child: Stack(clipBehavior: Clip.none, children: [
                  Center(child: AspectRatio(aspectRatio: 63 / 88, child: img)),
                  if (!s.pending)
                    Positioned(left: 0, top: 0, child: Tag('$conf', confColor(conf))),
                  if (s.qty > 1 && !dim) Positioned(right: 0, bottom: 0, child: Tag('x${s.qty}', P.ink)),
                ]),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              s.pending ? 'Reading…' : (s.removed ? 'Removed' : (card?.name.split(',').first ?? '???')),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
            ),
          ]),
        ),
      ),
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
    final card = s.picked;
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
