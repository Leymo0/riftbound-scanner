/// Piltover Archive deck-code encoder (format 1, versions 3/4/5).
/// Reimplemented from the spec of @piltoverarchive/riftbound-deck-codes (Apache-2.0).
library;

const Map<String, int> _sets = {'OGN': 0, 'OGS': 1, 'ARC': 2, 'SFD': 3, 'UNL': 4, 'VEN': 5, 'RAD': 6};
const Map<String, int> _variants = {'': 0, 'a': 1, 's': 2, '*': 2, 'b': 3};
const String _b32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
final RegExp _codeRe = RegExp(r'^([A-Z]{3})-((?:R|SP)?\d+)([a-z*]?)$');

bool canEncode(String code) {
  final m = _codeRe.firstMatch(code);
  return m != null && _sets.containsKey(m.group(1)) && _variants.containsKey(m.group(3));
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

List<_Group> _groups(Map<String, int> cards) {
  final g = <String, _Group>{};
  for (final code in cards.keys) {
    final m = _codeRe.firstMatch(code)!;
    final k = '${m.group(1)}-${m.group(3)}';
    g.putIfAbsent(k, () => _Group(_sets[m.group(1)]!, _variants[m.group(3)]!)).nums.add(m.group(2)!);
  }
  final list = g.values.toList()
    ..sort((a, b) => a.set != b.set ? a.set - b.set : a.variant - b.variant);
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

List<int> _groupBytes(Map<String, int> cards, bool flagged) {
  final out = <int>[];
  final gs = _groups(cards);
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

/// Encode {code: count}. Codes that can't be encoded must be filtered out first.
String encodeCollection(Map<String, int> counts) {
  final cards = Map<String, int>.fromEntries(counts.entries.where((e) => e.value > 0 && canEncode(e.key)));
  if (cards.isEmpty) return '';
  final hasR = cards.keys.any((c) => _codeRe.firstMatch(c)!.group(2)!.startsWith('R'));
  final hasSP = cards.keys.any((c) => _codeRe.firstMatch(c)!.group(2)!.startsWith('SP'));
  final big = cards.values.any((n) => n > 12);
  final version = (big || hasSP) ? 5 : (hasR ? 4 : 3);
  final flagged = hasR || hasSP;
  final bytes = <int>[(1 << 4) | version];
  if (version >= 5) {
    bytes.add(flagged ? 1 : 0);
    final counts2 = cards.values.toSet().toList()..sort((a, b) => b - a);
    bytes.addAll(_varint(counts2.length));
    for (final n in counts2) {
      bytes.addAll(_varint(n));
      bytes.addAll(_groupBytes(Map.fromEntries(cards.entries.where((e) => e.value == n)), flagged));
    }
    bytes.add(0); // empty sideboard: zero distinct counts
  } else {
    for (var n = 12; n >= 1; n--) {
      bytes.addAll(_groupBytes(Map.fromEntries(cards.entries.where((e) => e.value == n)), flagged));
    }
    for (var n = 3; n >= 1; n--) {
      bytes.add(0); // empty sideboard
    }
  }
  bytes.add(0); // no chosen champion
  return _base32(bytes);
}
