# Changelog

## 0.2.0 (2026-12-26)

- Reuse raycast records and filter storage, cache Hit and box faces, and release query references on Heartbeat. Cache input enum values, refresh vendored Nuntiare to v0.3.0 (`cba6fc2`), and explicitly select `"Roblox"` dispatch mode for Mouse events.
- Added 25 pinned fake-client workloads in both modes and regression cases for filter shrinkage, query errors and same-frame rotation.
- Fixed TargetSurface for rays parallel to box edges. The full Mouse comparison with three resizes passed 2690 checks, no mismatches, in Studio on 2026-12-26.

## 0.1.0 (2026-12-10)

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
