--!strict
-- Mouse's properties against a fake client: pixel coordinates, the ray, Hit
-- and Target with their filters and reach, raycast reuse, and TargetSurface.
-- The rules come from the real Mouse in Studio (tools/studio/compare.py);
-- these cases keep them from drifting.

local roblox = require("@lune/roblox")

local Gate = require("../Harness/Gate")
local World = require("../Harness/World")
local finished = Gate.watchdog()

local Vector2 = roblox.Vector2
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame
local Enum = roblox.Enum
local Instance = roblox.Instance

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-4)
end

local function same(a: any, b: any, tolerance: number?): boolean
	return near(a.X, b.X, tolerance) and near(a.Y, b.Y, tolerance) and near(a.Z, b.Z, tolerance)
end

local function model(name: string): (any, any)
	local container = Instance.new("Model")
	container.Name = name
	local humanoid = Instance.new("Humanoid")
	humanoid.Parent = container
	return container, humanoid
end

-- 1. X and Y are whole pixels below the top bar. ViewSizeX takes off the side
-- insets; ViewSizeY takes off the top inset twice, and the bottom one.
do
	local world = World.new()
	local mouse = world:load()
	world.location = Vector2.new(120.9, 200.7)
	assert(mouse.X == 120 and mouse.Y == 142, `X, Y: {mouse.X}, {mouse.Y}`)
	assert(mouse.ViewSizeX == 800 and mouse.ViewSizeY == 600 - 2 * 58, `view {mouse.ViewSizeX} x {mouse.ViewSizeY}`)

	world.topLeft = Vector2.new(10, 36)
	world.bottomRight = Vector2.new(6, 20)
	assert(mouse.X == 110 and mouse.Y == 164, `X, Y with side insets: {mouse.X}, {mouse.Y}`)
	assert(mouse.ViewSizeX == 784 and mouse.ViewSizeY == 600 - 72 - 20, `view {mouse.ViewSizeX} x {mouse.ViewSizeY}`)
end

-- 2. UnitRay is the camera's ray through the cursor; Origin sits at its start
-- facing along it, up +Y until the ray is within about 8 degrees of vertical,
-- then up +X.
do
	local world = World.new()
	local mouse = world:load()
	world.camera.CFrame = CFrame.new(5, 10, 20)
	local ray = mouse.UnitRay
	assert(same(ray.Direction, Vector3.new(0, 0, -1)) and same(ray.Origin, Vector3.new(5, 10, 19.9)), "the centre ray")
	local origin = mouse.Origin
	assert(same(origin.Position, ray.Origin) and same(origin.LookVector, ray.Direction), "Origin follows the ray")
	assert(same(origin.UpVector, Vector3.yAxis) and same(origin.RightVector, Vector3.xAxis), "level: up is +Y")

	for _, case in { { 0.98, "Y" }, { 0.995, "X" }, { 1, "X" } } do
		local down, axis = case[1], case[2]
		world.camera.CFrame = CFrame.new(0, 50, 0) * CFrame.Angles(-math.asin(down), 0, 0)
		local frame = mouse.Origin
		assert(near(frame.LookVector.Y, -down, 1e-3), `pitched to {down}: look {frame.LookVector}`)
		if axis == "Y" then
			assert(near(frame.RightVector.Y, 0), `|look.Y| = {down} keeps up +Y: right {frame.RightVector}`)
		else
			assert(near(frame.RightVector.X, 0), `|look.Y| = {down} switches up to +X: right {frame.RightVector}`)
		end
		assert(near(frame.RightVector:Dot(frame.LookVector), 0) and near(frame.UpVector:Dot(frame.LookVector), 0), "orthogonal")
		assert(same(mouse.Hit.RightVector, frame.RightVector, 1e-3), "Hit is built the same way")
	end
end

