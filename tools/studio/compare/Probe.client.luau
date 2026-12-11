-- Compares Indicare with the real Mouse in a Studio Play session. Builds a
-- test scene on the client, then answers tools/studio/compare.py through the
-- BindableFunction ReplicatedStorage.IndicareProbe (execute_luau calls it).
-- Commands: sample, pose <name>, filter <on|off>, lock <on|off>, events,
-- idle, icon <value>.

local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Indicare = require(ReplicatedStorage:WaitForChild("Indicare"))
local real = Players.LocalPlayer:GetMouse()
local mice = { real = real, ind = Indicare }

-- The scene: one of each kind of thing a mouse ray can meet.
local scene = Instance.new("Folder")
scene.Name = "Scene"
local function part(name: string, props: { [string]: any }, class: string?, parent: Instance?): BasePart
	local p = Instance.new(class or "Part") :: BasePart
	p.Name = name
	p.Anchored = true
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent or scene
	return p
end
local cube = Vector3.new(6, 6, 6)
part("Floor", { Size = Vector3.new(400, 2, 400), CFrame = CFrame.new(0, -1, 0) })
part("Rotated", { Size = cube, CFrame = CFrame.new(-14, 5, -4) * CFrame.Angles(0.4, 0.7, 0.2) })
part("Wedge", { Size = Vector3.new(6, 6, 8), CFrame = CFrame.new(14, 3, -4) * CFrame.Angles(0, 0.5, 0) }, "WedgePart")
part("CornerWedge", { Size = Vector3.new(6, 6, 6), CFrame = CFrame.new(-4, 3, -20) * CFrame.Angles(0, -0.3, 0) }, "CornerWedgePart")
part("Cylinder", { Shape = Enum.PartType.Cylinder, Size = Vector3.new(6, 5, 5), CFrame = CFrame.new(6, 3, -20) * CFrame.Angles(0, 0.3, 0.2) })
part("Ball", { Shape = Enum.PartType.Ball, Size = cube, CFrame = CFrame.new(0, 4, -12) })
part("NoQuery", { CanCollide = false, CanQuery = false, Size = cube, CFrame = CFrame.new(-8, 4, 8) })
part("Invisible", { Transparency = 1, Size = cube, CFrame = CFrame.new(0, 4, 10) })
part("NoCollide", { CanCollide = false, Size = cube, CFrame = CFrame.new(8, 4, 8) })
part("Glass", { Transparency = 0.5, Size = cube, CFrame = CFrame.new(-20, 4, 8) })
part("Ghost", { LocalTransparencyModifier = 1, Size = cube, CFrame = CFrame.new(20, 4, 8) })
local filtered = Instance.new("Model")
filtered.Name = "Filtered"
part("Inside", { Size = cube, CFrame = CFrame.new(-26, 4, -6), Color = Color3.new(1, 0, 0) }, nil, filtered)
filtered.Parent = scene

-- Another humanoid, to tell "the local character" from "any character".
local npc = Instance.new("Model")
npc.Name = "Npc"
local root = part("HumanoidRootPart", { Size = Vector3.new(2, 2, 1), CFrame = CFrame.new(26, 3, 6) }, nil, npc)
part("Head", { Size = Vector3.new(2, 1, 1), CFrame = CFrame.new(26, 4.5, 6) }, nil, npc)
part("Torso", { Size = Vector3.new(2, 2, 1), CFrame = CFrame.new(26, 3, 6.01) }, nil, npc)
npc.PrimaryPart = root
Instance.new("Humanoid").Parent = npc
npc.Parent = scene

