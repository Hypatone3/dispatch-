--[[
    SupermanFly.lua
    Place as a LocalScript inside StarterCharacterScripts

    Controls:
      F            - Toggle flying on/off
      Double-Jump  - Toggle flying on/off
      W/A/S/D      - Fly in camera-relative directions
      Space        - Fly upward
      Left Shift   - Fly downward
--]]

local Players       = game:GetService("Players")
local RunService    = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player    = Players.LocalPlayer
local camera    = workspace.CurrentCamera

-- Wait for character pieces
local character = player.Character or player.CharacterAdded:Wait()
local humanoid  = character:WaitForChild("Humanoid")
local rootPart  = character:WaitForChild("HumanoidRootPart")

-- ── Tuning ────────────────────────────────────────────────────────────────────
local FLY_SPEED       = 90    -- horizontal top speed (studs/s)
local VERTICAL_SPEED  = 50    -- vertical top speed   (studs/s)
local ACCEL           = 0.12  -- lerp factor each frame  (0 = no response, 1 = instant)
local TILT_DEGREES    = 72    -- max forward tilt angle (Superman dive)
local GYRO_SMOOTHING  = 0.10  -- how fast the body rotates to target orientation
-- ─────────────────────────────────────────────────────────────────────────────

-- Physics objects (parented to rootPart only while flying)
local bodyVelocity = Instance.new("BodyVelocity")
bodyVelocity.MaxForce = Vector3.new(1e6, 1e6, 1e6)
bodyVelocity.P        = 1e4

local bodyGyro = Instance.new("BodyGyro")
bodyGyro.MaxTorque = Vector3.new(1e6, 1e6, 1e6)
bodyGyro.P  = 6e3
bodyGyro.D  = 120

-- ── State ─────────────────────────────────────────────────────────────────────
local isFlying    = false
local smoothVel   = Vector3.zero   -- current interpolated velocity

-- ── Helpers ───────────────────────────────────────────────────────────────────
local function lerp(a, b, t) return a + (b - a) * t end

local function enableFlight()
    if isFlying then return end
    isFlying = true
    humanoid.PlatformStand = true
    bodyVelocity.Velocity  = Vector3.zero
    bodyGyro.CFrame        = rootPart.CFrame
    bodyVelocity.Parent    = rootPart
    bodyGyro.Parent        = rootPart
end

local function disableFlight()
    if not isFlying then return end
    isFlying  = false
    smoothVel = Vector3.zero
    humanoid.PlatformStand = false
    bodyVelocity.Parent    = nil
    bodyGyro.Parent        = nil
end

local function toggleFlight()
    if isFlying then disableFlight() else enableFlight() end
end

-- ── Input: F key ──────────────────────────────────────────────────────────────
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.F then
        toggleFlight()
    end
end)

-- ── Input: Double-jump ────────────────────────────────────────────────────────
local lastJumpTick = 0
local jumpTaps     = 0

humanoid.Jumping:Connect(function(active)
    if not active then return end
    local now = tick()
    if now - lastJumpTick < 0.35 then
        jumpTaps = jumpTaps + 1
        if jumpTaps >= 2 then
            toggleFlight()
            jumpTaps = 0
        end
    else
        jumpTaps = 1
    end
    lastJumpTick = now
end)

-- ── Main flight loop ──────────────────────────────────────────────────────────
RunService.RenderStepped:Connect(function()
    if not isFlying then return end
    if not rootPart or not rootPart.Parent then return end

    -- ── Gather directional input ──────────────────────────────────────────────
    local uis = UserInputService
    local fwd = uis:IsKeyDown(Enum.KeyCode.W) and  1 or 0
    local bwd = uis:IsKeyDown(Enum.KeyCode.S) and -1 or 0
    local rgt = uis:IsKeyDown(Enum.KeyCode.D) and  1 or 0
    local lft = uis:IsKeyDown(Enum.KeyCode.A) and -1 or 0
    local up  = uis:IsKeyDown(Enum.KeyCode.Space)     and  1 or 0
    local dn  = uis:IsKeyDown(Enum.KeyCode.LeftShift) and -1 or 0

    local hInput = fwd + bwd   -- forward/back magnitude
    local sInput = rgt + lft   -- strafe magnitude
    local vInput = up  + dn    -- vertical magnitude

    -- Camera-relative horizontal directions (Y-flattened)
    local camLook  = Vector3.new(camera.CFrame.LookVector.X,  0, camera.CFrame.LookVector.Z)
    local camRight = Vector3.new(camera.CFrame.RightVector.X, 0, camera.CFrame.RightVector.Z)

    if camLook.Magnitude  > 0 then camLook  = camLook.Unit  end
    if camRight.Magnitude > 0 then camRight = camRight.Unit end

    local moveDir = camLook * hInput + camRight * sInput
    if moveDir.Magnitude > 1 then moveDir = moveDir.Unit end

    -- ── Target velocity ───────────────────────────────────────────────────────
    local targetVel = Vector3.new(
        moveDir.X * FLY_SPEED,
        vInput    * VERTICAL_SPEED,
        moveDir.Z * FLY_SPEED
    )

    smoothVel = smoothVel:Lerp(targetVel, ACCEL)
    bodyVelocity.Velocity = smoothVel

    -- ── Body orientation (Superman tilt) ─────────────────────────────────────
    local hSpeed = Vector3.new(smoothVel.X, 0, smoothVel.Z).Magnitude
    local tiltT  = math.clamp(hSpeed / FLY_SPEED, 0, 1)

    local targetCF
    if hSpeed > 0.5 then
        -- Face direction of horizontal travel, then pitch forward
        local flyDir  = Vector3.new(smoothVel.X, 0, smoothVel.Z).Unit
        local baseCF  = CFrame.new(rootPart.Position, rootPart.Position + flyDir)
        local tiltRad = math.rad(TILT_DEGREES) * tiltT
        targetCF = baseCF * CFrame.Angles(-tiltRad, 0, 0)
    else
        -- Hovering: stay upright, face camera direction
        local camYaw  = math.atan2(-camera.CFrame.LookVector.X, -camera.CFrame.LookVector.Z)
        targetCF = CFrame.new(rootPart.Position) * CFrame.Angles(0, camYaw, 0)
    end

    bodyGyro.CFrame = bodyGyro.CFrame:Lerp(targetCF, GYRO_SMOOTHING)
end)

-- ── Re-initialise after respawn ───────────────────────────────────────────────
player.CharacterAdded:Connect(function(newChar)
    character = newChar
    humanoid  = newChar:WaitForChild("Humanoid")
    rootPart  = newChar:WaitForChild("HumanoidRootPart")
    isFlying  = false
    smoothVel = Vector3.zero
    bodyVelocity.Parent = nil
    bodyGyro.Parent     = nil

    -- Re-wire double-jump for new humanoid
    humanoid.Jumping:Connect(function(active)
        if not active then return end
        local now = tick()
        if now - lastJumpTick < 0.35 then
            jumpTaps = jumpTaps + 1
            if jumpTaps >= 2 then
                toggleFlight()
                jumpTaps = 0
            end
        else
            jumpTaps = 1
        end
        lastJumpTick = now
    end)
end)

player.CharacterRemoving:Connect(function()
    disableFlight()
end)
