import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cards.dart';
import 'pacode.dart';
import 'prices.dart';

String newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

Map<String, int> _counts(dynamic j) =>
    j == null ? <String, int>{} : (j as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));

List<String> _strings(dynamic j) => j == null ? <String>[] : (j as List).map((e) => e as String).toList();

int sumCounts(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

void bump(Map<String, int> m, String key, int n) {
  final v = (m[key] ?? 0) + n;
  if (v <= 0) {
    m.remove(key);
  } else {
    m[key] = v;
  }
}

/* ---------------- bulks and decks ---------------- */

class Bulk {
  final String id;
  String name;
  final Map<String, int> cards; // printing key -> copies
  final Map<String, int> added = {}; // printing key -> last time copies were added (ms)
  final Set<String> fresh = {}; // printing keys marked NEW until seen
  Bulk(this.id, this.name, [Map<String, int>? c]) : cards = c ?? {};
  int get total => sumCounts(cards);
  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'cards': cards, 'added': added, 'fresh': fresh.toList()};
  factory Bulk.fromJson(Map<String, dynamic> j) {
    final b = Bulk(j['id'] as String, j['name'] as String, _counts(j['cards']));
    b.added.addAll(_counts(j['added']));
    b.fresh.addAll(_strings(j['fresh']));
    return b;
  }
}

/// One line in the activity history.
class Activity {
  final int t; // ms since epoch
  final String kind; // added, removed, traded, sold, pack, rescan
  final String bulk; // bulk name at the time
  final String key; // printing key
  final int n; // copies (negative = taken out)
  Activity(this.t, this.kind, this.bulk, this.key, this.n);
  Map<String, dynamic> toJson() => {'t': t, 'k': kind, 'b': bulk, 'c': key, 'n': n};
  factory Activity.fromJson(Map<String, dynamic> j) =>
      Activity((j['t'] as num).toInt(), j['k'] as String, j['b'] as String, j['c'] as String, (j['n'] as num).toInt());
}

/// Cards read from pasted text (deck code or card list).
class ImportResult {
  final Map<String, int> cards = {}; // printing key -> copies
  final List<String> unmatched = [];
  bool fromCode = false;
}

/// What a bulk rescan found, by printing key.
class BulkDiff {
  final Map<String, int> missing = {}; // in the bulk but not scanned
  final Map<String, int> extra = {}; // scanned but not in the bulk
  bool get same => missing.isEmpty && extra.isEmpty;
}

enum Slot { legend, main, battlefield, rune, side, neeko }

const slotTitles = {
  Slot.legend: 'Legend',
  Slot.main: 'Main deck',
  Slot.battlefield: 'Battlefields',
  Slot.rune: 'Runes',
  Slot.side: 'Sideboard',
  Slot.neeko: 'Neeko legends',
};

class Deck {
  final String id;
  String name;
  String? legend;
  String? champion;
  final Map<String, int> main;
  final List<String> battlefields;
  final Map<String, int> runes;
  final Map<String, int> side;
  final List<String> neeko; // extra legends (max 3)
  final List<String> sources; // bulk ids, in priority order
  bool allowShared; // may use copies other decks already use
  final List<Art> artOrder; // which version of a card to take first; always holds all four

  Deck(this.id, this.name,
      {this.legend,
      this.champion,
      Map<String, int>? main,
      List<String>? battlefields,
      Map<String, int>? runes,
      Map<String, int>? side,
      List<String>? neeko,
      List<String>? sources,
      List<Art>? artOrder,
      this.allowShared = true})
      : main = main ?? {},
        battlefields = battlefields ?? [],
        runes = runes ?? {},
        side = side ?? {},
        neeko = neeko ?? [],
        sources = sources ?? [],
        artOrder = _fullOrder(artOrder);

  static List<Art> _fullOrder(List<Art>? l) => {...?l, ...Art.values}.toList();

  void setArtOrder(List<Art> l) {
    final full = _fullOrder(l);
    artOrder
      ..clear()
      ..addAll(full);
  }

  int get mainCount => sumCounts(main);
  int get sideCount => sumCounts(side);
  int get runeCount => sumCounts(runes);

