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
  final String tcg; // TCGplayer product id ('' if unknown)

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
    this.tcg = '',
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

/// The four versions a deck can put in order.
enum Art { base, alt, over, signed }

const Map<Art, String> artNames = {
  Art.base: 'Base card',
  Art.alt: 'Alt art',
  Art.over: 'Overnumbered',
  Art.signed: 'Ultimate / Signed',
};

/// Which version a printing counts as. Promos with the normal picture count as base cards.
Art artOf(RCard? c) {
  final v = (c?.variant ?? '').toLowerCase();
  if (v.contains('signature') || v.contains('ultimate')) return Art.signed;
  if (v.contains('overnumbered')) return Art.over;
  if (v.contains('alternate') || v.contains('special') || v.contains('full art')) return Art.alt;
  return Art.base;
}

/// What one scan found.
class Identification {
  final RCard? card;
  final int confidence; // 0-100
  final String note;
  final List<RCard> alts; // up to 2 runner-ups: other printings when sure of the card, else close cards
  const Identification(this.card, this.confidence, this.note, {this.alts = const []});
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
  final String title; // normalised part after the comma ('' if none)
  final List<RCard> cards;
  _NameEntry(this.full, this.first, this.title, this.cards);
  bool get isLegend => cards.any((c) => c.type == 'Legend');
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
        tcg: row.length > 16 ? '${row[16]}' : '',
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
      final comma = c.name.indexOf(',');
      final e = names.putIfAbsent(
          n, () => _NameEntry(n, norm(c.name.split(',').first), comma < 0 ? '' : norm(c.name.substring(comma + 1)), []));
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

