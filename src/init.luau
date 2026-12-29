--!strict
-- Indicare: the legacy Mouse (Player:GetMouse()) rebuilt from UserInputService
-- and the current camera, for code written against Mouse. Client only.
-- https://github.com/struere/indicare (MIT)
--
-- Every rule below was measured against the real Mouse in Studio with
-- tools/studio/compare.py, which also checks this module against it.
--
-- Properties are computed when read, from the cursor and camera as they are at
-- that moment, so Hit and Target inside Button1Down describe that click. A
-- raycast is reused for the rest of the frame while the cursor, camera and
-- filters stay put. Events are Nuntiare signals fired from UserInputService's
-- own listeners with FireImmediate, so a deferred place does not defer them
-- twice. The listeners are made on Nuntiare's own thread, so destroying the
-- script that first required this module does not stop them.

local Nuntiare = require(script.Nuntiare)

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- The mouse ray finds parts up to REACH studs away; on a miss, Hit is MISS
-- studs along it.
local REACH = 2048
local MISS = 10000

-- Mouse's own identity, as tostring and its error messages give it.
local NAME = "Instance"
local CLASS = "PlayerMouse"

-- Mouse's events as scripts see them: they connect and wait, and only
-- Indicare fires them.
export type Event<T...> = {
	Connect: (self: Event<T...>, callback: (T...) -> ()) -> Nuntiare.Connection,
	ConnectAsync: (self: Event<T...>, callback: (T...) -> ()) -> Nuntiare.Connection,
	Once: (self: Event<T...>, callback: (T...) -> ()) -> Nuntiare.Connection,
	Wait: (self: Event<T...>) -> T...,
}

export type Mouse = {
	Hit: CFrame,
	Icon: string,
	Origin: CFrame,
	Target: BasePart?,
	TargetFilter: Instance?,
	TargetSurface: Enum.NormalId,
	UnitRay: Ray,
	ViewSizeX: number,
	ViewSizeY: number,
	X: number,
	Y: number,
	hit: CFrame,
	target: BasePart?,
	Name: string,
	ClassName: string,
	Parent: nil,
	IsA: (self: Mouse, className: string) -> boolean,

	Button1Down: Event<()>,
	Button1Up: Event<()>,
	Button2Down: Event<()>,
	Button2Up: Event<()>,
	Idle: Event<()>,
	Move: Event<()>,
	WheelBackward: Event<()>,
	WheelForward: Event<()>,
	KeyDown: Event<string>,
	KeyUp: Event<string>,
	keyDown: Event<string>,
}

local Signal = Nuntiare.new
local events = {
	Button1Down = Signal("Roblox") :: Nuntiare.Signal<()>,
	Button1Up = Signal("Roblox") :: Nuntiare.Signal<()>,
	Button2Down = Signal("Roblox") :: Nuntiare.Signal<()>,
	Button2Up = Signal("Roblox") :: Nuntiare.Signal<()>,
	Idle = Signal("Roblox") :: Nuntiare.Signal<()>,
	Move = Signal("Roblox") :: Nuntiare.Signal<()>,
	WheelBackward = Signal("Roblox") :: Nuntiare.Signal<()>,
	WheelForward = Signal("Roblox") :: Nuntiare.Signal<()>,
	KeyDown = Signal("Roblox") :: Nuntiare.Signal<string>,
	KeyUp = Signal("Roblox") :: Nuntiare.Signal<string>,
}
-- The deprecated lowercase name is the same event, as on Mouse.
local eventsByName: { [string]: any } = table.clone(events) :: any
eventsByName.keyDown = events.KeyDown

local icon = ""
local targetFilter: Instance? = nil

local NO_CAMERA = "Indicare: Workspace has no CurrentCamera"
local CAMERA_MISSING: any = table.freeze({})

local function camera(): Camera?
	return Workspace.CurrentCamera
end

-- The cursor in viewport pixels, top bar included.
local function location(): Vector2
	return UserInputService:GetMouseLocation()
end

local function unitRay(): Ray?
	local current = camera()
	if current == nil then
		return nil
	end
	local at = location()
	return current:ViewportPointToRay(at.X, at.Y)
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude

