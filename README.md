# Indicare

*Indicare*, Latin "to point out". The legacy Roblox `Mouse`
(`Players.LocalPlayer:GetMouse()`) rebuilt from `UserInputService` and the
current camera. Code written against `Mouse` keeps working with a one-line
change. Each property and event follows a rule measured against the real
`Mouse` in Studio, and a Studio tool checks it against the real one again (see
[Checking it against the real Mouse](#checking-it-against-the-real-mouse)).

Part of [Struere](https://github.com/struere). Its events are
[Nuntiare](https://github.com/struere/nuntiare) signals.

Release: [v0.2.1](https://github.com/struere/indicare/releases/tag/v0.2.1) · [Documentation & benchmarks](https://struere.github.io/indicare/)

```lua
-- Before: local mouse = Players.LocalPlayer:GetMouse()
local mouse = require(ReplicatedStorage.Indicare)

mouse.Button1Down:Connect(function()
	print(mouse.Target, mouse.Hit.Position)
end)
mouse.TargetFilter = workspace.Effects
mouse.Icon = "rbxassetid://123"
```

See the [API reference](docs/API.md) for event signatures and raycast caching.

## Why Indicare

Roblox's documentation describes `Mouse` as superseded by `UserInputService`
and `ContextActionService`. It stays supported only because so much code uses
it. Moving off it normally means working out `Hit`, `Target`, the filters and
the events again from `UserInputService` and the camera.

The real `Mouse` has quirks that a quick rewrite gets wrong:
- Hits stop at 2048 studs, but a miss puts `Hit` 10,000 studs out.
- `TargetSurface` is the face the ray enters, not the face it hits.
- `ViewSizeY` loses the top bar twice.

Indicare does that work once, matched to the real `Mouse`. You get:
- **The same results** as `GetMouse()`, quirks included (see the table below),
  so nothing that relies on them changes.
- **Typed members.** `mouse.Hit` is a `CFrame`, `KeyDown` passes a `string`,
  and the type checker stops scripts firing Mouse's events or calling
  `DisconnectAll` on them.
- **Values computed when you read them**, at most one raycast a frame, and
  nothing when nothing is read.
- **Events that survive the script that loaded the module** being destroyed.
  They are [Nuntiare](https://github.com/struere/nuntiare) signals,
  vendored in `src/Nuntiare.luau`.

## Install

Download `Indicare.rbxm` from [the latest release](https://github.com/struere/indicare/releases/latest),
or build it yourself with the tools pinned in `rokit.toml`:

```sh
rokit install
lune run tools/verify.luau   # checks everything, then writes both models to build/
```

This produces:
- `build/Indicare.rbxm`: minified, with the Luau types kept.
- `build/Indicare-source.rbxm`: readable source.

Put it in `ReplicatedStorage` (or anywhere client scripts can require it) under
the name `Indicare`.

## Migrating from GetMouse

- Require it in LocalScripts only. Like `Mouse`, it reads the local cursor and
  camera.
- Replace `Players.LocalPlayer:GetMouse()` with the `require`. Every script
  gets the same mouse, as `GetMouse()` returns the same object every time.
- `Tool.Equipped` passes the real `Mouse` as its argument. Ignore that argument
  and use Indicare instead.
- For type annotations, require it into a name of its own and use that name's
  types:

  ```lua
  local Indicare = require(ReplicatedStorage.Indicare)
  local function aimPoint(mouse: Indicare.Mouse): Vector3
  	return mouse.Hit.Position
  end
  print(aimPoint(Indicare))
  ```

## Behaviour

What the real `Mouse` does and Indicare copies. Where a rule is surprising,
that is what the real `Mouse` does.

| Member | Rule |
| --- | --- |
| `X`, `Y` | The cursor (`UserInputService:GetMouseLocation()`) less the top-left GUI inset, rounded down to whole pixels. |
| `ViewSizeX` | `Camera.ViewportSize.X` less the side insets (the full width when there are none). |
| `ViewSizeY` | `Camera.ViewportSize.Y` less the top inset **twice**, and the bottom inset: 500 for a 616-pixel viewport under the 58-pixel top bar, at every window size measured. |
| `UnitRay` | `Camera:ViewportPointToRay` at the cursor. It starts a little in front of the camera. |
| `Origin` | At `UnitRay.Origin`, facing along the ray. |
| `Hit` | Where the ray meets a part, or 10,000 studs along the ray when it meets nothing. It faces along the ray. Up is +Y, but when the ray is within about 8° of vertical (`abs(look.Y) > 0.99`), up is +X, as in the old `lookAt`. `CFrame.lookAt` stays +Y much closer to vertical. |
| `Target` | The part the ray meets, or `nil`. Terrain counts; parts with `CanQuery` off do not. Transparent and non-colliding parts count. |
| Reach | The ray finds parts up to 2048 studs from its start. Beyond that is a miss, so Hit jumps to 10,000 studs. |
| What the ray skips | `TargetFilter` and its descendants, and the model of the `Humanoid` the camera's `CameraSubject` is set to. Normally that is your character, but it can be any Humanoid's model, and never a part the camera follows. `Hit` also always skips the local character, so when the camera follows something else, `Target` can name a part of your character while `Hit` is the point behind it. |
| `TargetSurface` | The face of the target part's box that the ray **enters** through, in the part's own axes. This is not the face it hits: on a ball, a cylinder or a wedge's slope the two differ. Exact edge ties favor X, then Y, then Z, including parallel faces. Terrain gives the axis its surface faces most. Water and misses give `Right`. It describes `Target`, not `Hit`. |
| `TargetFilter` | An `Instance` or `nil`. |
| `Icon` | Sets `UserInputService.MouseIcon`. A number is taken as its string. |
| `hit`, `target`, `keyDown` | The same as `Hit`, `Target`, `KeyDown`. |
| `Button1Down`/`Up`, `Button2Down`/`Up` | Left and right buttons; a touch counts as button 1. |
| `WheelForward`, `WheelBackward` | Each wheel notch. |
| `Move` | Each cursor or touch movement, **even over a GUI that takes the input**. |
| `KeyDown`, `KeyUp` | The key's code, low byte, as a one-character string: `"a"`, `"1"`, `" "`, `"\r"`. Left Shift is `"0"`, Right Shift `"/"`, Left Ctrl `"2"`, Left Alt `"4"`. The arrow keys are `"\17"` (up), `"\18"` (down), `"\19"` (right) and `"\20"` (left). |
| `Idle` | Every frame (Heartbeat) with no mouse event; a key press is not one. |
| Input a GUI took | Buttons, the wheel and keys taken by a GUI (gameProcessed) fire nothing. `Move` still fires. |
| `Name`, `ClassName`, `tostring` | `"Instance"`, `"PlayerMouse"`, `"Instance"`. `IsA` is true for `PlayerMouse`, `Mouse` and `Instance`. |
| Errors | Word for word the real ones, for example `Nope is not a valid member of PlayerMouse "Instance"`, `Unable to assign property Hit. Property is read only` and `Unable to assign property Icon. ContentId expected, got table`. |

### What does not match

- It is a table, so `typeof(mouse)` is `"table"`. It has none of `Instance`'s
  other members: `Changed`, `GetPropertyChangedSignal`, `Destroy`, and so on.
  `Name` and `Parent` are read-only.
- Its events are Nuntiare signals: `Connect`, `ConnectAsync`, `Once` and `Wait`,
  but no `ConnectParallel`. A listener that errors is warned as
  `Signal listener error:`.
- Not checked in Studio:
  - Touch input. Studio's input tools only drive a mouse.
  - A non-zero bottom inset (as on phones). It is taken off `ViewSizeY` once.
  - Side insets. They are taken off `X` and `ViewSizeX`.

## Performance

Properties are computed when read, from the cursor and camera at that moment.
So `Hit` and `Target` inside `Button1Down` describe that click. A raycast is
reused for the rest of the frame while the cursor, the camera and the filters
stay put. Reading every property costs one raycast a frame, or two when the
camera follows something other than your character. Nothing is computed for
frames in which nothing is read.

### Pinned fake-client measurements

On 26 December 2026, 11-round medians for 2,000 operations on Windows
(mask `0x5555`, Lune 0.10.4 interpreted and Luneblox 0.10.13 with codegen).
Before is `96178af`. Times include checks. These are local harness results,
not Studio timings.

| Operation | Interpreted ms before / after | Native ms before / after | Heap bytes/op before / after (interpreted) |
| --- | ---: | ---: | ---: |
| `Target` | 2.0302 / 1.8820 | 1.7255 / 1.3559 | 48.0 / 0.0 |
| `Hit` | 9.0986 / 2.3593 | 7.9784 / 1.7556 | 480.0 / 0.0 |
| `TargetSurface` | 15.4931 / 3.3902 | 12.2753 / 2.3976 | 480.0 / 0.0 |
| `part` | 37.2457 / 39.5396 | 31.2002 / 31.7680 | 1872.0 / 1056.0 |
| `terrain` | 25.0144 / 25.2916 | 19.4799 / 18.6416 | 1536.0 / 720.0 |
| `miss` | 21.6875 / 20.8148 | 16.9750 / 15.8714 | 1536.0 / 720.0 |
| `miss_subject_filter` | 32.8440 / 27.7900 | 32.7409 / 25.3861 | 1936.0 / 864.0 |
| `Move` | 4.7954 / 2.2884 | 3.9337 / 2.1566 | 96.0 / 0.0 |
| `KeyDown` | 12.8839 / 4.4284 | 10.0177 / 3.5151 | 384.0 / 0.0 |
| `Idle` | 1.9069 / 1.9894 | 1.6972 / 1.7025 | 0.0 / 0.0 |

The [benchmark](benchmarks/bench.luau) fixes the input ray and uses stable
part values for cache hits. The three targeting reads reuse two records and a
three-slot filter. Hit also reuses its CFrame. TargetSurface checks the part's
current CFrame and size before reusing a face. Heartbeat clears retained
references even when the next frame has no reads.

Frame cases read Target, TargetSurface and Hit together with a separate
local character (two queries). The matrix covers part, terrain and miss with
all four combinations of a Humanoid subject and TargetFilter. Events use one
listener and prebuilt inputs. Heap growth is the largest gcinfo change over
11 batches of 128 operations, divided by 128. It includes Lune userdata and
checks. Zero means no growth observed at that resolution. Engine allocations
and Roblox input latency are outside this measurement.

**Native directive decision (`src/init.luau`):** left unmarked (no `--!native`).
In a pinned same-process comparison (11 rounds, `n = 2000`), compiling
`src/init.luau` (and vendored `src/Nuntiare.luau`) natively sped uncached frame
queries by only 1.046×–1.068× (`Origin` 0.999×) and cached reads/events by
1.086×–1.272× (at most +0.35 ms per 2,000 calls), while emitting 105,322 B of
x64 native code before these edits (107,870 B after: `luau-compile -O2 --target=x64_ms`,
35 functions, 0 skipped, 0 errors, 8 spills / 103 restores). No `Native.check` gate was added.

Full results for [interpreted before](benchmarks/results/before-interpreted.csv),
[interpreted after](benchmarks/results/after-interpreted.csv),
[native before](benchmarks/results/before-native.csv) and
[native after](benchmarks/results/after-native.csv) include exact counts.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau interpreted src benchmarks/results/after-interpreted.csv
powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 luneblox run benchmarks/bench.luau native src benchmarks/results/after-native.csv
```

## Documentation

- [docs/API.md](docs/API.md) — every property and event, and raycast reuse.
- [Behaviour](#behaviour) above — each rule copied from the real `Mouse`, and what does not match.
- [CHANGELOG.md](CHANGELOG.md) — release history.

## Development

The tools are pinned in `rokit.toml` (`rokit install`). Run the same release
gate CI runs:

```sh
lune run tools/verify.luau
```

It does the following:
- Runs the tool specs (including the Nuntiare pin, `docs/nuntiare-upstream.json`)
  and the source specs.
- Type-checks `tests/Types/valid.luau` and `invalid.luau` with luau-lsp.
- Minifies with Darklua and builds both models with Argon.
- Checks the models module by module against the source.
- Runs every spec again against the minified source.

The source specs (`tests/Spec`) run Indicare against a fake client
(`tests/Harness/World.luau`) and pin each rule in the table above.

To change the signal, change it in Nuntiare and run Nuntiare's release check.
Then copy its `src/init.luau` over `src/Nuntiare.luau` and update the commit
and hash in `docs/nuntiare-upstream.json`.

### Checking it against the real Mouse

`tools/studio/compare.py` plays a test place in Studio and drives it with
Studio's MCP input tools. After every step it compares each property and event
of Indicare with `Players.LocalPlayer:GetMouse()`. The steps:
- Moves over a grid and over each kind of part and terrain.
- Tries `TargetFilter` and camera subjects.
- Looks straight up, steeply down and at walls either side of the reach.
- Clicks, scrolls and moves over the scene and over GUI.
- Types keys.
- Counts `Idle`.
- Locks the mouse.
- Sets `Icon`.
- Provokes the error messages.

```sh
python tools/studio/compare.py build           # build/compare/IndicareCompare.rbxl
# open that place in Studio with its MCP server enabled, then:
python tools/studio/compare.py run --resize    # exits 1 on any mismatch
```

`run` first copies the current `src/` and probe into the open place, so it
always tests the files on disk. `--resize` also resizes Studio's window a few
times, checks `ViewSizeX`/`ViewSizeY` at each size, and then puts the window
back. Windows only, like Studio's MCP launcher.

### Documentation site

Built with Astro Starlight from the Markdown docs in this repository:

```sh
cd tools/site
npm ci
npm run dev      # live preview
npm run build    # sync docs, build, check links
```

## Licence

MIT. See [LICENSE](LICENSE). `src/Nuntiare.luau` is Nuntiare (MIT).
