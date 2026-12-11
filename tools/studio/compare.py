"""Compare Indicare with the real Mouse in Roblox Studio.

    python tools/studio/compare.py build     (writes build/compare/IndicareCompare.rbxl)
    python tools/studio/compare.py run       (Studio must have that place open)

`build` makes a place with src/ as ReplicatedStorage.Indicare and
tools/studio/compare/Probe.client.luau as a player script. Open the place in
Studio with the MCP server enabled (%LOCALAPPDATA%\\Roblox\\mcp.bat), then
`run` plays it, moves the cursor, clicks, scrolls and types through Studio's
MCP input tools, and after each step compares every Mouse property and event
of Indicare with Players.LocalPlayer:GetMouse(). It prints each mismatch,
writes build/compare/report.json, and exits 1 if anything differs. With
--resize it also resizes Studio's window a few times (then puts it back) and
checks ViewSizeX/Y at each size.
"""

import argparse
import json
import math
import os
import pathlib
import re
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "build" / "compare"
PLACE = OUT / "IndicareCompare.rbxl"
PROBE = 'return game:GetService("ReplicatedStorage"):WaitForChild("IndicareProbe"):Invoke({args})'


class Studio:
    """A minimal client for Roblox Studio's MCP server."""

    def __init__(self, place: str):
        launcher = os.path.join(os.environ["LOCALAPPDATA"], "Roblox", "mcp.bat")
        self._process = subprocess.Popen(
            ["cmd", "/c", launcher],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            encoding="utf-8",
            bufsize=1,
        )
        self._next = 0
        self._call(
            "initialize",
            {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "indicare-compare", "version": "1"}},
        )
        self._send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        self.id = self._find(place)

    def _send(self, message: dict) -> None:
        self._process.stdin.write(json.dumps(message) + "\n")
        self._process.stdin.flush()

    def _call(self, method: str, params: dict) -> dict:
        self._next += 1
        wanted = self._next
        self._send({"jsonrpc": "2.0", "id": wanted, "method": method, "params": params})
        while True:
            line = self._process.stdout.readline()
            if not line:
                raise RuntimeError("the Studio MCP server closed")
            try:
                reply = json.loads(line)
            except ValueError:
                continue
            if reply.get("id") == wanted:
                return reply

    def _text(self, name: str, arguments: dict) -> str:
        reply = self._call("tools/call", {"name": name, "arguments": arguments})
        result = reply.get("result", {})
        text = "".join(item.get("text", "") for item in result.get("content", []))
        if result.get("isError") or "error" in reply:
            raise RuntimeError(text or json.dumps(reply))
        return text

    def _find(self, place: str) -> str:
        for _ in range(15):
            try:
                for studio in json.loads(self._text("list_roblox_studios", {}))["studios"]:
                    if studio.get("file") == place:
                        return studio["id"]
            except (ValueError, KeyError):
                pass
            time.sleep(2)
        raise RuntimeError(f"no open Studio has {place}; open it and enable Studio's MCP server")

    def tool(self, name: str, **arguments) -> str:
        return self._text(name, dict(arguments, studio_id=self.id))

    def probe(self, *args: str) -> dict:
        code = PROBE.format(args=", ".join(json.dumps(a) for a in args))
        text = self.tool("execute_luau", datamodel_type="Client", code=code)
        start = text.find("{")
        if start < 0:
            raise RuntimeError(f"probe {args}: {text}")
        return json.JSONDecoder().raw_decode(text[start:])[0]

    def mouse(self, *actions: dict) -> None:
        self.tool("user_mouse_input", datamodel_type="Client", actions=list(actions))

    def keys(self, *actions: dict) -> None:
        self.tool("user_keyboard_input", datamodel_type="Client", actions=list(actions))

    def close(self) -> None:
        self._process.kill()


def build() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    tree = {
        "$className": "DataModel",
        "Workspace": {"$className": "Workspace", "$properties": {"StreamingEnabled": False}},
        "ReplicatedStorage": {"$className": "ReplicatedStorage", "Indicare": {"$path": str(ROOT / "src")}},
        "StarterPlayer": {
            "$className": "StarterPlayer",
            "StarterPlayerScripts": {
                "$className": "StarterPlayerScripts",
                "Probe": {"$path": str(ROOT / "tools" / "studio" / "compare" / "Probe.client.luau")},
            },
        },
    }
    project = OUT / "IndicareCompare.project.json"
    project.write_text(json.dumps({"name": "IndicareCompare", "tree": tree}), encoding="utf-8")
    subprocess.run(["argon", "build", str(project), "-o", str(PLACE)], check=True)
    print(PLACE)