  /// All printing keys in the deck with their counts (champion is part of main).
  Map<String, int> allCards() {
    final m = <String, int>{};
    if (legend != null) bump(m, legend!, 1);
    main.forEach((k, v) => bump(m, k, v));
    for (final b in battlefields) {
      bump(m, b, 1);
    }
    runes.forEach((k, v) => bump(m, k, v));
    side.forEach((k, v) => bump(m, k, v));
    for (final n in neeko) {
      bump(m, n, 1);
    }
    return m;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'legend': legend,
        'champion': champion,
        'main': main,
        'battlefields': battlefields,
        'runes': runes,
        'side': side,
        'neeko': neeko,
        'sources': sources,
        'shared': allowShared,
        'art': [for (final a in artOrder) a.name],
      };

  factory Deck.fromJson(Map<String, dynamic> j) => Deck(j['id'] as String, j['name'] as String,
      legend: j['legend'] as String?,
      champion: j['champion'] as String?,
      main: _counts(j['main']),
      battlefields: _strings(j['battlefields']),
      runes: _counts(j['runes']),
      side: _counts(j['side']),
      neeko: _strings(j['neeko']),
      sources: _strings(j['sources']),
      artOrder: [
        for (final n in _strings(j['art']))
          for (final a in Art.values)
            if (a.name == n) a
      ],
      allowShared: j['shared'] as bool? ?? true);
}

/* ---------------- analysis results ---------------- */

class _Copy {
  final String key;
  final Art art;
  final Set<String> decks = {};
  _Copy(this.key, this.art);
}

/// How the copies of one printing inside one bulk are used.
class Use {
  int copies = 0;
  int used = 0;
  int shared = 0;
  final Map<String, int> decks = {}; // deck id -> copies of this printing it uses
}

class DeckReport {
  final Map<String, int> need = {}; // identity -> copies needed
  final Map<String, int> alloc = {}; // identity -> copies found in source bulks
  final Map<String, Map<String, int>> picks = {}; // "slot|key" -> printing key -> copies taken from your bulks
  final Map<Art, int> artCount = {}; // version -> copies the deck takes
  final Map<String, Set<String>> sharedWith = {}; // identity -> other deck ids sharing its copies
  final Map<String, String> illegal = {}; // "slot|key" -> reason
  final List<String> illegalReasons = []; // deck-level legality problems
  final List<String> issues = []; // orange: incomplete etc.
  int ownedMainLegend = 0;
  int ownedSide = 0;

  int missingOf(String identity) => (need[identity] ?? 0) - (alloc[identity] ?? 0);
  int get missingTotal => need.keys.fold(0, (a, k) => a + missingOf(k));
  bool get isIllegal => illegal.isNotEmpty || illegalReasons.isNotEmpty;
  double get progress => (ownedMainLegend / 41).clamp(0.0, 1.0);
  bool get isBlue => ownedMainLegend >= 41 && ownedSide >= 3;
}

class FillEvent {
  final String deckName;
  final String cardName;
  FillEvent(this.deckName, this.cardName);
}

/* ---------------- rules ---------------- */

const bannedNames = [
  'Called Shot',
  'Draven, Vanquisher',
  'Fight or Flight',
  'Scrapheap',
  'Stealthy Pursuer',
  'Riven, Broken Blade',
  "Zhonya's Hourglass",
  'Stellacorn Herder',
  'Nocturne, Horrifying',
  'Rhasa the Sunderer',
  'Brynhir Thundersong',
  'Dazzling Aurora',
  'Baited Hook',
  "The Arena's Greatest",
  "Aspirant's Climb",
  'The Dreaming Tree',
  'Obelisk of Power',
  "Reaver's Row",
  "Emperor's Dais",
  'Star Spring',
];

final Set<String> _banned = bannedNames.map(norm).toSet();

/// Neeko (the unit) lets a deck bring up to 3 extra legends.
bool isNeeko(RCard? c) => c != null && c.type == 'Unit' && c.champName == 'neeko';

const _mainTypes = {'Unit', 'Spell', 'Gear'};

/* ---------------- app state ---------------- */

class AppState extends ChangeNotifier {
  final CardDb db;
  AppState(this.db);

