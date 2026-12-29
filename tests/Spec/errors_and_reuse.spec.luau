--!strict
-- Error-level checks (R2) and scratch reuse, reentrancy, error-path, and
-- reference-cleanup checks for Indicare. Runs interpreted and --native.

local roblox = require("@lune/roblox")

local Gate = require("../Harness/Gate")
local World = require("../Harness/World")
local finished = Gate.watchdog()

local Vector2 = roblox.Vector2
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame
local Enum = roblox.Enum
local Instance = roblox.Instance

-- 1. R2: every camera-dependent property reports the caller's line at level 2
-- under both interpreted and native code (-O2 inlining must not lose it).
do
	local world = World.new()
	local mouse = world:load()
	world.workspace.CurrentCamera = nil

	local function checkCameraError(read: () -> any, name: string, line: number)
		local ok, err = pcall(read)
		assert(not ok, `{name} should error without CurrentCamera`)
		local msg = tostring(err)
		local expected = `errors_and_reuse.spec:{line}: Indicare: Workspace has no CurrentCamera`
		assert(string.find(msg, expected, 1, true) ~= nil, `{name}: expected {expected}, got {msg}`)
	end

	local l1 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.Hit end, "Hit", l1)
	local l2 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.hit end, "hit", l2)
	local l3 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.Target end, "Target", l3)
	local l4 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.target end, "target", l4)
	local l5 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.TargetSurface end, "TargetSurface", l5)
	local l6 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.Origin end, "Origin", l6)
	local l7 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.UnitRay end, "UnitRay", l7)
	local l8 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.ViewSizeX end, "ViewSizeX", l8)
	local l9 = debug.info(1, "l") :: number + 1
	checkCameraError(function() return mouse.ViewSizeY end, "ViewSizeY", l9)

	-- Non-camera properties still work without CurrentCamera.
	assert(mouse.X == 400 and mouse.Y == 242)
	assert(mouse.Name == "Instance" and mouse.ClassName == "PlayerMouse" and mouse.Parent == nil)
end

-- 2. Level-0 errors stay word-for-word with no file:line prefix.
do
	local world = World.new()
	local mouse = world:load()
	local function errOf(fn: () -> ()): string
		local ok, err = pcall(fn)
		assert(not ok, "expected error")
		return tostring(err)
	end
	assert(errOf(function() return mouse.Nope end) == 'Nope is not a valid member of PlayerMouse "Instance"')
	assert(errOf(function() mouse.Nope = 1 end) == 'Nope is not a valid member of PlayerMouse "Instance"')
	assert(errOf(function() mouse.Hit = CFrame.new() end) == "Unable to assign property Hit. Property is read only")
	assert(errOf(function() mouse.UnitRay = 1 end) == "Unable to assign property UnitRay. Property is read only")
	assert(errOf(function() mouse.ViewSizeX = 1 end) == "Unable to assign property ViewSizeX. Property is read only")
	assert(errOf(function() mouse.Icon = {} end) == "Unable to assign property Icon. ContentId expected, got table")
	assert(errOf(function() mouse.TargetFilter = 5 end) == "Unable to assign property TargetFilter. Instance expected, got number")
end

