# Auto-update graph: Studio -> GitHub -> github.io

Alur: plugin GraphSync mengirim script ke `game/` di repo -> GitHub Action menjalankan graphify -> situs github.io
memuat graph terbaru (cek tiap 30 detik). Yang dipublikasikan ke github.io hanya graph, bukan source script.

## Langkah (sekali saja)
1. Salin `.github/workflows/graph-pages.yml`, `site-template/index.html`, dan `.gitignore` ke root repo, lalu commit ke branch `master`.
   Repo harus sudah punya minimal 1 commit di `master` (mis. README).
2. Repo > Settings > Pages > Build and deployment > Source: **GitHub Actions**. Pastikan environment `github-pages` mengizinkan branch `master`.
   (Pages untuk repo private butuh plan GitHub berbayar. Di plan Free, repo harus public.)
3. Buat token: GitHub > Settings > Developer settings > Fine-grained tokens. Pilih HANYA repo ini,
   izin Repository permissions > **Contents: Read and write**.
4. Pasang plugin: salin `plugin/GraphSync.lua` ke folder Plugins Studio
   (Studio: Plugins tab > Plugins Folder), lalu restart Studio.
5. Buka panel GraphSync, tempel token, klik **Sync sekarang**. Pertama kali Studio meminta izin HTTP: Allow.
6. Tunggu Action selesai (tab Actions, sekitar 1 menit). Situs: https://koswara198.github.io/Recruit-a-monster/

Setelah itu auto-sync aktif: tiap script berubah dan diam 20 detik, plugin mengirim commit otomatis.

## Catatan
- Auto-sync memantau perubahan script, bukan tombol Save/Publish (Studio tidak punya event itu untuk plugin).
- Script di folder Vantage, MonsterModels, dan backup tidak dikirim (lihat tabel EXCLUDE di plugin).
- Jangan taruh token di dalam script game.

## Varian: repo private di plan GitHub Free
Pages tidak tersedia di repo private pada plan Free. Pakai `alt/graph-public-repo.yml` sebagai pengganti `graph.yml`:
1. Buat repo PUBLIK kosong, mis. `Recruit-a-monster-graph` (isinya hanya hasil graph, tanpa source).
2. Buat satu lagi fine-grained token: repo = repo publik itu saja, izin Contents: Read and write.
   Simpan di repo private: Settings > Secrets and variables > Actions > New secret, nama `PAGES_TOKEN`.
3. Di repo publik: Settings > Pages > Source: Deploy from a branch > `gh-pages` / root.
   (Langkah Pages di repo private tidak diperlukan.)
4. Situs: https://koswara198.github.io/Recruit-a-monster-graph/
Token untuk plugin Studio tetap token terpisah yang hanya untuk repo private.

## Catatan repo yang sudah ada
Repo sudah punya kerangka Rojo (`src/client|server|shared` + `default.project.json`). Plugin menulis ke folder BARU `game/`
sehingga tidak menyentuh `src/`. Workflow memakai `game/` jika tersedia, dan fallback ke `src/` untuk publish awal. Plugin dan workflow menggunakan branch `master`.
Pada `.gitignore` yang sudah ada, TAMBAHKAN baris `graphify-out/` (jangan ditimpa).

## Efek aliran air pada graph
`site-template/enhance_graph.py` dijalankan oleh workflow setelah graph dibuat. Skrip ini menyisipkan animasi canvas ke
`graph.html`: saat sebuah node dipilih atau di-hover, garis yang terhubung bercahaya dan mengalir (cyan = memanggil,
hijau = dipanggil oleh), ada tetesan yang meluncur di garis dan riak di node. Menghormati pengaturan "reduce motion".
Tambahkan folder `site-template/` yang baru (berisi `index.html` dan `enhance_graph.py`) ke repo.

## Situs vault (Quartz) di /vault
Setiap push ke `game/**` (atau ke `tools/`, `quartz/`, `site-template/`, workflow) menjalankan `graph-pages.yml`:
graphify membangun graph, lalu `tools/build_vault.sh` mengerjakan empat langkah berurutan:
1. `tools/graph_to_obsidian.py` mengubah `graph.html` menjadi vault Obsidian (catatan, kanvas, base).
2. `tools/check_vault.py` memeriksa wikilink, kanvas, dan YAML. Jika ada tautan putus, build berhenti sebelum deploy.
3. Quartz v5.5.0 (versi dikunci lewat `QUARTZ_REF`) di-clone dan memakai `quartz/quartz.config.yaml`
   (`__BASE_URL__` diisi otomatis dari nama pemilik dan repo).
4. `npx quartz build` menulis situs ke `site/vault`, lalu ikut di-deploy ke Pages.
Hasil: `https://<user>.github.io/<repo>/vault/` (pencarian, backlink, kanvas, tabel base; graph view butuh internet).

Salin ke repo: `tools/` (3 file), `quartz/quartz.config.yaml`, `.github/workflows/graph-pages.yml`, `site-template/index.html`.
Coba lokal: `tools/build_vault.sh site/graph.html game/graphify-out/GRAPH_REPORT.md /tmp/vault-out <user>.github.io/<repo>/vault` (butuh Node 22+).
Diuji lokal sampai selesai (477 catatan, 0 tautan putus, build Quartz sekitar 50 detik); belum dijalankan di runner GitHub.
