--!strict
-- Each marked line must be reported by the type checker.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local mouse = require(ReplicatedStorage.Indicare)

local function wrong()
	local x: string = mouse.X -- error: X is a number
	local part: Part = mouse.Target -- error: Target may be nil and is a BasePart
	mouse.KeyDown:Connect(function(_key: number) end) -- error: KeyDown passes a string
	mouse.Button1Down:Fire() -- error: scripts cannot fire Mouse's events
	mouse.Button1Down:DisconnectAll() -- error: nor disconnect other listeners
	local surface: Enum.Material = mouse.TargetSurface -- error: TargetSurface is a NormalId
	mouse.TargetFilter = "model" -- error: filters are instances
	mouse.Icon = false -- error: icons are strings
	mouse:IsA(42) -- error: class names are strings
	mouse.KeyUp:Once(function(_key: boolean) end) -- error: KeyUp passes a string
	mouse.Move:ConnectAsync(function(_position: Vector2) end) -- error: Move has no payload
	mouse:Nope() -- error: no such member
	print(x, part, surface)
end

return wrong