# --- comparison ---------------------------------------------------------------

TOLERANCE = 1e-3


def differs(a, b) -> bool:
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return not math.isclose(a, b, rel_tol=TOLERANCE, abs_tol=TOLERANCE)
    if isinstance(a, list) and isinstance(b, list):
        return len(a) != len(b) or any(differs(x, y) for x, y in zip(a, b))
    return a != b


class Report:
    def __init__(self):
        self.checks = 0
        self.mismatches = []
        self.notes = []

    def compare(self, where: str, real: dict, ind: dict, env: dict | None = None) -> None:
        for key in sorted(set(real) | set(ind)):
            self.checks += 1
            if differs(real.get(key), ind.get(key)):
                self.mismatches.append({"where": where, "key": key, "real": real.get(key), "ind": ind.get(key), "env": env})
                context = f" (real Target {real.get('Target')}, indicare {ind.get('Target')})" if key != "Target" and "Target" in real else ""
                print(f"  MISMATCH {where} {key}: real {real.get(key)} indicare {ind.get(key)}{context}")

    def note(self, where: str, value) -> None:
        self.notes.append({"where": where, "value": value})
        print(f"  {where}: {json.dumps(value)}")


def settle() -> None:
    time.sleep(0.25)


def sample(studio: Studio, report: Report, where: str) -> dict:
    data = studio.probe("sample")
    report.compare(where, data["real"], data["ind"], data["env"])
    return data


def compare_events(report: Report, where: str, events: list, ignore=("Move",)) -> None:
    by = {"real": [], "ind": []}
    for event in events:
        if event["name"] not in ignore:
            by[event["source"]].append(event)
    names = {s: [(e["name"], e["args"]) for e in by[s]] for s in by}
    report.checks += 1
    if names["real"] != names["ind"]:
        report.mismatches.append({"where": where, "key": "events", "real": names["real"], "ind": names["ind"]})
        print(f"  MISMATCH {where} events: real {names['real']} indicare {names['ind']}")
        return
    for real, ind in zip(by["real"], by["ind"]):
        report.compare(
            f"{where} {real['name']}",
            {k: real.get(k) for k in ("X", "Y", "Hit", "Target")},
            {k: ind.get(k) for k in ("X", "Y", "Hit", "Target")},
        )


PARTS = ("Rotated", "Wedge", "Ball", "NoQuery", "Invisible", "NoCollide", "Glass", "Ghost", "Inside", "Head", "Torso", "CameraPart", "water", "grass")


def aim(studio: Studio, name: str) -> dict:
    spot = studio.probe("screen", name)
    if not spot["visible"]:
        raise RuntimeError(f"{name} is off screen")
    studio.mouse({"action": "moveTo", "x": spot["x"], "y": spot["y"]})
    settle()
    return {"x": spot["x"], "y": spot["y"]}


