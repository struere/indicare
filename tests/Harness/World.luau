--!strict
-- A stand-in for the client Indicare runs in: the services it reads, a camera
-- with a plain pinhole projection, input signals the spec fires, and a
-- Workspace:Raycast the spec answers. Parts, models and humanoids are Lune's
-- own Instances, so typeof, IsA and IsDescendantOf behave as in Roblox.
--
-- Example:
--	local world = World.new()
--	local mouse = world:load()
--	world.cast = function(origin, direction, ignore) return nil end
--	world:move(400, 300)
--	print(mouse.Hit)

local roblox = require("@lune/roblox")
local task = require("@lune/task")

local Loader = require("./Loader")

local Vector2 = roblox.Vector2
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame
local Ray = roblox.Ray
local Enum = roblox.Enum

export type Cast = {
	origin: any,
	direction: any,
	ignore: { any },
}

local World = {}
World.__index = World

local function signal(): any
	local handlers: { (...any) -> () } = {}
	local threads: { thread } = {}
	return {
		handlers = handlers,
		threads = threads,
		Connect = function(_, handler: (...any) -> ())
			table.insert(handlers, handler)
			table.insert(threads, coroutine.running())
			return {
				Disconnect = function() end,
			}
		end,
		fire = function(_, ...: any)
			for _, handler in handlers do
				handler(...)
			end
		end,
	}
end

function World.new(): any
	local self = setmetatable({}, World) :: any
	-- The cursor in viewport pixels, top bar included, as GetMouseLocation.
	self.location = Vector2.new(400, 300)
	self.topLeft = Vector2.new(0, 58)
	self.bottomRight = Vector2.new(0, 0)
	self.casts = {} :: { Cast }
	-- Answers each raycast; nil means a miss. Gets the origin, the full
	-- direction (length = reach) and the ignore list.
	self.cast = function(_origin: any, _direction: any, _ignore: { any }): any
		return nil
	end

	self.camera = {
		CFrame = CFrame.new(),
		ViewportSize = Vector2.new(800, 600),
		CameraSubject = nil :: any,
		-- 90 degrees vertically; the ray starts 0.1 studs in front, as in Roblox.
		ViewportPointToRay = function(camera: any, x: number, y: number): any
			local half = camera.ViewportSize / 2
			local look = Vector3.new((x - half.X) / half.Y, -(y - half.Y) / half.Y, -1).Unit
			local direction = camera.CFrame:VectorToWorldSpace(look)
			return Ray.new(camera.CFrame.Position + direction * 0.1, direction)
		end,
	}

	local workspace = {
		CurrentCamera = self.camera,
		Raycast = function(_, origin: any, direction: any, params: any): any
			local ignore = table.clone(params.FilterDescendantsInstances)
			table.insert(self.casts, { origin = origin, direction = direction, ignore = ignore })
			return self.cast(origin, direction, ignore)
		end,
	}
	self.workspace = workspace
	self.player = { Character = nil :: any }
	self.input = {
		InputBegan = signal(),
		InputEnded = signal(),
		InputChanged = signal(),
		MouseIcon = "",
		GetMouseLocation = function()
			return self.location
		end,
	}
	self.heartbeat = signal()
	self.services = {
		GuiService = {
			GetGuiInset = function()
				return self.topLeft, self.bottomRight
			end,
		},
		Players = { LocalPlayer = self.player },
		RunService = { Heartbeat = self.heartbeat },
		UserInputService = self.input,
		Workspace = workspace,
	}
	self.warnings = {} :: { string }
	return self
end

-- Requires src/init.luau against this world.
function World.load(self: any): any
	local services = self.services
	local game = {
		GetService = function(_, name: string)
			return assert(services[name], `World: no service {name}`)
		end,
	}
	local loader = Loader.new({
		game = game,
		task = task,
		warn = function(...: any)
			local parts = {}
			for i = 1, select("#", ...) do
				parts[i] = tostring(select(i, ...))
			end
			table.insert(self.warnings, table.concat(parts, " "))
		end,
		RaycastParams = {
			new = function()
				return { FilterType = nil, FilterDescendantsInstances = {} }
			end,
		},
	})
	return loader:require("src/init.luau")
end

-- Moves the cursor to viewport pixel (x, y) and reports the move.
function World.move(self: any, x: number, y: number)
	self.location = Vector2.new(x, y)
	self.input.InputChanged:fire(
		{ UserInputType = Enum.UserInputType.MouseMovement, KeyCode = Enum.KeyCode.Unknown, Position = Vector3.new(x, y, 0) },
		false
	)
end

function World.input(kind: any, key: any?, position: any?): any
	return { UserInputType = kind, KeyCode = key or Enum.KeyCode.Unknown, Position = position or Vector3.zero }
end

function World.began(self: any, kind: any, key: any?, processed: boolean?)
	self.input.InputBegan:fire(World.input(kind, key), processed == true)
end

function World.ended(self: any, kind: any, key: any?, processed: boolean?)
	self.input.InputEnded:fire(World.input(kind, key), processed == true)
end

function World.wheel(self: any, z: number, processed: boolean?)
	self.input.InputChanged:fire(World.input(Enum.UserInputType.MouseWheel, nil, Vector3.new(0, 0, z)), processed == true)
end

function World.step(self: any)
	self.heartbeat:fire(1 / 60)
end

-- A raycast result at `position` on `instance`.
function World.hit(instance: any, position: any, normal: any?, material: any?): any
	return {
		Instance = instance,
		Position = position,
		Normal = normal or Vector3.new(0, 0, 1),
		Material = material or Enum.Material.Plastic,
	}
end

function World.part(name: string, cframe: any, size: any, parent: any?, class: string?): any
	local part = roblox.Instance.new(class or "Part")
	part.Name = name
	part.CFrame = cframe
	part.Size = size
	part.Parent = parent
	return part
end

-- Whether `instance` is one of `ignore` or inside one.
function World.ignored(instance: any, ignore: { any }): boolean
	for _, ancestor in ignore do
		if instance == ancestor or instance:IsDescendantOf(ancestor) then
			return true
		end
	end
	return false
end

return World