-- 3. Reentrant cast: reading mouse.Target inside a Hit Raycast hook (and
-- vice versa) must not corrupt either cache or filter snapshot.
do
	local world = World.new()
	local mouse = world:load()
	local npc = Instance.new("Model")
	local npcHum = Instance.new("Humanoid")
	npcHum.Parent = npc
	local char = Instance.new("Model")
	local filter = Instance.new("Folder")
	local partTarget = World.part("TargetPart", CFrame.new(0, 0, -10), Vector3.new(2, 2, 2))
	local partHit = World.part("HitPart", CFrame.new(0, 0, -30), Vector3.new(2, 2, 2))

	world.camera.CameraSubject = npcHum
	world.player.Character = char
	mouse.TargetFilter = filter

	local depth = 0
	local innerTarget: any = nil
	world.cast = function(_, _, ignore)
		depth += 1
		if depth == 1 then
			assert(#ignore == 3 and ignore[1] == npc and ignore[2] == filter and ignore[3] == char)
			innerTarget = mouse.Target
			return World.hit(partHit, Vector3.new(0, 0, -29))
		end
		assert(#ignore == 2 and ignore[1] == npc and ignore[2] == filter)
		return World.hit(partTarget, Vector3.new(0, 0, -9))
	end

	local h = mouse.Hit
	assert(innerTarget == partTarget, "reentrant Target saw targetPart")
	assert(math.abs(h.Position.Z - (-29)) < 1e-4, "outer Hit was not overwritten by reentrant Target")
	assert(mouse.Target == partTarget, "Target cache holds targetPart")
	assert(math.abs(mouse.Hit.Position.Z - (-29)) < 1e-4, "Hit cache holds hitPart")
	assert(#world.casts == 2, "both caches stayed valid after reentrant query")

	-- Reverse direction: reading Hit inside Target's raycast.
	world:step()
	depth = 0
	local innerHit: any = nil
	world.cast = function(_, _, ignore)
		depth += 1
		if depth == 1 then
			assert(#ignore == 2 and ignore[1] == npc and ignore[2] == filter)
			innerHit = mouse.Hit
			return World.hit(partTarget, Vector3.new(0, 0, -9))
		end
		assert(#ignore == 3 and ignore[1] == npc and ignore[2] == filter and ignore[3] == char)
		return World.hit(partHit, Vector3.new(0, 0, -29))
	end

	assert(mouse.Target == partTarget, "outer Target was not overwritten by reentrant Hit")
	assert(math.abs(innerHit.Position.Z - (-29)) < 1e-4, "reentrant Hit saw hitPart")
	assert(math.abs(mouse.Hit.Position.Z - (-29)) < 1e-4, "Hit cache holds hitPart")
	assert(#world.casts == 4)
end

-- 4. Reference cleanup: Heartbeat drops all Instance references held by
-- targetCache, hitCache, and filter, both after normal queries and after errors.
do
	local world = World.new()
	local mouse = world:load()
	local weak = setmetatable({}, { __mode = "v" })

	local function queryAndClear()
		local npc = Instance.new("Model")
		local npcHum = Instance.new("Humanoid")
		npcHum.Parent = npc
		local char = Instance.new("Model")
		local filter = Instance.new("Folder")
		local hitPart = World.part("HitBox", CFrame.new(0, 0, -10), Vector3.new(2, 2, 2))
		weak[1] = npc
		weak[2] = char
		weak[3] = filter
		weak[4] = hitPart

		world.camera.CameraSubject = npcHum
		world.player.Character = char
		mouse.TargetFilter = filter
		world.cast = function()
			return World.hit(hitPart, Vector3.new(0, 0, -9))
		end

		local _ = mouse.Target, mouse.TargetSurface, mouse.Hit
		world.camera.CameraSubject = nil
		world.player.Character = nil
		mouse.TargetFilter = nil
		world.cast = function()
			return nil
		end
		-- Drop the snapshots kept by World so only Indicare could hold references.
		table.clear(world.casts)
		world:step()
	end

	queryAndClear()
	assert(Gate.collected(weak), "Heartbeat must release all cached Instances (npc, char, filter, hitPart)")

	-- Same check when Workspace:Raycast throws after populating filter.
	local weakErr = setmetatable({}, { __mode = "v" })
	local function errorQueryAndClear()
		local npc = Instance.new("Model")
		local npcHum = Instance.new("Humanoid")
		npcHum.Parent = npc
		local char = Instance.new("Model")
		local filter = Instance.new("Folder")
		weakErr[1] = npc
		weakErr[2] = char
		weakErr[3] = filter

		world.camera.CameraSubject = npcHum
		world.player.Character = char
		mouse.TargetFilter = filter
		world.cast = function()
			error("boom")
		end
		assert(not pcall(function()
			return mouse.Hit
		end))
		world.camera.CameraSubject = nil
		world.player.Character = nil
		mouse.TargetFilter = nil
		table.clear(world.casts)
		world:step()
	end

	errorQueryAndClear()
	assert(Gate.collected(weakErr), "Heartbeat must release filter Instances even after a throwing Raycast")

	-- Extra Heartbeat with dirty == false is a safe no-op.
	world:step()
	world:step()
end

-- 5. TargetSurface cache invalidation: size change, different part at identical
-- CFrame/Size, and Terrain/Water/miss following a cached box face.
do
	local world = World.new()
	local mouse = world:load()
	local result: any = nil
	world.cast = function()
		return result
	end

	-- Resize same part in the same frame so ray shifts from entering Back to Left.
	local box = World.part("Box", CFrame.new(5, 0, -50), Vector3.new(10, 10, 10))
	result = World.hit(box, Vector3.new(0, 0, -45))
	assert(mouse.TargetSurface == Enum.NormalId.Left)
	box.Size = Vector3.new(12, 10, 10)
	assert(mouse.TargetSurface == Enum.NormalId.Back, "same-frame resize invalidates cached TargetSurface")

	-- New ray entering the exact same box (unchanged CFrame and Size) from a
	-- different angle must recompute TargetSurface because cast() resets surface.
	box.Size = Vector3.new(10, 10, 10)
	world.location = Vector2.new(400, 300)
	assert(mouse.TargetSurface == Enum.NormalId.Left)
	world.camera.CFrame = CFrame.new(5, 40, -50) * CFrame.Angles(-math.rad(90), 0, 0)
	assert(mouse.TargetSurface == Enum.NormalId.Top, "new ray on same CFrame/Size box recomputes TargetSurface")
	world.camera.CFrame = CFrame.new()

	-- Different raycast hitting Terrain/Water/miss must never return stale box face.
	local terrain = Instance.new("Terrain")
	result = World.hit(terrain, Vector3.new(0, 0, -30), Vector3.yAxis, Enum.Material.Grass)
	world.location = Vector2.new(401, 300)
	assert(mouse.TargetSurface == Enum.NormalId.Top, "terrain after cached box computes dominant normal")

	result = World.hit(terrain, Vector3.new(0, 0, -30), Vector3.yAxis, Enum.Material.Water)
	world.location = Vector2.new(402, 300)
	assert(mouse.TargetSurface == Enum.NormalId.Right, "water after terrain returns Right")

	result = nil
	world.location = Vector2.new(403, 300)
	assert(mouse.TargetSurface == Enum.NormalId.Right, "miss returns Right")
end

-- 6. A failed query after a valid cached read does not corrupt or overwrite the
-- earlier cached Target result, and next read retries on the new key.
do
	local world = World.new()
	local mouse = world:load()
	local box = World.part("Box", CFrame.new(0, 0, -10), Vector3.new(2, 2, 2))
	world.cast = function()
		return World.hit(box, Vector3.new(0, 0, -9))
	end
	assert(mouse.Target == box)
	world.location = Vector2.new(100, 100)
	world.cast = function()
		error("transient")
	end
	assert(not pcall(function()
		return mouse.Target
	end))
	world.cast = function()
		return nil
	end
	assert(mouse.Target == nil, "retry after failed query runs against new cursor")
	assert(mouse.Target == nil and #world.casts == 3)
end

-- 7. Same-frame TargetFilter / CameraSubject changes re-cast and never reuse stale entries.
do
	local world = World.new()
	local mouse = world:load()
	local a = World.part("A", CFrame.new(0, 0, -10), Vector3.new(2, 2, 2))
	local b = World.part("B", CFrame.new(0, 0, -20), Vector3.new(2, 2, 2))
	world.cast = function(_, _, ignore)
		if World.ignored(a, ignore) then
			return World.hit(b, Vector3.new(0, 0, -19))
		end
		return World.hit(a, Vector3.new(0, 0, -9))
	end
	assert(mouse.Target == a)
	mouse.TargetFilter = a
	assert(mouse.Target == b)
	mouse.TargetFilter = nil
	assert(mouse.Target == a)
	assert(#world.casts == 3)
end

-- 8. Filter array shrinks cleanly across 3 -> 2 -> 1 -> 0 exclusions.
do
	local world = World.new()
	local mouse = world:load()
	local model = Instance.new("Model")
	local hum = Instance.new("Humanoid")
	hum.Parent = model
	local char = Instance.new("Model")
	local filter = Instance.new("Folder")
	world.camera.CameraSubject = hum
	world.player.Character = char
	mouse.TargetFilter = filter

	local _ = mouse.Hit
	assert(#world.casts[1].ignore == 3)
	world.player.Character = nil
	local _ = mouse.Hit
	assert(#world.casts[2].ignore == 2)
	mouse.TargetFilter = nil
	local _ = mouse.Hit
	assert(#world.casts[3].ignore == 1)
	world.camera.CameraSubject = nil
	local _ = mouse.Hit
	assert(#world.casts[4].ignore == 0)
end

finished()
print("errors_and_reuse.spec: ok")
