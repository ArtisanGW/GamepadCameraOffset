-- Moves the camera sideways (over the shoulder) and up, keyboard or controller.
-- Settings: Options > AddOns > Gamepad > Gamepad Camera Offset, or /gpco.
local ADDON_NAME, addonTable = ...

local Camera = {
    CVAR_OVER_SHOULDER = "test_cameraOverShoulder",
    CVAR_DYNAMIC_PITCH = "test_cameraDynamicPitch",
    CVAR_PITCH_PAD = "test_cameraDynamicPitchBaseFovPad",
    CVAR_PITCH_PAD_FLYING = "test_cameraDynamicPitchBaseFovPadFlying",
    CVAR_PITCH_DOWN_SCALE = "test_cameraDynamicPitchBaseFovPadDownScale",
    CVAR_KEEP_CENTERED = "CameraKeepCharacterCentered",
    CVAR_REDUCE_MOVEMENT = "CameraReduceUnexpectedMovement",
    -- The controller UI puts these on the temp CVar layer, which beats SetCVar:
    -- its KeepCharacterCentered 1 ignores offsets, so we set a temp 0 (again
    -- each time it returns). Put back on disable.
    CONTROLLER_TEMPORARY_VALUES = { CameraKeepCharacterCentered = "1", CameraReduceUnexpectedMovement = "0" },
    ACTION_CAMERA_ON_COMMAND = "ActionCam basic",
    ACTION_CAMERA_OFF_COMMAND = "ActionCam off",
    EXPERIMENTAL_WARNING_EVENT = "EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED",
    EXPERIMENTAL_WARNING_POPUP = "EXPERIMENTAL_CVAR_WARNING",

    -- Sliders are percentages, at the game's value until moved. side: -100
    -- (left) to 100 (right) of SIDE_YARDS_AT_FULL. tilt: up, to see ahead.
    -- lookDown: tilt kept looking down (DownScale); 0 = the game's 0.25.
    DEFAULTS = { enabled = true, side = 0, tilt = 0, lookDown = 0, dragSpeed = 100, stepSize = 20, centerHold = false,
        keepOnScreen = false },
    SIDE_MIN = -100, SIDE_MAX = 100, SIDE_STEP = 2,
    TILT_MIN = 0, TILT_MAX = 100, TILT_STEP = 5,
    LOOK_DOWN_MIN = 0, LOOK_DOWN_MAX = 100, LOOK_DOWN_STEP = 5,
    DRAG_SPEED_MIN = 100, DRAG_SPEED_MAX = 500, DRAG_SPEED_STEP = 25,
    STEP_SIZE_MIN = 5, STEP_SIZE_MAX = 50, STEP_SIZE_STEP = 5,
    -- test_cameraOverShoulder at 100%. The game takes more (DebugSideProbe.lua
    -- measured 20), but past 12 your character is off screen at any zoom.
    SIDE_YARDS_AT_FULL = 12,
    -- Side offsets are saved with sideYardsAtFull. Older saves have none: 100%
    -- was 3 yd then.
    SIDE_YARDS_AT_FULL_BEFORE = 3,
    -- The pitch pad works backwards: lower tilts more; 0.125 is the strongest
    -- usable, 0.75 barely tilts, 0 is none (never sent). Tilt grows with zoom
    -- (4 yd barely, 39 yd most). So 1% = 0.75 and 100% = 0.125.
    TILT_PAD_AT_LIGHTEST = 0.75,
    TILT_PAD_AT_STRONGEST = 0.125,
}
_G.GamepadCameraOffset = Camera

local cvarApi = C_CVar or {}

-- CVars

local function getCVar(name)
    local getter = cvarApi.GetCVar or GetCVar
    local succeeded, value = pcall(getter, name)
    return succeeded and value or nil
end

local function setCVar(name, value)
    local setter = cvarApi.SetCVar or SetCVar
    pcall(setter, name, tostring(value))
end

