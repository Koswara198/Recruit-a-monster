# Project Context for AI Tools

Use this file as a portable orientation for any AI assistant working on this repository. It is a map, not a substitute for reading the current source code. Verify behavior in the owning scripts before editing.

## Source Layout

- `game/` contains the gameplay scripts synchronized by `plugin/GraphSync.lua` to the GitHub repository under the same `game/` path.
- `game/ServerScriptService/Main.lua` creates the shared `ReplicatedStorage.Remotes` events, loads server services, and defines player join/leave flow. Preserve its service initialization order; several services depend on earlier services.
- `game/ServerScriptService/Services/` contains server gameplay systems such as data, plots, monsters, combat, recruiting, army, economy, skills, and pets.
- `game/ReplicatedStorage/Shared/` contains shared configuration and utility modules, including game, monster, mutation, pet, shop, skill, and UI configuration.
- `game/StarterPlayer/` contains client scripts. Trace both client calls and server listeners when changing a RemoteEvent flow; keep authoritative game-state decisions on the server.
- `src/` is the tree mapped by `default.project.json` for Rojo. It is distinct from the `game/` tree used by GraphSync and the graph workflow; check which tree owns the behavior before editing to avoid duplicate implementations.
- `plugin/GraphSync.lua` sends readable Lua source from selected Roblox services to `game/`. It excludes some named folders; never put tokens or other secrets in game scripts.

## Runtime Flow

- Server startup in `Main.lua` creates missing RemoteEvents, requires services, and initializes them in dependency order. `ShopService` initializes before services that read pass/boost effects; `ArmyService` follows `MonsterService` and `CombatService`; `PlotPetService` follows plot, economy, and monster-factory setup. `WorldService.Init()` is currently commented out.
- Player join flow: capacity check -> `DataService.Load` -> `PlotService.AssignPlot` -> `MonsterService.Sync` -> `PlotPetService.Load` -> respawn hook -> `Player:LoadCharacter()`.
- Player leave flow: `PlotService.ReleasePlot` -> `DataService.Unload`.
- Client/server gameplay communication goes through RemoteEvents under `ReplicatedStorage.Remotes`; inspect both ends of a remote before changing its payload or timing.

## Build and Graph

- Publish flow: Studio GraphSync -> GitHub `game/` -> `.github/workflows/graph-pages.yml` -> graphify output -> `site-template/enhance_graph.py` -> GitHub Pages graph and Quartz vault. Generated graph output is not the source of truth for gameplay behavior.
- Edit graph enhancements in `site-template/enhance_graph.py`; the workflow injects it into generated `graph.html`. Do not hand-edit a generated graph artifact.
- `reports/GRAPH_REPORT.md` and `reports/roblox-scripts-graph.json` are dated snapshots and may be partial or stale. Confirm details against current source.
- `SETUP.md` documents the sync and publishing setup.

## Change Guidance

- Follow existing Luau style and keep changes scoped to the owning service or client/server boundary.
- For a RemoteEvent change, inspect its client caller, server listener, and related service before changing the contract.
- Keep persistence and economy changes consistent with `DataService` and `game/ReplicatedStorage/Shared/GameConfig.lua`.
- Do not silently change `default.project.json`, the GraphSync source tree, or deployment behavior as part of an unrelated gameplay edit.
- Run the narrowest relevant check available and report checks that could not be run.