/// Piltover Archive deck codes (format 1, versions 1-6): encode and decode.
/// Reimplemented from the spec of @piltoverarchive/riftbound-deck-codes (Apache-2.0).
library;

const Map<String, int> _sets = {'OGN': 0, 'OGS': 1, 'ARC': 2, 'SFD': 3, 'UNL': 4, 'VEN': 5, 'RAD': 6};
const Map<String, int> _variants = {'': 0, 'a': 1, 's': 2, '*': 2, 'b': 3};
const Map<int, String> _setNames = {0: 'OGN', 1: 'OGS', 2: 'ARC', 3: 'SFD', 4: 'UNL', 5: 'VEN', 6: 'RAD'};
const Map<int, String> _variantNames = {0: '', 1: 'a', 2: '*', 3: 'b'};
const String _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
final RegExp _codeRe = RegExp(r'^([A-Z]{3})-((?:R|SP)?\d+)([a-z*]?)$');

bool canEncode(String code) {
  final m = _codeRe.firstMatch(code);
  return m != null && _sets.containsKey(m.group(1)) && _variants.containsKey(m.group(3));
}

/// A decoded deck code.
class DeckCode {
  final Map<String, int> main; // includes legend, battlefields and runes
  final Map<String, int> side;
  final String? champion;
  final List<String> legends; // extra legends (Neeko)
  DeckCode(this.main, this.side, this.champion, this.legends);
}

List<int> _varint(int v) {
  if (v == 0) return [0];
  final out = <int>[];
  while (v != 0) {
    var b = v & 0x7f;
    v = v >> 7;
    if (v != 0) b |= 0x80;
    out.add(b);
  }
  return out;
}

String _base32(List<int> bytes) {
  final sb = StringBuffer();
  var buf = 0, bits = 0;
  for (final b in bytes) {
    buf = (buf << 8) | b;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      sb.write(_b32[(buf >> bits) & 31]);
    }
    buf &= (1 << bits) - 1;
  }
  if (bits > 0) sb.write(_b32[(buf << (5 - bits)) & 31]);
  return sb.toString();
}

List<int> _unbase32(String s) {
  final out = <int>[];
  var buf = 0, bits = 0;
  for (final ch in s.trim().toUpperCase().split('')) {
    final v = _b32.indexOf(ch);
    if (v < 0) throw FormatException('Invalid character in code: $ch');
    buf = (buf << 5) | v;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.add((buf >> bits) & 255);
    }
    buf &= (1 << bits) - 1;
  }
  return out;
}

class _Group {
  final int set, variant;
  final List<String> nums = [];
  _Group(this.set, this.variant);
}

int _numCompare(String a, String b) {
  String p(String s) => s.startsWith('SP') ? 'SP' : (s.startsWith('R') ? 'R' : '');
  final pa = p(a), pb = p(b);
  if (pa != pb) return pa.compareTo(pb);
  return int.parse(a.substring(pa.length)).compareTo(int.parse(b.substring(pb.length)));
}

List<_Group> _groups(Iterable<String> codes) {
  final g = <String, _Group>{};
  for (final code in codes) {
    final m = _codeRe.firstMatch(code)!;
    final k = '${m.group(1)}-${m.group(3)}';
    g.putIfAbsent(k, () => _Group(_sets[m.group(1)]!, _variants[m.group(3)]!)).nums.add(m.group(2)!);
  }
  final list = g.values.toList()..sort((a, b) => a.set != b.set ? a.set - b.set : a.variant - b.variant);
  for (final x in list) {
    x.nums.sort(_numCompare);
  }
  return list;
}

List<int> _num(String n, bool flagged) {
  if (!flagged) return _varint(int.parse(n));
  if (n.startsWith('SP')) return [2, ..._varint(int.parse(n.substring(2)))];
  if (n.startsWith('R')) return [1, ..._varint(int.parse(n.substring(1)))];
  return [0, ..._varint(int.parse(n))];
}

List<int> _groupBytes(Iterable<String> codes, bool flagged) {
  final out = <int>[];
  final gs = _groups(codes);
  out.addAll(_varint(gs.length));
  for (final g in gs) {
    out.addAll(_varint(g.nums.length));
    out.add(g.set);
    out.add(g.variant);
    for (final n in g.nums) {
      out.addAll(_num(n, flagged));
    }
  }
  return out;
}

List<int> _cardRef(String code, bool flagged) {
  final m = _codeRe.firstMatch(code)!;
  return [_sets[m.group(1)]!, _variants[m.group(3)]!, ..._num(m.group(2)!, flagged)];
}

Map<String, int> _clean(Map<String, int> m) =>
    Map.fromEntries(m.entries.where((e) => e.value > 0 && canEncode(e.key)));