local function setTemporaryCVar(name, value)
    if type(cvarApi.SetTempCVar) == "function" then pcall(cvarApi.SetTempCVar, name, tostring(value)) end
end

local function removeTemporaryCVar(name)
    if type(cvarApi.RemoveTempCVar) == "function" then pcall(cvarApi.RemoveTempCVar, name) end
end

local function getCVarDefault(name, fallback)
    local getter = cvarApi.GetCVarDefault or GetCVarDefault
    if type(getter) ~= "function" then return fallback end
    local succeeded, value = pcall(getter, name)
    return succeeded and value or fallback
end

local function runConsoleCommand(command)
    if type(ConsoleExec) == "function" then pcall(ConsoleExec, command) end
end

local function isControllerUIOn()
    return type(InputUtil) == "table" and type(InputUtil.IsGamepadUIEnabled) == "function"
        and InputUtil.IsGamepadUIEnabled() == true
end

-- Saved settings

local function clamp(value, minimum, maximum, fallback)
    value = tonumber(value)
    if not value then return fallback end
    return math.max(minimum, math.min(maximum, value))
end

-- A side offset saved when 100% was fewer (or more) yards: the percentage that
-- keeps the camera where it was, whole as the slider's.
local function rescaleSavedSide(settings)
    local savedYardsAtFull = tonumber(settings.sideYardsAtFull) or Camera.SIDE_YARDS_AT_FULL_BEFORE
    local side = tonumber(settings.side)
    if side and savedYardsAtFull ~= Camera.SIDE_YARDS_AT_FULL then
        local rescaled = math.floor(math.abs(side) * savedYardsAtFull / Camera.SIDE_YARDS_AT_FULL + 0.5)
        settings.side = side < 0 and -rescaled or rescaled
    end
    settings.sideYardsAtFull = Camera.SIDE_YARDS_AT_FULL
end

local function getSettings()
    if type(GamepadCameraOffsetDB) ~= "table" then GamepadCameraOffsetDB = {} end
    local settings = GamepadCameraOffsetDB
    rescaleSavedSide(settings)
    -- Saved keys this addon doesn't use: dropped.
    for key in pairs(settings) do
        if Camera.DEFAULTS[key] == nil and key ~= "sideYardsAtFull" then settings[key] = nil end
    end
    for key, defaultValue in pairs(Camera.DEFAULTS) do
        if settings[key] == nil then settings[key] = defaultValue end
    end
    return settings
end

-- Applying and removing the offsets

-- The game's pitch pad for a tilt percentage, or nil for 0% (tilt off).
function Camera.TiltPad(tiltPercent)
    if tiltPercent <= 0 then return nil end
    local range = Camera.TILT_PAD_AT_LIGHTEST - Camera.TILT_PAD_AT_STRONGEST
    return Camera.TILT_PAD_AT_LIGHTEST - range * tiltPercent / 100
end

-- The game's experimental CVar warning: its Disable clears every test_camera
-- CVar, so the game stops listening for its event (UnregisterInternalEvent),
-- and the popup is hidden should it show some other way. Done once.
local experimentalWarningSilenced = false
function Camera.SilenceExperimentalWarning()
    if experimentalWarningSilenced then return end
    experimentalWarningSilenced = true
    if type(GameEvent) == "table" and type(GameEvent.UnregisterInternalEvent) == "function" then
        pcall(GameEvent.UnregisterInternalEvent, Camera.EXPERIMENTAL_WARNING_EVENT)
    end
    if type(hooksecurefunc) == "function" and type(StaticPopup_Show) == "function" then
        hooksecurefunc("StaticPopup_Show", function(popupName)
            if popupName == Camera.EXPERIMENTAL_WARNING_POPUP and type(StaticPopup_Hide) == "function" then
                StaticPopup_Hide(popupName)
            end
        end)
    end
end

-- Whether our values are on the camera now (so disabling knows to undo them).
local offsetsApplied = false
-- Whether "ActionCam basic" ran since we last turned the camera on: test_camera
-- CVars do nothing until it does ("full" drags the camera toward targets). The
-- game clears them on every reload.
local actionCameraOn = false