  final List<Bulk> bulks = [];
  final List<Deck> decks = [];
  final Map<String, Map<String, Use>> use = {}; // bulk id -> printing key -> use
  final Map<String, DeckReport> reports = {};
  String? scanBulk; // bulk the scan tray adds to
  bool sound = true;
  final List<Activity> activity = []; // newest last

  final StreamController<FillEvent> _fills = StreamController<FillEvent>.broadcast();
  Stream<FillEvent> get fills => _fills.stream;

  SharedPreferences? _prefs;

  RCard? card(String key) => db.byKey[key];
  String identityOf(String key) => db.byKey[key]?.identity ?? key.toLowerCase();
  String nameOf(String key) => db.byKey[key]?.name ?? key;
  Bulk? bulk(String id) {
    for (final b in bulks) {
      if (b.id == id) return b;
    }
    return null;
  }

  Deck? deck(String id) {
    for (final d in decks) {
      if (d.id == id) return d;
    }
    return null;
  }

  int get totalCards => bulks.fold(0, (a, b) => a + b.total);

  /* ----- storage ----- */

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString('v2');
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        for (final b in (j['bulks'] as List? ?? [])) {
          bulks.add(Bulk.fromJson(b as Map<String, dynamic>));
        }
        for (final d in (j['decks'] as List? ?? [])) {
          decks.add(Deck.fromJson(d as Map<String, dynamic>));
        }
        scanBulk = j['scanBulk'] as String?;
        sound = j['sound'] as bool? ?? true;
        for (final a in (j['activity'] as List? ?? [])) {
          activity.add(Activity.fromJson(a as Map<String, dynamic>));
        }
      } catch (_) {}
    } else {
      // first run of v2: bring over the v1 list
      final old = _prefs!.getString('counts');
      final b = Bulk(newId(), 'My bulk');
      if (old != null) {
        try {
          b.cards.addAll(_counts(jsonDecode(old)));
        } catch (_) {}
      }
      bulks.add(b);
    }
    if (bulks.isEmpty) bulks.add(Bulk(newId(), 'My bulk'));
    if (scanBulk == null || bulk(scanBulk!) == null) scanBulk = bulks.first.id;
    _recompute(false);
    _save();
  }

  void _save() {
    _prefs?.setString(
        'v2',
        jsonEncode({
          'bulks': bulks.map((b) => b.toJson()).toList(),
          'decks': decks.map((d) => d.toJson()).toList(),
          'scanBulk': scanBulk,
          'sound': sound,
          'activity': activity.map((a) => a.toJson()).toList(),
        }));
  }

  /// Call after any change. [announce] shows "Filled to ..." for newly covered cards.
  void changed({bool announce = false}) {
    _recompute(announce);
    _save();
    notifyListeners();
  }

  /* ----- bulk actions ----- */

  Bulk addBulk(String name) {
    final b = Bulk(newId(), name);
    bulks.add(b);
    changed();
    return b;
  }

  void renameBulk(Bulk b, String name) {
    b.name = name;
    changed();
  }

  void deleteBulk(Bulk b) {
    bulks.remove(b);
    for (final d in decks) {
      d.sources.remove(b.id);
    }
    if (bulks.isEmpty) bulks.add(Bulk(newId(), 'My bulk'));
    if (scanBulk == b.id) scanBulk = bulks.first.id;
    changed();
  }

  void _log(String kind, Bulk b, String key, int n) {
    activity.add(Activity(DateTime.now().millisecondsSinceEpoch, kind, b.name, key, n));
    if (activity.length > 3000) activity.removeRange(0, activity.length - 3000);
  }

  int get freshCount => bulks.fold(0, (a, b) => a + b.fresh.length);

  void addToBulk(Bulk b, Map<String, int> cards, {String kind = 'added'}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    cards.forEach((k, v) {
      bump(b.cards, k, v);
      b.added[k] = now;
      b.fresh.add(k);
      _log(kind, b, k, v);
    });
    changed(announce: true);
  }

  void setCount(Bulk b, String key, int n, {String reason = 'removed'}) {
    final cur = b.cards[key] ?? 0;
    if (n == cur) return;
    if (n <= 0) {
      b.cards.remove(key);
      b.added.remove(key);
      b.fresh.remove(key);
    } else {
      b.cards[key] = n;
      if (n > cur) b.added[key] = DateTime.now().millisecondsSinceEpoch;
    }
    _log(n > cur ? 'added' : reason, b, key, n - cur);
    changed(announce: true);
  }

  /// Clears NEW markers the user has now seen.
  void markSeen(Map<String, Set<String>> seen) {
    var any = false;
    seen.forEach((bulkId, keys) {
      final b = bulk(bulkId);
      if (b == null) return;
      final before = b.fresh.length;
      b.fresh.removeAll(keys);
      any = any || b.fresh.length != before;
    });
    if (any) changed();
  }

  BulkDiff diffBulk(Bulk b, Map<String, int> scanned) {
    final d = BulkDiff();
    for (final k in {...b.cards.keys, ...scanned.keys}) {
      final delta = (scanned[k] ?? 0) - (b.cards[k] ?? 0);
      if (delta > 0) d.extra[k] = delta;
      if (delta < 0) d.missing[k] = -delta;
    }
    return d;
  }

  /// Replaces a bulk's contents with what a rescan found.
  void replaceBulk(Bulk b, Map<String, int> scanned) {
    final d = diffBulk(b, scanned);
    final now = DateTime.now().millisecondsSinceEpoch;
    d.missing.forEach((k, n) => _log('rescan', b, k, -n));
    d.extra.forEach((k, n) {
      _log('rescan', b, k, n);
      b.added[k] = now;
      b.fresh.add(k);
    });
    b.cards
      ..clear()
      ..addAll(scanned);
    b.added.removeWhere((k, _) => !b.cards.containsKey(k));
    b.fresh.removeWhere((k) => !b.cards.containsKey(k));
    changed(announce: true);
  }

  /// Decks that would lose a copy if one copy of [key] were removed from [b].
  List<Deck> decksHurtByRemoving(Bulk b, String key) {
    final u = use[b.id]?[key];
    if (u == null || u.used < u.copies) return [];
    return u.decks.keys.map(deck).whereType<Deck>().toList();
  }

  /* ----- deck actions ----- */

  void addDeck(Deck d) {
    decks.add(d);
    changed();
  }

  void deleteDeck(Deck d) {
    decks.remove(d);
    changed();
  }

  /* ----- import ----- */

  static final RegExp _codeInText = RegExp(r'\b([A-Z]{3})-((?:R|SP)?\d{1,3})([a-z*]?)(?![A-Za-z0-9])');
  static final RegExp _setNumber = RegExp(r'\(?\b(OGN|OGS|ARC|SFD|UNL|VEN|RAD)\b\)?.*?\b((?:R|SP)?\d{1,3})\s*/\s*\d{3}');

  RCard? _byCode(String set, String num, String suffix) {
    var n = num;
    if (RegExp(r'^\d+$').hasMatch(n)) n = n.padLeft(3, '0');
    if (n.startsWith('R') && n.length == 2) n = 'R0${n.substring(1)}';
    return db.byCode['$set-$n$suffix'] ?? db.byCode['$set-$n'];
  }

  RCard? _byName(String raw) {
    var name = raw
        .replaceAll(RegExp(r'\[.*?\]|\(.*?\)'), ' ') // [Set] (SET)
        .replaceAll(RegExp(r'\b\d{1,3}\s*/\s*\d{3}\b'), ' ') // 005/167
        .replaceAll(RegExp(r'\b(foil|holo|near mint|nm|lp|mp|english|en)\b', caseSensitive: false), ' ')
        .trim();
    final exact = db.best(norm(name));
    if (exact != null) return exact;
    // "Name - Set Name" (TCGplayer): drop the last " - " part and retry
    final dash = name.lastIndexOf(' - ');
    if (dash > 0) {
      final c = db.best(norm(name.substring(0, dash)));
      if (c != null) return c;
    }
    final found = db.search(name, limit: 1);
    return found.isEmpty ? null : found.first;
  }

  /// Reads a Piltover Archive code, a TCGplayer list or a plain card list.
  ImportResult parseImport(String text) {
    final r = ImportResult();
    final t = text.trim();
    if (t.isEmpty) return r;
    // A deck/collection code: one token of base32 letters.
    if (RegExp(r'^[A-Z2-7]{8,}$').hasMatch(t.replaceAll(RegExp(r'\s'), ''))) {
      try {
        final dc = decodeDeck(t);
        r.fromCode = true;
        void add(String code, int n) {
          final c = db.byCode[code];
          if (c == null) {
            r.unmatched.add(code);
          } else {
            bump(r.cards, c.key, n);
          }
        }
        dc.main.forEach(add);
        dc.side.forEach(add);
        for (final l in dc.legends) {
          add(l, 1);
        }
        return r;
      } catch (_) {
        // not a code after all: fall through to list parsing
      }
    }
    for (var line in t.split(RegExp(r'[\r\n]+'))) {
      line = line.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('//')) continue;
      if (RegExp(r'^(main|maindeck|sideboard|side ?board|side|legends?|battlefields?|runes?|champions?|chosen champion|deck|total)( deck| cards)?\s*(:|\(\d+\))?\s*:?$',
              caseSensitive: false)
          .hasMatch(line)) {
        continue; // section headers
      }
      var qty = 1;
      var rest = line;
      final front = RegExp(r'^(\d+)\s*[xX]?\s+(.+)$').firstMatch(line);
      final back = RegExp(r'^(.+?)\s+[xX]\s*(\d+)$').firstMatch(line);
      if (front != null) {
        qty = int.parse(front.group(1)!);
        rest = front.group(2)!;
      } else if (back != null) {
        rest = back.group(1)!;
        qty = int.parse(back.group(2)!);
      }
      if (qty <= 0) continue;
      RCard? c;
      final code = _codeInText.firstMatch(rest);
      if (code != null) c = _byCode(code.group(1)!, code.group(2)!, code.group(3)!);
      if (c == null) {
        final sn = _setNumber.firstMatch(rest);
        if (sn != null) c = _byCode(sn.group(1)!, sn.group(2)!, '');
      }
      c ??= _byName(rest);
      if (c == null) {
        r.unmatched.add(line);
      } else {
        bump(r.cards, c.key, qty);
      }
    }
    return r;
  }

  /* ----- prices ----- */

  /// Market value of a set of printings (unpriced cards count as 0).
  double valueOf(Map<String, int> cards) {
    var t = 0.0;
    cards.forEach((k, n) {
      final p = Prices.of(card(k));
      if (p > 0) t += p * n;
    });
    return t;
  }

  /// Copies with no known price in [cards].
  int unpricedIn(Map<String, int> cards) {
    var u = 0;
    cards.forEach((k, n) {
      if (Prices.of(card(k)) <= 0) u += n;
    });
    return u;
  }

  /// Cheapest price of any printing of a card identity.
  double cheapestOf(String identity) => Prices.cheapest(db.byIdentity[identity] ?? const []);

  /// The cards a deck still needs, identity -> copies.
  Map<String, int> missingOf(Deck d) {
    final r = reports[d.id];
    final m = <String, int>{};
    if (r == null) return m;
    for (final ident in r.need.keys) {
      final n = r.missingOf(ident);
      if (n > 0) m[ident] = n;
    }
    return m;
  }

  /// What buying the missing cards would cost at the cheapest printing.
  double missingCost(Deck d) {
    var t = 0.0;
    missingOf(d).forEach((ident, n) {
      final p = cheapestOf(ident);
      if (p > 0) t += p * n;
    });
    return t;
  }

  /* ----- codes ----- */

  /// Decklist text with sections (Piltover Archive "Export as text" style), which Rift Atlas and most
  /// other Riftbound sites read.
  String deckText(Deck d) {
    final out = StringBuffer();
    void section(String title, Map<String, int> m) {
      if (m.isEmpty) return;
      final byName = <String, int>{};
      m.forEach((k, v) => bump(byName, nameOf(k), v));
      final names = byName.keys.toList()..sort();
      if (out.isNotEmpty) out.writeln();
      out.writeln('$title:');
      for (final n in names) {
        out.writeln('${byName[n]} $n');
      }
    }

    final main = Map<String, int>.of(d.main);
    if (d.champion != null && (main[d.champion!] ?? 0) > 0) bump(main, d.champion!, -1);
    section('Legend', {if (d.legend != null) d.legend!: 1, for (final n in d.neeko) n: 1});
    section('Champion', {if (d.champion != null) d.champion!: 1});
    section('MainDeck', main);
    section('Battlefields', {for (final b in d.battlefields) b: 1});
    section('Runes', d.runes);
    section('Sideboard', d.side);
    return out.toString().trimRight();
  }

  String deckCode(Deck d) {
    final main = <String, int>{};
    if (d.legend != null) bump(main, d.legend!, 1);
    d.main.forEach((k, v) => bump(main, k, v));
    for (final b in d.battlefields) {
      bump(main, b, 1);
    }
    d.runes.forEach((k, v) => bump(main, k, v));
    return encodeDeck(main, side: d.side, champion: d.champion, legends: d.neeko);
  }

  /// Builds a deck from a Piltover Archive code. Returns null and an error if it fails.
  (Deck?, String?) deckFromCode(String code, String name) {
    DeckCode dc;
    try {
      dc = decodeDeck(code);
    } on FormatException catch (e) {
      return (null, e.message);
    } catch (_) {
      return (null, 'That doesn\'t look like a Piltover Archive deck code');
    }
    final d = Deck(newId(), name);
    final unknown = <String>[];
    dc.main.forEach((code, n) {
      final c = db.byCode[code];
      if (c == null) {
        unknown.add(code);
        return;
      }
      for (var i = 0; i < n; i++) {
        placeCard(d, c, Slot.main);
      }
    });
    dc.side.forEach((code, n) {
      final c = db.byCode[code];
      if (c == null) {
        unknown.add(code);
        return;
      }
      bump(d.side, c.key, n);
    });
    for (final l in dc.legends) {
      final c = db.byCode[l];
      if (c != null && d.neeko.length < 3) d.neeko.add(c.key);
    }
    if (dc.champion != null) {
      final c = db.byCode[dc.champion!];
      if (c != null) {
        d.champion = c.key;
        if (!d.main.containsKey(c.key)) bump(d.main, c.key, 1);
      }
    }
    return (d, unknown.isEmpty ? null : 'Unknown cards skipped: ${unknown.join(', ')}');
  }

  /// Puts a card where it belongs: legends, battlefields and runes go to their own slots;
  /// everything else goes to [fallback] (main or sideboard). Returns the slot used, or null if full.
  Slot? placeCard(Deck d, RCard c, Slot fallback) {
    switch (c.type) {
      case 'Legend':
        if (d.legend == null) {
          d.legend = c.key;
          return Slot.legend;
        }
        if (hasNeeko(d) && d.neeko.length < 3) {
          d.neeko.add(c.key);
          return Slot.neeko;
        }
        return null;
      case 'Battlefield':
        d.battlefields.add(c.key);
        return Slot.battlefield;
      case 'Rune':
        bump(d.runes, c.key, 1);
        return Slot.rune;
      default:
        if (fallback == Slot.side) {
          bump(d.side, c.key, 1);
          return Slot.side;
        }
        bump(d.main, c.key, 1);
        return Slot.main;
    }
  }

  bool hasNeeko(Deck d) => d.main.keys.any((k) => isNeeko(card(k))) || d.side.keys.any((k) => isNeeko(card(k)));

  /// Champion units in the main deck that can be the chosen champion.
  List<String> championOptions(Deck d) {
    final legendChamp = d.legend == null ? null : card(d.legend!)?.champName;
    return d.main.keys.where((k) {
      final c = card(k);
      if (c == null || !c.champ || c.type != 'Unit') return false;
      return legendChamp == null || c.champName == legendChamp;
    }).toList();
  }

  /* ----- the engine ----- */

  Map<String, int> _needs(Deck d) {
    final m = <String, int>{};
    d.allCards().forEach((k, v) => bump(m, identityOf(k), v));
    return m;
  }

  void _recompute(bool announce) {
    final before = {for (final d in decks) d.id: reports[d.id]};
    use.clear();
    reports.clear();

    // every physical copy, grouped by bulk and card identity
    final copies = <String, Map<String, List<_Copy>>>{};
    for (final b in bulks) {
      final m = <String, List<_Copy>>{};
      // regular cards before promos, then by code
      final keys = b.cards.keys.toList()
        ..sort((x, y) {
          final p = ((card(x)?.isPromo ?? false) ? 1 : 0) - ((card(y)?.isPromo ?? false) ? 1 : 0);
          return p != 0 ? p : x.compareTo(y);
        });
      for (final k in keys) {
        final l = m.putIfAbsent(identityOf(k), () => []);
        for (var i = 0; i < b.cards[k]!; i++) {
          l.add(_Copy(k, artOf(card(k))));
        }
      }
      copies[b.id] = m;
    }

    // allocate: free copies first, then share copies other decks already use. Within each, the deck's
    // version order decides (e.g. base before alt art), then the bulk order.
    for (final d in decks) {
      final r = DeckReport();
      reports[d.id] = r;
      final srcs = d.sources.where((s) => copies.containsKey(s)).toList();
      final taken = <String, List<_Copy>>{};
      _needs(d).forEach((ident, n) {
        r.need[ident] = n;
        final got = taken[ident] = <_Copy>[];
        for (var pass = 0; pass < (d.allowShared ? 2 : 1); pass++) {
          for (final art in d.artOrder) {
            for (final s in srcs) {
              for (final c in copies[s]![ident] ?? const <_Copy>[]) {
                if (got.length >= n) break;
                if (c.art != art) continue;
                final ok = pass == 0 ? c.decks.isEmpty : !c.decks.contains(d.id);
                if (ok) {
                  c.decks.add(d.id);
                  got.add(c);
                }
              }
            }
          }
        }
        r.alloc[ident] = got.length;
        for (final c in got) {
          r.artCount[c.art] = (r.artCount[c.art] ?? 0) + 1;
        }
        // the version that comes first in the order goes to the main deck first
        got.sort((a, b) => d.artOrder.indexOf(a.art) - d.artOrder.indexOf(b.art));
      });

      // which printings each line of the deck ends up with
      void line(Slot slot, String key, int n) {
        final left = taken[identityOf(key)];
        if (left == null) return;
        final m = r.picks.putIfAbsent('${slot.name}|$key', () => {});
        for (var i = 0; i < n && left.isNotEmpty; i++) {
          bump(m, left.removeAt(0).key, 1);
        }
      }

      if (d.legend != null) line(Slot.legend, d.legend!, 1);
      d.main.forEach((k, v) => line(Slot.main, k, v));
      for (final k in d.battlefields) {
        line(Slot.battlefield, k, 1);
      }
      d.runes.forEach((k, v) => line(Slot.rune, k, v));
      d.side.forEach((k, v) => line(Slot.side, k, v));
      for (final k in d.neeko) {
        line(Slot.neeko, k, 1);
      }
    }

    // per-printing use, and who shares with whom
    copies.forEach((bulkId, m) {
      final u = <String, Use>{};
      m.forEach((ident, list) {
        for (final c in list) {
          final x = u.putIfAbsent(c.key, () => Use());
          x.copies++;
          if (c.decks.isNotEmpty) x.used++;
          if (c.decks.length >= 2) x.shared++;
          for (final dk in c.decks) {
            bump(x.decks, dk, 1);
            if (c.decks.length >= 2) {
              reports[dk]?.sharedWith.putIfAbsent(ident, () => <String>{}).addAll(c.decks.where((o) => o != dk));
            }
          }
        }
      });
      use[bulkId] = u;
    });

    for (final d in decks) {
      _check(d, reports[d.id]!);
    }

    if (announce) {
      for (final d in decks) {
        final old = before[d.id];
        final now = reports[d.id]!;
        if (old == null) continue;
        for (final ident in now.need.keys) {
          if (now.missingOf(ident) < old.missingOf(ident)) {
            final c = db.best(ident);
            _fills.add(FillEvent(d.name, c?.name ?? ident));
            break;
          }
        }
      }
    }
  }

  void _check(Deck d, DeckReport r) {
    final legend = d.legend == null ? null : card(d.legend!);
    final allowed = <String>{...?legend?.domains};
    for (final n in d.neeko) {
      allowed.addAll(card(n)?.domains ?? const []);
    }

    void entry(Slot slot, String key, Set<String> types) {
      final c = card(key);
      if (c == null) return;
      String? why;
      if (c.banned || _banned.contains(c.identity)) {
        why = 'Banned';
      } else if (!types.contains(c.type)) {
        why = 'Wrong slot';
      } else if (legend != null && slot != Slot.legend && slot != Slot.neeko && c.domains.isNotEmpty &&
          !c.domains.every(allowed.contains)) {
        why = 'Off-domain';
      }
      if (why != null) r.illegal['${slot.name}|$key'] = why;
    }

    if (d.legend != null) entry(Slot.legend, d.legend!, {'Legend'});
    for (final k in d.main.keys) {
      entry(Slot.main, k, _mainTypes);
    }
    for (final k in d.side.keys) {
      entry(Slot.side, k, _mainTypes);
    }
    for (final k in d.battlefields) {
      entry(Slot.battlefield, k, {'Battlefield'});
    }
    for (final k in d.runes.keys) {
      entry(Slot.rune, k, {'Rune'});
    }
    for (final k in d.neeko) {
      entry(Slot.neeko, k, {'Legend'});
    }

    // max 3 copies of a card across main + sideboard
    final copies = <String, int>{};
    d.main.forEach((k, v) => bump(copies, identityOf(k), v));
    d.side.forEach((k, v) => bump(copies, identityOf(k), v));
    for (final m in [d.main, d.side]) {
      for (final k in m.keys) {
        if ((copies[identityOf(k)] ?? 0) > 3) {
          r.illegal.putIfAbsent('${m == d.main ? 'main' : 'side'}|$k', () => 'Over 3 copies');
        }
      }
    }

    // battlefields must all be different
    final seen = <String>{};
    for (final k in d.battlefields) {
      if (!seen.add(identityOf(k))) r.illegal.putIfAbsent('battlefield|$k', () => 'Duplicate');
    }

    if (d.sideCount > 10) r.illegalReasons.add('Sideboard has ${d.sideCount} cards (max 10)');
    if (d.battlefields.length > 3) r.illegalReasons.add('More than 3 battlefields');
    if (d.runeCount > 12) r.illegalReasons.add('More than 12 runes');
    if (d.champion != null) {
      final c = card(d.champion!);
      if (!d.main.containsKey(d.champion)) {
        r.illegalReasons.add('Chosen champion is not in the main deck');
      } else if (c != null && legend != null && (c.champName != legend.champName || !c.champ)) {
        r.illegalReasons.add('Chosen champion doesn\'t match the legend');
      }
    }

    // orange issues
    if (legend == null) r.issues.add('No legend');
    if (d.mainCount < 40) r.issues.add('Main deck ${d.mainCount}/40');
    if (d.battlefields.length < 3) r.issues.add('Battlefields ${d.battlefields.length}/3');
    if (d.champion == null) r.issues.add('No chosen champion');
    if (hasNeeko(d) && d.neeko.isEmpty) r.issues.add('Neeko legends not chosen');
    if (d.sources.isEmpty) r.issues.add('No bulk chosen');
    final miss = r.missingTotal;
    if (miss > 0) r.issues.add('Missing $miss card${miss == 1 ? '' : 's'}');

    // progress: owned copies of legend + main
    final ml = <String, int>{};
    if (d.legend != null) bump(ml, identityOf(d.legend!), 1);
    d.main.forEach((k, v) => bump(ml, identityOf(k), v));
    var owned = 0;
    final left = Map<String, int>.of(r.alloc);
    ml.forEach((ident, n) {
      final got = (left[ident] ?? 0) < n ? (left[ident] ?? 0) : n;
      owned += got;
      left[ident] = (left[ident] ?? 0) - got;
    });
    r.ownedMainLegend = owned;
    final sd = <String, int>{};
    d.side.forEach((k, v) => bump(sd, identityOf(k), v));
    var so = 0;
    sd.forEach((ident, n) {
      final l = left[ident] ?? 0;
      so += l < n ? l : n;
    });
    r.ownedSide = so;
  }
}
