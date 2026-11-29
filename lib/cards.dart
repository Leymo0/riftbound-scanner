import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

/// One printing of a card from assets/cards.json.
class RCard {
  final String code; // Piltover Archive code, e.g. UNL-128, OGN-007a, UNL-230*; '' if none
  final String name;
  final String set;
  final int num;
  final String total;
  final String variant;
  final String rarity;
  final String type;
  final double price;
  final bool champ; // champion unit
  final List<String> domains; // empty = colourless
  final int cost; // -1 = unknown
  final int might; // -1 = unknown / none
  final bool banned;

  const RCard({
    required this.code,
    required this.name,
    required this.set,
    required this.num,
    required this.total,
    required this.variant,
    required this.rarity,
    required this.type,
    required this.price,
    this.champ = false,
    this.domains = const [],
    this.cost = -1,
    this.might = -1,
    this.banned = false,
  });

  /// Rare or better, or a special printing: gets the sparkle on reveal.
  bool get isShiny => rarity == 'Rare' || rarity == 'Epic' || rarity == 'Showcase' || variant.isNotEmpty;

  bool get isPromo => set == 'OPP' || set == 'PR' || set == 'JDG';

  /// Same card regardless of printing (alt art, promo, signature...).
  String get identity => norm(name);

  /// First part of the name, e.g. "ahri" for "Ahri, Alluring".
  String get champName => norm(name.split(',').first);

  /// Key used in the saved list: the code, or set + number when there is no code.
  String get key => code.isNotEmpty ? code : '$set $num';

  String get imageUrl =>
      'https://cdn.piltoverarchive.com/cards/${Uri.encodeComponent(code).replaceAll('%2A', '*')}.webp';
}

/// What one scan found.
class Identification {
  final RCard? card;
  final int confidence; // 0-100
  final String note;
  const Identification(this.card, this.confidence, this.note);
}

String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

int _lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (j) => j);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      final cost = ca == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + cost);
    }
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

/// 0..1 similarity of two already-normalised strings.
double sim(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  return 1 - _lev(a, b) / math.max(a.length, b.length);
}

const Map<String, String> totalToSet = {
  '298': 'OGN',
  '024': 'OGS',
  '221': 'SFD',
  '219': 'UNL',
  '166': 'VEN',
  '167': 'RAD',
  '006': 'VEN', // Vendetta special cards (SP1-SP6)
};
const List<String> setOrder = ['OGN', 'OGS', 'ARC', 'SFD', 'UNL', 'VEN', 'RAD', 'OPP', 'PR', 'JDG'];

class _NameEntry {
  final String full; // normalised full name
  final String first; // normalised part before the comma (champions)
  final List<RCard> cards;
  _NameEntry(this.full, this.first, this.cards);
}

class CardDb {
  final List<RCard> all = [];
  final Map<String, RCard> byCode = {};
  final Map<String, RCard> byKey = {};
  final Map<String, List<RCard>> byIdentity = {};
  final List<_NameEntry> _names = [];

  static Future<CardDb> load() async {
    final db = CardDb();
    final rows = jsonDecode(await rootBundle.loadString('assets/cards.json')) as List<dynamic>;
    final names = <String, _NameEntry>{};
    for (final r in rows) {
      final row = r as List<dynamic>;
      final c = RCard(
        code: row[0] as String,
        name: row[1] as String,
        set: row[2] as String,
        num: (row[3] as num).toInt(),
        total: row[4] as String,
        variant: row[5] as String,
        rarity: row[6] as String,
        type: row[7] as String,
        price: (row[9] as num).toDouble(),
        champ: row.length > 12 && row[12] == 1,
        domains: (row[8] as String).split('/').where((d) => d.isNotEmpty).toList(),
        cost: row.length > 13 ? (row[13] as num).toInt() : -1,
        might: row.length > 14 ? (row[14] as num).toInt() : -1,
        banned: row.length > 15 && row[15] == 1,
      );
      db.all.add(c);
      if (c.code.isNotEmpty) {
        final old = db.byCode[c.code];
        if (old == null || (old.isPromo && !c.isPromo)) db.byCode[c.code] = c;
      }
      final k = c.key;
      final oldK = db.byKey[k];
      if (oldK == null || (oldK.isPromo && !c.isPromo)) db.byKey[k] = c;
      if (c.type == 'Token') continue;
      db.byIdentity.putIfAbsent(c.identity, () => []).add(c);
      final n = norm(c.name);
      final e = names.putIfAbsent(n, () => _NameEntry(n, norm(c.name.split(',').first), []));
      e.cards.add(c);
    }
    db._names.addAll(names.values);
    return db;
  }