-- 3. The ray reaches 2048 studs from its start; Hit is the point hit, or
-- 10000 studs along the ray on a miss, where Target is nil.
do
	local world = World.new()
	local mouse = world:load()
	local wall = World.part("Wall", CFrame.new(0, 0, -50), Vector3.new(10, 10, 2))
	world.cast = function()
		return World.hit(wall, Vector3.new(0, 0, -49))
	end
	assert(same(mouse.Hit.Position, Vector3.new(0, 0, -49)), `Hit: {mouse.Hit}`)
	assert(same(mouse.Hit.LookVector, Vector3.new(0, 0, -1)), "Hit faces along the ray")
	assert(mouse.Target == wall and mouse.target == wall, "Target and target name the part")
	assert(mouse.hit == mouse.Hit, "hit is Hit")
	local cast = world.casts[#world.casts]
	assert(near(cast.direction.Magnitude, 2048, 1e-2) and same(cast.origin, Vector3.new(0, 0, -0.1)), "cast 2048 studs")

	world.cast = function()
		return nil
	end
	world:step()
	assert(same(mouse.Hit.Position, Vector3.new(0, 0, -10000.1), 1e-2), `a miss: {mouse.Hit}`)
	assert(mouse.Target == nil and mouse.target == nil, "a miss has no Target")
end

-- 4. Target looks through TargetFilter and the model of the Humanoid the camera
-- follows. Hit also looks through the local character, wherever the camera is.
do
	local world = World.new()
	local mouse = world:load()
	local character, humanoid = model("Character")
	local head = World.part("Head", CFrame.new(0, 0, -10), Vector3.new(2, 2, 2), character)
	local npc, npcHumanoid = model("Npc")
	local npcHead = World.part("Head", CFrame.new(0, 0, -20), Vector3.new(2, 2, 2), npc)
	-- Turned so the ray enters it through its Left face, not its Back.
	local floor = World.part("Floor", CFrame.new(0, 0, -100) * CFrame.Angles(0, math.rad(90), 0), Vector3.new(2, 50, 50))
	world.player.Character = character
	-- Along the ray: the character, then the NPC, then the floor.
	world.cast = function(_, _, ignore)
		for _, entry in { { head, -9 }, { npcHead, -19 }, { floor, -99 } } do
			if not World.ignored(entry[1], ignore) then
				return World.hit(entry[1], Vector3.new(0, 0, entry[2]))
			end
		end
		return nil
	end

	world.camera.CameraSubject = humanoid
	assert(mouse.Target == npcHead and near(mouse.Hit.Position.Z, -19), "following the character, both skip it")
	assert(mouse.TargetSurface == Enum.NormalId.Back, "and TargetSurface follows Target")
	assert(#world.casts == 1, `one raycast serves both: {#world.casts}`)

	world.camera.CameraSubject = npcHumanoid
	world:step()
	assert(mouse.Target == head, "following the NPC, Target sees the character")
	assert(near(mouse.Hit.Position.Z, -99), "while Hit skips both")
	assert(mouse.TargetSurface == Enum.NormalId.Back, "TargetSurface is Target's face, not Hit's")

	world.camera.CameraSubject = npcHead
	world:step()
	assert(mouse.Target == head and near(mouse.Hit.Position.Z, -19), "a followed part hides nothing, nor its model")

	world.player.Character = nil
	world.camera.CameraSubject = nil
	world:step()
	assert(mouse.Target == head and near(mouse.Hit.Position.Z, -9), "no character, no subject: nothing skipped")

	mouse.TargetFilter = character
	assert(mouse.TargetFilter == character, "TargetFilter reads back")
	assert(mouse.Target == npcHead and near(mouse.Hit.Position.Z, -19), "TargetFilter hides from both")
	mouse.TargetFilter = nil
	assert(mouse.TargetFilter == nil and mouse.Target == head, "and can be cleared")
end

-- Reuse the filter across three, two and zero exclusions without stale entries.
do
	local world = World.new()
	local mouse = world:load()
	local model, character, filter = Instance.new("Model"), Instance.new("Model"), Instance.new("Folder")
	local subject = Instance.new("Humanoid")
	subject.Parent = model
	world.camera.CameraSubject = subject
	world.player.Character = character
	mouse.TargetFilter = filter
	local _ = mouse.Hit, mouse.Target, mouse.Hit
	local a, b = world.casts[1].ignore, world.casts[2].ignore
	assert(#world.casts == 2 and #a == 3 and a[1] == model and a[2] == filter and a[3] == character)
	assert(#b == 2 and b[1] == model and b[2] == filter)
	world.player.Character = filter
	local _ = mouse.Hit
	assert(#world.casts == 2, "a filtered character shares the target cast")
	mouse.TargetFilter = nil
	world.camera.CameraSubject = nil
	world.player.Character = nil
	local _ = mouse.Hit, mouse.Target
	assert(#world.casts == 3 and #world.casts[3].ignore == 0)
end

-- A failed query must not publish a stale key. The next read retries.
do
	local world = World.new()
	local mouse = world:load()
	mouse.TargetFilter = Instance.new("Folder")
	world.cast = function() error("failed raycast") end
	assert(not pcall(function() return mouse.Target end))
	world.cast = function() return nil end
	assert(mouse.Target == nil and mouse.Target == nil and #world.casts == 2)
end

-- 5. One raycast per frame while nothing it depends on changes; a moved cursor,
-- a moved camera, a new filter or the next frame casts again.
do
	local world = World.new()
	local mouse = world:load()
	local function reads()
		local _ = mouse.Hit, mouse.Target, mouse.TargetSurface, mouse.hit, mouse.target
	end
	reads()
	reads()
	assert(#world.casts == 1, `repeated reads: {#world.casts} casts`)
	world.location = Vector2.new(10, 20)
	reads()
	assert(#world.casts == 2, "a moved cursor casts again")
	world.camera.CFrame = CFrame.new(0, 1, 0)
	reads()
	assert(#world.casts == 3, "a moved camera casts again")
	mouse.TargetFilter = Instance.new("Folder")
	reads()
	assert(#world.casts == 4, "a new filter casts again")
	world:step()
	reads()
	assert(#world.casts == 5, "the next frame casts again")
	local _ = mouse.X, mouse.Y, mouse.UnitRay, mouse.Origin, mouse.ViewSizeX
	assert(#world.casts == 5, "coordinates and the ray need no cast")
end

-- 6. TargetSurface is the face of the part's box the ray enters through, in
-- the part's own axes; terrain gives the axis its surface faces most, water
-- and a miss give Right.
do
	local world = World.new()
	local mouse = world:load()
	local result: any = nil
	world.cast = function()
		return result
	end
	local function surface(hit: any): any
		result = hit
		world:step()
		return mouse.TargetSurface
	end

	local box = World.part("Box", CFrame.new(0, 0, -50), Vector3.new(10, 10, 10))
	assert(surface(World.hit(box, Vector3.new(0, 0, -45))) == Enum.NormalId.Back, "a box from the front")
	local original = box.CFrame
	box.CFrame = original * CFrame.Angles(0, math.rad(90), 0)
	assert(mouse.TargetSurface == Enum.NormalId.Left, "same-frame rotation changes the cached face")
	box.CFrame = original
	-- A ball's surface that faces up, met by a ray that entered the box
	-- through its front: Back, not Top.
	assert(surface(World.hit(box, Vector3.new(0, 4, -47), Vector3.new(0, 0.8, 0.6))) == Enum.NormalId.Back, "entry, not normal")

	local turned = World.part("Turned", CFrame.new(0, 0, -50) * CFrame.Angles(0, math.rad(90), 0), Vector3.new(10, 10, 10))
	assert(surface(World.hit(turned, Vector3.new(0, 0, -45))) == Enum.NormalId.Left, "in the part's own axes")

	world.camera.CFrame = CFrame.new(0, 40, -50) * CFrame.Angles(-math.rad(90), 0, 0)
	assert(surface(World.hit(box, Vector3.new(0, 5, -50), Vector3.yAxis)) == Enum.NormalId.Top, "from above")
	world.camera.CFrame = CFrame.new()

	-- The center ray travels along -Z. Parallel faces win exact ties.
	box.CFrame = CFrame.new(5, 5, -50)
	assert(surface(World.hit(box, Vector3.new(0, 0, -45))) == Enum.NormalId.Left)
	box.CFrame = CFrame.new(4.999, 5, -50)
	assert(mouse.TargetSurface == Enum.NormalId.Bottom)
	box.CFrame = CFrame.new(-5, 0, -50)
	assert(mouse.TargetSurface == Enum.NormalId.Right)
	box.CFrame = CFrame.new(0, -5, -50)
	assert(mouse.TargetSurface == Enum.NormalId.Top)
	box.CFrame = CFrame.new(4.999, 4.999, -50)
	assert(mouse.TargetSurface == Enum.NormalId.Back)

	local terrain = Instance.new("Terrain")
	local grass = World.hit(terrain, Vector3.new(0, 0, -30), Vector3.new(0.1, 0.2, 0.97), Enum.Material.Grass)
	assert(surface(grass) == Enum.NormalId.Back, "terrain by its normal")
	local water = World.hit(terrain, Vector3.new(0, 0, -30), Vector3.yAxis, Enum.Material.Water)
	assert(surface(water) == Enum.NormalId.Right, "water is Right")
	assert(surface(nil) == Enum.NormalId.Right, "a miss is Right")
end

-- Character replacement changes Hit's exclusions but leaves Target reusable.
do
	local world = World.new()
	local mouse = world:load()
	for i = 1, 64 do
		local character = Instance.new("Model")
		world.player.Character = character
		local _ = mouse.Target, mouse.Hit, mouse.hit, mouse.TargetSurface
		assert(#world.casts == i + 1 and world.casts[i + 1].ignore[1] == character)
	end
	world:step()
	local _ = mouse.Hit, mouse.Target, mouse.Hit
	assert(#world.casts == 67, "Heartbeat must expire both independent caches")
end

finished()
print("properties.spec: ok")
