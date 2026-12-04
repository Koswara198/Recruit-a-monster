# Roblox Scripts Graph Report

Machine-readable graph data is stored in `roblox-scripts-graph.json` beside
this report.

## Snapshot

- Project: `roblox-scripts`
- Graph snapshot updated: 2026-12-02
- Base report date: 2026-11-27
- Approximate corpus size: 24,809 words
- Nodes: 294
- Edges: 698
- Communities: 12 (11 shown; the thin `Player Sword` community is omitted)
- Edge extraction: 84% extracted, 16% inferred
- Inferred edges: 109, with average confidence 0.85
- Import cycles reported: none

The summary counts describe the full analyzed graph. The JSON currently stores
29 node entries and 17 edge entries, so its `nodes` and `edges` arrays are a
partial snapshot rather than the complete inventory.

## Communities

The graph groups the code into Combat & Service Wiring, Monster Animation,
Army System, Plot Pets, Data & Sprint, Monster Spawning, Pet Selling & Stats,
Monster AI & Pathfinding, Economy, UI Style, Plot Building, and Player Sword.

## Recent Update

On 2026-12-02, `Pet-Targeting AI Priority` changed monster targeting to prefer
an active pet owned by the player over the player character, using runtime
hooks without introducing an import cycle.