type Cast = {
	valid: boolean?,
	origin: Vector3?,
	direction: Vector3?,
	ignore1: Instance?,
	ignore2: Instance?,
	ignore3: Instance?,
	result: RaycastResult?,
	hit: CFrame?,
	surface: Enum.NormalId?,
	partFrame: CFrame?,
	partSize: Vector3?,
}

local function newCast(): Cast
	return {
		valid = false,
		origin = nil,
		direction = nil,
		ignore1 = nil,
		ignore2 = nil,
		ignore3 = nil,
		result = nil,
		hit = nil,
		surface = nil,
		partFrame = nil,
		partSize = nil,
	}
end

local targetCache, hitCache = newCast(), newCast()
local filter: { Instance } = table.create(3)
local dirty = false

-- RaycastParams copies the filter. Only rebuild its dense prefix on a miss.
-- Publish the key after Raycast succeeds, so an error cannot cache a miss.
local function cast(forHit: boolean): (Ray?, RaycastResult?, Cast?)
	local current = camera()
	if current == nil then
		return nil, nil, nil
	end
	local at = location()
	local ray = current:ViewportPointToRay(at.X, at.Y)
	local subject = current.CameraSubject
	local first = if subject ~= nil and subject:IsA("Humanoid") then subject.Parent else nil
	local second = targetFilter
	if first == nil then
		first, second = second, nil
	end
	local third: Instance? = nil
	local last = targetCache
	if forHit then
		local player = Players.LocalPlayer
		local character = if player ~= nil then player.Character else nil
		if character ~= nil and character ~= first and character ~= second then
			third = character
			last = hitCache
		end
	end
	local origin, direction = ray.Origin, ray.Direction
	if last.valid and last.origin == origin and last.direction == direction
		and last.ignore1 == first and last.ignore2 == second and last.ignore3 == third then
		return ray, last.result, last
	end
	dirty = true
	table.clear(filter)
	if first then table.insert(filter, first) end
	if second then table.insert(filter, second) end
	if third then table.insert(filter, third) end
	params.FilterDescendantsInstances = filter
	local result = Workspace:Raycast(origin, direction * REACH, params)
	last.origin, last.direction = origin, direction
	last.ignore1, last.ignore2, last.ignore3 = first, second, third
	last.result, last.hit, last.valid = result, nil, true
	last.surface = nil
	return ray, result, last
end

