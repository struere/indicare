--!strict
-- Mouse's events against a fake client: which UserInputService input fires
-- which event, what a GUI swallows, the legacy key strings, Idle, and that a
-- listener sees the mouse as it is at that input.

local roblox = require("@lune/roblox")

local Gate = require("../Harness/Gate")
local World = require("../Harness/World")
local finished = Gate.watchdog()

local Vector2 = roblox.Vector2
local Vector3 = roblox.Vector3
local Enum = roblox.Enum
local Kind = Enum.UserInputType
local Key = Enum.KeyCode

local NAMES = {
	"Button1Down",
	"Button1Up",
	"Button2Down",
	"Button2Up",
	"WheelForward",
	"WheelBackward",
	"Move",
	"KeyDown",
	"KeyUp",
}

local function record(mouse: any): { string }
	local log = {}
	for _, name in NAMES do
		mouse[name]:Connect(function(key: string?)
			table.insert(log, if key ~= nil then `{name}:{key}` else name)
		end)
	end
	return log
end

-- 1. Each input fires its event before UserInputService's listener returns.
do
	local world = World.new()
	local mouse = world:load()
	local log = record(mouse)
	world:began(Kind.MouseButton1)
	assert(log[1] == "Button1Down", "fired before the input listener returned")
	world:ended(Kind.MouseButton1)
	world:began(Kind.MouseButton2)
	world:ended(Kind.MouseButton2)
	world:wheel(1)
	world:wheel(-1)
	world:move(10, 20)
	world:began(Kind.Touch)
	world.input.InputChanged:fire(World.input(Kind.Touch), false)
	world:ended(Kind.Touch)
	local expected = "Button1Down Button1Up Button2Down Button2Up WheelForward WheelBackward Move Button1Down Move Button1Up"
	assert(table.concat(log, " ") == expected, `events: {table.concat(log, " ")}`)
end

-- 2. Input a GUI took fires nothing, except that moving over a GUI still
-- fires Move.
do
	local world = World.new()
	local mouse = world:load()
	local log = record(mouse)
	world:began(Kind.MouseButton1, nil, true)
	world:ended(Kind.MouseButton1, nil, true)
	world:began(Kind.MouseButton2, nil, true)
	world:wheel(1, true)
	world:began(Kind.Keyboard, Key.Tab, true)
	world:ended(Kind.Keyboard, Key.Tab, false)
	world.input.InputChanged:fire(World.input(Kind.MouseMovement), true)
	assert(table.concat(log, " ") == "KeyUp:\t Move", `over a GUI: {table.concat(log, " ")}`)
end

-- 3. KeyDown and KeyUp pass the key code's low byte as a string.
do
	local world = World.new()
	local mouse = world:load()
	local log = record(mouse)
	local keys = {
		{ Key.A, "a" },
		{ Key.One, "1" },
		{ Key.Space, " " },
		{ Key.Return, "\r" },
		{ Key.LeftShift, "0" },
		{ Key.RightShift, "/" },
		{ Key.LeftControl, "2" },
		{ Key.Up, "\17" },
		{ Key.Down, "\18" },
		{ Key.Right, "\19" },
		{ Key.Left, "\20" },
	}
	for _, case in keys do
		world:began(Kind.Keyboard, case[1])
		world:ended(Kind.Keyboard, case[1])
		local down, up = log[#log - 1], log[#log]
		assert(down == `KeyDown:{case[2]}` and up == `KeyUp:{case[2]}`, `{case[1]}: {down} {up}`)
	end
	assert(rawequal(mouse.keyDown, mouse.KeyDown), "keyDown is KeyDown")
end

-- 4. Idle fires on each frame without a mouse event; a key is not one.
do
	local world = World.new()
	local mouse = world:load()
	local idle = 0
	mouse.Idle:Connect(function()
		idle += 1
	end)
	world:step()
	world:step()
	assert(idle == 2, `idle frames: {idle}`)
	world:move(5, 5)
	world:step()
	assert(idle == 2, "a frame with a move is not idle")
	world:step()
	assert(idle == 3, "the next one is")
	world:began(Kind.MouseButton1)
	world:step()
	world:wheel(1)
	world:step()
	assert(idle == 3, "buttons and the wheel are mouse events")
	world:began(Kind.Keyboard, Key.A)
	world:step()
	assert(idle == 4, "a key is not")
end

-- 5. A listener reads the mouse as it is at that input, even within the frame
-- an earlier read was made in.
do
	local world = World.new()
	local mouse = world:load()
	local seen: { number } = {}
	mouse.Button1Down:Connect(function()
		table.insert(seen, mouse.UnitRay.Direction.X)
		table.insert(seen, mouse.Hit.LookVector.X)
		table.insert(seen, mouse.X)
	end)
	local _ = mouse.Hit
	world.location = Vector2.new(700, 300)
	world:began(Kind.MouseButton1)
	assert(seen[1] > 0.5 and math.abs(seen[2] - seen[1]) < 1e-4 and seen[3] == 700, `at the click: {table.concat(seen, ", ")}`)
	assert(#world.casts == 2, "the click cast afresh")
end

-- 6. The input listeners are made on Nuntiare's own thread, not the thread
-- that required the module, so they outlive the script that loaded it.
do
	local world = World.new()
	local main = coroutine.running()
	world:load()
	for _, event in { world.input.InputBegan, world.input.InputEnded, world.input.InputChanged, world.heartbeat } do
		assert(#event.handlers == 1, "one listener each")
		assert(event.threads[1] ~= main, "connected off the requiring thread")
	end
end

-- 7. Wheel input with no direction fires neither wheel event.
do
	local world = World.new()
	local mouse = world:load()
	local log = record(mouse)
	world.input.InputChanged:fire(World.input(Kind.MouseWheel, nil, Vector3.zero), false)
	assert(#log == 0, `a zero wheel: {table.concat(log, " ")}`)
end

finished()
print("events.spec: ok")
