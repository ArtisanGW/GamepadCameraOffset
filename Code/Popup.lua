-- A popup in the game's dialog look; our frame, not StaticPopup (our code there
-- breaks controller nav). copyText: a link shown selected for Ctrl+C. Reload is
-- a secure /reload button: addon code can't call ReloadUI() on this client.
local Camera = _G.GamepadCameraOffset

local Popup = { WIDTH = 440, BUTTON_WIDTH = 170, BUTTON_HEIGHT = 24, BUTTONS = 3, HINT_HEIGHT = 18 }
Camera.Popup = Popup

local frame                -- the popup, built on its first show
local combatEndFrame       -- waits for the fight to end to close or show it
local hideAfterCombat      -- closed in a fight: it hides when the fight ends
local pendingOptions       -- the options of a popup asked for in a fight

local function onCombatEnd(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    -- the close first: a popup asked for after it opens
    if hideAfterCombat then
        hideAfterCombat = false
        frame:Hide()
    end
    if pendingOptions then
        local waitingOptions = pendingOptions
        pendingOptions = nil
        Popup.Show(waitingOptions)
    end
end

local function waitForCombatEnd()
    if not combatEndFrame then
        combatEndFrame = CreateFrame("Frame")
        combatEndFrame:SetScript("OnEvent", onCombatEnd)
    end
    combatEndFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

-- Closes the popup, or in a fight once it's over.
local function hidePopup()
    if not frame then return end
    frame.editBox:ClearFocus()   -- keys back to the game now, also in a fight
    if InCombatLockdown() then
        hideAfterCombat = true
        waitForCombatEnd()
        return
    end
    frame:Hide()
end

local function build()
    frame = CreateFrame("Frame", "GamepadCameraOffsetPopup", UIParent, "SecureHandlerBaseTemplate")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetWidth(Popup.WIDTH)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -135)   -- as the game's popups
    frame.Border = CreateFrame("Frame", nil, frame, "DialogBorderTemplate")
    frame.Border:SetAllPoints()

    frame.text = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    frame.text:SetPoint("TOP", frame, "TOP", 0, -20)
    frame.text:SetWidth(Popup.WIDTH - 50)

    frame.editBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    frame.editBox:SetSize(Popup.WIDTH - 70, 24)
    frame.editBox:SetPoint("TOP", frame.text, "BOTTOM", 0, -12)
    frame.editBox:SetAutoFocus(false)
    frame.editBox:SetScript("OnEscapePressed", hidePopup)

    -- Plain buttons are protected: only their click runs the restricted
    -- owner:ClearBindings(), so A and B let go in a fight too (else A, often
    -- Jump, clicks Reload). The secure Reload is made now, out of combat.
    frame.buttons = {}
    for index = 1, Popup.BUTTONS do
        local button = CreateFrame("Button", "GamepadCameraOffsetPopupButton" .. index, frame,
            "SecureFrameTemplate,UIPanelButtonTemplate")
        button:SetSize(Popup.BUTTON_WIDTH, Popup.BUTTON_HEIGHT)
        button:RegisterForClicks("AnyUp")
        button:SetScript("OnClick", function(self)
            local onClick = self.onClick
            hidePopup()
            if onClick then onClick() end
        end)
        -- Before the click above: A and B let go, in a fight too.
        SecureHandlerWrapScript(button, "OnClick", frame, "owner:ClearBindings()")
        frame.buttons[index] = button
    end
    frame.reloadButton = CreateFrame("Button", "GamepadCameraOffsetPopupReload", frame,
        "SecureActionButtonTemplate,UIPanelButtonTemplate")
    frame.reloadButton:SetSize(Popup.BUTTON_WIDTH, Popup.BUTTON_HEIGHT)
    frame.reloadButton:SetAttribute("type", "macro")
    frame.reloadButton:SetAttribute("macrotext", "/reload")
    frame.reloadButton:RegisterForClicks("AnyUp", "AnyDown")
    frame.reloadButton:SetScript("PreClick", function(self)
        if self.beforeReload then pcall(self.beforeReload) end
    end)
    -- The controller hint, under the buttons.
    frame.hint = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    frame.hint:SetPoint("BOTTOM", frame, "BOTTOM", 0, 12)
    -- Closing gives the controller's buttons back (after the fight if in one).
    frame:SetScript("OnHide", function() Popup.ReleaseControllerButtons() end)
    Popup.frame = frame
end

local function controllerUIOn()
    return type(InputUtil) == "table" and type(InputUtil.IsGamepadUIEnabled) == "function"
        and InputUtil.IsGamepadUIEnabled() == true
end

-- A controller button's name as the game shows it, else a plain letter.
local function buttonLabel(key, fallback)
    local text = type(GetBindingText) == "function" and GetBindingText(key) or nil
    if type(text) ~= "string" or text == "" or text == key then return fallback end
    return text
end