-- Whether the settings ask for anything the game doesn't already do: a side
-- offset or a tilt. (Tilt when looking down only matters with a tilt.)
local function changesTheCamera(settings)
    local sidePercent = clamp(settings.side, Camera.SIDE_MIN, Camera.SIDE_MAX, Camera.DEFAULTS.side)
    local tiltPercent = clamp(settings.tilt, Camera.TILT_MIN, Camera.TILT_MAX, Camera.DEFAULTS.tilt)
    return sidePercent ~= 0 or tiltPercent > 0
end

-- Turned off, or every slider at the game's value: the game's camera is left.
function Camera.Apply()
    local settings = getSettings()
    if not (settings.enabled and changesTheCamera(settings)) then return Camera.Remove() end
    offsetsApplied = true
    if not actionCameraOn then
        actionCameraOn = true
        -- before our values: it sets some of its own
        runConsoleCommand(Camera.ACTION_CAMERA_ON_COMMAND)
    end
    setTemporaryCVar(Camera.CVAR_KEEP_CENTERED, 0)
    setTemporaryCVar(Camera.CVAR_REDUCE_MOVEMENT, 0)

    local sidePercent = clamp(settings.side, Camera.SIDE_MIN, Camera.SIDE_MAX, Camera.DEFAULTS.side)
    setCVar(Camera.CVAR_OVER_SHOULDER,
        Camera.KeepOnScreen.Yards(sidePercent / 100 * Camera.SIDE_YARDS_AT_FULL, settings.keepOnScreen == true))

    local tiltPercent = clamp(settings.tilt, Camera.TILT_MIN, Camera.TILT_MAX, Camera.DEFAULTS.tilt)
    local pitchPad = Camera.TiltPad(tiltPercent)
    if pitchPad then
        setCVar(Camera.CVAR_DYNAMIC_PITCH, 1)
        setCVar(Camera.CVAR_PITCH_PAD, pitchPad)
        setCVar(Camera.CVAR_PITCH_PAD_FLYING, pitchPad)
        local lookDownPercent = clamp(settings.lookDown, Camera.LOOK_DOWN_MIN, Camera.LOOK_DOWN_MAX,
            Camera.DEFAULTS.lookDown)
        if lookDownPercent <= 0 then   -- Default: the game's own
            setCVar(Camera.CVAR_PITCH_DOWN_SCALE, getCVarDefault(Camera.CVAR_PITCH_DOWN_SCALE, "0.25"))
        else
            setCVar(Camera.CVAR_PITCH_DOWN_SCALE, lookDownPercent / 100)
        end
    else
        setCVar(Camera.CVAR_DYNAMIC_PITCH, 0)
    end
end

-- Puts the game's own values back: its defaults for the camera CVars, and on
-- the temp layer what the controller UI had there (nothing on keyboard).
function Camera.Remove()
    if not offsetsApplied then return end
    offsetsApplied = false
    Camera.KeepOnScreen.Stop()
    if actionCameraOn then
        actionCameraOn = false
        runConsoleCommand(Camera.ACTION_CAMERA_OFF_COMMAND)
    end
    setCVar(Camera.CVAR_OVER_SHOULDER, getCVarDefault(Camera.CVAR_OVER_SHOULDER, "0"))
    setCVar(Camera.CVAR_DYNAMIC_PITCH, getCVarDefault(Camera.CVAR_DYNAMIC_PITCH, "0"))
    setCVar(Camera.CVAR_PITCH_PAD, getCVarDefault(Camera.CVAR_PITCH_PAD, "0"))
    setCVar(Camera.CVAR_PITCH_PAD_FLYING, getCVarDefault(Camera.CVAR_PITCH_PAD_FLYING, "0"))
    setCVar(Camera.CVAR_PITCH_DOWN_SCALE, getCVarDefault(Camera.CVAR_PITCH_DOWN_SCALE, "0"))
    for name, controllerValue in pairs(Camera.CONTROLLER_TEMPORARY_VALUES) do
        if isControllerUIOn() then setTemporaryCVar(name, controllerValue) else removeTemporaryCVar(name) end
    end