  /// Preferred printing for a card identity (standard art, main set, has a code).
  RCard? best(String identity) {
    final l = byIdentity[identity];
    if (l == null || l.isEmpty) return null;
    return _pick(l, '');
  }

  /// Name search for the "add a card" boxes. [types] limits card types (e.g. {'Legend'}).
  List<RCard> search(String q, {Set<String>? types, int limit = 40}) {
    final n = norm(q);
    final out = <RCard>[];
    final seen = <String>{};
    void scan(bool Function(RCard) test) {
      for (final c in all) {
        if (out.length >= limit) return;
        if (c.type == 'Token' || c.code.isEmpty) continue;
        if (types != null && !types.contains(c.type)) continue;
        if (seen.contains(c.key)) continue;
        if (test(c)) {
          seen.add(c.key);
          out.add(c);
        }
      }
    }

    if (n.isEmpty) {
      scan((c) => c.variant.isEmpty && !c.isPromo);
    } else {
      scan((c) => c.identity.startsWith(n) && c.variant.isEmpty && !c.isPromo);
      scan((c) => c.identity.contains(n) && c.variant.isEmpty && !c.isPromo);
      scan((c) => c.identity.contains(n) || c.key.toLowerCase().contains(q.trim().toLowerCase()));
    }
    return out;
  }

  RCard? _lookup(String set, String number, String suffix) {
    if (set.isEmpty) return null;
    String n;
    if (number.startsWith('SP')) {
      n = 'SP${int.parse(number.substring(2))}';
    } else if (number.startsWith('R')) {
      n = 'R${number.substring(1).padLeft(2, '0')}';
    } else {
      n = number.padLeft(3, '0');
    }
    return byCode['$set-$n$suffix'] ?? (suffix.isNotEmpty ? byCode['$set-$n'] : null);
  }

  /// Best printing among cards that share a name.
  RCard _pick(List<RCard> cards, String set) {
    int score(RCard c) =>
        (c.set == set ? 8 : 0) + (c.variant.isEmpty ? 4 : 0) + (c.isPromo ? 0 : 2) + (c.code.isNotEmpty ? 1 : 0);
    final sorted = [...cards]..sort((a, b) => score(b) - score(a));
    return sorted.first;
  }

