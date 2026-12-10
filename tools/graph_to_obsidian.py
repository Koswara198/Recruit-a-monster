#!/usr/bin/env python3
"""
graph_to_obsidian.py - ubah graphify graph.html menjadi vault Obsidian.

Pemakaian:
    python3 graph_to_obsidian.py graph.html OUT_DIR [GRAPH_REPORT.md]

Data dibaca dari RAW_NODES / RAW_EDGES / LEGEND yang ditanam graphify di graph.html.
Hasil: Index.md, Nodes/*.md, Communities/*.md, Graph Overview.canvas, Top Nodes.canvas,
Nodes.base, Communities.base (dan Graph Report.md bila diberikan).
Format mengikuti skill obsidian-markdown, json-canvas, dan obsidian-bases.
"""
import collections
import hashlib
import json
import math
import re
import shutil
import sys
from pathlib import Path

REL_OUT = {
    "calls": "Memanggil", "contains": "Berisi", "imports": "Mengimpor",
    "imports_from": "Mengimpor dari", "rationale_for": "Alasan untuk",
}
REL_IN = {
    "calls": "Dipanggil oleh", "contains": "Dimiliki oleh", "imports": "Diimpor oleh",
    "imports_from": "Diimpor dari oleh", "rationale_for": "Dijelaskan oleh",
}
REL_ORDER = ["calls", "imports", "imports_from", "contains", "rationale_for"]
BAD = re.compile(r'[\\/:*?"<>|#^\[\]]')


def grab(html: str, name: str):
    m = re.search(r"const\s+" + name + r"\s*=\s*", html)
    if not m:
        raise SystemExit(f"{name} tidak ditemukan di HTML")
    obj, _ = json.JSONDecoder().raw_decode(html, m.end())
    return obj


def fname(s: str) -> str:
    s = BAD.sub("_", s).strip().strip(".")
    # akhiran ".Get" dianggap ekstensi file oleh Quartz dan merusak tautan; ganti titiknya dengan spasi
    m = re.search(r"\.([A-Za-z0-9_]+)$", s)
    if m and any(c.isupper() for c in m.group(1)):
        s = s[: m.start()] + " " + m.group(1)
    return re.sub(r"\s+", " ", s)[:120] or "_"


def slug(s: str) -> str:
    return re.sub(r"[^a-z0-9_-]+", "-", s.lower()).strip("-") or "x"


def q(s) -> str:  # string aman untuk YAML (JSON string = YAML double-quoted)
    return json.dumps(s, ensure_ascii=False)


def sq(s: str) -> str:  # untuk dalam YAML single-quoted
    return s.replace("'", "''")


def hid(*parts) -> str:
    return hashlib.sha1("|".join(map(str, parts)).encode()).hexdigest()[:16]


