--!strict
-- From the repo root, through pinned.ps1:
-- lune run benchmarks/bench.luau interpreted src build/before.csv
-- luneblox run benchmarks/bench.luau native src build/after.csv
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local R = require("@lune/roblox")
local World = require("../tests/Harness/World")
local mode, root, path = process.args[1], process.args[2], process.args[3]
local mask = process.env.CELER_PINNED
assert(mask and string.match(mask, "^0x%x+$"), "use benchmarks/pinned.ps1")
assert(mode == "interpreted" or mode == "native")
local native = mode == "native"
local function loadModule(file: string, args: string): any
	local header = if native then "--!native\n--!optimize 2\n" else "--!optimize 2\n"
	local body = fs.readFile(root .. "/" .. file .. ".luau")
	return (luau.load(header .. "return function(" .. args .. ")\n" .. body .. "\nend",
		{ codegenEnabled = native, debugName = file }) :: any)()
end

local world = World.new()
local V, E = R.Vector3, R.Enum
local ray = { Origin = V.new(0, 0, -0.1), Direction = V.new(0, 0, -1) }
world.camera.ViewportPointToRay = function() return ray end
local part = World.part("Box", R.CFrame.new(0, 0, -6), V.new(2, 2, 2))
-- Stable property values isolate Luau cache allocation from Lune's boxing
-- of every Instance property read. Frame-boundary cases use the real Part.
local stable = { CFrame = part.CFrame, Size = part.Size, IsA = function() return false end }
local box = World.hit(part, V.new(0, 0, -5))
local land = World.hit(R.Instance.new("Terrain"), box.Position, V.yAxis, E.Material.Grass)
local answer: any = World.hit(stable, box.Position)
local casts, deliveries = 0, 0
world.workspace.Raycast = function()
	casts += 1
	return answer
end
local function fail(message: string) error(message, 0) end
local signal = loadModule("Nuntiare", "task, warn")(require("@lune/task"), fail)
local mouse = loadModule("init", "game, script, require, RaycastParams, Enum, Vector3, CFrame")(
	{ GetService = function(_, name) return world.services[name] end },
	{ Nuntiare = signal }, function(v) return v end, { new = function() return {} end }, E, V, R.CFrame)
local rows = { "mode,case,iterations,rounds,median_ms,heap_bytes_per_op,casts,deliveries,mask" }
local function median(a: { number }): number
	table.sort(a)
	return a[(#a + 1) / 2]
end

-- Timing includes the same correctness checks on both sides. The allocation
-- sample uses short batches, keeping the largest delta to avoid GC undercounts.
local function bench(name: string, op: () -> boolean, rays: number, events: number)
	local function run(n: number)
		local c, d, count = casts, deliveries, 0
		for _ = 1, n do
			if op() then count += 1 end
		end
		assert(count == n and casts - c == rays * n and deliveries - d == events * n, name)
	end
	run(128)
	local times = {}
	local n = 2000
	for i = 1, 11 do
		local start = os.clock()
		run(n)
		times[i] = (os.clock() - start) * 1000
	end
	local growth = 0
	for _ = 1, 11 do
		local start = gcinfo()
		run(128)
		growth = math.max(growth, gcinfo() - start)
	end
	local line = string.format("%s,%s,%d,11,%.4f,%.1f,%d,%d,%s", mode, name, n, median(times),
		growth * 1024 / 128, rays * n, events * n, mask)
	print(line)
	table.insert(rows, line)
end

local back = E.NormalId.Back
local expectedHit = R.CFrame.new(0, 0, -5)
assert(mouse.Target == stable and mouse.TargetSurface == back and mouse.Hit == expectedHit)
bench("Target", function() return mouse.Target == stable end, 0, 0)
bench("Hit", function() return mouse.Hit == expectedHit end, 0, 0)
bench("TargetSurface", function() return mouse.TargetSurface == back end, 0, 0)
bench("Origin", function() return mouse.Origin.LookVector.Z == -1 end, 0, 0)
bench("UnitRay", function() return mouse.UnitRay == ray end, 0, 0)
bench("XY", function() return mouse.X == 400 and mouse.Y == 242 end, 0, 0)
bench("ViewSize", function() return mouse.ViewSizeX == 800 and mouse.ViewSizeY == 484 end, 0, 0)

local model = R.Instance.new("Model")
local humanoid = R.Instance.new("Humanoid")
humanoid.Parent = model
world.player.Character = R.Instance.new("Model")
for _, custom in { false, true } do
	world.camera.CameraSubject = if custom then humanoid else nil
	for _, filtered in { false, true } do
		mouse.TargetFilter = if filtered then R.Instance.new("Folder") else nil
		for _, kind in { "part", "terrain", "miss" } do
			answer = if kind == "part" then box elseif kind == "terrain" then land else nil
			local target = if answer then answer.Instance else nil
			local surface = if answer == box then E.NormalId.Back elseif answer == land then E.NormalId.Top else E.NormalId.Right
			local expectedZ = if answer then -5 else ray.Origin.Z - 10000
			local suffix = (if custom then "_subject" else "") .. (if filtered then "_filter" else "")
			bench(kind .. suffix, function()
				world:step()
				return mouse.Target == target and mouse.TargetSurface == surface and math.abs(mouse.Hit.Position.Z - expectedZ) < 0.001
			end, 2, 0)
		end
	end
end

local function event(name: string, source: any, kind: any)
	local input = World.input(kind, E.KeyCode.A)
	local expectedKey = if kind == E.UserInputType.Keyboard then "a" else nil
	local connection = mouse[name]:Connect(function(key)
		assert(key == expectedKey)
		deliveries += 1
	end)
	bench(name, function()
		source:fire(input, false)
		return true
	end, 0, 1)
	connection:Disconnect()
end
event("Move", world.input.InputChanged, E.UserInputType.MouseMovement)
event("Button1Down", world.input.InputBegan, E.UserInputType.MouseButton1)
event("Button1Up", world.input.InputEnded, E.UserInputType.MouseButton1)
event("KeyDown", world.input.InputBegan, E.UserInputType.Keyboard)
event("KeyUp", world.input.InputEnded, E.UserInputType.Keyboard)
world:step()
event("Idle", world.heartbeat, E.UserInputType.MouseMovement)
fs.writeFile(path, table.concat(rows, "\n") .. "\n")
