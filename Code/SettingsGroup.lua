-- Settings group: our addons of one system (the .toc Category without "Unreleased": Gamepad,
-- Auction, Interface, Quests) share one row in Options > AddOns, so the list stays short. The row's
-- + shows the addons in it; its own page has an Open button per addon. The first of our addons to
-- load makes the row, the others join it, in load order (by folder name).
--
-- Needs: the addon table (SettingsGroup puts itself at addonTable.SettingsGroup).
--
-- Use, in place of Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnCategory:
--   local category, layout = addonTable.SettingsGroup.Register("Gamepad", "Gamepad Fast Map")
--   -- build the page on category and layout as before; the row is already registered
--
-- The rows live in the global ArtisanSettingsGroups, shared by every copy of this file.

local _, addonTable = ...

local SettingsGroup = {}
addonTable.SettingsGroup = SettingsGroup

function SettingsGroup.Register(groupName, pageName)
    ArtisanSettingsGroups = ArtisanSettingsGroups or {}
    local group = ArtisanSettingsGroups[groupName]
    local isNewGroup = group == nil
    if isNewGroup then
        group = { category = Settings.RegisterVerticalLayoutCategory(groupName) }
        ArtisanSettingsGroups[groupName] = group
    end

    local category, layout = Settings.RegisterVerticalLayoutSubcategory(group.category, pageName)
    local categoryID = category:GetID()
    Settings.RegisterInitializer(group.category, CreateSettingsButtonInitializer(pageName, "Open",
        function() Settings.OpenToCategory(categoryID) end, nil, false))

    -- Registered once it has a page in it, so the list draws the row with its +.
    if isNewGroup then Settings.RegisterAddOnCategory(group.category) end
    return category, layout
end
