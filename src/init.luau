--!strict
-- Indicare: the legacy Mouse (Player:GetMouse()) rebuilt from UserInputService
-- and the current camera, for code written against Mouse. Client only.
-- https://gitlab.com/adiont/iterum/indicare (MIT)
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
	Button1Down = Signal() :: Nuntiare.Signal<()>,
	Button1Up = Signal() :: Nuntiare.Signal<()>,
	Button2Down = Signal() :: Nuntiare.Signal<()>,
	Button2Up = Signal() :: Nuntiare.Signal<()>,
	Idle = Signal() :: Nuntiare.Signal<()>,
	Move = Signal() :: Nuntiare.Signal<()>,
	WheelBackward = Signal() :: Nuntiare.Signal<()>,
	WheelForward = Signal() :: Nuntiare.Signal<()>,
	KeyDown = Signal() :: Nuntiare.Signal<string>,
	KeyUp = Signal() :: Nuntiare.Signal<string>,
}
-- The deprecated lowercase name is the same event, as on Mouse.
local eventsByName: { [string]: any } = table.clone(events) :: any
eventsByName.keyDown = events.KeyDown

local icon = ""
local targetFilter: Instance? = nil

-- Counts frames; a raycast is only reused within one.
local frame = 0

local function camera(): Camera
	local current = Workspace.CurrentCamera
	if current == nil then
		error("Indicare: Workspace has no CurrentCamera", 3)
	end
	return current
end

-- The cursor in viewport pixels, top bar included.
local function location(): Vector2
	return UserInputService:GetMouseLocation()
end

local function unitRay(): Ray
	local at = location()
	return camera():ViewportPointToRay(at.X, at.Y)
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude

type Cast = {
	frame: number,
	origin: Vector3,
	direction: Vector3,
	ignore: { Instance },
	result: RaycastResult?,
}
local casts: { [string]: Cast } = {}

local function sameList(a: { Instance }, b: { Instance }): boolean
	if #a ~= #b then
		return false
	end
	for i, instance in a do
		if b[i] ~= instance then
			return false
		end
	end
	return true
end

local function cast(kind: string, ray: Ray, ignore: { Instance }): RaycastResult?
	local last = casts[kind]
	if
		last ~= nil
		and last.frame == frame
		and last.origin == ray.Origin
		and last.direction == ray.Direction
		and sameList(last.ignore, ignore)
	then
		return last.result
	end
	params.FilterDescendantsInstances = ignore
	local result = Workspace:Raycast(ray.Origin, ray.Direction * REACH, params)
	casts[kind] = { frame = frame, origin = ray.Origin, direction = ray.Direction, ignore = ignore, result = result }
	return result
end

-- Target and TargetSurface look through TargetFilter and through the model of
-- the Humanoid the camera follows (not a part the camera follows).
local function targetIgnores(): { Instance }
	local ignore: { Instance } = {}
	local subject = camera().CameraSubject
	if subject ~= nil and subject:IsA("Humanoid") and subject.Parent ~= nil then
		table.insert(ignore, subject.Parent)
	end
	if targetFilter ~= nil then
		table.insert(ignore, targetFilter)
	end
	return ignore
end

local function targetCast(): (Ray, RaycastResult?)
	local ray = unitRay()
	return ray, cast("target", ray, targetIgnores())
end

-- Hit also looks through the local character, even when the camera follows
-- something else and Target would name a part of it.
local function hitCast(): (Ray, RaycastResult?)
	local ray = unitRay()
	local ignore = targetIgnores()
	local player = Players.LocalPlayer
	local character = if player ~= nil then player.Character else nil
	if character ~= nil and table.find(ignore, character) == nil then
		table.insert(ignore, character)
		return ray, cast("hit", ray, ignore)
	end
	return ray, cast("target", ray, ignore)
end

-- A CFrame at `at` facing along the unit vector `look`, built as Mouse builds
-- Hit and Origin: up is +Y unless `look` is within about 8 degrees of
-- vertical, where it is +X. CFrame.lookAt keeps +Y much closer to vertical.
local function facing(at: Vector3, look: Vector3): CFrame
	local up = if math.abs(look.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	up = (up - look * look:Dot(up)).Unit
	local right = look:Cross(up).Unit
	return CFrame.fromMatrix(at, right, (-look):Cross(right), -look)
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
	if result == nil or result.Material == Enum.Material.Water then
		return Enum.NormalId.Right
	end
	local part = result.Instance
	if part:IsA("Terrain") then
		return dominant(result.Normal)
	end
	local frame = part.CFrame
	local origin = frame:PointToObjectSpace(ray.Origin)
	local direction = frame:VectorToObjectSpace(ray.Direction)
	local half = part.Size / 2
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
	return face
end

local function hit(): CFrame
	local ray, result = hitCast()
	local position = if result ~= nil then result.Position else ray.Origin + ray.Direction * MISS
	return facing(position, ray.Direction)
end

local function target(): BasePart?
	local _, result = targetCast()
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
		return surfaceOf(targetCast())
	end,
	Origin = function()
		local ray = unitRay()
		return facing(ray.Origin, ray.Direction)
	end,
	UnitRay = unitRay,
	X = function()
		local topLeft = inset()
		return math.floor(location().X - topLeft.X)
	end,
	Y = function()
		local topLeft = inset()
		return math.floor(location().Y - topLeft.Y)
	end,
	ViewSizeX = function()
		local topLeft, bottomRight = inset()
		return camera().ViewportSize.X - topLeft.X - bottomRight.X
	end,
	ViewSizeY = function()
		local topLeft, bottomRight = inset()
		return camera().ViewportSize.Y - 2 * topLeft.Y - bottomRight.Y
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
			return getter()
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
local function began(input: InputObject, processed: boolean)
	if processed then
		return
	end
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
		busy = true
		events.Button1Down:FireImmediate()
	elseif kind == Enum.UserInputType.MouseButton2 then
		busy = true
		events.Button2Down:FireImmediate()
	elseif kind == Enum.UserInputType.Keyboard then
		events.KeyDown:FireImmediate(keyString(input))
	end
end

local function ended(input: InputObject, processed: boolean)
	if processed then
		return
	end
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
		busy = true
		events.Button1Up:FireImmediate()
	elseif kind == Enum.UserInputType.MouseButton2 then
		busy = true
		events.Button2Up:FireImmediate()
	elseif kind == Enum.UserInputType.Keyboard then
		events.KeyUp:FireImmediate(keyString(input))
	end
end

local function changed(input: InputObject, processed: boolean)
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch then
		busy = true
		events.Move:FireImmediate()
	elseif kind == Enum.UserInputType.MouseWheel and not processed then
		busy = true
		if input.Position.Z > 0 then
			events.WheelForward:FireImmediate()
		elseif input.Position.Z < 0 then
			events.WheelBackward:FireImmediate()
		end
	end
end

local function heartbeat()
	frame += 1
	if busy then
		busy = false
	else
		events.Idle:FireImmediate()
	end
end

Nuntiare.runOwned(function()
	UserInputService.InputBegan:Connect(began)
	UserInputService.InputEnded:Connect(ended)
	UserInputService.InputChanged:Connect(changed)
	RunService.Heartbeat:Connect(heartbeat)
end)

return (mouse :: any) :: Mouse
