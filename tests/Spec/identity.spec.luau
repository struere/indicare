--!strict
-- What a script sees of Mouse itself: its name and class, which members it
-- has, which it lets you set, and the messages, word for word, that the real
-- Mouse gives when you get it wrong.

local roblox = require("@lune/roblox")

local Gate = require("../Harness/Gate")
local World = require("../Harness/World")
local finished = Gate.watchdog()

local CFrame = roblox.CFrame
local Instance = roblox.Instance

local function message(fn: () -> ()): string
	local ok, err = pcall(fn)
	assert(not ok, "expected an error")
	return tostring(err)
end

local world = World.new()
local mouse = world:load()

-- 1. Its identity, as the real PlayerMouse gives it.
assert(tostring(mouse) == "Instance", `tostring: {tostring(mouse)}`)
assert(mouse.Name == "Instance" and mouse.ClassName == "PlayerMouse" and mouse.Parent == nil, "Name, ClassName, Parent")
assert(mouse:IsA("PlayerMouse") and mouse:IsA("Mouse") and mouse:IsA("Instance"), "IsA its classes")
assert(not mouse:IsA("Part"), "and not others")

-- 2. Unknown members, read or written.
local missing = 'Nope is not a valid member of PlayerMouse "Instance"'
assert(message(function()
	local _ = mouse.Nope
end) == missing, "reading an unknown member")
assert(message(function()
	mouse.Nope = 1
end) == missing, "writing an unknown member")

-- 3. Everything but Icon and TargetFilter is read only.
for _, name in { "Hit", "X", "Target", "ViewSizeY", "Button1Down", "keyDown", "IsA", "Name" } do
	assert(
		message(function()
			mouse[name] = CFrame.new()
		end) == `Unable to assign property {name}. Property is read only`,
		`{name} is read only`
	)
end

-- 4. Icon takes a string, or a number as its string, and sets the cursor.
assert(mouse.Icon == "", "no icon at first")
mouse.Icon = "rbxasset://textures/ArrowCursor.png"
assert(mouse.Icon == "rbxasset://textures/ArrowCursor.png", "Icon reads back")
assert(world.input.MouseIcon == "rbxasset://textures/ArrowCursor.png", "and sets UserInputService.MouseIcon")
mouse.Icon = 5
assert(mouse.Icon == "5" and world.input.MouseIcon == "5", "a number becomes its string")
assert(message(function()
	mouse.Icon = {}
end) == "Unable to assign property Icon. ContentId expected, got table", "a table is refused")
assert(mouse.Icon == "5", "and leaves Icon as it was")

-- 5. TargetFilter takes an Instance or nil.
local folder = Instance.new("Folder")
mouse.TargetFilter = folder
assert(mouse.TargetFilter == folder, "an Instance")
assert(message(function()
	mouse.TargetFilter = 5
end) == "Unable to assign property TargetFilter. Instance expected, got number", "a number is refused")
assert(mouse.TargetFilter == folder, "and leaves the filter as it was")
mouse.TargetFilter = nil
assert(mouse.TargetFilter == nil, "nil clears it")

finished()
print("identity.spec: ok")
