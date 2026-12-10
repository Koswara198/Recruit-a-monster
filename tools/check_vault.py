#!/usr/bin/env python3
"""check_vault.py - validasi vault hasil graph_to_obsidian.py sebelum dibangun Quartz.

Cek: setiap [[wikilink]] menunjuk file yang ada, semua .canvas berupa JSON valid dengan edge yang
merujuk node yang ada, dan YAML frontmatter ada penutupnya. Keluar dengan kode 1 jika ada masalah.
"""
import json
import re
import sys
from pathlib import Path

LINK = re.compile(r"(?<!!)\[\[([^\]]+)\]\]")
EMBED_OR_LINK = re.compile(r"!?\[\[([^\]]+)\]\]")


def target(raw: str) -> str:
    t = raw.replace("\\|", "|").split("|")[0].split("#")[0].strip()
    return t


def main(vault: str) -> int:
    root = Path(vault)
    if not root.is_dir():
        print(f"Vault tidak ditemukan: {root}")
        return 1
    names = set()
    for p in root.rglob("*"):
        if p.is_file():
            names.add(p.name)
            names.add(p.stem)
            names.add(p.relative_to(root).as_posix())
            names.add(p.relative_to(root).with_suffix("").as_posix())
    problems = []
    md_count = link_count = 0
    for md in root.rglob("*.md"):
        md_count += 1
        text = md.read_text(encoding="utf-8")
        if text.startswith("---"):
            if "\n---" not in text[3:]:
                problems.append(f"{md.relative_to(root)}: frontmatter tidak ditutup")
        # abaikan blok kode agar contoh sintaks tidak dihitung
        body = re.sub(r"```.*?```", "", text, flags=re.S)
        for m in EMBED_OR_LINK.finditer(body):
            t = target(m.group(1))
            if not t:
                continue
            link_count += 1
            if t not in names:
                problems.append(f"{md.relative_to(root)}: tautan putus [[{m.group(1)}]]")
    for cv in root.rglob("*.canvas"):
        try:
            data = json.loads(cv.read_text(encoding="utf-8"))
        except json.JSONDecodeError as e:
            problems.append(f"{cv.name}: JSON tidak valid ({e})")
            continue
        ids = {n["id"] for n in data.get("nodes", [])}
        for e in data.get("edges", []):
            if e["fromNode"] not in ids or e["toNode"] not in ids:
                problems.append(f"{cv.name}: edge {e.get('id')} merujuk node yang tidak ada")
        for n in data.get("nodes", []):
            if n.get("type") == "file" and n.get("file") not in names:
                problems.append(f"{cv.name}: node file tidak ada: {n.get('file')}")
    print(f"Vault: {md_count} catatan, {link_count} wikilink diperiksa, {len(problems)} masalah")
    for p in problems[:50]:
        print("  -", p)
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Pemakaian: check_vault.py VAULT_DIR")
    sys.exit(main(sys.argv[1]))