/// Encode a deck (or a plain collection: pass only [main]).
String encodeDeck(Map<String, int> main,
    {Map<String, int> side = const {}, String? champion, List<String> legends = const []}) {
  final m = _clean(main), s = _clean(side);
  final champ = (champion != null && canEncode(champion)) ? champion : null;
  final legs = legends.where(canEncode).toList();
  if (m.isEmpty && s.isEmpty) return '';
  final all = [...m.keys, ...s.keys, if (champ != null) champ, ...legs];
  bool has(String p) => all.any((c) => _codeRe.firstMatch(c)!.group(2)!.startsWith(p));
  final hasR = has('R'), hasSP = has('SP');
  final big = m.values.any((n) => n > 12) || s.values.any((n) => n > 3);
  final version = legs.isNotEmpty ? 6 : ((big || hasSP) ? 5 : (hasR ? 4 : 3));
  final flagged = hasR || hasSP;
  final bytes = <int>[(1 << 4) | version];
  if (version >= 5) {
    bytes.add(flagged ? 1 : 0);
    for (final sec in [m, s]) {
      final counts = sec.values.toSet().toList()..sort((a, b) => b - a);
      bytes.addAll(_varint(counts.length));
      for (final n in counts) {
        bytes.addAll(_varint(n));
        bytes.addAll(_groupBytes(sec.entries.where((e) => e.value == n).map((e) => e.key), flagged));
      }
    }
  } else {
    for (var n = 12; n >= 1; n--) {
      bytes.addAll(_groupBytes(m.entries.where((e) => e.value == n).map((e) => e.key), flagged));
    }
    for (var n = 3; n >= 1; n--) {
      bytes.addAll(_groupBytes(s.entries.where((e) => e.value == n).map((e) => e.key), flagged));
    }
  }
  if (champ != null) {
    bytes.add(1);
    bytes.addAll(_cardRef(champ, flagged));
  } else {
    bytes.add(0);
  }
  if (version >= 6) {
    bytes.addAll(_varint(legs.length));
    for (final l in legs) {
      bytes.addAll(_cardRef(l, flagged));
    }
  }
  return _base32(bytes);
}

/// Decode a Piltover Archive deck code. Throws FormatException if it isn't one.
DeckCode decodeDeck(String code) {
  final b = _unbase32(code.replaceAll(RegExp(r'\s'), ''));
  var i = 0;
  int byte() {
    if (i >= b.length) throw const FormatException('The code is cut off');
    return b[i++];
  }

  int vint() {
    var r = 0, sh = 0;
    while (true) {
      final x = byte();
      r |= (x & 0x7f) << sh;
      if (x & 0x80 == 0) return r;
      sh += 7;
    }
  }

  final head = byte();
  final fmt = head >> 4, ver = head & 15;
  if (fmt != 1 || ver < 1 || ver > 6) throw const FormatException('Not a Piltover Archive deck code');
  final flagged = ver >= 5 ? byte() == 1 : ver >= 4;

  String num() {
    if (!flagged) return vint().toString().padLeft(3, '0');
    final f = byte();
    final n = vint();
    if (f == 2) return 'SP$n';
    if (f == 1) return 'R${n.toString().padLeft(2, '0')}';
    if (f == 0) return n.toString().padLeft(3, '0');
    throw const FormatException('Unknown card flag in code');
  }

  String ref() {
    final s = byte(), v = byte();
    final sn = _setNames[s], vn = _variantNames[v];
    if (sn == null || vn == null) throw const FormatException('Unknown set or variant in code');
    return '$sn-${num()}$vn';
  }

  void group(int count, Map<String, int> out) {
    final k = vint();
    final s = byte(), v = byte();
    final sn = _setNames[s], vn = _variantNames[v];
    if (sn == null || vn == null) throw const FormatException('Unknown set or variant in code');
    for (var j = 0; j < k; j++) {
      final c = '$sn-${num()}$vn';
      out[c] = (out[c] ?? 0) + count;
    }
  }

  Map<String, int> fixed(int max) {
    final out = <String, int>{};
    for (var n = max; n >= 1; n--) {
      final g = vint();
      for (var x = 0; x < g; x++) {
        group(n, out);
      }
    }
    return out;
  }

  Map<String, int> sparse() {
    final out = <String, int>{};
    final nc = vint();
    for (var x = 0; x < nc; x++) {
      final n = vint();
      final g = vint();
      for (var y = 0; y < g; y++) {
        group(n, out);
      }
    }
    return out;
  }

  Map<String, int> main;
  var side = <String, int>{};
  if (ver >= 5) {
    main = sparse();
    side = sparse();
  } else {
    main = fixed(12);
    if (ver >= 2) side = fixed(3);
  }
  String? champion;
  if (ver >= 3 && i < b.length) {
    if (byte() == 1) champion = ref();
  }
  final legends = <String>[];
  if (ver >= 6 && i < b.length) {
    final n = vint();
    for (var x = 0; x < n; x++) {
      legends.add(ref());
    }
  }
  return DeckCode(main, side, champion, legends);
}
