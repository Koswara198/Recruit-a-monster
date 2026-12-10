#!/usr/bin/env bash
# build_vault.sh - graph.html -> vault Obsidian -> situs Quartz.
# Dipakai oleh GitHub Actions dan bisa dijalankan lokal.
#
# Pemakaian:
#   tools/build_vault.sh GRAPH_HTML REPORT_MD OUT_DIR BASE_URL
# Contoh:
#   tools/build_vault.sh site/graph.html game/graphify-out/GRAPH_REPORT.md site/vault koswara198.github.io/Recruit-a-monster/vault
# Variabel opsional: WORK_DIR (default: dir sementara), QUARTZ_REF (default: v5.5.0)
set -euo pipefail

GRAPH_HTML="$1"; REPORT_MD="$2"; OUT_DIR="$3"; BASE_URL="$4"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
WORK="${WORK_DIR:-$(mktemp -d)}"
QUARTZ_REF="${QUARTZ_REF:-v5.5.0}"
OUT_ABS="$(mkdir -p "$OUT_DIR" && cd "$OUT_DIR" && pwd)"

echo "==> 1/4 graph.html -> vault Obsidian"
python3 "$HERE/graph_to_obsidian.py" "$GRAPH_HTML" "$WORK/vault" "$REPORT_MD"

echo "==> 2/4 cek vault (wikilink, canvas, YAML)"
python3 "$HERE/check_vault.py" "$WORK/vault"

echo "==> 3/4 siapkan Quartz $QUARTZ_REF"
git clone --quiet --depth 1 --branch "$QUARTZ_REF" https://github.com/jackyzha0/quartz "$WORK/quartz"
rm -rf "$WORK/quartz/content"
mkdir -p "$WORK/quartz/content"
cp -r "$WORK/vault"/. "$WORK/quartz/content/"
sed "s#__BASE_URL__#${BASE_URL}#g" "$ROOT/quartz/quartz.config.yaml" > "$WORK/quartz/quartz.config.yaml"

echo "==> 4/4 build Quartz -> $OUT_ABS"
cd "$WORK/quartz"
npm ci --no-audit --no-fund --loglevel=error
npx quartz build -o "$OUT_ABS"
echo "Selesai: $(find "$OUT_ABS" -name '*.html' | wc -l) halaman HTML di $OUT_ABS"