def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    html = Path(sys.argv[1]).read_text(encoding="utf-8")
    out = Path(sys.argv[2])
    report = Path(sys.argv[3]) if len(sys.argv) > 3 else None
    nodes, edges, legend = grab(html, "RAW_NODES"), grab(html, "RAW_EDGES"), grab(html, "LEGEND")
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    byid = {n["id"]: n for n in nodes}
    legend_by_name = {l["label"]: l for l in legend}
    hub_name = {l["label"]: fname("C - " + l["label"]) for l in legend}

    # nama file unik untuk tiap node
    names, used = {}, collections.Counter(fname(n["label"]) for n in nodes)
    taken = set()
    for n in sorted(nodes, key=lambda n: n["id"]):
        base = fname(n["label"])
        if used[base] > 1:
            stem = Path(n.get("source_file") or "").stem or n["file_type"]
            base = fname(f"{n['label']} ({stem})")
        cand, i = base, 2
        while cand.lower() in taken:
            cand = f"{base} {i}"
            i += 1
        taken.add(cand.lower())
        names[n["id"]] = cand

    outg, inc = collections.defaultdict(list), collections.defaultdict(list)
    for e in edges:
        outg[e["from"]].append(e)
        inc[e["to"]].append(e)

    # ---------- catatan node ----------
    def rel_block(title, groups, mapping, other_key):
        lines = []
        for rel in REL_ORDER:
            es = groups.get(rel)
            if not es:
                continue
            lines.append(f"### {mapping[rel]} ({rel})")
            for e in sorted(es, key=lambda e: names[e[other_key]].lower()):
                mark = " ==INFERRED==" if e["confidence"] == "INFERRED" else ""
                lines.append(f"- [[{names[e[other_key]]}]]{mark}")
            lines.append("")
        return lines

    for n in nodes:
        o, i = outg[n["id"]], inc[n["id"]]
        og, ig = collections.defaultdict(list), collections.defaultdict(list)
        for e in o:
            og[e["label"]].append(e)
        for e in i:
            ig[e["label"]].append(e)
        inferred = sum(1 for e in o + i if e["confidence"] == "INFERRED")
        cname = n["community_name"]
        fm = [
            "---",
            f"title: {q(n['label'])}",
            f"node_id: {q(n['id'])}",
            f"kind: {q(n['file_type'])}",
            f"community: {q(cname)}",
            f"source_file: {q(n.get('source_file') or '')}",
            f"degree: {n['degree']}",
            f"links_out: {len(o)}",
            f"links_in: {len(i)}",
            f"inferred: {inferred}",
            f"tags: [graphify, kind/{slug(n['file_type'])}, community/{slug(cname)}]",
            "---",
            "",
            f"# {n['label']}",
            "",
            "> [!info] Ringkasan",
            f"> **Tipe:** {n['file_type']} · **File:** `{n.get('source_file') or '-'}` · "
            f"**Komunitas:** [[{hub_name[cname]}]] · **Derajat:** {n['degree']}",
            "",
        ]
        body = []
        if o:
            body += ["## Relasi keluar", ""] + rel_block("", og, REL_OUT, "to")
        if i:
            body += ["## Relasi masuk", ""] + rel_block("", ig, REL_IN, "from")
        if not o and not i:
            body = ["_Tidak ada relasi tercatat._", ""]
        write(out / "Nodes" / f"{names[n['id']]}.md", "\n".join(fm + body).rstrip() + "\n")

    # ---------- statistik komunitas ----------
    members = collections.defaultdict(list)
    for n in nodes:
        members[n["community_name"]].append(n)
    cross = collections.Counter()
    flow = collections.Counter()
    for e in edges:
        a, b = byid[e["from"]]["community_name"], byid[e["to"]]["community_name"]
        if a != b:
            cross[frozenset((a, b))] += 1
            flow[(a, b)] += 1
    neighbors = collections.defaultdict(collections.Counter)
    for pair, c in cross.items():
        a, b = tuple(pair)
        neighbors[a][b] += c
        neighbors[b][a] += c

    # ---------- hub komunitas ----------
    for l in legend:
        cname = l["label"]
        ms = sorted(members[cname], key=lambda n: (-n["degree"], n["label"]))
        types = collections.Counter(n["file_type"] for n in ms)
        files = sorted({n.get("source_file") or "-" for n in ms})
        lines = [
            "---",
            f"title: {q(cname)}",
            "kind: community",
            f"community_id: {l['cid']}",
            f"members: {len(ms)}",
            f"color: {q(l['color'])}",
            f"tags: [graphify, kind/community, community/{slug(cname)}]",
            "---",
            "",
            f"# {cname}",
            "",
            "> [!abstract] Ringkasan",
            f"> {len(ms)} node · tipe: " + ", ".join(f"{k} {v}" for k, v in types.most_common())
            + " · file sumber: " + ", ".join(f"`{f}`" for f in files[:4]) + (" …" if len(files) > 4 else ""),
            "",
            "## Node terhubung paling banyak",
            "",
        ]
        lines += [f"- [[{names[n['id']]}]] — derajat {n['degree']}" for n in ms[:10]]
        lines += ["", "## Komunitas bertetangga", ""]
        if neighbors[cname]:
            lines += [f"- [[{hub_name[o]}]] — {c} relasi" for o, c in neighbors[cname].most_common(8)]
        else:
            lines.append("_Tidak ada relasi lintas komunitas._")
        lines += ["", "## Semua node", ""]
        for kind in sorted(types):
            lines.append(f"### {kind}")
            lines += [f"- [[{names[n['id']]}]]" for n in sorted(ms, key=lambda n: n["label"].lower()) if n["file_type"] == kind]
            lines.append("")
        lines += [
            "## Tampilan tabel", "",
            "```base",
            "filters:",
            "  and:",
            '    - file.inFolder("Nodes")',
            f"    - 'community == \"{sq(cname)}\"'",
            "properties:",
            "  note.degree:",
            "    displayName: Derajat",
            "  note.kind:",
            "    displayName: Tipe",
            "views:",
            "  - type: table",
            "    name: Anggota",
            "    sort:",
            "      - property: degree",
            "        direction: DESC",
            "    order:",
            "      - file.name",
            "      - kind",
            "      - degree",
            "```",
            "",
        ]
        write(out / "Communities" / f"{hub_name[cname]}.md", "\n".join(lines))

    # ---------- Index ----------
    rel_count = collections.Counter(e["label"] for e in edges)
    conf = collections.Counter(e["confidence"] for e in edges)
    top = sorted(nodes, key=lambda n: (-n["degree"], n["label"]))[:15]
    idx = [
        "---",
        'title: "Recruit a Monster - Peta Kode"',
        "kind: index",
        f"nodes: {len(nodes)}",
        f"edges: {len(edges)}",
        f"communities: {len(legend)}",
        "tags: [graphify, kind/index]",
        "---",
        "",
        "# Recruit a Monster - Peta Kode",
        "",
        f"Vault ini dibuat dari graph graphify: **{len(nodes)} node**, **{len(edges)} relasi**, **{len(legend)} komunitas**.",
        "Buka **Graph view** Obsidian untuk melihat jaringannya, atau mulai dari kanvas di bawah.",
        "",
        "> [!tip] Mulai dari sini",
        "> - [[Graph Overview.canvas]] — peta komunitas dan hubungan antarkomunitas",
        "> - [[Top Nodes.canvas]] — 24 fungsi paling banyak terhubung",
        "> - [[Nodes.base]] dan [[Communities.base]] — tabel yang bisa difilter",
        "",
        "## Komunitas",
        "",
        "| Komunitas | Node |",
        "| --- | --- |",
    ]
    idx += [f"| [[{hub_name[l['label']]}\\|{l['label']}]] | {l['count']} |" for l in sorted(legend, key=lambda l: -l["count"])]
    idx += ["", "## Node paling terhubung", ""]
    idx += [f"{k}. [[{names[n['id']]}]] — derajat {n['degree']} ({n['community_name']})" for k, n in enumerate(top, 1)]
    idx += ["", "## Jenis relasi", "", "| Relasi | Jumlah |", "| --- | --- |"]
    idx += [f"| {k} | {v} |" for k, v in rel_count.most_common()]
    idx += [
        "",
        "> [!note] Tingkat keyakinan",
        f"> {conf.get('EXTRACTED', 0)} relasi **EXTRACTED** (terbaca langsung dari kode) dan "
        f"{conf.get('INFERRED', 0)} **INFERRED** (disimpulkan). Di catatan node, relasi INFERRED diberi sorotan ==INFERRED==.",
        "",
        "## Top node (tabel)",
        "",
        "![[Nodes.base#Top derajat]]",
        "",
        "## Memperbarui vault",
        "",
        "```bash",
        "python3 graph_to_obsidian.py graph.html RecruitAMonster-Graph graphify-out/GRAPH_REPORT.md",
        "```",
        "",
    ]
    write(out / "Index.md", "\n".join(idx))

    # ---------- kanvas: peta komunitas ----------
    def side(dx, dy, outward=True):
        if abs(dx) > abs(dy):
            s = "right" if dx > 0 else "left"
        else:
            s = "bottom" if dy > 0 else "top"
        return s

    OPP = {"right": "left", "left": "right", "top": "bottom", "bottom": "top"}
    cnodes, cedges, pos = [], [], {}
    R = 900
    order = sorted(legend, key=lambda l: -l["count"])
    cnodes.append({
        "id": hid("center"), "type": "text", "x": -230, "y": -90, "width": 460, "height": 180,
        "text": f"# Recruit a Monster\n{len(nodes)} node · {len(edges)} relasi · {len(legend)} komunitas\n\nBuka [[Index]]",
    })
    for k, l in enumerate(order):
        ang = 2 * math.pi * k / len(order) - math.pi / 2
        w = 280 + min(l["count"], 45) * 3
        cx, cy = R * 1.5 * math.cos(ang), R * math.sin(ang)
        x, y = int(round(cx - w / 2, -1)), int(round(cy - 60, -1))
        pos[l["label"]] = (cx, cy, hid("c", l["label"]))
        cnodes.append({
            "id": hid("c", l["label"]), "type": "file", "file": f"Communities/{hub_name[l['label']]}.md",
            "x": x, "y": y, "width": int(w), "height": 120, "color": l["color"],
        })
    pairs = sorted(cross.items(), key=lambda kv: -kv[1])[:45]
    for pair, c in pairs:
        a, b = tuple(pair)
        if flow[(b, a)] > flow[(a, b)]:
            a, b = b, a
        (ax, ay, aid), (bx, by, bid) = pos[a], pos[b]
        cedges.append({
            "id": hid("e", a, b), "fromNode": aid, "fromSide": side(bx - ax, by - ay),
            "toNode": bid, "toSide": OPP[side(bx - ax, by - ay)], "toEnd": "arrow", "label": str(c),
        })
    write(out / "Graph Overview.canvas", json.dumps({"nodes": cnodes, "edges": cedges}, ensure_ascii=False, indent=2))

    # ---------- kanvas: node teratas ----------
    topn = sorted(nodes, key=lambda n: (-n["degree"], n["label"]))[:24]
    topids = {n["id"] for n in topn}
    tn, te = [], []
    cols = 6
    for k, n in enumerate(topn):
        tn.append({
            "id": hid("t", n["id"]), "type": "file", "file": f"Nodes/{names[n['id']]}.md",
            "x": (k % cols) * 460, "y": (k // cols) * 320, "width": 380, "height": 220,
            "color": legend_by_name[n["community_name"]]["color"],
        })
    seen = set()
    for e in edges:
        if e["from"] in topids and e["to"] in topids and e["from"] != e["to"]:
            key = (e["from"], e["to"], e["label"])
            if key in seen:
                continue
            seen.add(key)
            a = tn[[x["id"] for x in tn].index(hid("t", e["from"]))]
            b = tn[[x["id"] for x in tn].index(hid("t", e["to"]))]
            dx, dy = b["x"] - a["x"], b["y"] - a["y"]
            te.append({
                "id": hid("te", *key), "fromNode": a["id"], "fromSide": side(dx, dy),
                "toNode": b["id"], "toSide": OPP[side(dx, dy)], "toEnd": "arrow", "label": e["label"],
            })
    write(out / "Top Nodes.canvas", json.dumps({"nodes": tn, "edges": te}, ensure_ascii=False, indent=2))

    # ---------- bases ----------
    write(out / "Nodes.base", """filters:
  and:
    - file.inFolder("Nodes")

properties:
  note.community:
    displayName: Komunitas
  note.source_file:
    displayName: File sumber
  note.degree:
    displayName: Derajat
  note.kind:
    displayName: Tipe
  note.inferred:
    displayName: Relasi INFERRED

views:
  - type: table
    name: Semua node
    sort:
      - property: degree
        direction: DESC
      - property: file.name
        direction: ASC
    order:
      - file.name
      - kind
      - community
      - source_file
      - degree

  - type: table
    name: Top derajat
    limit: 30
    sort:
      - property: degree
        direction: DESC
    order:
      - file.name
      - community
      - degree
      - links_out
      - links_in

  - type: table
    name: Per komunitas
    groupBy:
      property: community
      direction: ASC
    sort:
      - property: degree
        direction: DESC
    order:
      - file.name
      - kind
      - degree

  - type: table
    name: Konsep
    filters:
      and:
        - 'kind == "concept"'
    order:
      - file.name
      - community
      - degree

  - type: table
    name: Ada relasi INFERRED
    filters:
      and:
        - 'inferred > 0'
    sort:
      - property: inferred
        direction: DESC
    order:
      - file.name
      - community
      - inferred
      - degree
""")
    write(out / "Communities.base", """filters:
  and:
    - file.inFolder("Communities")

properties:
  note.members:
    displayName: Anggota
  note.community_id:
    displayName: ID

views:
  - type: table
    name: Daftar komunitas
    sort:
      - property: members
        direction: DESC
    order:
      - file.name
      - members
      - community_id

  - type: cards
    name: Kartu
    sort:
      - property: members
        direction: DESC
    order:
      - file.name
      - members
""")
    if report and report.exists():
        txt = report.read_text(encoding="utf-8")
        write(out / "Graph Report.md", "---\ntitle: \"Graph Report\"\nkind: report\ntags: [graphify, kind/report]\n---\n\n" + txt)

    print(f"OK: {len(nodes)} node, {len(legend)} hub, {len(cedges)} edge kanvas ringkasan, {len(te)} edge kanvas node -> {out}")


if __name__ == "__main__":
    main()
