-- Debug only. Where your character sits on screen (own nameplate, screenshot)
-- for offsets at ZOOMS x SHARES, then how far MAX_YARDS goes. Runs at login
-- when RUN_ID changed, or /gpco debug side. Your settings come back afterwards.
local Camera = _G.GamepadCameraOffset

local DebugSideProbe = {
    RUN_ID = 11,
    START_SECONDS = 6,
    SETTLE_SECONDS = 2.5,
    AFTER_SHOT_SECONDS = 0.5,   -- the shot is taken before the camera moves on
    -- Measured in RUN_ID 5 (zooms 5, 10, 20: KeepOnScreen's limit); {} skips.
    ZOOMS = {},
    SHARES = { 0, 0.3, 0.6 },   -- side offset in yards = share * zoom
    MAX_ZOOM = 10,
    -- Found: right, the picture moves up to 260, then the camera jumps back by
    -- 262; left, no limit (to -10000). The game won't say where the camera is
    -- (C_Commentator returns nothing outside spectator mode).
    MAX_YARDS = { 250, 262, 300, 400, 500, 1000, 2000, 5000, 10000 },
    -- Your own nameplate, on for the run: it follows your character on screen.
    NAMEPLATE_CVARS = { nameplateShowSelf = "1", nameplatePersonalShowAlways = "1" },
}
Camera.DebugSideProbe = DebugSideProbe

local probe   -- the run in progress, or nil

local timerText = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
timerText:SetPoint("TOPLEFT", 12, -12)

local function getDebugStore()
    if type(GamepadCameraOffsetDebugDB) ~= "table" then GamepadCameraOffsetDebugDB = {} end
    return GamepadCameraOffsetDebugDB
end

-- Every camera CVar the game lists, with its value: what else moves the camera.
local function cameraCVars()
    local values = {}
    local console = _G.C_Console
    if type(console) ~= "table" or type(console.GetAllCommands) ~= "function" then return values end
    local succeeded, commands = pcall(console.GetAllCommands)
    if not succeeded or type(commands) ~= "table" then return values end
    for _, command in ipairs(commands) do
        local name = command.command
        if type(name) == "string" and name:lower():find("camera") then
            values[name] = Camera.GetCVar(name)
        end
    end
    return values
end

-- Every function the game has with "camera" in its name: globals, and the
-- members of its C_ namespaces. Looking for one that says where the camera is.
local function cameraFunctions()
    local names = {}
    for name, value in pairs(_G) do
        if type(name) == "string" then
            if type(value) == "function" and name:lower():find("camera") then
                names[#names + 1] = name
            elseif type(value) == "table" and name:find("^C_") then
                for memberName, member in pairs(value) do
                    if type(memberName) == "string" and type(member) == "function"
                        and (name:lower():find("camera") or memberName:lower():find("camera")) then
                        names[#names + 1] = name .. "." .. memberName
                    end
                end
            end
        end
    end
    table.sort(names)
    return names
end

-- A function's results, saved as they are (numbers, strings, booleans) or as
-- text; { false, error } when it failed or doesn't exist.
local function results(gameFunction, ...)
    if type(gameFunction) ~= "function" then return { false, "missing" } end
    local packed = { pcall(gameFunction, ...) }
    for i = 1, #packed do
        local valueType = type(packed[i])
        if valueType ~= "number" and valueType ~= "string" and valueType ~= "boolean" then
            packed[i] = tostring(packed[i])
        end
    end
    return packed
end

-- Where the game says the camera is: the spectator mode's camera functions
-- (C_Commentator), and your character's position to compare with.
local function cameraPlace()
    local commentator = _G.C_Commentator or {}
    return {
        commentatorPosition = results(commentator.GetCameraPosition),
        commentatorCamera = results(commentator.GetCamera),
        playerPosition = results(_G.UnitPosition, "player"),
        playerFacing = results(_G.GetPlayerFacing),
    }
end

-- The game's "Screen captured" line stays out of the next shot.
local savedActionStatusAlpha
local function hideScreenCapturedMessage(hidden)
    if not ActionStatus then return end
    if hidden then
        savedActionStatusAlpha = ActionStatus:GetAlpha()
        ActionStatus:SetAlpha(0)
    else
        ActionStatus:SetAlpha(savedActionStatusAlpha or 1)
    end
end

local function setCVar(name, value)
    local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
    pcall(setter, name, tostring(value))
end

local function zoomTo(zoom)
    local change = zoom - GetCameraZoom()
    if change > 0 then pcall(CameraZoomOut, change) elseif change < 0 then pcall(CameraZoomIn, -change) end
end

-- Your side offset, nameplate settings and zoom, as they were before the run.
local function putSettingsBack(run)
    if run.sideToRestore ~= nil then
        Camera.OffsetKeys.SetSide(run.sideToRestore)
        run.sideToRestore = nil
    end
    for name, value in pairs(run.cvarsToRestore or {}) do setCVar(name, value) end
    run.cvarsToRestore = nil
    if run.zoomToRestore then zoomTo(run.zoomToRestore) end
    run.zoomToRestore = nil
end

-- Where your own nameplate's center is across the screen: -1 the left edge,
-- 0 the center, 1 the right edge; nil without one.
local function nameplateAcross()
    local namePlates = _G.C_NamePlate
    if type(namePlates) ~= "table" or type(namePlates.GetNamePlateForUnit) ~= "function" then return nil end
    local succeeded, namePlate = pcall(namePlates.GetNamePlateForUnit, "player")
    if not succeeded or not namePlate or not namePlate:IsVisible() then return nil end
    local x = namePlate:GetCenter()
    if not x then return nil end
    local screenWidth = UIParent:GetWidth() * UIParent:GetEffectiveScale()
    return (x * namePlate:GetEffectiveScale() - screenWidth / 2) / (screenWidth / 2)
end

-- Every (zoom, yards) pair to measure, in order.
local function measurements()
    local list = {}
    for _, zoom in ipairs(DebugSideProbe.ZOOMS) do
        for _, share in ipairs(DebugSideProbe.SHARES) do
            list[#list + 1] = { zoom = zoom, yards = share * zoom }
        end
    end
    for _, yards in ipairs(DebugSideProbe.MAX_YARDS) do
        list[#list + 1] = { zoom = DebugSideProbe.MAX_ZOOM, yards = yards }
    end
    return list
end

local function finish(stopReason)
    local run = probe
    probe = nil
    run.stopped = stopReason
    putSettingsBack(run)
    timerText:SetText("")
    hideScreenCapturedMessage(false)
    Camera.Popup.Show({ text = "Side offset measured.\n\nReload to save it.",
        buttons = { { text = RELOADUI or "Reload", reload = true }, { text = LATER or "Later" } } })
end

-- The side slider at its end on that side turns the offsets on (ActionCam);
-- then the yards go straight to the CVar, past what the slider sends.
local function sendYards(yards)
    local sidePercent = (yards > 0 and Camera.SIDE_MAX) or (yards < 0 and Camera.SIDE_MIN) or 0
    Camera.OffsetKeys.SetSide(sidePercent)
    Camera.KeepOnScreen.Stop()   -- it would put back the yards it limits
    local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
    pcall(setter, Camera.CVAR_OVER_SHOULDER, tostring(yards))
end

local function measure(index)
    if not probe then return end
    local list = measurements()
    local measurement = list[index]
    if measurement == nil then return finish() end
    local yards = measurement.yards
    zoomTo(measurement.zoom)
    sendYards(yards)
    local tookAtOnce = Camera.GetCVar(Camera.CVAR_OVER_SHOULDER)
    local secondsLeft = (#list - index + 1) * (DebugSideProbe.SETTLE_SECONDS + DebugSideProbe.AFTER_SHOT_SECONDS)
    timerText:SetText(string.format("Side offset test: %d s left. Don't move.", math.ceil(secondsLeft)))
    C_Timer.After(DebugSideProbe.SETTLE_SECONDS, function()
        if not probe then return end
        probe.shots[#probe.shots + 1] = {
            yardsSent = yards,
            overShoulderAtOnce = tookAtOnce,
            overShoulder = Camera.GetCVar(Camera.CVAR_OVER_SHOULDER),
            zoomSent = measurement.zoom,
            zoom = GetCameraZoom(),
            nameplateAcross = nameplateAcross(),
            cameraPlace = cameraPlace(),
            time = date("%H:%M:%S"),
        }
        Screenshot()
        C_Timer.After(DebugSideProbe.AFTER_SHOT_SECONDS, function() measure(index + 1) end)
    end)
end

function DebugSideProbe.Start()
    if probe then return end
    if InCombatLockdown() then return print("|cff88ccffgco debug|r side probe: not in combat") end
    local cvarsToRestore = {}
    for name in pairs(DebugSideProbe.NAMEPLATE_CVARS) do cvarsToRestore[name] = Camera.GetCVar(name) end
    probe = {
        -- saved from the start: a reload mid-run doesn't run it again
        runID = DebugSideProbe.RUN_ID,
        time = date("%Y-%m-%d %H:%M:%S"),
        sideToRestore = Camera.GetSettings().side,
        cvarsToRestore = cvarsToRestore,
        zoomToRestore = GetCameraZoom(),
        screenAspect = GetScreenWidth() / GetScreenHeight(),
        tilt = Camera.GetSettings().tilt,
        screenWidth = GetScreenWidth() * UIParent:GetEffectiveScale(),
        cameraCVars = cameraCVars(),
        cameraFunctions = cameraFunctions(),
        fieldOfView = results(_G.GetCameraFOVDefaults),
        shots = {},
    }
    getDebugStore().sideProbe = probe
    for name, value in pairs(DebugSideProbe.NAMEPLATE_CVARS) do setCVar(name, value) end
    hideScreenCapturedMessage(true)
    measure(1)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        -- A reload during a run left test settings in: put yours back.
        local lastRun = getDebugStore().sideProbe
        if lastRun then putSettingsBack(lastRun) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        eventFrame:UnregisterEvent("PLAYER_ENTERING_WORLD")
        local lastRun = getDebugStore().sideProbe
        if lastRun and lastRun.runID == DebugSideProbe.RUN_ID then return end
        timerText:SetText(string.format("Side offset test starts in %d s. Don't move.", DebugSideProbe.START_SECONDS))
        C_Timer.After(DebugSideProbe.START_SECONDS, DebugSideProbe.Start)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if probe then finish("combat") end
    end
end)
