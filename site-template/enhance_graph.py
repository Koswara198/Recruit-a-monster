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
#flow-legend .line { width: 46px; height: 4px; border-radius: 4px;
  background: linear-gradient(90deg, #35d4ff, #4dffb0); box-shadow: 0 0 8px rgba(53,212,255,.45); }
</style>
"""

HTML = """
<div id="flow-legend"><b>Alur panggilan</b>
  <div class="row"><span class="line"></span>pemanggil &rarr; dipanggil</div>
</div>
"""

JS = """
/* ==== flow-enhance ==== */
(function () {
  try {
    network.setOptions({
      edges: { smooth: false, arrows: { to: { enabled: true, scaleFactor: 0.45 } } }
    });
  } catch (e) {}

  const reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const positionKey = 'graphify-node-positions:' + location.pathname;
  function savePositions() {
    try { localStorage.setItem(positionKey, JSON.stringify(network.getPositions())); } catch (e) {}
  }

  let restored = false;
  try {
    const saved = JSON.parse(localStorage.getItem(positionKey) || 'null');
    const current = network.getPositions();
    if (saved && typeof saved === 'object') {
      Object.keys(saved).forEach(id => {
        const p = saved[id];
        if (current[id] && p && Number.isFinite(p.x) && Number.isFinite(p.y)) {
          network.moveNode(id, p.x, p.y);
          restored = true;
        }
      });
    }
  } catch (e) {}

  if (restored) {
    network.setOptions({ physics: { enabled: false } });
  } else {
    let layoutFrozen = false;
    function freezeLayout() {
      if (layoutFrozen) return;
      layoutFrozen = true;
      network.setOptions({ physics: { enabled: false } });
      savePositions();
    }
    network.on('stabilizationIterationsDone', freezeLayout);
    setTimeout(freezeLayout, 8000);
  }

  network.on('dragEnd', p => {
    if (p.nodes && p.nodes.length) savePositions();
  });

  const OUT = [53, 212, 255], IN = [77, 255, 176];
  const rgba = (c, a) => 'rgba(' + c[0] + ',' + c[1] + ',' + c[2] + ',' + a + ')';

  network.on('afterDrawing', ctx => {
    const t = performance.now() / 1000;
    const k = network.getScale() || 1;
    const pos = network.getPositions();
    const allEdges = edgesDS.get();

    ctx.save();
    ctx.lineCap = 'round';
    allEdges.forEach((e, idx) => {
      if (!e || !pos[e.from] || !pos[e.to]) return;
      const a = pos[e.from], b = pos[e.to];
      const endX = a.x + (b.x - a.x) * 0.92;
      const endY = a.y + (b.y - a.y) * 0.92;
      const line = ctx.createLinearGradient(a.x, a.y, endX, endY);
      line.addColorStop(0, rgba(OUT, 0.9));
      line.addColorStop(1, rgba(IN, 0.9));
      ctx.setLineDash([]);
      ctx.shadowColor = rgba(OUT, 0.5);
      ctx.shadowBlur = 5 / k;
      ctx.strokeStyle = line;
      ctx.lineWidth = 2.2 / k;
      ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(endX, endY); ctx.stroke();
      if (!reduced) {
        ctx.setLineDash([]);
        const f = ((t * 0.34) + (idx % 11) / 11) % 1;
        const x = a.x + (b.x - a.x) * f, y = a.y + (b.y - a.y) * f;
        const r = 3.8 / k;
        ctx.shadowBlur = 0;
        ctx.fillStyle = rgba(f < 0.5 ? OUT : IN, 0.95);
        ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
      }
    });
    ctx.restore();
  });

  // Redraw continuously so every call edge flows without a node selection.
  if (!reduced) {
    let last = 0;
    (function tick(ts) {
      if (ts - last > 33) { last = ts; network.redraw(); }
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
