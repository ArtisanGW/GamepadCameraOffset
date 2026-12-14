-- Key bindings (Bindings.xml, category "ADDONS") that move the side offset:
-- Hold & drag (mouse, left stick, D-pad) and Left / Right steps. Changes go
-- through the slider's setting, so the page, saved value and camera follow.
local Camera = _G.GamepadCameraOffset

local OffsetKeys = {
    DRAG_PERCENT_PER_SCREEN = 200,  -- the whole screen: the slider's range
    STICK_PERCENT_PER_SECOND = 100, -- the left stick pushed all the way
    REPEAT_DELAY = 0.4,             -- seconds a held step waits to repeat
    REPEAT_INTERVAL = 0.08,         -- then seconds between steps
    STICK = "Movement",             -- the game's name for the left stick
    PAD_STEPS = { PADDLEFT = -1, PADDRIGHT = 1 },
}
Camera.OffsetKeys = OffsetKeys

-- Binding names (Options > Key Bindings > AddOns).
BINDING_NAME_GAMEPADCAMERAOFFSET_DRAG = "Camera side: hold & drag"
BINDING_NAME_GAMEPADCAMERAOFFSET_LEFT = "Camera side: left"
BINDING_NAME_GAMEPADCAMERAOFFSET_RIGHT = "Camera side: right"

-- The key held now: { drag, value, lastX, stickX, controllerTaken, centerHold }
-- for Hold & drag; { direction, untilNext } while a step repeats.
local held
local updater = CreateFrame("Frame")
updater:Hide()

local function sideValue()
    return tonumber(Camera.GetSettings().side) or Camera.DEFAULTS.side
end

local function clampSide(value)
    return Camera.Clamp(value, Camera.SIDE_MIN, Camera.SIDE_MAX, Camera.DEFAULTS.side)
end

-- Sets the slider's value (clamped, whole percent) as the settings page would.
function OffsetKeys.SetSide(value)
    value = math.floor(clampSide(value) + 0.5)
    if value == sideValue() then return end
    local setting = Camera.sliderSettings and Camera.sliderSettings.side
    if setting and setting.SetValue then
        setting:SetValue(value)
    else
        Camera.GetSettings().side = value
        Camera.Apply()
    end
end

-- The Step size slider, in percent.
local function stepSize()
    return Camera.Clamp(Camera.GetSettings().stepSize, Camera.STEP_SIZE_MIN, Camera.STEP_SIZE_MAX,
        Camera.DEFAULTS.stepSize)
end

local function step(direction)
    -- Back onto the steps first, so a dragged 37% goes to 40% or 20% (at 20%).
    local value, size = sideValue(), stepSize()
    local onStep
    if direction > 0 then
        onStep = math.ceil(value / size) * size
    else
        onStep = math.floor(value / size) * size
    end
    if onStep ~= value then
        OffsetKeys.SetSide(onStep)
    else
        OffsetKeys.SetSide(value + direction * size)
    end
    if held and held.drag then held.value = sideValue() end
end

-- A step, and whether it repeats while held: not once it's at the center
-- with Stop at center on, so the next press goes past it.
local function stepAndRepeat(direction)
    step(direction)
    if Camera.CenterStop.StopsStep(sideValue()) then
        held.direction = nil
    else
        held.direction = direction
    end
end

-- A step now, then again and again while held.
local function startStepping(direction)
    stepAndRepeat(direction)
    held.untilNext = OffsetKeys.REPEAT_DELAY
end

local function cursorX()
    return (GetCursorPosition())
end

-- The Drag speed slider, as a multiplier (1 = Normal).
local function dragSpeed()
    return Camera.Clamp(Camera.GetSettings().dragSpeed, Camera.DRAG_SPEED_MIN, Camera.DRAG_SPEED_MAX,
        Camera.DEFAULTS.dragSpeed) / 100
end

local function screenWidth()
    return GetScreenWidth() * UIParent:GetEffectiveScale()
end

local function setControllerTaken(taken)
    if held then held.controllerTaken = taken end
    updater:EnableGamePadStick(taken)
    updater:EnableGamePadButton(taken)
end

local function release()
    if held and held.controllerTaken and not InCombatLockdown() then setControllerTaken(false) end
    held = nil
    updater:Hide()