def run_session(studio: Studio, report: Report) -> None:
    first = studio.probe("sample")
    env = first["env"]
    report.note("environment", env)
    width, height = env["viewport"]
    inset_top = env["inset"][1]
    # The viewport's centre, in moveTo's coordinates (which start below the top bar).
    center = (round(width / 2), round(height / 2 - inset_top))

    print("grid, scene pose")
    studio.probe("pose", "scene")
    for row in range(7):
        for column in range(9):
            x = round(width * (column + 0.5) / 9)
            y = round((height - inset_top) * (row + 0.5) / 7)  # below the top bar
            studio.mouse({"action": "moveTo", "x": x, "y": y})
            settle()
            data = sample(studio, report, f"grid {x},{y}")
            if row == 0 and column == 0:
                report.note("cursor vs moveTo", {"moveTo": [x, y], "location": data["env"]["location"], "realXY": [data["real"]["X"], data["real"]["Y"]]})

    print("each scene part")
    for name in PARTS:
        aim(studio, name)
        data = sample(studio, report, f"part {name}")
        report.note(f"real at {name}", {"Target": data["real"]["Target"], "Surface": data["real"]["TargetSurface"]})

    print("surfaces")
    for name in ("Wedge", "CornerWedge", "Cylinder", "Ball", "Rotated", "water", "grass"):
        spot = studio.probe("screen", name)
        for dx in (-24, -8, 8, 24):
            for dy in (-24, -8, 8, 24):
                studio.mouse({"action": "moveTo", "x": spot["x"] + dx, "y": spot["y"] + dy})
                settle()
                data = sample(studio, report, f"surface {name} {dx},{dy}")
                report.note(f"surface {name} {dx},{dy}", {"real": data["real"]["TargetSurface"], "ind": data["ind"]["TargetSurface"], "diagnosis": data["env"]["diagnosis"]})

    print("camera subject")
    studio.probe("subject", "npc")
    for name in ("Head", "Torso"):
        aim(studio, name)
        data = sample(studio, report, f"subject npc, part {name}")
        report.note(f"real at {name} with the NPC as subject", {"Target": data["real"].get("Target")})
    studio.probe("pose", "character")
    studio.mouse({"action": "moveTo", "x": center[0], "y": center[1]})
    settle()
    data = sample(studio, report, "subject npc, character below")
    report.note("real at the character with the NPC as subject", {"Target": data["real"].get("Target"), "unfiltered": (data["env"]["diagnosis"] or {}).get("instance")})
    studio.probe("subject", "none")
    settle()
    data = sample(studio, report, "no subject, character below")
    report.note("real at the character with no subject", {"Target": data["real"].get("Target"), "unfiltered": (data["env"]["diagnosis"] or {}).get("instance")})
    studio.probe("pose", "scene")
    # From the side, Target (a character part) and Hit (the floor behind it)
    # come from different rays; TargetSurface shows which one it follows.
    for name in ("HumanoidRootPart", "Head"):
        spot = studio.probe("screen", f"character:{name}")
        studio.mouse({"action": "moveTo", "x": spot["x"], "y": spot["y"]})
        settle()
        data = sample(studio, report, f"no subject, character {name}")
        report.note(f"real at the character's {name} with no subject", {k: data["real"].get(k) for k in ("Target", "TargetSurface", "Hit")})
    for subject, name in (("Rotated", "Rotated"), ("Inside", "Inside"), ("Inside", "Head")):
        studio.probe("subject", subject)
        aim(studio, name)
        data = sample(studio, report, f"subject {subject}, part {name}")
        report.note(f"real at {name} with {subject} as subject", {"Target": data["real"].get("Target"), "unfiltered": (data["env"]["diagnosis"] or {}).get("instance")})
    studio.probe("subject", "character")
    studio.probe("pose", "scene")

    print("TargetFilter")
    aim(studio, "Inside")
    studio.probe("filter", "on")
    settle()
    data = sample(studio, report, "filtered")
    report.note("real with filter", {"Target": data["real"]["Target"]})
    studio.probe("filter", "off")

    print("reach")
    poses = ["sky", "down"] + [f"reach{d}" for d in ("990", "2047", "2048.5", "2049.05", "2049.5", "2051", "4990", "9990")]
    poses += [f"pitch{p}" for p in ("60", "80", "81.5", "82.3", "85", "89.9", "90")]
    for pose in poses:
        studio.probe("pose", pose)
        studio.mouse({"action": "moveTo", "x": center[0], "y": center[1]})
        settle()
        data = sample(studio, report, f"pose {pose}")
        hit = data["real"]["Hit"]
        origin = data["real"]["RayOrigin"]
        distance = math.dist(hit[:3], origin)
        report.note(f"real {pose}", {"Target": data["real"].get("Target"), "distance": round(distance, 2), "Hit": [round(v, 4) for v in hit]})
    studio.probe("pose", "scene")

    print("events: buttons and wheel over the scene")
    studio.probe("events", "clear")
    spot = aim(studio, "Ball")
    studio.probe("events", "clear")
    studio.mouse(
        {"action": "mouseButtonDown", "mouse_button": "left", **spot},
        {"action": "wait", "wait_time_ms": 100},
        {"action": "mouseButtonUp", "mouse_button": "left"},
        {"action": "wait", "wait_time_ms": 100},
        {"action": "mouseButtonDown", "mouse_button": "right"},
        {"action": "wait", "wait_time_ms": 100},
        {"action": "mouseButtonUp", "mouse_button": "right"},
        {"action": "wait", "wait_time_ms": 100},
        {"action": "scrollUp"},
        {"action": "wait", "wait_time_ms": 100},
        {"action": "scrollDown"},
        {"action": "wait", "wait_time_ms": 100},
    )
    settle()
    events = studio.probe("events")["events"]
    compare_events(report, "scene buttons", events)
    report.note("scene events", {s: [e["name"] for e in events if e["source"] == s] for s in ("real", "ind")})

    print("events: a click that moves first")
    spot = studio.probe("screen", "Rotated")
    studio.mouse({"action": "moveTo", "x": spot["x"], "y": spot["y"]}, {"action": "mouseButtonClick", "mouse_button": "left"})
    settle()
    events = studio.probe("events")["events"]
    compare_events(report, "move then click", events)

    print("events: over GUI")
    for path in ("LocalPlayer.PlayerGui.ProbeGui.Button", "LocalPlayer.PlayerGui.ProbeGui.Frame"):
        studio.mouse({"action": "moveTo", "instance_path": path})
        settle()
        studio.probe("events", "clear")
        studio.mouse(
            {"action": "mouseButtonClick", "mouse_button": "left", "instance_path": path},
            {"action": "wait", "wait_time_ms": 100},
            {"action": "scrollUp"},
            {"action": "wait", "wait_time_ms": 100},
        )
        settle()
        events = studio.probe("events")["events"]
        compare_events(report, f"gui {path}", events)
        report.note(f"events over {path}", {s: [e["name"] for e in events if e["source"] == s] for s in ("real", "ind")})
        sample(studio, report, f"over {path}")

    print("events: moves")
    studio.mouse({"action": "moveTo", "x": center[0], "y": center[1]})
    settle()
    studio.probe("events", "clear")
    studio.mouse({"action": "moveTo", "x": center[0] + 40, "y": center[1] + 10}, {"action": "wait", "wait_time_ms": 50})
    settle()
    events = studio.probe("events")["events"]
    moves = {s: sum(1 for e in events if e["source"] == s and e["name"] == "Move") for s in ("real", "ind")}
    report.note("Move count for one moveTo", moves)
    compare_events(report, "move", events, ignore=())

    print("keys")
    studio.probe("events", "clear")
    keys = ("A", "Z", "One", "Space", "Return", "Tab", "Backspace", "LeftShift", "RightShift", "LeftControl", "LeftAlt", "Up", "Down", "Left", "Right", "F1", "Slash", "KeypadOne", "Escape")
    for key in keys:
        studio.keys({"action": "keyPress", "key_code": key}, {"action": "wait", "wait_time_ms": 60})
    settle()
    events = studio.probe("events")["events"]
    compare_events(report, "keys", events)
    report.note("real keys", [[e["name"], e["args"]] for e in events if e["source"] == "real"])

    print("idle")
    studio.probe("idle")
    time.sleep(2)
    counts = studio.probe("idle")
    report.note("Idle counts over 2 s still", counts)
    report.checks += 1
    if abs(counts["real"] - counts["ind"]) > max(3, 0.05 * counts["real"]):
        report.mismatches.append({"where": "idle still", "key": "Idle", "real": counts["real"], "ind": counts["ind"]})
        print(f"  MISMATCH idle: real {counts['real']} indicare {counts['ind']}")
    studio.probe("idle")
    for i in range(10):
        studio.mouse({"action": "moveTo", "x": center[0] + 10 * i, "y": center[1]}, {"action": "wait", "wait_time_ms": 100})
    counts = studio.probe("idle")
    report.note("Idle counts while moving", counts)

    print("mouse lock")
    studio.probe("lock", "on")
    studio.mouse({"action": "moveTo", "x": center[0] - 200, "y": center[1] - 100})
    time.sleep(0.5)
    data = sample(studio, report, "locked")
    report.note("locked env", data["env"])
    studio.probe("lock", "off")
    settle()

    print("icon and errors")
    icons = studio.probe("icon", "rbxasset://textures/ArrowCursor.png")
    report.note("icon", icons)
    studio.probe("icon", "")
    errors = studio.probe("errors")
    report.note("errors", errors)
    report.compare("errors", errors["real"], errors["ind"])