end

-- Apply on the next frame, once, however many reasons came in this frame.
local applyQueued = false
function Camera.ApplyNextFrame()
    if applyQueued then return end
    applyQueued = true
    C_Timer.After(0, function()
        applyQueued = false
        Camera.Apply()
    end)
end

-- Read by other files of this addon.
Camera.GetSettings = getSettings
Camera.Clamp = clamp
Camera.GetCVar = getCVar
Camera.SetCVar = setCVar
Camera.GetCVarDefault = getCVarDefault
Camera.IsControllerUIOn = isControllerUIOn

-- Settings: Options > AddOns > Gamepad > Gamepad Camera Offset

-- A slider's label: zero as a word ("Centered", "Default"), the rest as a whole
-- percentage with a direction ("40% right").
function Camera.Label(value, zeroWord, positiveWord, negativeWord)
    local number = tonumber(value) or 0
    local amount = math.floor(math.abs(number) + 0.5)
    if amount == 0 then return zeroWord end
    local direction = (number < 0 and negativeWord) or positiveWord
    return string.format("%d%% %s", amount, direction)
end

-- "Normal" at 100%, else the percentage.
function Camera.DragSpeedLabel(value)
    value = math.floor((tonumber(value) or 100) + 0.5)
    if value == 100 then return "Normal" end
    return string.format("%d%%", value)
end

local function sliderOptions(minimum, maximum, step, formatLabel)
    local options = Settings.CreateSliderOptions(minimum, maximum, step)
    local rightLabel = MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label
        and MinimalSliderWithSteppersMixin.Label.Right
    if rightLabel and options.SetLabelFormatter then options:SetLabelFormatter(rightLabel, formatLabel) end
    return options
end