-- A CFrame at `at` facing along the unit vector `look`, built as Mouse builds
-- Hit and Origin: up is +Y unless `look` is within about 8 degrees of
-- vertical, where it is +X. CFrame.lookAt keeps +Y much closer to vertical.
local function facing(at: Vector3, look: Vector3): CFrame
	local up = if math.abs(look.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	up = (up - look * look:Dot(up)).Unit
	local right = look:Cross(up).Unit
	local back = -look
	return CFrame.fromMatrix(at, right, back:Cross(right), back)
end

local function dominant(normal: Vector3): Enum.NormalId
	local x, y, z = math.abs(normal.X), math.abs(normal.Y), math.abs(normal.Z)
	if x >= y and x >= z then
		return if normal.X > 0 then Enum.NormalId.Right else Enum.NormalId.Left
	elseif y >= z then
		return if normal.Y > 0 then Enum.NormalId.Top else Enum.NormalId.Bottom
	end
	return if normal.Z > 0 then Enum.NormalId.Back else Enum.NormalId.Front
end

-- Mouse names the face of the part's box that the ray enters through, not the
-- face it hits: on a ball, a cylinder or a wedge's slope these differ. Terrain
-- gives the axis its surface faces most, water always Right, a miss Right.
local function surfaceOf(ray: Ray, result: RaycastResult?): Enum.NormalId
	local cached = targetCache.surface
	if cached and result then
		local part = result.Instance
		if targetCache.partFrame == part.CFrame and targetCache.partSize == part.Size then
			return cached
		end
	end
	if result == nil or result.Material == Enum.Material.Water then
		return Enum.NormalId.Right
	end
	local part = result.Instance
	if part:IsA("Terrain") then
		return dominant(result.Normal)
	end
	-- A part can move or resize during the same frame. Reuse the face only
	-- while the box and the cached raycast still match.
	local frame, size = part.CFrame, part.Size
	local origin = frame:PointToObjectSpace(ray.Origin)
	local direction = frame:VectorToObjectSpace(ray.Direction)
	local half = size / 2
	local entry, face = -math.huge, Enum.NormalId.Right
	if direction.X ~= 0 then
		local t = ((if direction.X > 0 then -half.X else half.X) - origin.X) / direction.X
		if t > entry then
			entry, face = t, if direction.X > 0 then Enum.NormalId.Left else Enum.NormalId.Right
		end
	end
	if direction.Y ~= 0 then
		local t = ((if direction.Y > 0 then -half.Y else half.Y) - origin.Y) / direction.Y
		if t > entry then
			entry, face = t, if direction.Y > 0 then Enum.NormalId.Bottom else Enum.NormalId.Top
		end
	end
	if direction.Z ~= 0 then
		local t = ((if direction.Z > 0 then -half.Z else half.Z) - origin.Z) / direction.Z
		if t > entry then
			face = if direction.Z > 0 then Enum.NormalId.Front else Enum.NormalId.Back
		end
	end
	-- Mouse breaks exact edge ties in X, Y, Z order, including a ray
	-- parallel to a face. A parallel axis has no entry time of its own.
	if direction.X == 0 and math.abs(origin.X) == half.X then
		face = if origin.X < 0 then Enum.NormalId.Left else Enum.NormalId.Right
	elseif direction.Y == 0 and math.abs(origin.Y) == half.Y
		and (face == Enum.NormalId.Front or face == Enum.NormalId.Back) then
		face = if origin.Y < 0 then Enum.NormalId.Bottom else Enum.NormalId.Top
	end
	targetCache.surface, targetCache.partFrame, targetCache.partSize = face, frame, size
	return face
end

local function hit(): any
	local ray, result, last = cast(true)
	if ray == nil or last == nil then
		return CAMERA_MISSING
	end
	local cached = last.hit
	if cached then
		return cached
	end
	local position = if result ~= nil then result.Position else ray.Origin + ray.Direction * MISS
	local value = facing(position, ray.Direction)
	last.hit = value
	return value
end

local function target(): any
	local ray, result = cast(false)
	if ray == nil then
		return CAMERA_MISSING
	end
	return if result ~= nil then result.Instance else nil
end

-- X and Y are whole pixels below the top bar, as ScreenGui coordinates are.
-- ViewSizeY takes the top inset off twice (a 616-pixel viewport under the
-- 58-pixel top bar gives 500, at every window size measured); ViewSizeX is
-- the full width.
local function inset(): (Vector2, Vector2)
	return GuiService:GetGuiInset()
end

local getters: { [string]: () -> any } = {
	Hit = hit,
	hit = hit,
	Target = target,
	target = target,
	TargetSurface = function()
		local ray, result = cast(false)
		if ray == nil then
			return CAMERA_MISSING
		end
		return surfaceOf(ray, result)
	end,
	Origin = function()
		local ray = unitRay()
		if ray == nil then
			return CAMERA_MISSING
		end
		return facing(ray.Origin, ray.Direction)
	end,
	UnitRay = function()
		local ray = unitRay()
		if ray == nil then
			return CAMERA_MISSING
		end
		return ray
	end,
	X = function()
		local topLeft = inset()
		return math.floor(location().X - topLeft.X)
	end,
	Y = function()
		local topLeft = inset()
		return math.floor(location().Y - topLeft.Y)
	end,
	ViewSizeX = function()
		local current = camera()
		if current == nil then
			return CAMERA_MISSING
		end
		local topLeft, bottomRight = inset()
		return current.ViewportSize.X - topLeft.X - bottomRight.X
	end,
	ViewSizeY = function()
		local current = camera()
		if current == nil then
			return CAMERA_MISSING
		end
		local topLeft, bottomRight = inset()
		return current.ViewportSize.Y - 2 * topLeft.Y - bottomRight.Y
	end,
	Icon = function()
		return icon
	end,
	TargetFilter = function()
		return targetFilter
	end,
	Name = function()
		return NAME
	end,
	ClassName = function()
		return CLASS
	end,
	Parent = function()
		return nil
	end,
}

local ANCESTRY = { [CLASS] = true, Mouse = true, Instance = true }
local methods = {
	IsA = function(_, className: string): boolean
		return ANCESTRY[className] == true
	end,
}

local function missing(key: any): never
	error(`{tostring(key)} is not a valid member of {CLASS} "{NAME}"`, 0)
end

local mouse = setmetatable({}, {
	__index = function(_, key: any): any
		local getter = getters[key]
		if getter ~= nil then
			local value = getter()
			if value == CAMERA_MISSING then
				error(NO_CAMERA, 2)
			end
			return value
		end
		return eventsByName[key] or methods[key] or missing(key)
	end,
	__newindex = function(_, key: any, value: any)
		if key == "Icon" then
			if type(value) == "number" then
				value = tostring(value)
			elseif type(value) ~= "string" then
				error(`Unable to assign property Icon. ContentId expected, got {typeof(value)}`, 0)
			end
			icon = value
			UserInputService.MouseIcon = value
		elseif key == "TargetFilter" then
			if value ~= nil and typeof(value) ~= "Instance" then
				error(`Unable to assign property TargetFilter. Instance expected, got {typeof(value)}`, 0)
			end
			targetFilter = value
		elseif getters[key] ~= nil or eventsByName[key] ~= nil or methods[key] ~= nil then
			error(`Unable to assign property {key}. Property is read only`, 0)
		else
			missing(key)
		end
	end,
	__tostring = function()
		return NAME
	end,
})

-- Legacy KeyDown/KeyUp strings: the key code's low byte, so letters and digits
-- are themselves, the arrow keys are "\17" to "\20" and Left Shift is "0".
local function keyString(input: InputObject): string
	return string.char(input.KeyCode.Value % 256)
end

-- Whether a mouse event happened this frame; Idle fires on frames without one.
local busy = false

-- Input a GUI took (gameProcessed) does not reach the buttons, wheel or keys,
-- but the cursor moving over a GUI still fires Move.
local MouseButton1 = Enum.UserInputType.MouseButton1
local MouseButton2 = Enum.UserInputType.MouseButton2
local Touch = Enum.UserInputType.Touch
local Keyboard = Enum.UserInputType.Keyboard
local MouseMovement = Enum.UserInputType.MouseMovement
local MouseWheel = Enum.UserInputType.MouseWheel

local function began(input: InputObject, processed: boolean)
	if processed then
		return
	end
	local kind = input.UserInputType
	if kind == MouseButton1 or kind == Touch then
		busy = true
		events.Button1Down:FireImmediate()
	elseif kind == MouseButton2 then
		busy = true
		events.Button2Down:FireImmediate()
	elseif kind == Keyboard then
		events.KeyDown:FireImmediate(keyString(input))
	end
end

local function ended(input: InputObject, processed: boolean)
	if processed then
		return
	end
	local kind = input.UserInputType
	if kind == MouseButton1 or kind == Touch then
		busy = true
		events.Button1Up:FireImmediate()
	elseif kind == MouseButton2 then
		busy = true
		events.Button2Up:FireImmediate()
	elseif kind == Keyboard then
		events.KeyUp:FireImmediate(keyString(input))
	end
end

local function changed(input: InputObject, processed: boolean)
	local kind = input.UserInputType
	if kind == MouseMovement or kind == Touch then
		busy = true
		events.Move:FireImmediate()
	elseif kind == MouseWheel and not processed then
		busy = true
		if input.Position.Z > 0 then
			events.WheelForward:FireImmediate()
		elseif input.Position.Z < 0 then
			events.WheelBackward:FireImmediate()
		end
	end
end

local idle = events.Idle
local function heartbeat()
	-- Release instance references even if no property is ever read again.
	if dirty then
		dirty = false
		if targetCache.valid then table.clear(targetCache) end
		if hitCache.valid then table.clear(hitCache) end
		if #filter > 0 then
			table.clear(filter)
			params.FilterDescendantsInstances = filter
		end
	end
	if busy then
		busy = false
	else
		idle:FireImmediate()
	end
end

Nuntiare.runOwned(function()
	UserInputService.InputBegan:Connect(began)
	UserInputService.InputEnded:Connect(ended)
	UserInputService.InputChanged:Connect(changed)
	RunService.Heartbeat:Connect(heartbeat)
end)

return (mouse :: any) :: Mouse
