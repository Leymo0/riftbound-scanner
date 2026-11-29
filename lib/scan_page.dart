import 'package:flutter/material.dart';

import 'model.dart';
import 'scanner.dart';
import 'theme.dart';

/// Scanned cards waiting for "Add to bulk". Kept while switching tabs.
final List<Scan> bulkTray = [];
final ValueNotifier<int> trayTick = ValueNotifier(0);

class ScanPage extends StatefulWidget {
  final AppState app;
  const ScanPage({super.key, required this.app});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  AppState get app => widget.app;

  void _shot(Scan s) {
    s.onDone = (_) => trayTick.value++;
    bulkTray.insert(0, s);
    trayTick.value++;
    ScanService.instance.read(s);
  }

  Map<String, int> _good() {
    final m = <String, int>{};
    for (final s in bulkTray) {
      final c = s.card;
      if (c != null) bump(m, c.key, 1);
    }
    return m;
  }

  void _add() {
    final b = app.bulk(app.scanBulk ?? '') ?? app.bulks.first;
    final m = _good();
    if (m.isEmpty) return;
    app.addToBulk(b, m);
    bulkTray.removeWhere((s) => !s.pending);
    trayTick.value++;
    toast(context, 'Added ${sumCounts(m)} to ${b.name}');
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
      final b = app.addBulk(name);
      app.scanBulk = b.id;
    } else {
      app.scanBulk = picked;
    }
    app.changed();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: trayTick,
      builder: (ctx, _, __) {
        final target = app.bulk(app.scanBulk ?? '') ?? app.bulks.first;
        final ready = sumCounts(_good());
        final pending = bulkTray.where((s) => s.pending).length;
        return SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 12, 6),
              child: Row(children: [
                const Text('Scan', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                const Spacer(),
                ActionChip(
                  avatar: const Icon(Icons.inventory_2, size: 18, color: P.accent),
                  label: Text(target.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: _pickBulk,
                ),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: CameraBox(onShot: _shot, pending: pending),
              ),
            ),
            SizedBox(
              height: 214,
              child: bulkTray.isEmpty
                  ? const Center(
                      child: Text('Scanned cards land here.\nTap "Wrong" to drop a bad read.',
                          textAlign: TextAlign.center, style: TextStyle(color: P.sub)))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                      scrollDirection: Axis.horizontal,
                      itemCount: bulkTray.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, i) {
                        final s = bulkTray[i];
                        return ScanTile(s, key: ValueKey(s.id), onWrong: () {
                          s.removed = true;
                          trayTick.value++;
                        });
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: Row(children: [
                IconButton.filledTonal(
                  tooltip: 'Clear tray',
                  onPressed: bulkTray.isEmpty
                      ? null
                      : () async {
                          if (await confirm(context, 'Clear tray?', 'Scanned cards not added yet will be dropped.')) {
                            bulkTray.clear();
                            trayTick.value++;
                          }
                        },
                  icon: const Icon(Icons.delete_sweep),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: ready == 0 ? null : _add,
                    icon: const Icon(Icons.add_task),
                    label: Text(ready == 0 ? 'Add to bulk' : 'Add $ready to ${target.name}',
                        overflow: TextOverflow.ellipsis),
                  ),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