  /// Identify a card from the text lines the OCR found on one photo.
  Identification identify(List<String> lines) {
    // ---- collector line: "UNL • 128/219", "OGN-007a/298", "VEN SP1/006" ----
    String setLetters = '';
    String number = '', suffix = '', total = '';
    final setRe = RegExp(r'\b(OGN|OGS|SFD|UNL|VEN|RAD)\b');
    final numRe = RegExp(r'((?:SP|R)?\d{1,3})\s*([AB*]?)\s*[/|]\s*(\d{3})');
    for (final raw in lines) {
      final up = raw.toUpperCase();
      final fixed = up.replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1').replaceAll('Ø', '0');
      final m = numRe.firstMatch(up) ?? numRe.firstMatch(fixed);
      if (m == null) continue;
      final t = m.group(3)!;
      final known = totalToSet.containsKey(t);
      if (number.isEmpty || (known && !totalToSet.containsKey(total))) {
        number = m.group(1)!.replaceAll(' ', '');
        suffix = m.group(2)!.toLowerCase();
        total = t;
        final s = setRe.firstMatch(up.replaceAll('0', 'O'));
        if (s != null) setLetters = s.group(1)!;
      }
    }
    if (setLetters.isEmpty) {
      for (final raw in lines) {
        final s = setRe.firstMatch(raw.toUpperCase());
        if (s != null) {
          setLetters = s.group(1)!;
          break;
        }
      }
    }
    final setFromTotal = totalToSet[total] ?? '';
    String set;
    bool setRead;
    if (setLetters.isNotEmpty && (setFromTotal.isEmpty || setFromTotal == setLetters)) {
      set = setLetters;
      setRead = true;
    } else {
      set = setFromTotal.isNotEmpty ? setFromTotal : setLetters;
      setRead = false;
    }
    RCard? codeCard;
    if (number.isNotEmpty && set.isNotEmpty) {
      try {
        codeCard = _lookup(set, number, suffix);
      } catch (_) {
        codeCard = null;
      }
    }

    // ---- name candidates: single lines and pairs of neighbouring lines ----
    final cands = <String>{};
    final wordCands = <String>{}; // single words, only used for champion names
    for (final l in lines) {
      for (final w in l.split(RegExp(r'[^A-Za-z]+'))) {
        if (w.length >= 4) wordCands.add(norm(w));
      }
    }
    final words = lines.where((l) => RegExp(r'[A-Za-z]{3,}').hasMatch(l)).take(30).toList();
    for (var i = 0; i < words.length; i++) {
      final a = norm(words[i]);
      if (a.length >= 3) cands.add(a);
      if (i + 1 < words.length) {
        final ab = norm(words[i] + words[i + 1]);
        if (ab.length >= 4 && ab.length <= 40) cands.add(ab);
      }
    }

    double nameScore(_NameEntry e) {
      var best = 0.0;
      final champ = e.first != e.full;
      for (final c in cands) {
        if ((c.length - e.full.length).abs() <= math.max(3, e.full.length ~/ 3)) {
          best = math.max(best, sim(c, e.full));
        }
        if (champ && (c.length - e.first.length).abs() <= 3) {
          best = math.max(best, 0.88 * sim(c, e.first));
        }
        if (best >= 1) break;
      }
      if (champ && best < 0.88) {
        for (final w in wordCands) {
          if ((w.length - e.first.length).abs() <= 2) best = math.max(best, 0.88 * sim(w, e.first));
        }
      }
      return best;
    }

    _NameEntry? bestName;
    var bestSim = 0.0;
    for (final e in _names) {
      final s = nameScore(e);
      if (s > bestSim) {
        bestSim = s;
        bestName = e;
      }
    }

    int clampPct(num v) => v.round().clamp(0, 100).toInt();
    double over(double s, double from) => ((s - from) / (1 - from)).clamp(0.0, 1.0).toDouble();

    if (codeCard != null) {
      final entry = _names.where((e) => e.full == norm(codeCard!.name)).toList();
      final ns = entry.isEmpty ? 0.0 : nameScore(entry.first);
      if (ns < 0.6 && bestName != null && bestSim >= 0.9 && bestName.full != norm(codeCard.name)) {
        final c = _pick(bestName.cards, set);
        return Identification(c, clampPct(55 + 10 * over(bestSim, 0.9)), 'Name read, number didn\'t match');
      }
      final conf = 60 + (setRead ? 10 : 0) + 30 * over(ns, 0.5);
      return Identification(codeCard, clampPct(conf), ns >= 0.8 ? 'Code and name match' : 'Matched by code');
    }
    if (bestName != null && bestSim >= 0.75) {
      final c = _pick(bestName.cards, set);
      final printings = bestName.cards.map((x) => x.code).where((x) => x.isNotEmpty).toSet().length;
      final conf = 40 + 40 * over(bestSim, 0.5) - (printings > 1 ? 10 : 0);
      return Identification(c, clampPct(conf), 'Matched by name only');
    }
    return const Identification(null, 0, 'Not recognised');
  }
}
