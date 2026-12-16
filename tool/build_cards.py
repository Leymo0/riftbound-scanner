"""Builds assets/cards.json from the Riftbound-Database repo's cards.js.
Usage: python3 tool/build_cards.py path/to/Riftbound-Database/cards.js [riftbound-tools cards.json]
Row format: [paCode, name, set, number, printedTotal, variant, rarity, type, domains, priceUSD, foil, id, champ, cost, might, banned, tcgProductId]  (cost/might -1 = unknown)"""
import json
import pathlib
import re
import sys

src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
cards = json.loads(re.search(r"window\.RB_CARDS=(\[.*?\]);", src, re.S).group(1))

# Optional cost / might from the riftbound-tools package (MIT), matched by name.
stats = {}
if len(sys.argv) > 2:
    def key(n):
        return re.sub(r"[^a-z0-9]", "", n.lower().replace(" - ", ", "))
    for t in json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")):
        cost = t.get("cost") if t.get("cost") is not None else t.get("energy")
        stats.setdefault(key(t["name"]), (cost, t.get("might")))
else:
    def key(n):
        return n

TOT = {"OGN": "298", "SFD": "221", "UNL": "219", "VEN": "166", "RAD": "167", "OGS": "024"}
BYTOT = {v: k for k, v in TOT.items()}
PA = {"OGN", "OGS", "ARC", "SFD", "UNL", "VEN", "RAD"}

rows = []
for c in cards:
    st, num, var = c["set"], c["num"], c.get("variant")
    typ = "Token" if c.get("token") else c["type"]
    code, total = None, TOT.get(st, "")
    m = None if c["id"].startswith("tcg-") else re.match(r"^([a-z]{2,3})-((?:sp|r)?\d+)([a-z*]?)(?:-(\d{3}))?$", c["id"])
    if m:
        numpart, suf, tot = m.group(2).upper(), m.group(3), m.group(4) or ""
        pset = st
        if st in ("OPP", "PR", "JDG"):
            pset = None if var else BYTOT.get(tot)
        if tot:
            total = tot
        if pset in PA:
            code = f"{pset}-{numpart}{suf}"
    elif st in PA and typ != "Token":
        if typ == "Rune" and var is None:
            code = f"{st}-R{num:02d}"
        elif var is None:
            code = f"{st}-{num:03d}"
        elif var == "Alternate Art" and typ != "Rune":
            code = f"{st}-{num:03d}a"
        elif var == "Signature":
            code = f"{st}-{num:03d}*"
        elif var == "Overnumbered":
            code = f"{st}-{num:03d}"
    price = c.get("price")
    rows.append([code or "", c["name"].replace(" - ", ", "), st, num, total, var or "", c["rarity"], typ,
                 "/".join(c["domains"]), price if price is not None else -1, 1 if c.get("foil") else 0, c["id"],
                 1 if c.get("champ") else 0,
                 *[(-1 if v is None else v) for v in stats.get(key(c["name"]), (None, None))],
                 1 if c.get("ban") == "std" else 0, str(c.get("tcg") or "")])

out = pathlib.Path(__file__).resolve().parent.parent / "assets" / "cards.json"
out.parent.mkdir(exist_ok=True)
out.write_text("[\n" + ",\n".join(json.dumps(r, separators=(",", ":"), ensure_ascii=False) for r in rows) + "\n]",
               encoding="utf-8")
print(f"wrote {len(rows)} cards to {out}")