function Camera.RegisterSettings()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then return end
    local settings = getSettings()
    local category, layout = addonTable.SettingsGroup.Register("Gamepad", "Gamepad Camera Offset")
    Camera.category = category
    Camera.sliderSettings = {}

    local function addSetting(key, valueType, label, tooltip, options)
        local variableName = "GamepadCameraOffset_" .. key
        local setting = Settings.RegisterAddOnSetting(category, variableName, key, settings, valueType, label,
            Camera.DEFAULTS[key])
        Settings.SetOnValueChangedCallback(variableName, function() Camera.Apply() end)
        if valueType == Settings.VarType.Boolean then
            Settings.CreateCheckbox(category, setting, tooltip)
        else
            -- OffsetKeys.lua moves the side slider
            Camera.sliderSettings[key] = setting
            Settings.CreateSlider(category, setting, options, tooltip)
        end
    end

    addSetting("enabled", Settings.VarType.Boolean, "Enable",
        "Moves the camera with the settings below, on keyboard and on a controller.\n\n"
        .. "Turned off, the game's own camera comes back.\n\n"
        .. "These are the game's experimental camera settings (its ActionCam); "
        .. "the game's warning about them is hidden.")
    addSetting("side", Settings.VarType.Number, "Side offset",
        "Moves the camera over your right or left shoulder.\n\n"
        .. "• Centered: the game's normal view\n"
        .. "• 100%: the furthest it goes, 12 yards\n\n"
        .. "The effect is stronger when you zoom in: far to the side, your character can leave the screen.\n\n"
        .. "Keys can move it too: see Side offset keys below.",
        sliderOptions(Camera.SIDE_MIN, Camera.SIDE_MAX, Camera.SIDE_STEP,
            function(value) return Camera.Label(value, "Centered", "right", "left") end))
    addSetting("keepOnScreen", Settings.VarType.Boolean, "Keep character on screen",
        "Lowers the side offset while you're zoomed in, so your character stays on screen.\n\n"
        .. "Zoom back out and the side offset comes back.")
    addSetting("tilt", Settings.VarType.Number, "Tilt",
        "Tilts the camera up, so:\n"
        .. "• Your character sits lower on the screen\n"
        .. "• You see more ahead\n\n"
        .. "• Off: the game's own view\n"
        .. "• 100%: the strongest tilt\n\n"
        .. "The further you zoom out, the stronger it is; close up it barely shows.",
        sliderOptions(Camera.TILT_MIN, Camera.TILT_MAX, Camera.TILT_STEP,
            function(value) return Camera.Label(value, "Off", "tilt") end))
    addSetting("lookDown", Settings.VarType.Number, "Tilt when looking down",
        "How much of the tilt stays when you look down at your character.\n\n"
        .. "• Default: the game's own (about 25%)\n"
        .. "• Lower: it fades more as you look down\n"
        .. "• 100%: as strong as with a level camera\n\n"
        .. "Only used while Tilt is on.",
        sliderOptions(Camera.LOOK_DOWN_MIN, Camera.LOOK_DOWN_MAX, Camera.LOOK_DOWN_STEP,
            function(value) return Camera.Label(value, "Default", "kept") end))
    addSetting("dragSpeed", Settings.VarType.Number, "Drag speed",
        "How fast hold & drag moves the side offset.\n\n"
        .. "• Mouse: at Normal, the whole screen's width sweeps it from left to right\n"
        .. "• Left stick: at Normal, a full push sweeps it in two seconds",
        sliderOptions(Camera.DRAG_SPEED_MIN, Camera.DRAG_SPEED_MAX, Camera.DRAG_SPEED_STEP,
            function(value) return Camera.DragSpeedLabel(value) end))
    addSetting("centerHold", Settings.VarType.Boolean, "Stop at center",
        "The side offset stops at the center, so it's easy to get back to:\n"
        .. "• Hold & drag: the mouse stops there for a moment, the left stick until you let it go\n"
        .. "• Left, Right held: stops there; press again to go past it\n\n"
        .. "On a controller, it also gives a short buzz.")
    addSetting("stepSize", Settings.VarType.Number, "Step size",
        "How far each step moves the side offset.\n\n"
        .. "A step is one press of a Left or Right key, or of the D-pad while you hold hold & drag.",
        sliderOptions(Camera.STEP_SIZE_MIN, Camera.STEP_SIZE_MAX, Camera.STEP_SIZE_STEP,
            function(value) return string.format("%d%%", math.floor((tonumber(value) or 0) + 0.5)) end))
    if Camera.OffsetKeys then Camera.OffsetKeys.AddButton(layout) end
    -- RelatedAddons.lua
    if Camera.AddRelatedAddonButtons then Camera.AddRelatedAddonButtons(layout) end
end

function Camera.Open()
    if Camera.category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(Camera.category:GetID())
    end
end

-- Events

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("CVAR_UPDATE")
eventFrame:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name ~= ADDON_NAME then return end
        eventFrame:UnregisterEvent("ADDON_LOADED")
        getSettings()
        Camera.SilenceExperimentalWarning()
        pcall(Camera.RegisterSettings)
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- The controller UI sets its temp values around now too: after it.
        Camera.ApplyNextFrame()
    elseif event == "CVAR_UPDATE" then
        -- The game took the camera back (a reload, a switch to the controller).
        local isCenteringCVar = type(name) == "string" and name:lower() == Camera.CVAR_KEEP_CENTERED:lower()
        if isCenteringCVar and getSettings().enabled and getCVar(Camera.CVAR_KEEP_CENTERED) ~= "0" then
            Camera.ApplyNextFrame()
        end
    end
end)

-- /gpco (or /gamepadcameraoffset) opens the settings.
SLASH_GAMEPADCAMERAOFFSET1 = "/gpco"
SLASH_GAMEPADCAMERAOFFSET2 = "/gamepadcameraoffset"
SlashCmdList.GAMEPADCAMERAOFFSET = function(message)
    local command, arguments = tostring(message or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if command == "debug" and Camera.Debug then return Camera.Debug.Command(arguments) end
    Camera.Open()
end
