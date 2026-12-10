"""Tambah efek aliran air pada graph.html buatan graphify (vis-network, canvas).
Pakai: python enhance_graph.py path/ke/graph.html   (mengubah file di tempat; aman dijalankan berulang)
"""
import sys
from pathlib import Path

MARK = "/* ==== flow-enhance ==== */"

CSS = """
<style>
/* ==== flow-enhance css ==== */
#flow-legend { position: fixed; left: 14px; bottom: 14px; z-index: 5; padding: 10px 12px; border-radius: 10px;
  background: color-mix(in srgb, var(--panel) 88%, transparent); border: 1px solid var(--border);
  backdrop-filter: blur(6px); font-size: 12px; color: var(--text-2); pointer-events: none; }
#flow-legend b { display: block; margin-bottom: 6px; color: var(--text); font-weight: 600; }
#flow-legend .row { display: flex; align-items: center; gap: 8px; margin-top: 4px; }
#flow-legend .line { width: 46px; height: 4px; border-radius: 4px; background-size: 18px 100%;
  animation: flowmove 0.9s linear infinite; }
#flow-legend .out { background-image: repeating-linear-gradient(90deg, #35d4ff 0 9px, rgba(53,212,255,.15) 9px 18px);
  box-shadow: 0 0 8px rgba(53,212,255,.55); }
#flow-legend .in  { background-image: repeating-linear-gradient(90deg, #4dffb0 0 9px, rgba(77,255,176,.15) 9px 18px);
  box-shadow: 0 0 8px rgba(77,255,176,.55); animation-direction: reverse; }
@keyframes flowmove { from { background-position: 0 0; } to { background-position: 18px 0; } }
@media (prefers-reduced-motion: reduce) { #flow-legend .line { animation: none; } }
</style>
"""

HTML = """
<div id="flow-legend"><b>Alur panggilan</b>
  <div class="row"><span class="line out"></span>memanggil (keluar)</div>
  <div class="row"><span class="line in"></span>dipanggil oleh (masuk)</div>
  <div class="row" style="opacity:.8">Klik atau arahkan ke sebuah node</div>
</div>
"""

JS = """
/* ==== flow-enhance ==== */
(function () {
  try { network.setOptions({ edges: { smooth: false } }); } catch (e) {}  // garis lurus: aliran pas menempel di garis
  const reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  let hovered = null;
  network.on('hoverNode', p => { hovered = p.node; });
  network.on('blurNode', () => { hovered = null; });

  function active() {
    const sel = network.getSelectedNodes();
    return sel.length ? sel[0] : hovered;
  }
  const OUT = [53, 212, 255], IN = [77, 255, 176];
  const rgba = (c, a) => 'rgba(' + c[0] + ',' + c[1] + ',' + c[2] + ',' + a + ')';

  network.on('afterDrawing', ctx => {
    const id = active();
    if (id === null || id === undefined) return;
    const t = performance.now() / 1000;
    const k = network.getScale() || 1;
    const edgeIds = network.getConnectedEdges(id);
    if (!edgeIds.length) return;
    const ends = new Set();
    edgeIds.forEach(eid => { const e = edgesDS.get(eid); if (e) { ends.add(e.from); ends.add(e.to); } });
    const pos = network.getPositions(Array.from(ends));

    ctx.save();
    ctx.lineCap = 'round';
    edgeIds.forEach((eid, idx) => {
      const e = edgesDS.get(eid);
      if (!e || !pos[e.from] || !pos[e.to]) return;
      const a = pos[e.from], b = pos[e.to];
      const outgoing = e.from === id;
      const col = outgoing ? OUT : IN;
      // 1) cahaya lembut di sepanjang garis
      ctx.setLineDash([]);
      ctx.shadowColor = rgba(col, 0.9);
      ctx.shadowBlur = 14;
      ctx.strokeStyle = rgba(col, 0.22);
      ctx.lineWidth = 7 / k;
      ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y); ctx.stroke();
      // 2) garis putus-putus yang mengalir dari sumber ke tujuan
      ctx.shadowBlur = 8;
      ctx.strokeStyle = rgba(col, 0.95);
      ctx.lineWidth = 2.6 / k;
      ctx.setLineDash([10 / k, 12 / k]);
      ctx.lineDashOffset = reduced ? 0 : -(t * 46) / k;
      ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y); ctx.stroke();
      // 3) tetesan air yang meluncur sepanjang garis
      if (!reduced) {
        ctx.setLineDash([]);
        const drops = 2;
        for (let i = 0; i < drops; i++) {
          const f = ((t * 0.32) + i / drops + (idx % 7) * 0.13) % 1;
          const x = a.x + (b.x - a.x) * f, y = a.y + (b.y - a.y) * f;
          const r = 4.2 / k;
          const g = ctx.createRadialGradient(x, y, 0, x, y, r * 2.2);
          g.addColorStop(0, 'rgba(255,255,255,0.95)');
          g.addColorStop(0.35, rgba(col, 0.85));
          g.addColorStop(1, rgba(col, 0));
          ctx.shadowBlur = 0;
          ctx.fillStyle = g;
          ctx.beginPath(); ctx.arc(x, y, r * 2.2, 0, Math.PI * 2); ctx.fill();
        }
      }
    });
    // 4) riak di sekitar node terpilih
    if (!reduced) {
      const c = network.getPositions([id])[id];
      if (c) {
        ctx.setLineDash([]); ctx.shadowBlur = 0;
        for (let i = 0; i < 2; i++) {
          const ph = ((t * 0.7) + i * 0.5) % 1;
          ctx.strokeStyle = rgba(OUT, 0.5 * (1 - ph));
          ctx.lineWidth = 2 / k;
          ctx.beginPath(); ctx.arc(c.x, c.y, (14 + ph * 34) / k, 0, Math.PI * 2); ctx.stroke();
        }
      }
    }
    ctx.restore();
  });

  // gerakkan animasi (maks ~45 fps) hanya saat ada node aktif
  if (!reduced) {
    let last = 0;
    (function tick(ts) {
      if (ts - last > 22 && active() !== null && active() !== undefined) { last = ts; network.redraw(); }
      requestAnimationFrame(tick);
    })(0);
  }
})();
"""


def main(path: str) -> None:
    p = Path(path)
    s = p.read_text(encoding="utf-8")
    if MARK in s:
        print("sudah diproses, dilewati")
        return
    if "</style>" not in s or "network.on('click'" not in s:
        sys.exit("format graph.html tidak dikenali; efek tidak ditambahkan")
    s = s.replace("</style>", "</style>" + CSS, 1)
    # sisipkan HTML legend tepat setelah <body ...>
    i = s.find("<body")
    j = s.find(">", i) + 1
    s = s[:j] + HTML + s[j:]
    # sisipkan JS di akhir skrip inline terakhir (cakupan sama dengan `network`)
    k = s.rfind("</script>")
    s = s[:k] + JS + s[k:]
    p.write_text(s, encoding="utf-8")
    print("efek aliran air ditambahkan ke", path)


if __name__ == "__main__":
    main(sys.argv[1])