def long_string(text: str) -> str:
    level = 0
    while f"]{'=' * level}]" in text:
        level += 1
    return f"[{'=' * level}[\n{text}]{'=' * level}]"


# Copies the current sources into the open place, so a run always tests the
# files on disk without rebuilding and reopening the place.
SOURCES = {
    'game:GetService("ReplicatedStorage").Indicare': ROOT / "src" / "init.luau",
    'game:GetService("ReplicatedStorage").Indicare.Nuntiare': ROOT / "src" / "Nuntiare.luau",
    'game:GetService("StarterPlayer").StarterPlayerScripts.Probe': ROOT / "tools" / "studio" / "compare" / "Probe.client.luau",
}


def sync(studio: Studio) -> None:
    for path, file in SOURCES.items():
        source = file.read_text(encoding="utf-8").replace("\r\n", "\n")
        studio.tool("execute_luau", datamodel_type="Edit", code=f"{path}.Source = {long_string(source)}\nreturn 'ok'")


class Window:
    """The Studio window showing the place, to sample ViewSizeX/Y at other
    viewport sizes. Windows only, like the MCP launcher."""

    def __init__(self, title: str):
        import ctypes
        import ctypes.wintypes as wt

        self._user32 = user32 = ctypes.windll.user32
        found = []

        @ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
        def each(hwnd, _):
            length = user32.GetWindowTextLengthW(hwnd)
            if length and user32.IsWindowVisible(hwnd):
                buffer = ctypes.create_unicode_buffer(length + 1)
                user32.GetWindowTextW(hwnd, buffer, length + 1)
                if title in buffer.value and "Roblox Studio" in buffer.value:
                    found.append(hwnd)
            return True

        user32.EnumWindows(each, 0)
        if len(found) != 1:
            raise RuntimeError(f"expected one Studio window showing {title}, found {len(found)}")
        self._hwnd = found[0]

        class Placement(ctypes.Structure):
            _fields_ = [("length", wt.UINT), ("flags", wt.UINT), ("showCmd", wt.UINT),
                        ("ptMin", wt.POINT), ("ptMax", wt.POINT), ("rc", wt.RECT)]

        self._placement = Placement()
        self._placement.length = ctypes.sizeof(Placement)
        user32.GetWindowPlacement(self._hwnd, ctypes.byref(self._placement))

    def resize(self, width: int, height: int) -> None:
        self._user32.ShowWindow(self._hwnd, 9)  # SW_RESTORE
        self._user32.SetWindowPos(self._hwnd, 0, 40, 40, width, height, 0x0004)  # SWP_NOZORDER

    def restore(self) -> None:
        import ctypes

        self._user32.SetWindowPlacement(self._hwnd, ctypes.byref(self._placement))