-- Walls for the reach poses, each alone on its own heading from REACH_EYE.
local REACH_EYE = Vector3.new(0, 600, 0)
-- Each wall's near face is (distance - 1) studs from REACH_EYE, and the
-- mouse ray starts 0.1 studs in front of the camera.
local DISTANCES = { 990, 2047, 2048.5, 2049.05, 2049.5, 2051, 4990, 9990 }
local function heading(i: number): Vector3
	local angle = math.rad(i * 360 / #DISTANCES)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end
for i, distance in DISTANCES do
	local at = REACH_EYE + heading(i) * distance
	part(`Wall{distance}`, { Size = Vector3.new(100, 1000, 2), CFrame = CFrame.lookAt(at, REACH_EYE) })
end
scene.Parent = Workspace

local terrain = Workspace.Terrain
terrain:FillBlock(CFrame.new(-30, 1, -30), Vector3.new(16, 4, 16), Enum.Material.Water)
terrain:FillBlock(CFrame.new(30, 1, -30), Vector3.new(16, 4, 16), Enum.Material.Grass)

-- A button over the viewport, for events over GUI.
local gui = Instance.new("ScreenGui")
gui.Name = "ProbeGui"
gui.ResetOnSpawn = false
local button = Instance.new("TextButton")
button.Name = "Button"
button.Size = UDim2.fromOffset(120, 60)
button.Position = UDim2.fromOffset(20, 20)
button.Text = "Probe"
button.Parent = gui
local frame = Instance.new("Frame")
frame.Name = "Frame"
frame.Size = UDim2.fromOffset(120, 60)
frame.Position = UDim2.fromOffset(160, 20)
frame.Active = false
frame.Parent = gui
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local camera = Workspace.CurrentCamera
camera.CameraType = Enum.CameraType.Scriptable
local poses: { [string]: CFrame } = {
	scene = CFrame.lookAt(Vector3.new(0, 30, 50), Vector3.new(0, 2, 0)),
	sky = CFrame.lookAt(Vector3.new(0, 10, 0), Vector3.new(0, 1000, 1)),
	down = CFrame.lookAt(Vector3.new(3, 40, 3), Vector3.new(3, 0, 2.9)),
}
for i, distance in DISTANCES do
	poses[`reach{distance}`] = CFrame.lookAt(REACH_EYE, REACH_EYE + heading(i))
end
-- Steep looks, for where Hit's orientation switches its up axis.
for _, pitch in { 60, 80, 81.5, 82.3, 85, 89.9, 90 } do
	local angle = math.rad(pitch)
	local look = Vector3.new(0.3 * math.cos(angle), -math.sin(angle), -math.cos(angle)).Unit
	poses[`pitch{pitch}`] = CFrame.lookAt(Vector3.new(5, 50, 5), Vector3.new(5, 50, 5) + look, Vector3.xAxis)
end
camera.CFrame = poses.scene
-- A part under the camera, as viewmodels are.
part("CameraPart", { Size = cube, CFrame = CFrame.new(-26, 4, 20) }, nil, camera)

local POINTS: { [string]: Vector3 } = {
	water = Vector3.new(-30, 2.5, -30),
	grass = Vector3.new(30, 2.5, -30),
}

local locked = false
local pose = poses.scene
RunService:BindToRenderStep("IndicareProbe", Enum.RenderPriority.Camera.Value + 1, function()
	-- The camera scripts take the camera back when the character spawns.
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = pose
	if locked then
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
	end
end)

local function cf(value: CFrame): { number }
	return { value:GetComponents() }
end
local function v3(value: Vector3): { number }
	return { value.X, value.Y, value.Z }
end

local function snapshot(mouse: any): { [string]: any }
	local target = mouse.Target
	return {
		X = mouse.X,
		Y = mouse.Y,
		ViewSizeX = mouse.ViewSizeX,
		ViewSizeY = mouse.ViewSizeY,
		Hit = cf(mouse.Hit),
		Origin = cf(mouse.Origin),
		Target = if target then target:GetFullName() else nil,
		TargetSurface = mouse.TargetSurface.Name,
		RayOrigin = v3(mouse.UnitRay.Origin),
		RayDirection = v3(mouse.UnitRay.Direction),
		Icon = mouse.Icon,
		TargetFilter = if mouse.TargetFilter then mouse.TargetFilter:GetFullName() else nil,
	}
end

-- What a plain raycast along the real Mouse's ray meets, for working out
-- the rules behind TargetSurface and the filters.
local function diagnose(): { [string]: any }?
	local ray = real.UnitRay
	local params = RaycastParams.new()
	local result = Workspace:Raycast(ray.Origin, ray.Direction * 20000, params)
	if result == nil then
		return nil
	end
	local instance = result.Instance :: BasePart
	return {
		instance = instance:GetFullName(),
		normal = v3(result.Normal),
		material = result.Material.Name,
		objectNormal = v3(instance.CFrame:VectorToObjectSpace(result.Normal)),
		objectPoint = v3(instance.CFrame:PointToObjectSpace(result.Position)),
		size = v3(instance.Size),
	}
end

local function environment(): { [string]: any }
	local topLeft, bottomRight = GuiService:GetGuiInset()
	return {
		location = { UserInputService:GetMouseLocation().X, UserInputService:GetMouseLocation().Y },
		inset = { topLeft.X, topLeft.Y, bottomRight.X, bottomRight.Y },
		viewport = { camera.ViewportSize.X, camera.ViewportSize.Y },
		camera = cf(camera.CFrame),
		mouseBehavior = UserInputService.MouseBehavior.Name,
		mouseIcon = UserInputService.MouseIcon,
		diagnosis = diagnose(),
		character = if Players.LocalPlayer.Character then Players.LocalPlayer.Character:GetFullName() else nil,
	}
end

-- Events from both mice, each with what its own mouse said at that moment.
local frameCount = 0
RunService.Heartbeat:Connect(function()
	frameCount += 1
end)
local log: { any } = {}
local MAX_LOG = 400
local idle = { real = 0, ind = 0 }
local NAMES = {
	"Button1Down",
	"Button1Up",
	"Button2Down",
	"Button2Up",
	"Move",
	"WheelForward",
	"WheelBackward",
	"KeyDown",
	"KeyUp",
}
for source, mouse in mice do
	for _, name in NAMES do
		mouse[name]:Connect(function(...)
			if #log >= MAX_LOG then
				return
			end
			local target = mouse.Target
			table.insert(log, {
				source = source,
				name = name,
				args = { ... },
				frame = frameCount,
				clock = os.clock(),
				X = mouse.X,
				Y = mouse.Y,
				Hit = v3(mouse.Hit.Position),
				Target = if target then target:GetFullName() else nil,
			})
		end)
	end
	mouse.Idle:Connect(function()
		idle[source] += 1
	end)
end

local commands = {}
function commands.sample()
	return { real = snapshot(real), ind = snapshot(Indicare), env = environment() }
end
-- Where a scene part, the camera part or a named point is, in the
-- coordinates user_mouse_input takes (the viewport below the top bar).
function commands.screen(name: string)
	local at = POINTS[name]
	local characterPart = string.match(name, "^character:(.+)$")
	if characterPart ~= nil then
		local character = assert(Players.LocalPlayer.Character, "no character")
		at = (character:FindFirstChild(characterPart, true) :: BasePart).Position
	elseif at == nil then
		local found = scene:FindFirstChild(name, true) or camera:FindFirstChild(name)
		at = assert(found, `no part {name}`).Position
	end
	local point, visible = camera:WorldToScreenPoint(at)
	return { x = math.round(point.X), y = math.round(point.Y), visible = visible }
end
function commands.pose(name: string)
	if name == "character" then
		-- Straight down onto the character, wherever it stands.
		local root = assert(Players.LocalPlayer.Character, "no character"):WaitForChild("HumanoidRootPart") :: BasePart
		poses.character = CFrame.lookAt(root.Position + Vector3.new(0, 30, 0), root.Position + Vector3.new(0, 0, -0.01))
	end
	pose = assert(poses[name], `no pose {name}`)
	camera.CFrame = pose
	return { pose = name }
end
function commands.filter(state: string)
	local value = if state == "on" then filtered else nil
	real.TargetFilter = value
	Indicare.TargetFilter = value
	return { filter = state }
end
function commands.lock(state: string)
	locked = state == "on"
	if not locked then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
	return { lock = state }
end
-- Points the camera at another humanoid, or back at the character.
function commands.subject(which: string)
	local character = Players.LocalPlayer.Character
	camera.CameraSubject = if which == "npc"
		then npc:FindFirstChildOfClass("Humanoid")
		elseif which == "none" then nil
		elseif which == "character" then character and character:FindFirstChildOfClass("Humanoid")
		else scene:FindFirstChild(which, true)
	return { subject = if camera.CameraSubject then camera.CameraSubject:GetFullName() else nil }
end
function commands.events(mode: string?)
	local taken = log
	log = {}
	if mode == "clear" then
		return { cleared = #taken }
	end
	return { events = taken }
end
function commands.idle()
	local counts = { real = idle.real, ind = idle.ind, frames = frameCount }
	idle.real, idle.ind = 0, 0
	return counts
end
function commands.icon(value: string)
	real.Icon = value
	local afterReal = UserInputService.MouseIcon
	Indicare.Icon = value
	return { realIcon = real.Icon, indIcon = Indicare.Icon, uisAfterReal = afterReal, uisAfterInd = UserInputService.MouseIcon }
end
function commands.errors()
	local results = {}
	for source, mouse in mice do
		local readOnly = { pcall(function()
			mouse.Hit = CFrame.new()
		end) }
		local missing = { pcall(function()
			return mouse.Nope
		end) }
		local numberIcon = { pcall(function()
			mouse.Icon = 5
		end) }
		local numberIconValue = mouse.Icon
		local tableIcon = { pcall(function()
			mouse.Icon = {}
		end) }
		local badFilter = { pcall(function()
			mouse.TargetFilter = 5
		end) }
		mouse.Icon = ""
		results[source] = {
			readOnly = tostring(readOnly[2]),
			missing = tostring(missing[2]),
			numberIcon = tostring(numberIcon[2]),
			numberIconValue = numberIconValue,
			tableIcon = tostring(tableIcon[2]),
			badFilter = tostring(badFilter[2]),
			tostring = tostring(mouse),
			Name = mouse.Name,
			ClassName = mouse.ClassName,
			Parent = tostring(mouse.Parent),
			IsA = { mouse:IsA("Mouse"), mouse:IsA("PlayerMouse"), mouse:IsA("Instance"), mouse:IsA("Part") },
			hitAlias = mouse.hit == mouse.Hit,
		}
	end
	return results
end

local probe = Instance.new("BindableFunction")
probe.Name = "IndicareProbe"
probe.OnInvoke = function(command: string, argument: string?)
	local handler = assert(commands[command], `no command {command}`)
	return HttpService:JSONEncode(handler(argument))
end
probe.Parent = ReplicatedStorage

task.wait(1)
print("IND_READY")