  /// Best matches while someone is still typing: one per card, closest first. Forgives small typos.
  /// A code (e.g. "OGN-066a") finds that exact printing.
  List<RCard> suggest(String q, {Set<String>? types, int limit = 5}) {
    final n = norm(q);
    if (n.length < 2) return const [];
    bool ok(RCard c) => c.type != 'Token' && c.code.isNotEmpty && (types == null || types.contains(c.type));
    final raw = q.trim().toLowerCase();
    if (RegExp(r'^[a-z]{3}[- ]?(r|sp)?\d').hasMatch(raw)) {
      final want = raw.replaceAll(RegExp(r'[- ]'), '');
      final hits = byCode.values.where((c) => ok(c) && c.code.toLowerCase().replaceAll('-', '').startsWith(want)).toList()
        ..sort((a, b) => a.code.compareTo(b.code));
      if (hits.isNotEmpty) return hits.take(limit).toList();
    }
    final scored = <(double, String, RCard)>[];
    byIdentity.forEach((ident, cards) {
      final l = cards.where(ok).toList();
      if (l.isEmpty) return;
      final c = _pick(l, '');
      double? s;
      if (ident == n) {
        s = 0;
      } else if (ident.startsWith(n)) {
        s = 1;
      } else if (_wordStart(c.name, n)) {
        s = 2;
      } else if (ident.contains(n)) {
        s = 3;
      } else if (n.length >= 4) {
        // typo: compare with the same length of each word start
        var best = 0.0;
        for (final w in _tails(c.name)) {
          final len = math.min(w.length, n.length);
          if (len < 3) continue;
          best = math.max(best, sim(n, w.substring(0, len)));
        }
        if (best >= 0.7) s = 5 - best;
      }
      if (s != null) scored.add((s, c.name, c));
    });
    scored.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final x in scored.take(limit)) x.$3];
  }

  /// The name from each word on: "Ahri, Alluring" -> ahrialluring, alluring.
  static Iterable<String> _tails(String name) {
    final w = name.split(RegExp(r'[\s,-]+')).where((x) => norm(x).isNotEmpty).toList();
    return [for (var i = 0; i < w.length; i++) norm(w.sublist(i).join())];
  }

  static bool _wordStart(String name, String n) => _tails(name).any((t) => t.startsWith(n));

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
  /// [types] limits the answer to those card types (e.g. {'Legend'} on the deck scanner's Legend step).
  Identification identify(List<String> lines, {Set<String>? types}) {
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
    if (codeCard != null && types != null && !types.contains(codeCard.type)) codeCard = null;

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

    // Legends and champion units share the champion's name ("Jinx" on Jinx, Loose Cannon and on
    // Jinx, Rebel), so the champion name alone must never decide between them: the part after the
    // comma (the title) does. The title is often printed apart from the big name tag, so it is
    // matched on its own too.
    final saysLegend = lines.any((l) => RegExp(r'\bLEGEND\b', caseSensitive: false).hasMatch(l));
    final firstSeen = <String, double>{}; // champion name -> best match among single words/lines
    double firstScore(String first) => firstSeen.putIfAbsent(first, () {
          var b = 0.0;
          for (final w in {...wordCands, ...cands}) {
            if ((w.length - first.length).abs() <= 2) b = math.max(b, sim(w, first));
          }
          return b;
        });

    double nameScore(_NameEntry e) {
      var best = 0.0;
      final champ = e.first != e.full;
      for (final c in cands) {
        if ((c.length - e.full.length).abs() <= math.max(3, e.full.length ~/ 3)) {
          best = math.max(best, sim(c, e.full));
        }
        if (champ && e.title.length >= 4 && (c.length - e.title.length).abs() <= math.max(2, e.title.length ~/ 4)) {
          // title read on its own line: nearly as good as the full name when the champion name is there too
          final t = sim(c, e.title);
          if (t >= 0.8) best = math.max(best, t * (firstScore(e.first) >= 0.8 ? 0.97 : 0.9));
        }
        if (champ && (c.length - e.first.length).abs() <= 3) {
          best = math.max(best, 0.8 * sim(c, e.first)); // champion name only: weak on purpose
        }
        if (best >= 1) break;
      }
      if (champ && best < 0.8) {
        for (final w in wordCands) {
          if ((w.length - e.first.length).abs() <= 2) best = math.max(best, 0.8 * sim(w, e.first));
        }
      }
      if (saysLegend && e.isLegend && best > 0) best = math.min(1.0, best + 0.03);
      return best;
    }

    bool okType(RCard c) => types?.contains(c.type) ?? true;
    bool allowed(_NameEntry e) => e.cards.any(okType);

    _NameEntry? bestName;
    var bestSim = 0.0;
    var tie = false; // several cards scored the same (e.g. only "Jinx" was read)
    final scored = <(_NameEntry, double)>[];
    for (final e in _names) {
      if (!allowed(e)) continue;
      final s = nameScore(e);
      if (s >= 0.6) scored.add((e, s));
      if (s > bestSim + 0.005) {
        bestSim = s;
        bestName = e;
        tie = false;
      } else if (bestName != null && (s - bestSim).abs() <= 0.005 && s > 0) {
        tie = true;
      }
    }

    RCard pickIn(_NameEntry e) => _pick(e.cards.where(okType).toList(), set);
    scored.sort((a, b) => b.$2.compareTo(a.$2));

    /// Other printings of [c]: when [c] is the regular one, alt art first, then overnumbered, signature, promos.
    List<RCard> printingsOf(RCard c) {
      final seen = <String>{c.key};
      final out = <RCard>[];
      for (final x in byIdentity[c.identity] ?? const <RCard>[]) {
        final k = byKey[x.key] ?? x;
        if (k.code.isEmpty || !okType(k) || !seen.add(k.key)) continue;
        out.add(k);
      }
      int rank(RCard x) {
        if (x.variant.isEmpty && !x.isPromo) return c.variant.isEmpty ? 5 : -1; // the regular one, if c is a variant
        if (x.variant == 'Alternate Art') return 0;
        if (x.variant == 'Overnumbered') return 1;
        if (x.variant == 'Signature') return 2;
        return x.isPromo ? 4 : 3;
      }
      out.sort((a, b) => rank(a) - rank(b));
      return out;
    }

    /// The next-best different cards by name.
    List<RCard> closeCards(RCard? not) => [
          for (final (e, _) in scored)
            if (not == null || e.full != norm(not.name)) pickIn(e)
        ];

    /// Up to 2 runner-ups for [c]. [sure] = the card itself is certain, so offer its other printings.
    List<RCard> altsFor(RCard c, bool sure, [List<RCard> first = const []]) {
      final pool = sure ? [...first, ...printingsOf(c)] : [...first, ...closeCards(c), ...printingsOf(c)];
      final seen = <String>{c.key};
      return [
        for (final x in pool)
          if (seen.add(x.key)) x
      ].take(2).toList();
    }

    int clampPct(num v) => v.round().clamp(0, 100).toInt();
    double over(double s, double from) => ((s - from) / (1 - from)).clamp(0.0, 1.0).toDouble();

    if (codeCard != null) {
      final entry = _names.where((e) => e.full == norm(codeCard!.name)).toList();
      final ns = entry.isEmpty ? 0.0 : nameScore(entry.first);
      // Only let the name overrule the printed number when it's a different champion/card altogether:
      // a legend and its own champion units share a name tag, and the number tells them apart.
      final sameChamp = bestName != null && entry.isNotEmpty && bestName.first == entry.first.first;
      if (ns < 0.6 && bestName != null && bestSim >= 0.9 && !tie && !sameChamp && bestName.full != norm(codeCard.name)) {
        final c = pickIn(bestName);
        return Identification(c, clampPct(55 + 10 * over(bestSim, 0.9)), 'Name read, number didn\'t match',
            alts: altsFor(c, false, [codeCard]));
      }
      final conf = 60 + (setRead ? 10 : 0) + 30 * over(ns, 0.5);
      return Identification(codeCard, clampPct(conf), ns >= 0.8 ? 'Code and name match' : 'Matched by code',
          alts: altsFor(codeCard, ns >= 0.8 || setRead));
    }
    if (bestName != null && bestSim >= 0.75) {
      final c = pickIn(bestName);
      final printings = bestName.cards.map((x) => x.code).where((x) => x.isNotEmpty).toSet().length;
      var conf = 40 + 40 * over(bestSim, 0.5) - (printings > 1 ? 10 : 0);
      if (tie) conf = math.min(conf, 45); // only the champion name was read: could be any of its cards
      return Identification(c, clampPct(conf), tie ? 'Only the champion name was read' : 'Matched by name only',
          alts: altsFor(c, !tie && bestSim >= 0.95));
    }
    return const Identification(null, 0, 'Not recognised');
  }
}
