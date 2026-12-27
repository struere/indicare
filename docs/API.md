# Indicare API

Require Indicare on the client. Each require in the same Luau environment returns the same mouse. Use the exported `Indicare.Mouse` and `Indicare.Event<T...>` types for annotations.

## Properties

| Member | Type | Behavior |
| --- | --- | --- |
| `Hit`, `hit` | CFrame | Faces along the ray. A miss places it 10,000 studs from the origin. |
| `Origin`, `UnitRay` | CFrame, Ray | Read the cursor ray without casting. |
| `Target`, `target` | BasePart? | First eligible part within 2,048 studs. |
| `TargetSurface` | Enum.NormalId | Face of the target. A miss returns Right. |
| `TargetFilter` | Instance? | Writable. Excludes this instance and its descendants. Assign nil to clear. |
| `Icon` | string | Writable cursor asset. |
| `X`, `Y`, `ViewSizeX`, `ViewSizeY` | number | Cursor and viewport coordinates in pixels. |
| `ClassName`, `Name`, `Parent` | string, string, nil | PlayerMouse, Instance and nil. |

`mouse:IsA(className: string)` returns a boolean. Only Icon and TargetFilter are writable.

## Events

`KeyDown` (alias `keyDown`) and `KeyUp` pass a string. `Move`, `Idle`, `Button1Down`, `Button1Up`, `Button2Down`, `Button2Up`, `WheelForward` and `WheelBackward` have no arguments. Read X and Y inside Move. Idle runs on Heartbeat when there was no mouse event.

`Connect(callback)`, `ConnectAsync(callback)` and `Once(callback)` return a connection. Call `:Disconnect()` to unsubscribe. `Wait()` yields for the next event and returns its arguments.

## Raycast reuse

Hit and Target exclude TargetFilter and the camera subject's parent when the subject is a Humanoid. Hit additionally excludes the local character. When that adds an exclusion, Hit uses a separate cache. Replacing the character can therefore invalidate Hit alone.

A read reuses the previous result for that cache, including a miss, while the ray and exclusions match. Heartbeat clears both caches. Moving a part alone does not force another raycast within the frame. TargetSurface rechecks the target's transform and size before reusing its face.
