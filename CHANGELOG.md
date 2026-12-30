# Changelog

All notable changes to Indicare are documented here.

## 0.2.2 - 29 December 2026

- Updated vendored Nuntiare to v0.3.2 (`0c98453`). Connecting and disconnecting is 1.10 to 1.16 times as fast in native code (Apple M1).

## 0.2.1 - 29 December 2026

- Updated vendored Nuntiare to v0.3.1 (`fc1dabd`). A deferred fire that fails to enqueue no longer keeps its arguments alive, and signal errors name the calling line.
- Error levels under `-O2` inlining: removed `camera()`'s level-3 error; `__index` now raises `Indicare: Workspace has no CurrentCamera` at level 2 via a private `CAMERA_MISSING` sentinel on the single `getters` table. Level-0 Roblox-matching errors are unchanged.
- Added `tests/Spec/errors_and_reuse.spec.luau` covering caller-line checks for all 9 camera properties, level-0 exact messages, reentrant `Hit`/`Target` queries, weak-ref GC cleanup after normal and throwing queries, `TargetSurface` resize/angle/Terrain/Water invalidation, and filter shrinking across 3 → 2 → 1 → 0 exclusions.
- Measured `--!native` on `src/init.luau` (same-process pinned comparison, 11 rounds, `n = 2000`): uncached frame queries gain 1.046×–1.068× (`Origin` 0.999×) and cached reads/events gain 1.086×–1.272× for ~108 KiB of native code, so `src/init.luau` remains unmarked and no `Native.check` gate was added.
- Rejected: splitting `getters` into `cameraGetters` and `getters` regressed native `XY` by −24% (`0.759×`) and cached reads by −9% to −14%; replaced with the single `getters` table and `CAMERA_MISSING` sentinel (all native rows `0.977×–1.027×`).

## 0.2.0 - 26 December 2026

- Reuse raycast records and filter storage, cache Hit and box faces, and release query references on Heartbeat. Cache input enum values, refresh vendored Nuntiare to v0.3.0 (`cba6fc2`), and explicitly select `"Roblox"` dispatch mode for Mouse events.
- Added 25 pinned fake-client workloads in both modes and regression cases for filter shrinkage, query errors and same-frame rotation.
- Fixed TargetSurface for rays parallel to box edges. The full Mouse comparison with three resizes passed 2690 checks, no mismatches, in Studio on 2026-12-26.

## 0.1.0 - 10 December 2026

First release.

- Every `Mouse` property and event, read through a module instead of
  `Players.LocalPlayer:GetMouse()`. The rules were measured against the real
  `Mouse` in Studio and are listed in the README.
- Events are [Nuntiare v0.1.0](https://github.com/struere/nuntiare/releases/tag/v0.1.0)
  signals, vendored and hash-pinned in `docs/nuntiare-upstream.json`. They
  fire with `FireImmediate` from `UserInputService`'s listeners, which are made
  on Nuntiare's own thread.
- `Indicare.Mouse` and `Indicare.Event<T...>` types. The type checker stops
  scripts firing Mouse's events or calling `DisconnectAll` on them.
- Source specs against a fake client. `tools/studio/compare.py` checks the
  module against the real `Mouse`: 2818 checks, no mismatches, in Studio on
  2026-12-10.
