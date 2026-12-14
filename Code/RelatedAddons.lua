-- A "Get" button on the settings page per controller addon of ours missing; its
-- popup shows the link to copy (the game can't open a web page). The others are
-- named here only as text: nothing calls them or depends on them.
local Camera = _G.GamepadCameraOffset

local RelatedAddons = {
    -- LINK: the CurseForge project's permanent short address (it redirects).
    SIBLINGS = {
        {
            NAME = "GamepadReticleOnTarget",
            TITLE = "Gamepad Reticle On Target",
            LABEL = "Reticle on your target",   -- the row: what it does
            LINK = "https://www.curseforge.com/projects/1819101",
            TOOLTIP = "Puts the controller's reticle just below your target's nameplate.\n\n"
            .. "A separate addon; this one works without it.",
        },
        {
            NAME = "GamepadReticleCustomizer",
            TITLE = "Gamepad Reticle Customizer",
            LABEL = "Customize the reticle",   -- the row: what it does
            LINK = "https://www.curseforge.com/projects/1818557",
            TOOLTIP = "Customizes the reticle:\n\n"
            .. "• Its shape, size, color and border\n"
            .. "• An icon on your target: its class, a raid marker\n\n"
            .. "A separate addon; this one works without it.",
        },
        {
            NAME = "GamepadFastMap",
            TITLE = "Gamepad Fast Map",
            LABEL = "Map without its hitch",   -- the row: what it does
            LINK = "https://www.curseforge.com/projects/1827949",
            TOOLTIP = "Opens and closes the world map without its hitch on the controller UI.\n\n"
            .. "A separate addon; this one works without it.",
        },
    },
}
Camera.RelatedAddons = RelatedAddons

-- Whether a sibling is off for this character in the AddOns list: GetAddOnInfo
-- reason "DISABLED", or GetAddOnEnableState 0 (the character is its GUID, as
-- the game's AddOns list uses).
function RelatedAddons.TurnedOff(sibling)
    local addOns = _G.C_AddOns
    if type(addOns) ~= "table" then return false end
    if type(addOns.GetAddOnInfo) == "function" then
        local succeeded, _, _, _, _, reason = pcall(addOns.GetAddOnInfo, sibling.NAME)
        if succeeded and reason == "DISABLED" then return true end
    end
    if type(addOns.GetAddOnEnableState) == "function" then
        local character = type(UnitGUID) == "function" and UnitGUID("player") or nil
        local succeeded, state = pcall(addOns.GetAddOnEnableState, sibling.NAME, character)
        if succeeded and tonumber(state) == 0 then return true end
    end
    return false
end

-- Whether a sibling is installed. With countTurnedOffAsMissing set (development
-- builds), one turned off in the AddOns list counts as missing too.
function RelatedAddons.Installed(sibling)
    local addOns = _G.C_AddOns
    if type(addOns) ~= "table" or type(addOns.DoesAddOnExist) ~= "function" then return false end
    local succeeded, exists = pcall(addOns.DoesAddOnExist, sibling.NAME)
    if not (succeeded and exists == true) then return false end
    return not (RelatedAddons.countTurnedOffAsMissing and RelatedAddons.TurnedOff(sibling))
end

-- The siblings that aren't installed, in order.
function RelatedAddons.Missing()
    local missing = {}
    for _, sibling in ipairs(RelatedAddons.SIBLINGS) do
        if not RelatedAddons.Installed(sibling) then missing[#missing + 1] = sibling end
    end
    return missing
end

-- Its link to copy, and a Reload for once it's installed (Popup.lua).
-- intro (optional): a first paragraph.
function RelatedAddons.ShowLink(sibling, intro)
    Camera.Popup.Show({
        text = (intro or "") .. "To get " .. sibling.TITLE .. ":\n"
            .. "• Copy the link (Ctrl+C)\n"
            .. "• Install it\n"
            .. "• Reload",
        copyText = sibling.LINK,
        buttons = { { text = "Reload", reload = true }, { text = "Close" } },
    })
end

-- The settings page's buttons (GamepadCameraOffset.lua calls this).
function Camera.AddRelatedAddonButtons(layout)
    if not (layout and type(CreateSettingsButtonInitializer) == "function") then return end
    for _, sibling in ipairs(RelatedAddons.Missing()) do
        layout:AddInitializer(CreateSettingsButtonInitializer(sibling.LABEL, "Get the addon",
            function() RelatedAddons.ShowLink(sibling) end, sibling.TOOLTIP, true))
    end
end