def resize_session(studio: Studio, report: Report) -> None:
    """ViewSizeX/Y at several window sizes: the rule for the top inset must
    hold at each, not only at the size Studio happens to have."""
    print("window sizes")
    window = Window(PLACE.stem)
    try:
        for width, height in ((1600, 900), (1400, 1000), (1700, 760)):
            window.resize(width, height)
            time.sleep(1.5)
            data = sample(studio, report, f"window {width}x{height}")
            report.note(f"window {width}x{height}", {"viewport": data["env"]["viewport"], "inset": data["env"]["inset"],
                                                    "real": [data["real"]["ViewSizeX"], data["real"]["ViewSizeY"]]})
    finally:
        window.restore()


def run(resize: bool) -> int:
    studio = Studio(PLACE.name)
    report = Report()
    sync(studio)
    studio.tool("start_stop_play", is_start=True)
    try:
        deadline = time.time() + 120
        while "IND_READY" not in studio.tool("get_console_output"):
            if time.time() > deadline:
                raise TimeoutError("the probe never printed IND_READY")
            time.sleep(1)
        run_session(studio, report)
        if resize:
            resize_session(studio, report)
    finally:
        try:
            studio.tool("start_stop_play", is_start=False)
        finally:
            studio.close()
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "report.json").write_text(json.dumps(vars(report), indent=1), encoding="utf-8")
    print(f"\n{report.checks} checks, {len(report.mismatches)} mismatches; report in {OUT / 'report.json'}")
    return 1 if report.mismatches else 0


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=["build", "run"])
    parser.add_argument("--resize", action="store_true", help="also resize Studio's window and check ViewSizeX/Y at each size")
    args = parser.parse_args()
    if args.command == "build":
        build()
    else:
        sys.exit(run(args.resize))


if __name__ == "__main__":
    main()