local releaseAfterCombat
function Popup.ReleaseControllerButtons()
    if not frame or type(ClearOverrideBindings) ~= "function" then return end
    if InCombatLockdown() then
        releaseAfterCombat = releaseAfterCombat or CreateFrame("Frame")
        releaseAfterCombat:SetScript("OnEvent", function(self)
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            if not frame:IsShown() then ClearOverrideBindings(frame) end
        end)
        releaseAfterCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    ClearOverrideBindings(frame)
end

-- The active controller's icon for a button key (an atlas), or nil.
local function controllerIconAtlas(key)
    local iconUtility = _G.InputIconTextureSetUtility
    if type(iconUtility) ~= "table" or type(iconUtility.GetNormalActiveInputIconButtonTexture) ~= "function" then return nil end
    local succeeded, atlas = pcall(iconUtility.GetNormalActiveInputIconButtonTexture, key)
    return succeeded and type(atlas) == "string" and atlas or nil
end

-- Shows (or hides, with no key) a controller button's icon at a button's left.
local function setButtonIcon(button, key)
    if not button.controllerIcon then
        button.controllerIcon = button:CreateTexture(nil, "OVERLAY")
        button.controllerIcon:SetSize(Popup.BUTTON_HEIGHT - 4, Popup.BUTTON_HEIGHT - 4)
        button.controllerIcon:SetPoint("LEFT", button, "LEFT", 4, 0)
    end
    local atlas = key and controllerIconAtlas(key)
    if atlas then
        button.controllerIcon:SetAtlas(atlas)
        button.controllerIcon:Show()
    else
        button.controllerIcon:Hide()
    end
    return atlas ~= nil
end

-- A clicks the first button, B the last (override bindings: a real press lets
-- the secure Reload work). Returns the hint height, 0 when icons show.
local function takeControllerButtons(first, last)
    frame.hint:SetText("")
    for _, button in ipairs(frame.buttons) do setButtonIcon(button, nil) end
    setButtonIcon(frame.reloadButton, nil)
    if not (controllerUIOn() and type(SetOverrideBindingClick) == "function") then return 0 end
    local confirmKey, backKey = GAMEPAD_FACE_BOTTOM or "PAD1", GAMEPAD_FACE_RIGHT or "PAD2"
    ClearOverrideBindings(frame)
    SetOverrideBindingClick(frame, true, confirmKey, first:GetName(), "LeftButton")
    local iconsShown = setButtonIcon(first, confirmKey)
    local hint = buttonLabel(confirmKey, "A") .. ": " .. first:GetText()
    if last ~= first then
        SetOverrideBindingClick(frame, true, backKey, last:GetName(), "LeftButton")
        iconsShown = setButtonIcon(last, backKey) and iconsShown
        hint = hint .. "      " .. buttonLabel(backKey, "B") .. ": " .. last:GetText()
    end
    if iconsShown then return 0 end
    frame.hint:SetText(hint)   -- no icons on this client: say it in words
    return Popup.HINT_HEIGHT
end

local function layout(options)
    frame.text:SetText(options.text or "")
    -- Centered as the game's popups; a list ("•" lines) reads better left.
    frame.text:SetJustifyH((options.text or ""):find("•", 1, true) and "LEFT" or "CENTER")
    local height = 20 + (frame.text:GetStringHeight() or 40) + 16
    frame.editBox:SetShown(options.copyText ~= nil)
    frame.editBox:SetText(options.copyText or "")
    if options.copyText then height = height + 36 end

    for _, button in ipairs(frame.buttons) do button:Hide() end
    frame.reloadButton:Hide()
    local shown = {}
    local plainIndex = 0
    for _, spec in ipairs(options.buttons or { { text = CLOSE or "Close" } }) do
        local button
        if spec.reload then
            button = frame.reloadButton
            button.beforeReload = spec.beforeReload
        else
            plainIndex = plainIndex + 1
            button = frame.buttons[plainIndex]
            button.onClick = spec.onClick
        end
        button:SetText(spec.text)
        shown[#shown + 1] = button
    end
    -- The buttons in a centered row at the bottom, as the game's popups.
    local gap = 10
    local rowWidth = #shown * Popup.BUTTON_WIDTH + (#shown - 1) * gap
    for _, button in ipairs(shown) do
        button:ClearAllPoints()
        button:Show()
    end
    local hintHeight = takeControllerButtons(shown[1], shown[#shown])
    for index, button in ipairs(shown) do
        button:SetPoint("BOTTOMLEFT", frame, "BOTTOM", -rowWidth / 2 + (index - 1) * (Popup.BUTTON_WIDTH + gap), 16 + hintHeight)
    end
    frame:SetHeight(height + Popup.BUTTON_HEIGHT + 16 + hintHeight)
end

function Popup.Show(options)
    if InCombatLockdown() then
        -- A frame with a secure button can't show in combat: after the fight.
        pendingOptions = options
        waitForCombatEnd()
        return false
    end
    hideAfterCombat = false   -- shown again: a close waiting for it is off
    if not frame then build() end
    layout(options)
    frame:Show()
    if options.copyText then
        frame.editBox:SetFocus()
        frame.editBox:HighlightText()
    end
    return true
end

function Popup.Hide()
    hidePopup()
end
