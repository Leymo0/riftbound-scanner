import 'package:flutter/material.dart';

import 'model.dart';
import 'theme.dart';

/// History of what went in and out of your bulks.
class ActivityPage extends StatefulWidget {
  final AppState app;
  const ActivityPage({super.key, required this.app});
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  String filter = 'all';

  static const kinds = {
    'all': 'All',
    'added': 'Added',
    'pack': 'Packs',
    'traded': 'Traded',
    'sold': 'Sold',
    'removed': 'Removed',
    'rescan': 'Rescans',
  };

  static const icons = {
    'added': (Icons.add_circle, P.green),
    'pack': (Icons.card_giftcard, P.accent2),
    'traded': (Icons.swap_horiz, P.blue),
    'sold': (Icons.sell, P.orange),
    'removed': (Icons.remove_circle, P.red),
    'rescan': (Icons.document_scanner, P.sub),
  };

  String _day(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final list = app.activity.reversed.where((a) => filter == 'all' || a.kind == filter).toList();
    final rows = <Widget>[];
    String? lastDay;
    for (final a in list) {
      final d = DateTime.fromMillisecondsSinceEpoch(a.t);
      final day = _day(d);
      if (day != lastDay) {
        lastDay = day;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Text(day, style: const TextStyle(fontWeight: FontWeight.w900, color: P.sub)),
        ));
      }
      final (icon, color) = icons[a.kind] ?? (Icons.circle, P.sub);
      final hh = d.hour.toString().padLeft(2, '0'), mm = d.minute.toString().padLeft(2, '0');
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Panel(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(children: [
            SizedBox(width: 30, child: CardImage(app.card(a.key), radius: 4, cacheWidth: 100)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app.nameOf(a.key),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('${kinds[a.kind] ?? a.kind} · ${a.bulk} · $hh:$mm',
                    style: const TextStyle(color: P.sub, fontSize: 12)),
              ]),
            ),
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 6),
            Text(a.n > 0 ? '+${a.n}' : '${a.n}',
                style: TextStyle(fontWeight: FontWeight.w900, color: a.n > 0 ? P.green : P.red)),
          ]),
        ),
      ));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Activity')),
      body: Bg(
        child: Column(children: [
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              children: [
                for (final e in kinds.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: filter == e.key,
                      onSelected: (_) => setState(() => filter = e.key),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('Nothing yet', style: TextStyle(color: P.sub)))
                : ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 30), children: rows),
          ),
        ]),
      ),
    );
  }
}
