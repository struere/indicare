# Changelog

## 0.1.0 (2026-12-10)

First release.

- Every `Mouse` property and event, read through a module instead of
  `Players.LocalPlayer:GetMouse()`. The rules were measured against the real
  `Mouse` in Studio and are listed in the README.
- Events are [Nuntiare v0.1.0](https://gitlab.com/adiont/iterum/nuntiare/-/releases/v0.1.0)
  signals, vendored and hash-pinned in `docs/nuntiare-upstream.json`. They
  fire with `FireImmediate` from `UserInputService`'s listeners, which are made
  on Nuntiare's own thread.
- `Indicare.Mouse` and `Indicare.Event<T...>` types. The type checker stops
  scripts firing Mouse's events or calling `DisconnectAll` on them.
- Source specs against a fake client. `tools/studio/compare.py` checks the
  module against the real `Mouse`: 2818 checks, no mismatches, in Studio on
  2026-12-10.
