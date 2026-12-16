import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'cards.dart';

/// TCGplayer market prices, fetched from tcgcsv.com (a free daily copy of TCGplayer's prices).
/// Nothing is downloaded unless live prices are turned on; then only when turned on or refreshed.
/// With live prices off, the prices that came with the app's card list are used.
class Prices {
  static const _category = 89; // Riftbound on TCGplayer
  static const _api = 'https://tcgcsv.com/tcgplayer/$_category';

  static bool live = false;
  static final Map<String, double> _market = {}; // TCGplayer product id -> market price (USD)
  static DateTime? updated;
  static bool busy = false;

  /// Market price of one copy in USD, or -1 if unknown.
  static double of(RCard? c) {
    if (c == null) return -1;
    if (live && c.tcg.isNotEmpty) {
      final p = _market[c.tcg];
      if (p != null) return p;
    }
    return c.price;
  }

  /// Cheapest known price among a card's printings (for buying a missing copy). -1 if none.
  static double cheapest(Iterable<RCard> printings) {
    var best = -1.0;
    for (final c in printings) {
      final p = of(c);
      if (p > 0 && (best < 0 || p < best)) best = p;
    }
    return best;
  }

  static String money(double v) => v < 0 ? '—' : '\$${v.toStringAsFixed(2)}';

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    live = p.getBool('livePrices') ?? false;
    final raw = p.getString('livePriceData');
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        updated = DateTime.tryParse(j['t'] as String? ?? '');
        (j['p'] as Map).forEach((k, v) => _market[k as String] = (v as num).toDouble());
      } catch (_) {}
    }
  }

  static Future<void> setLive(bool on) async {
    live = on;
    final p = await SharedPreferences.getInstance();
    await p.setBool('livePrices', on);
  }

  static Future<dynamic> _get(HttpClient http, String url) async {
    final req = await http.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.userAgentHeader, 'RiftboundScanner/1.0 (+https://github.com/Leymo0/riftbound-scanner)');
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return jsonDecode(await res.transform(utf8.decoder).join());
  }

  /// Downloads today's market prices for every Riftbound product. Returns how many prices were read.
  static Future<int> refresh() async {
    if (busy) return 0;
    busy = true;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final groups = (await _get(http, '$_api/groups'))['results'] as List;
      final normal = <String, double>{}, foil = <String, double>{};
      for (final g in groups) {
        final id = (g as Map)['groupId'];
        final rows = (await _get(http, '$_api/$id/prices'))['results'] as List;
        for (final r in rows) {
          final m = r as Map;
          final price = m['marketPrice'] ?? m['midPrice'] ?? m['lowPrice'];
          if (price == null) continue;
          final pid = '${m['productId']}';
          final isFoil = ('${m['subTypeName'] ?? ''}').toLowerCase().startsWith('foil');
          (isFoil ? foil : normal)[pid] = (price as num).toDouble();
        }
      }
      // the regular printing's price, or the foil one when a card only comes in foil
      final merged = <String, double>{...foil, ...normal};
      if (merged.isEmpty) throw const FormatException('No prices found');
      _market
        ..clear()
        ..addAll(merged);
      updated = DateTime.now();
      final p = await SharedPreferences.getInstance();
      await p.setString('livePriceData', jsonEncode({'t': updated!.toIso8601String(), 'p': _market}));
      return _market.length;
    } finally {
      http.close(force: true);
      busy = false;
    }
  }

  static bool get hasLiveData => _market.isNotEmpty;

  static String get updatedLabel {
    final u = updated;
    if (u == null) return 'never';
    final d = DateTime.now().difference(u);
    if (d.inMinutes < 2) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }
}