end

-- A drag's move, in percent before Drag speed; byStick: the stick moved it.
local function dragBy(moved, byStick)
    held.value = Camera.CenterStop.Move(held, moved, dragSpeed(), clampSide, byStick)
    OffsetKeys.SetSide(held.value)
end

updater:SetScript("OnUpdate", function(_, elapsed)
    if not held then return release() end
    if held.drag then
        local x = cursorX()
        local stickPush = Camera.CenterStop.StickPush(held, held.stickX)
        local stickMoved = stickPush * OffsetKeys.STICK_PERCENT_PER_SECOND * elapsed
        local moved = (x - held.lastX) / screenWidth() * OffsetKeys.DRAG_PERCENT_PER_SCREEN + stickMoved
        held.lastX = x
        if moved ~= 0 then dragBy(moved, stickMoved ~= 0) end
    end
    if held.direction then
        held.untilNext = held.untilNext - elapsed
        if held.untilNext <= 0 then
            held.untilNext = OffsetKeys.REPEAT_INTERVAL
            stepAndRepeat(held.direction)
        end
    end
end)

-- The left stick while Hold & drag is held (EnableGamePadStick/Button, as the
-- soft cursor does), so it doesn't walk; the other sticks go on to the game.
-- Any other button let go ends it, so the controller never stays taken.
updater:SetScript("OnGamePadStick", function(_, stick, x)
    if stick ~= OffsetKeys.STICK or not held then return true end
    held.stickX = x or 0
    return false
end)

updater:SetScript("OnGamePadButtonDown", function(_, button)
    local direction = OffsetKeys.PAD_STEPS[button]
    if direction and held then startStepping(direction) end
end)

updater:SetScript("OnGamePadButtonUp", function(_, button)
    if OffsetKeys.PAD_STEPS[button] then
        if held then held.direction = nil end
    else
        release()   -- the right stick's click let go (or any other button)
    end
end)

-- A fight starting: the controller goes back before it's locked.
updater:RegisterEvent("PLAYER_REGEN_DISABLED")
updater:SetScript("OnEvent", function()
    if held and held.controllerTaken then release() end
end)

-- Bindings.xml: keystate is "down" or "up" (runOnUp).
function OffsetKeys.Drag(keystate)
    if keystate ~= "down" then return release() end
    held = { drag = true, value = sideValue(), lastX = cursorX(), stickX = 0 }
    updater:Show()
    if not InCombatLockdown() then setControllerTaken(true) end
end

-- While hold & drag is held (CombatDPad.lua's D-pad in a fight), a step
-- leaves it held.
function OffsetKeys.Step(direction, keystate)
    local dragHeld = held and held.drag
    if keystate ~= "down" then
        if dragHeld then
            held.direction = nil
        else
            release()
        end
        return
    end
    if not dragHeld then held = {} end
    startStepping(direction)
    updater:Show()
end

-- Opens Options > Key Bindings at its AddOns section, opened up, as the game's
-- own Ping page does for its keys.
function OffsetKeys.OpenBindings()
    local categoryID = Settings.KEYBINDINGS_CATEGORY_ID
    if not categoryID then return end
    local sectionName = ADDONS
    local category = SettingsPanel and SettingsPanel:GetCategory(categoryID)
    local layout = category and SettingsPanel:GetLayout(category)
    if layout and layout.EnumerateInitializers then
        for _, initializer in layout:EnumerateInitializers() do
            if initializer:GetName() == sectionName and initializer.data then initializer.data.expanded = true end
        end
    end
    Settings.OpenToCategory(categoryID, sectionName)
end

-- The settings page's button (GamepadCameraOffset.lua calls this).
function OffsetKeys.AddButton(layout)
    if not (layout and type(CreateSettingsButtonInitializer) == "function") then return end
    layout:AddInitializer(CreateSettingsButtonInitializer("Side offset keys", "Key Bindings",
        function() pcall(OffsetKeys.OpenBindings) end,
        "Bind keys that move the side offset.\n\n"
        .. "• Hold & drag: hold it, then the mouse, the left stick or the D-pad\n"
        .. "• Left, Right: a step each press; held, it keeps going until the center (with Stop at center)",
        true))
end
