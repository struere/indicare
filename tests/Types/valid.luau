--!strict
-- Must type-check with no errors.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local mouse = require(ReplicatedStorage.Indicare)

local hit: CFrame = mouse.Hit
local lower: CFrame = mouse.hit
local origin: CFrame = mouse.Origin
local target: BasePart? = mouse.Target
local surface: Enum.NormalId = mouse.TargetSurface
local ray: Ray = mouse.UnitRay
local x: number, y: number = mouse.X, mouse.Y
local width: number, height: number = mouse.ViewSizeX, mouse.ViewSizeY
local isMouse: boolean = mouse:IsA("Mouse")
local className: string = mouse.ClassName
print(hit, lower, origin, target, surface, ray, x, y, width, height, isMouse, className)

mouse.Icon = "rbxasset://textures/ArrowCursor.png"
mouse.TargetFilter = workspace
mouse.TargetFilter = nil

local clicked = mouse.Button1Down:Connect(function()
	print(mouse.Hit.Position)
end)
clicked:Disconnect()
mouse.KeyDown:Connect(function(key: string)
	print(string.byte(key))
end)
mouse.keyDown:Once(function(_key) end)
mouse.Move:ConnectAsync(function() end)
task.spawn(function()
	local key: string = mouse.KeyUp:Wait()
	print(key)
end)

-- The README's way to name the types.
local Indicare = require(ReplicatedStorage.Indicare)
local function aimPoint(m: Indicare.Mouse): Vector3
	return m.Hit.Position
end
local key: Indicare.Event<string> = Indicare.KeyDown
print(aimPoint(Indicare), key)

local filtered: Instance? = mouse.TargetFilter
local alias: BasePart? = mouse.target
local wheel: Indicare.Event<()> = mouse.WheelForward
local connection = wheel:Once(function() print(filtered, alias) end)
connection:Disconnect()
mouse.KeyUp:ConnectAsync(function(key: string) print(key) end)

return nil
