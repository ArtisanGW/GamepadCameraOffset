-- Zoomed in, lowers the side offset so your character stays on screen: it moves
-- by offset / zoom (measured; the game won't say). The view widens with the
-- screen. GetCameraZoom is the asked zoom: a wall pulling in can overshoot.
local Camera = _G.GamepadCameraOffset

local KeepOnScreen = {
    -- the most side offset, as a share of the zoom, on MEASURED_ASPECT (21:9):
    -- the character then sits about a fifth in from the edge
    ZOOM_SHARE = 0.45,
    MEASURED_ASPECT = 2.4,
    RESEND_YARDS = 0.01,        -- a smaller change isn't sent to the camera
}
Camera.KeepOnScreen = KeepOnScreen

local sliderYards = 0   -- the side offset the slider asks for, in yards
local sentYards = 0     -- what the camera has now

-- The most side offset that keeps your character on screen at this zoom.
function KeepOnScreen.MaxYards()
    local zoom = tonumber(GetCameraZoom()) or 0
    local aspect = GetScreenWidth() / GetScreenHeight()
    return zoom * KeepOnScreen.ZOOM_SHARE * aspect / KeepOnScreen.MEASURED_ASPECT
end

local function limit(yards)
    local maxYards = KeepOnScreen.MaxYards()
    return math.max(-maxYards, math.min(maxYards, yards))
end

-- Follows the zoom while the limit is on.
local zoomWatcher = CreateFrame("Frame")
zoomWatcher:Hide()
zoomWatcher:SetScript("OnUpdate", function()
    local yards = limit(sliderYards)
    if math.abs(yards - sentYards) < KeepOnScreen.RESEND_YARDS then return end
    sentYards = yards
    Camera.SetCVar(Camera.CVAR_OVER_SHOULDER, yards)
end)

-- The side offset the camera gets for the slider's yards: limited by the zoom
-- while the checkbox is on, and kept up to date as you zoom.
function KeepOnScreen.Yards(yards, turnedOn)
    sliderYards = yards
    sentYards = turnedOn and limit(yards) or yards
    zoomWatcher:SetShown(turnedOn and yards ~= 0)
    return sentYards
end

function KeepOnScreen.Stop()
    zoomWatcher:Hide()
end
