-- Settings UI and configuration
local addon = WhisperManager;

local DEFAULT_SETTINGS = {
    theme = "guildhelper",
    messageFontSize = 14,
    inputFontSize = 14,
    fontFamily = "Fonts\\ARIALN.TTF", -- Default to Arial per user request
    
    -- Notification settings
    notificationSound = SOUNDKIT.TELL_MESSAGE, -- Default notification sound (using sound kit ID)
    soundChannel = "Master", -- Sound channel (Master, SFX, Music, Ambience, Dialog)
    enableTaskbarAlert = true, -- Enable Windows taskbar alert on whisper
    
    -- Chat suppression 
    suppressDefaultChat = false, -- Do not suppress whispers from default chat

    -- Chat mode
    chatModeEnabled = false, -- Enables in-window reply editbox and multi-window mode

    -- Startup behavior settings
    defaultBehavior = "silent_off_chat_off", -- Startup preset for Silent/Chat mode
    settingBehavior = "preferRemembering", -- preferRemembering | preferLoadingDefault

    -- Silent Mode settings (legacy compatibility)
    silentModeEnabled = false, -- Current Silent Mode state (used when persistence is enabled)
    rememberSilentModeAcrossSessions = false, -- Persist Silent Mode state across sessions
    silentModeDefaultEnabled = false, -- Session default when persistence is disabled
    
    -- Window spawn settings
    spawnAnchorX = 450, -- X offset from center (default: screen center)
    spawnAnchorY = 200, -- Y offset from center (default: upper center)
    
    -- Default window size
    defaultWindowWidth = 340,
    defaultWindowHeight = 200,
    
    -- History retention settings
    historyRetentionMode = "mode1", -- none, mode1, mode2, mode3, mode4, mode5
    
    -- Window appearance settings
    windowBackgroundColor = {r = 0, g = 0, b = 0},
    windowBackgroundAlpha = 0.9,
    titleBarColor = {r = 0, g = 0, b = 0},
    titleBarAlpha = 0.8,
    inputBoxColor = {r = 0, g = 0, b = 0},
    inputBoxAlpha = 0.9,
    recentChatBackgroundColor = {r = 0, g = 0, b = 0},
    recentChatBackgroundAlpha = 0.9,
    
    floatingButtonSize = 64,

    -- Button settings
    enableTRP3Button = false, -- Show TRP3 button (disabled by default)
    enableGinviteButton = false, -- Show ginvite button (disabled by default)
}

addon:WriteThemeColors(DEFAULT_SETTINGS, "guildhelper")

local function CopyValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, entry in pairs(value) do
        copy[key] = CopyValue(entry)
    end
    return copy
end

local function GetDefaultSetting(key)
    return CopyValue(DEFAULT_SETTINGS[key])
end

-- Available fonts
local FONT_OPTIONS = {
    {name = "Arial (Default)", path = "Fonts\\ARIALN.TTF"},
    {name = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF"},
    {name = "Skurri", path = "Fonts\\skurri.ttf"},
    {name = "Morpheus", path = "Fonts\\MORPHEUS.TTF"},
}

-- Available notification sounds
-- Using WoW Sound Kit IDs (more reliable than file paths)
local SOUND_OPTIONS = {
    {name = "None (Disabled)", soundKit = 0},
    {name = "Tell Message", soundKit = SOUNDKIT.TELL_MESSAGE},
    {name = "Whisper Inform", soundKit = SOUNDKIT.WHISPER_INFORM},
    {name = "UI Quest Complete", soundKit = SOUNDKIT.UI_QUEST_OBJECTIVES_COMPLETE},
    {name = "Level Up", soundKit = SOUNDKIT.LEVEL_UP},
    {name = "Auction Open", soundKit = SOUNDKIT.AUCTION_WINDOW_OPEN},
    {name = "Ready Check", soundKit = SOUNDKIT.READY_CHECK},
}

-- Available sound channels
local SOUND_CHANNEL_OPTIONS = {
    {name = "Master (Default)", value = "Master"},
    {name = "SFX", value = "SFX"},
    {name = "Music", value = "Music"},
    {name = "Ambience", value = "Ambience"},
    {name = "Dialog", value = "Dialog"},
}

-- History retention modes
local RETENTION_OPTIONS = {
    {name = "(Safest) Keep 10 recent (3 mo), delete rest 3 mo", value = "mode1", keepCount = 10, keepMonths = 3, deleteMonths = 3},
    {name = "(Safe) Keep 20 recent (6 mo), delete rest 4 mo", value = "mode2", keepCount = 20, keepMonths = 6, deleteMonths = 4},
    {name = "(!Recruiter) Keep 5 recent (6 mo), delete rest 6 mo", value = "mode3", keepCount = 5, keepMonths = 6, deleteMonths = 6},
    {name = "(!Unsafe) Keep 30 recent (12 mo), delete rest 6 mo", value = "mode4", keepCount = 30, keepMonths = 12, deleteMonths = 6},
}
addon.RETENTION_OPTIONS = RETENTION_OPTIONS

local DEFAULT_BEHAVIOR_OPTIONS = {
    {name = "Silent Mode Enabled | Chat Mode Enabled", value = "silent_on_chat_on"},
    {name = "Silent Mode Disabled | Chat Mode Enabled", value = "silent_off_chat_on"},
    {name = "Silent Mode Disabled | Chat Mode Disabled", value = "silent_off_chat_off"},
    {name = "Silent Mode Enabled | Chat Mode Disabled", value = "silent_on_chat_off"},
}

local SETTING_BEHAVIOR_OPTIONS = {
    {name = "Prefer Remembering", value = "preferRemembering"},
    {name = "Prefer Loading Default", value = "preferLoadingDefault"},
}

function addon:LoadSettings()
    self:DebugMessage("[LoadSettings] Starting...")
    
    -- Ensure the global config table and its settings sub-table exist.
    if not WhisperManager_Config then
        WhisperManager_Config = { settings = {} }
        self:DebugMessage("[LoadSettings] Created new WhisperManager_Config table.")
    elseif not WhisperManager_Config.settings then
        WhisperManager_Config.settings = {}
        self:DebugMessage("[LoadSettings] Created new WhisperManager_Config.settings sub-table.")
    end

    self:DebugMessage("[LoadSettings] Current values BEFORE applying defaults:")
    self:DebugMessage("  spawnAnchorX: " .. tostring(WhisperManager_Config.settings.spawnAnchorX))
    self:DebugMessage("  spawnAnchorY: " .. tostring(WhisperManager_Config.settings.spawnAnchorY))
    self:DebugMessage("  windowSpacing: " .. tostring(WhisperManager_Config.settings.windowSpacing))
    self:DebugMessage("  defaultWindowWidth: " .. tostring(WhisperManager_Config.settings.defaultWindowWidth))
    self:DebugMessage("  defaultWindowHeight: " .. tostring(WhisperManager_Config.settings.defaultWindowHeight))

    -- Migrate untouched black defaults to GuildHelper, preserving personalized colors.
    local saved = WhisperManager_Config.settings
    if saved.theme == nil then
        local personalized = false
        for _, prefix in ipairs({"windowBackground", "titleBar", "inputBox", "recentChatBackground"}) do
            local c = saved[prefix .. "Color"]
            if c and (c.r ~= 0 or c.g ~= 0 or c.b ~= 0) then personalized = true end
            local alpha = saved[prefix .. "Alpha"]
            if alpha and alpha ~= (prefix == "titleBar" and 0.8 or 0.9) then personalized = true end
        end
        saved.theme = personalized and "custom" or "guildhelper"
        if not personalized then self:WriteThemeColors(saved, "guildhelper") end
    end

    -- Set defaults for any missing values - DIRECTLY on the global table.
    -- Copy table defaults so editing one character's colors never mutates the
    -- shared default palette for other characters.
    for key, value in pairs(DEFAULT_SETTINGS) do
        if WhisperManager_Config.settings[key] == nil then
            local copied = CopyValue(value)
            WhisperManager_Config.settings[key] = copied
            self:DebugMessage("[LoadSettings] Applied default for '" .. key .. "' = " .. tostring(copied))
        end
    end
    -- Ensure new button settings always exist
    if WhisperManager_Config.settings.enableTRP3Button == nil then
        WhisperManager_Config.settings.enableTRP3Button = false
    end
    if WhisperManager_Config.settings.enableGinviteButton == nil then
        WhisperManager_Config.settings.enableGinviteButton = false
    end

    self:DebugMessage("[LoadSettings] Values AFTER applying defaults:")
    self:DebugMessage("  spawnAnchorX: " .. tostring(WhisperManager_Config.settings.spawnAnchorX))
    self:DebugMessage("  spawnAnchorY: " .. tostring(WhisperManager_Config.settings.spawnAnchorY))
    self:DebugMessage("  windowSpacing: " .. tostring(WhisperManager_Config.settings.windowSpacing))
    self:DebugMessage("  defaultWindowWidth: " .. tostring(WhisperManager_Config.settings.defaultWindowWidth))
    self:DebugMessage("  defaultWindowHeight: " .. tostring(WhisperManager_Config.settings.defaultWindowHeight))
    
    self:DebugMessage("[LoadSettings] Returning DIRECT reference to WhisperManager_Config.settings")
    -- Return the ACTUAL global table, not a local variable copy
    return WhisperManager_Config.settings
end

function addon:SaveSettings()
    -- This function is now simpler, as we directly modify addon.settings
    -- which is a reference to WhisperManager_Config.settings.
    -- The game handles saving the global table automatically.
    if not WhisperManager_Config then
        WhisperManager_Config = {}
    end
    WhisperManager_Config.settings = self.settings or WhisperManager_Config.settings or {}
    self:DebugMessage("Settings saved to WhisperManager_Config.settings")
end

function addon:GetSetting(key)
    -- addon.settings is now guaranteed to be loaded at startup.
    local value = self.settings and self.settings[key]
    if value == nil then
        self:DebugMessage("Warning: No setting found for '", key, "'. Using default.")
        return GetDefaultSetting(key)
    end
    return value
end

function addon:SetSetting(key, value)
    self:DebugMessage("[SetSetting] Called for key: '" .. key .. "' with value: " .. tostring(value))
    
    -- FORCE addon.settings to always be WhisperManager_Config.settings
    if self.settings ~= WhisperManager_Config.settings then
        self:DebugMessage("[SetSetting] WARNING: Table mismatch detected! Fixing reference...")
        self.settings = WhisperManager_Config.settings
    end
    
    if not self.settings then
        self:DebugMessage("[SetSetting] ERROR: addon.settings is nil!")
        return
    end
    
    -- Directly modify the settings table (which is now guaranteed to be the global one)
    self.settings[key] = value
    
    self:DebugMessage("[SetSetting] Updated addon.settings['" .. key .. "'] = " .. tostring(self.settings[key]))
    self:DebugMessage("[SetSetting] Verifying write to global table...")
    self:DebugMessage("[SetSetting] WhisperManager_Config.settings['" .. key .. "'] = " .. tostring(WhisperManager_Config.settings[key]))
    self:DebugMessage("[SetSetting] Same table reference? " .. tostring(self.settings == WhisperManager_Config.settings))
end

-- Apply Settings to Existing Windows
function addon:ApplyFontSettings()
    local fontPath = self:GetSetting("fontFamily") or "Fonts\\FRIZQT__.TTF"
    local messageSize = self:GetSetting("messageFontSize") or 14
    local inputSize = self:GetSetting("inputFontSize") or 14
    
    -- Update all open whisper windows
    for _, window in pairs(self.windows) do
        if window and window.History then
            -- Update history font
            local _, _, flags = window.History:GetFont()
            window.History:SetFont(fontPath, messageSize, flags or "")
        end
        
        if window and window.Input then
            -- Update input font
            local _, _, flags = window.Input:GetFont()
            window.Input:SetFont(fontPath, inputSize, flags or "")
        end
    end
    
    -- Update history viewer if it exists
    if self.historyFrame and self.historyFrame.detailScrollFrame then
        local detail = self.historyFrame.detailScrollFrame
        local _, _, flags = detail:GetFont()
        detail:SetFont(fontPath, messageSize, flags or "")
    end
end

function addon:ApplyAppearanceSettings()
    if self.ApplyFloatingButtonSize then self:ApplyFloatingButtonSize() end
    self:RefreshTheme()
end

-- Sound Notification Functions
function addon:PlayNotificationSound()
    local soundKitID = self:GetSetting("notificationSound")

    -- Migrate legacy string values (e.g. "Level Up" persisted by older
    -- versions) to numeric SOUNDKIT IDs. PlaySound requires a number since
    -- Legion 7.3 and 12.x validates strictly via C_Sound.PlaySound.
    if type(soundKitID) == "string" then
        local legacyMap = {
            ["Tell Message"] = SOUNDKIT and SOUNDKIT.TELL_MESSAGE,
            ["Whisper Inform"] = SOUNDKIT and SOUNDKIT.WHISPER_INFORM,
            ["UI Quest Complete"] = SOUNDKIT and SOUNDKIT.UI_QUEST_OBJECTIVES_COMPLETE,
            ["Level Up"] = SOUNDKIT and SOUNDKIT.LEVEL_UP,
            ["Auction Open"] = SOUNDKIT and SOUNDKIT.AUCTION_WINDOW_OPEN,
            ["Ready Check"] = SOUNDKIT and SOUNDKIT.READY_CHECK,
            ["None (Disabled)"] = 0,
        }
        local mapped = legacyMap[soundKitID]
        if mapped == nil then mapped = 0 end
        -- Persist the migration so we only do it once.
        self:SetSetting("notificationSound", mapped)
        soundKitID = mapped
    end

    if not soundKitID or type(soundKitID) ~= "number" or soundKitID <= 0 then
        addon:DebugMessage("|cffff8800Sound notification disabled|r")
        self:DebugMessage("Sound notification disabled (nil/non-numeric soundKit)")
        return -- Sound disabled
    end
    
    -- Debug output
    addon:DebugMessage("|cff00ff00Attempting to play sound kit ID: " .. tostring(soundKitID) .. "|r")
    self:DebugMessage("Attempting to play sound kit ID: " .. tostring(soundKitID))
    
    -- PlaySound API:
    -- PlaySound(soundKitID, channel, forceNoDuplicateSounds, runFinishCallback)
    -- Returns true if successful
    -- Channel is optional, uses Master by default
    
    local channel = self:GetSetting("soundChannel")
    if type(channel) ~= "string" then channel = "Master" end
    -- Play the sound; PlaySound does not reliably return a success value, so don't depend on a return.
    -- pcall so a stricter 12.x C_Sound validator can never throw a Lua error at the user.
    local ok = pcall(PlaySound, soundKitID, channel)
    if not ok then
        pcall(PlaySound, soundKitID)
    end
    self:DebugMessage("Triggered PlaySound for kit ID: " .. tostring(soundKitID) .. " on channel: " .. tostring(channel))
    addon:DebugMessage("|cff00ff00Played notification sound.|r")
end

-- Preview the notification sound
function addon:PreviewNotificationSound()
    addon:DebugMessage("|cff00ff00Preview Sound button clicked|r")
    self:DebugMessage("PreviewNotificationSound called")
    self:PlayNotificationSound()
end

-- Settings Frame Creation
-- Helper function to create color picker with opacity
local function CreateColorAlphaPicker(parent, label, colorKey, alphaKey, x, y, applyCallback)
    -- Label
    local labelText = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    labelText:SetPoint("TOPLEFT", x, y)
    labelText:SetText(label)
    
    -- Color swatch button
    local colorSwatch = CreateFrame("Button", nil, parent, "BackdropTemplate")
    colorSwatch:SetPoint("TOPLEFT", x + 200, y - 3)
    colorSwatch:SetSize(20, 20)
    colorSwatch:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false,
        edgeSize = 8,
        insets = { left = 1, right = 1, top = 1, bottom = 1 }
    })
    
    local function ReadColor()
        local color = addon:GetSetting(colorKey)
        if type(color) ~= "table" then color = {r = 0, g = 0, b = 0} end
        return {r = tonumber(color.r) or 0, g = tonumber(color.g) or 0, b = tonumber(color.b) or 0}
    end
    local color = ReadColor()
    local alpha = tonumber(addon:GetSetting(alphaKey)) or 0.9
    colorSwatch:SetBackdropColor(color.r, color.g, color.b, alpha)
    colorSwatch:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    
    colorSwatch:SetScript("OnClick", function(self)
        local currentColor = ReadColor()
        local currentAlpha = tonumber(addon:GetSetting(alphaKey)) or 0.9
        
        local currentTheme = addon:GetSetting("theme")
        ColorPickerFrame:SetupColorPickerAndShow({
            r = currentColor.r,
            g = currentColor.g,
            b = currentColor.b,
            opacity = currentAlpha,
            hasOpacity = true,
            swatchFunc = function()
                local r, g, b = ColorPickerFrame:GetColorRGB()
                local a = ColorPickerFrame:GetColorAlpha()
                addon:SetSetting(colorKey, {r = r, g = g, b = b})
                addon:SetSetting(alphaKey, a)
                self:SetBackdropColor(r, g, b, a)
                addon:SetSetting("theme", "custom")
                if applyCallback then applyCallback() end
            end,
            opacityFunc = function()
                local r, g, b = ColorPickerFrame:GetColorRGB()
                local a = ColorPickerFrame:GetColorAlpha()
                addon:SetSetting(colorKey, {r = r, g = g, b = b})
                addon:SetSetting(alphaKey, a)
                self:SetBackdropColor(r, g, b, a)
                addon:SetSetting("theme", "custom")
                if applyCallback then applyCallback() end
            end,
            cancelFunc = function()
                addon:SetSetting(colorKey, currentColor)
                addon:SetSetting(alphaKey, currentAlpha)
                self:SetBackdropColor(currentColor.r, currentColor.g, currentColor.b, currentAlpha)
                addon:SetSetting("theme", currentTheme)
                if applyCallback then applyCallback() end
            end,
        })
    end)
    
    colorSwatch:SetScript("OnEnter", function(self)
        addon:ShowAddonTooltip(self, "ANCHOR_RIGHT", {{"Click to change color and transparency", 1, 1, 1}})
    end)
    
    colorSwatch:SetScript("OnLeave", function(self)
        addon:HideAddonTooltip()
    end)
    
    return colorSwatch
end

local function GetCenterOffsets(frame, parent)
    if not frame then return 0, 0 end
    parent = parent or UIParent

    local centerX, centerY = frame:GetCenter()
    local parentCenterX, parentCenterY = parent:GetCenter()
    if not centerX or not centerY or not parentCenterX or not parentCenterY then
        return 0, 0
    end

    return math.floor(centerX - parentCenterX + 0.5), math.floor(centerY - parentCenterY + 0.5)
end

function addon:UpdateSpawnPreviewStatus()
    if not self.settingsFrame or not self.settingsFrame.spawnPreviewStatus then return end

    local preview = self.spawnPreviewWindow
    if not preview or not preview:IsShown() then
        self.settingsFrame.spawnPreviewStatus:SetText("Example window is hidden.")
        return
    end

    local width, height = preview:GetSize()
    local x, y = GetCenterOffsets(preview, addon:GetOverlayParent())
    self.settingsFrame.spawnPreviewStatus:SetText(
        string.format("Preview X:%d  Y:%d  W:%d  H:%d", x, y, math.floor(width + 0.5), math.floor(height + 0.5))
    )
end

function addon:CreateSpawnPreviewWindow()
    if self.spawnPreviewWindow then
        if not self:CanChangeAddonFrame(self.spawnPreviewWindow) then
            self:QueueWindowAction("spawn-preview", function() self:CreateSpawnPreviewWindow() end)
            return self.spawnPreviewWindow
        end
        local x = self:GetSetting("spawnAnchorX") or 0
        local y = self:GetSetting("spawnAnchorY") or 200
        local w = self:GetSetting("defaultWindowWidth") or 340
        local h = self:GetSetting("defaultWindowHeight") or 200
        self.spawnPreviewWindow:ClearAllPoints()
        self.spawnPreviewWindow:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER", x, y)
        self.spawnPreviewWindow:SetSize(w, h)
        self.spawnPreviewWindow:Show()
        self:UpdateSpawnPreviewStatus()
        return self.spawnPreviewWindow
    end

    local preview = CreateFrame("Frame", "WhisperManager_SpawnPreview", addon:GetOverlayParent(), "BackdropTemplate")
    preview:SetFrameStrata("DIALOG")
    preview:SetToplevel(true)
    preview:SetMovable(true)
    preview:SetResizable(true)
    preview:SetResizeBounds(250, 100, 800, 600)
    preview:EnableMouse(true)
    preview:RegisterForDrag("LeftButton")
    preview:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    preview:SetBackdropColor(0, 0, 0, 0.9)
    preview:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)

    preview.titleBar = CreateFrame("Frame", nil, preview, "BackdropTemplate")
    preview.titleBar:SetPoint("TOPLEFT", 3, -3)
    preview.titleBar:SetPoint("TOPRIGHT", -3, -3)
    preview.titleBar:SetHeight(24)
    preview.titleBar:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground", tile = false })
    preview.titleBar:SetBackdropColor(0, 0, 0, 0.8)

    preview.title = preview.titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    preview.title:SetPoint("CENTER", 0, 0)
    preview.title:SetText("Example Whisper Window")

    preview.closeBtn = CreateFrame("Button", nil, preview, "UIPanelCloseButton")
    preview.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    preview.closeBtn:SetSize(24, 24)
    preview.closeBtn:SetScript("OnClick", function()
        preview:Hide()
    end)

    preview.resizeBtn = CreateFrame("Button", nil, preview)
    preview.resizeBtn:SetSize(16, 16)
    preview.resizeBtn:SetPoint("BOTTOMRIGHT")
    preview.resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    preview.resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    preview.resizeBtn:SetScript("OnMouseDown", function()
        preview:StartSizing("BOTTOMRIGHT")
    end)
    preview.resizeBtn:SetScript("OnMouseUp", function()
        preview:StopMovingOrSizing()
        addon:UpdateSpawnPreviewStatus()
    end)

    preview:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    preview:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        addon:UpdateSpawnPreviewStatus()
    end)
    preview:SetScript("OnSizeChanged", function()
        addon:UpdateSpawnPreviewStatus()
    end)
    preview:SetScript("OnShow", function()
        addon:UpdateSpawnPreviewStatus()
    end)
    preview:SetScript("OnHide", function()
        addon:UpdateSpawnPreviewStatus()
    end)

    self:RegisterThemeFrame(preview, "preview")
    self.spawnPreviewWindow = preview
    return self:CreateSpawnPreviewWindow()
end

function addon:SaveSpawnSettingsFromPreview()
    if not self.spawnPreviewWindow then
        self:CreateSpawnPreviewWindow()
    end

    local preview = self.spawnPreviewWindow
    if not preview then return end

    local width, height = preview:GetSize()
    local x, y = GetCenterOffsets(preview, addon:GetOverlayParent())
    local savedWidth = math.floor(width + 0.5)
    local savedHeight = math.floor(height + 0.5)

    self:SetSetting("spawnAnchorX", x)
    self:SetSetting("spawnAnchorY", y)
    self:SetSetting("defaultWindowWidth", savedWidth)
    self:SetSetting("defaultWindowHeight", savedHeight)

    if not WhisperManager_Config then
        WhisperManager_Config = {}
    end
    WhisperManager_Config.windowPositions = {}
    addon.sessionWindowSizes = {}
    addon.sessionWindowPositions = {}

    local function ApplyWindowGeometry(win)
        if not win then return end
        if not self:CanChangeAddonFrame(win) then
            self:QueueWindowAction("spawn-window:" .. tostring(win), function()
                if self:CanChangeAddonFrame(win) then
                    win:ClearAllPoints()
                    win:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER", x, y)
                    win:SetSize(savedWidth, savedHeight)
                end
            end)
            return
        end
        win:ClearAllPoints()
        win:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER", x, y)
        win:SetSize(savedWidth, savedHeight)
    end

    for _, win in pairs(self.windows) do
        ApplyWindowGeometry(win)
    end

    self:SaveSettings()
    self:UpdateSpawnPreviewStatus()
    self:Print("Saved example window as default whisper window size and spawn position. Previous per-chat position overrides were cleared.")
end

function addon:RefreshWindowFeatureButtons()
    local showTRP3 = self:GetSetting("enableTRP3Button") == true
    local showGinvite = self:GetSetting("enableGinviteButton") == true
    for _, win in pairs(self.windows or {}) do
        if win then
            local function ApplyFeatureButtons()
                if win.trp3Btn then
                    if showTRP3 then win.trp3Btn:Show() else win.trp3Btn:Hide() end
                end
                if win.ginviteBtn then
                    if showGinvite then win.ginviteBtn:Show() else win.ginviteBtn:Hide() end
                end
            end
            if self:CanChangeAddonFrame(win)
                and (not win.trp3Btn or self:CanChangeAddonFrame(win.trp3Btn))
                and (not win.ginviteBtn or self:CanChangeAddonFrame(win.ginviteBtn)) then
                ApplyFeatureButtons()
            else
                self:QueueWindowAction("feature-buttons:" .. tostring(win), ApplyFeatureButtons)
            end
        end
    end
end

local function CreateSettingDropdown(parent, name, width, options, getValue, setValue)
    local dropdown = CreateFrame("DropdownButton", name, parent, "WowStyle1DropdownTemplate")
    dropdown:SetSize(width, 28)
    dropdown:SetDefaultText(options[1] and options[1].name or "")
    dropdown:SetupMenu(function(_, rootDescription)
        for _, option in ipairs(options) do
            rootDescription:CreateRadio(
                option.name,
                function() return getValue() == option.value end,
                function()
                    setValue(option.value, option)
                end
            )
        end
    end)
    function dropdown:RefreshSelectedText()
        if self.GenerateMenu then
            local ok = pcall(self.GenerateMenu, self)
            if ok then return end
        end
        for _, option in ipairs(options) do
            if option.value == getValue() then
                if self.SetDefaultText then self:SetDefaultText(option.name) end
                return
            end
        end
    end
    dropdown:RefreshSelectedText()
    return dropdown
end

local function CreateSettingSlider(parent, name, value, minimum, maximum, width, valueFormatter)
    local slider = CreateFrame("Frame", name, parent, "MinimalSliderWithSteppersTemplate")
    slider:SetWidth(width or 280)
    local eventName = MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Event
        and MinimalSliderWithSteppersMixin.Event.OnValueChanged or "OnValueChanged"
    local rightLabel = MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label
        and MinimalSliderWithSteppersMixin.Label.Right
    local formatters
    if rightLabel then
        formatters = {[rightLabel] = valueFormatter or function(v) return tostring(math.floor(v + 0.5)) end}
    end
    slider:Init(value, minimum, maximum, math.max(1, maximum - minimum), formatters)
    function slider:OnSettingChanged(callback)
        self:RegisterCallback(eventName, function(_, newValue)
            if self.syncingSetting then return end
            callback(math.floor(newValue + 0.5))
        end, self)
    end
    function slider:RefreshSetting(newValue)
        local target = tonumber(newValue) or tonumber(value) or minimum
        target = math.max(minimum, math.min(maximum, target))
        self.syncingSetting = true
        self:SetValue(target)
        if self.FormatValue then self:FormatValue(target) end
        self.syncingSetting = false
    end
    return slider
end

function addon:CreateSettingsFrame()
    local frame = CreateFrame("Frame", "WhisperManager_Settings", UIParent,
        "BackdropTemplate,WhisperManager_KeyboardInputTemplate")
    frame:SetSize(500, 700)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    frame:SetBackdropColor(0, 0, 0, 0.9)
    frame:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    frame:Hide()
    
    frame:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            self:Hide()
        end
    end)
    frame:SetScript("OnHide", function()
        local preview = addon.spawnPreviewWindow
        if preview and preview:IsShown() then
            if addon:CanChangeAddonFrame(preview) then
                preview:Hide()
            else
                addon:QueueWindowAction("spawn-preview-hide", function()
                    if preview:IsShown() then preview:Hide() end
                end)
            end
        end
    end)
    
    -- Title
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOP", 0, -10)
    frame.title:SetText("WhisperManager Settings")
    frame.title:SetTextColor(1, 0.82, 0)
    
    -- Close button
    frame.closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    frame.closeBtn:SetSize(24, 24)
    
    -- Scroll frame for all settings
    frame.scrollFrame = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    frame.scrollFrame:SetPoint("TOPLEFT", 10, -40)
    frame.scrollFrame:SetPoint("BOTTOMRIGHT", -30, 40)
    
    frame.scrollChild = CreateFrame("Frame", nil, frame.scrollFrame)
    frame.scrollChild:SetSize(450, 1)
    frame.scrollFrame:SetScrollChild(frame.scrollChild)
    
    -- Enable mouse wheel scrolling
    frame.scrollFrame:EnableMouseWheel(true)
    frame.scrollFrame:SetScript("OnMouseWheel", function(self, delta)
        local scrollBar = self.ScrollBar
        if scrollBar then
            local current = scrollBar:GetValue()
            local _, maxValue = scrollBar:GetMinMaxValues()
            local step = 50 * delta
            scrollBar:SetValue(math.max(0, math.min(maxValue, current - step)))
        end
    end)
    
    local scrollChild = frame.scrollChild
    local yOffset = 0

    local themeLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    themeLabel:SetPoint("TOPLEFT", 10, yOffset)
    themeLabel:SetText("Appearance & Theme")
    yOffset = yOffset - 32
    local themeDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_ThemeDropdown", 230,
        addon.THEME_OPTIONS,
        function() return addon:GetSetting("theme") end,
        function(value)
            addon:SelectTheme(value)
        end)
    themeDropdown:SetPoint("TOPLEFT", 10, yOffset)
    frame.themeDropdown = themeDropdown
    yOffset = yOffset - 44
    local themeHint = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    themeHint:SetPoint("TOPLEFT", 10, yOffset)
    themeHint:SetWidth(420)
    themeHint:SetJustifyH("LEFT")
    themeHint:SetText("Themes apply instantly to all windows. Fine-tune colors and transparency under Window Appearance below.")
    yOffset = yOffset - 46
    
    -- Font Family Section
    local fontLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fontLabel:SetPoint("TOPLEFT", 10, yOffset)
    fontLabel:SetText("Font Family:")
    yOffset = yOffset - 25
    
    local fontDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_FontDropdown", 250, FONT_OPTIONS,
        function() return addon:GetSetting("fontFamily") end,
        function(value)
            addon:SetSetting("fontFamily", value)
            addon:ApplyFontSettings()
        end)
    fontDropdown:SetPoint("TOPLEFT", 10, yOffset)
    frame.fontDropdown = fontDropdown
    yOffset = yOffset - 36
    
    -- Message Font Size Section
    local messageSizeLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    messageSizeLabel:SetPoint("TOPLEFT", 10, yOffset)
    messageSizeLabel:SetText("Message Font Size:")
    yOffset = yOffset - 44
    
    local messageSizeSlider = CreateSettingSlider(scrollChild, "WhisperManager_MessageSizeSlider",
        tonumber(addon:GetSetting("messageFontSize")) or 14, 8, 36, 260)
    messageSizeSlider:SetPoint("TOPLEFT", 6, yOffset)
    messageSizeSlider:OnSettingChanged(function(value)
        addon:SetSetting("messageFontSize", value)
        addon:ApplyFontSettings()
    end)
    frame.messageSizeSlider = messageSizeSlider
    yOffset = yOffset - 50
    
    -- Input Font Size Section
    local inputSizeLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    inputSizeLabel:SetPoint("TOPLEFT", 10, yOffset)
    inputSizeLabel:SetText("Input Box Font Size:")
    yOffset = yOffset - 44
    
    local inputSizeSlider = CreateSettingSlider(scrollChild, "WhisperManager_InputSizeSlider",
        tonumber(addon:GetSetting("inputFontSize")) or 14, 8, 36, 260)
    inputSizeSlider:SetPoint("TOPLEFT", 6, yOffset)
    inputSizeSlider:OnSettingChanged(function(value)
        addon:SetSetting("inputFontSize", value)
        addon:ApplyFontSettings()
    end)
    frame.inputSizeSlider = inputSizeSlider
    yOffset = yOffset - 56
    
    -- Color Settings Section Header
    -- REMOVED per user request
    -- yOffset = yOffset - 30
    
    -- Whisper Receive / Send (inline)
    -- REMOVED
    -- yOffset = yOffset - 30

    -- BNet Receive / Send (inline)
    -- REMOVED
    -- yOffset = yOffset - 30

    -- Timestamp Color (own line)
    -- REMOVED
    -- yOffset = yOffset - 50
    
    -- Notification Settings Header
    local notificationHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    notificationHeader:SetPoint("TOPLEFT", 10, yOffset)
    notificationHeader:SetText("Notification Settings")
    notificationHeader:SetTextColor(1, 0.82, 0)
    yOffset = yOffset - 30
    
    -- Notification Sound Dropdown, Channel dropdown and Preview button inline
    local soundLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    soundLabel:SetPoint("TOPLEFT", 10, yOffset)
    soundLabel:SetText("Sound:")

    local soundDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_SoundDropdown", 140, SOUND_OPTIONS,
        function() return addon:GetSetting("notificationSound") end,
        function(value)
            addon:SetSetting("notificationSound", value)
        end)
    soundDropdown:SetPoint("LEFT", soundLabel, "RIGHT", 5, 0)
    frame.soundDropdown = soundDropdown

    local channelLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    channelLabel:SetPoint("LEFT", soundDropdown, "RIGHT", 10, 0)
    channelLabel:SetText("Channel:")

    local channelDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_ChannelDropdown", 105, SOUND_CHANNEL_OPTIONS,
        function() return addon:GetSetting("soundChannel") end,
        function(value)
            addon:SetSetting("soundChannel", value)
        end)
    channelDropdown:SetPoint("LEFT", channelLabel, "RIGHT", 8, 0)
    frame.channelDropdown = channelDropdown

    local previewBtn = CreateFrame("Button", nil, scrollChild, "UIPanelButtonTemplate")
    previewBtn:SetSize(52, 24)
    previewBtn:SetPoint("LEFT", channelDropdown, "RIGHT", 8, 0)
    previewBtn:SetText("Play")
    previewBtn:SetScript("OnClick", function()
        addon:PreviewNotificationSound()
    end)

    yOffset = yOffset - 38
    
    -- Taskbar Alert Checkbox
    local taskbarCheckbox = CreateFrame("CheckButton", nil, scrollChild, "UICheckButtonTemplate")
    taskbarCheckbox:SetPoint("TOPLEFT", 10, yOffset)
    taskbarCheckbox:SetSize(24, 24)
    taskbarCheckbox:SetChecked(addon:GetSetting("enableTaskbarAlert"))

    local taskbarLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    taskbarLabel:SetPoint("LEFT", taskbarCheckbox, "RIGHT", 5, 0)
    taskbarLabel:SetText("Enable Windows Taskbar Alert on Whisper")

    taskbarCheckbox:SetScript("OnClick", function(self)
        addon:SetSetting("enableTaskbarAlert", self:GetChecked())
    end)

    yOffset = yOffset - 34

    -- Default Behavior dropdown
    local defaultBehaviorLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    defaultBehaviorLabel:SetPoint("TOPLEFT", 10, yOffset)
    defaultBehaviorLabel:SetText("Default Behavior:")

    local defaultBehaviorDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_DefaultBehaviorDropdown", 280,
        DEFAULT_BEHAVIOR_OPTIONS,
        function() return addon:GetSetting("defaultBehavior") end,
        function(value)
            addon:SetSetting("defaultBehavior", value)
        end)
    defaultBehaviorDropdown:SetPoint("LEFT", defaultBehaviorLabel, "RIGHT", 6, 0)
    frame.defaultBehaviorDropdown = defaultBehaviorDropdown

    yOffset = yOffset - 38

    -- Setting Behavior dropdown
    local settingBehaviorLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    settingBehaviorLabel:SetPoint("TOPLEFT", 10, yOffset)
    settingBehaviorLabel:SetText("Setting Behavior:")

    local settingBehaviorDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_SettingBehaviorDropdown", 220,
        SETTING_BEHAVIOR_OPTIONS,
        function() return addon:GetSetting("settingBehavior") end,
        function(value)
            addon:SetSetting("settingBehavior", value)
        end)
    settingBehaviorDropdown:SetPoint("LEFT", settingBehaviorLabel, "RIGHT", 12, 0)
    frame.settingBehaviorDropdown = settingBehaviorDropdown

    yOffset = yOffset - 38

    -- TRP3 Button Toggle Checkbox
    local trp3Checkbox = CreateFrame("CheckButton", nil, scrollChild, "UICheckButtonTemplate")
    trp3Checkbox:SetPoint("TOPLEFT", 10, yOffset)
    trp3Checkbox:SetSize(24, 24)
    trp3Checkbox:SetChecked(addon:GetSetting("enableTRP3Button"))

    local trp3Label = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    trp3Label:SetPoint("LEFT", trp3Checkbox, "RIGHT", 5, 0)
    trp3Label:SetText("Show 'Open TRP3' Button in Whisper Window")

    trp3Checkbox:SetScript("OnClick", function(self)
        addon:SetSetting("enableTRP3Button", self:GetChecked() == true)
        addon:RefreshWindowFeatureButtons()
    end)
    frame.trp3Checkbox = trp3Checkbox
    -- Place Ginvite checkbox directly below TRP3 checkbox
    yOffset = yOffset - 34

    -- Ginvite Button Toggle Checkbox
    local ginviteCheckbox = CreateFrame("CheckButton", nil, scrollChild, "UICheckButtonTemplate")
    ginviteCheckbox:SetPoint("TOPLEFT", 10, yOffset)
    ginviteCheckbox:SetSize(24, 24)
    ginviteCheckbox:SetChecked(addon:GetSetting("enableGinviteButton"))

    local ginviteLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ginviteLabel:SetPoint("LEFT", ginviteCheckbox, "RIGHT", 5, 0)
    ginviteLabel:SetText("Show 'Send Guild Invite' Button in Whisper Window")

    ginviteCheckbox:SetScript("OnClick", function(self)
        addon:SetSetting("enableGinviteButton", self:GetChecked() == true)
        addon:RefreshWindowFeatureButtons()
    end)
    frame.ginviteCheckbox = ginviteCheckbox
    yOffset = yOffset - 34
    
    -- History Retention Header
    local retentionHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    retentionHeader:SetPoint("TOPLEFT", 10, yOffset)
    retentionHeader:SetText("History Retention")
    retentionHeader:SetTextColor(1, 0.82, 0)
    yOffset = yOffset - 30
    
    -- Retention Mode Dropdown
    local retentionLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    retentionLabel:SetPoint("TOPLEFT", 10, yOffset)
    retentionLabel:SetText("Automatic Cleanup:")
    yOffset = yOffset - 25
    
    local retentionDropdown = CreateSettingDropdown(scrollChild, "WhisperManager_RetentionDropdown", 350,
        RETENTION_OPTIONS,
        function() return addon:GetSetting("historyRetentionMode") end,
        function(value)
            addon:SetSetting("historyRetentionMode", value)
            -- Apply the new policy in batches.
            addon:RunHistoryRetentionCleanup(true)
        end)
    retentionDropdown:SetPoint("TOPLEFT", 10, yOffset)
    frame.retentionDropdown = retentionDropdown
    yOffset = yOffset - 36
    
    -- Info text about retention
    local retentionInfo = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    retentionInfo:SetPoint("TOPLEFT", 10, yOffset)
    retentionInfo:SetPoint("TOPRIGHT", -10, yOffset)
    retentionInfo:SetJustifyH("LEFT")
    retentionInfo:SetText("History keeps up to 2,500 messages per conversation and 50,000 across your account. Above the account limit, it removes entire conversations starting with the least recent. Age cleanup runs on login and once per day.")
    retentionInfo:SetTextColor(0.7, 0.7, 0.7)
    yOffset = yOffset - 60
    
    -- Window Spawn Settings Header
    local spawnHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    spawnHeader:SetPoint("TOPLEFT", 10, yOffset)
    spawnHeader:SetText("Window Size / Position")
    spawnHeader:SetTextColor(1, 0.82, 0)
    yOffset = yOffset - 35

    local spawnInfo = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    spawnInfo:SetPoint("TOPLEFT", 10, yOffset)
    spawnInfo:SetPoint("TOPRIGHT", -10, yOffset)
    spawnInfo:SetJustifyH("LEFT")
    spawnInfo:SetText("Open an example window, move and resize it, then click Save Example. Its final position and size become your default whisper window spawn settings.")
    spawnInfo:SetTextColor(0.7, 0.7, 0.7)
    yOffset = yOffset - 42

    local openExampleBtn = CreateFrame("Button", nil, scrollChild, "UIPanelButtonTemplate")
    openExampleBtn:SetSize(140, 24)
    openExampleBtn:SetPoint("TOPLEFT", 10, yOffset)
    openExampleBtn:SetText("Open Example")
    openExampleBtn:SetScript("OnClick", function()
        addon:CreateSpawnPreviewWindow()
    end)

    local saveExampleBtn = CreateFrame("Button", nil, scrollChild, "UIPanelButtonTemplate")
    saveExampleBtn:SetSize(140, 24)
    saveExampleBtn:SetPoint("LEFT", openExampleBtn, "RIGHT", 12, 0)
    saveExampleBtn:SetText("Save Example")
    saveExampleBtn:SetScript("OnClick", function()
        addon:SaveSpawnSettingsFromPreview()
    end)

    yOffset = yOffset - 30

    frame.spawnPreviewStatus = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.spawnPreviewStatus:SetPoint("TOPLEFT", 10, yOffset)
    frame.spawnPreviewStatus:SetPoint("TOPRIGHT", -10, yOffset)
    frame.spawnPreviewStatus:SetJustifyH("LEFT")
    frame.spawnPreviewStatus:SetTextColor(0.8, 0.8, 0.8)
    frame.spawnPreviewStatus:SetText("Example window is hidden.")
    addon:UpdateSpawnPreviewStatus()

    yOffset = yOffset - 40
    
    -- Appearance Settings Header
    local appearanceHeader = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    appearanceHeader:SetPoint("TOPLEFT", 10, yOffset)
    appearanceHeader:SetText("Window Appearance")
    appearanceHeader:SetTextColor(1, 0.82, 0)
    yOffset = yOffset - 35
    
    frame.appearanceSliders = {}
    frame.colorSwatches = {}
    local function RefreshAppearanceSwatch(prefix)
        local swatch = frame.colorSwatches[prefix]
        if not swatch then return end
        local c = addon:GetSetting(prefix .. "Color") or {}
        swatch:SetBackdropColor(tonumber(c.r) or 0, tonumber(c.g) or 0, tonumber(c.b) or 0,
            tonumber(addon:GetSetting(prefix .. "Alpha")) or 0.9)
    end
    local function RefreshThemeDropdownText()
        if frame.themeDropdown then frame.themeDropdown:RefreshSelectedText() end
    end
    for _, spec in ipairs({
        {"windowBackgroundAlpha", "windowBackground", "Chat background transparency", 0, 100},
        {"titleBarAlpha", "titleBar", "Title bar transparency", 0, 100},
        {"inputBoxAlpha", "inputBox", "Edit box transparency", 0, 100},
        {"recentChatBackgroundAlpha", "recentChatBackground", "Recent chats transparency", 0, 100},
        {"floatingButtonSize", nil, "Launcher button size", 24, 96},
    }) do
        local key, prefix, label, minimum, maximum = unpack(spec)
        local isAlpha = prefix ~= nil
        local setting = addon:GetSetting(key)
        local current = math.floor((isAlpha and (1 - (tonumber(setting) or 0.9)) * 100 or (tonumber(setting) or 64)) + 0.5)
        local valueLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        valueLabel:SetPoint("TOPLEFT", 10, yOffset)
        valueLabel:SetText(label)
        local slider = CreateSettingSlider(scrollChild, "WhisperManager_Appearance_" .. key,
            current, minimum, maximum, 240,
            function(v)
                v = math.floor(v + 0.5)
                return tostring(v) .. (isAlpha and "%" or " px")
            end)
        slider:SetPoint("TOPLEFT", 6, yOffset - 24)
        function slider:RefreshSetting()
            local value = addon:GetSetting(key)
            local mapped = math.floor((isAlpha and (1 - (tonumber(value) or 0.9)) * 100 or (tonumber(value) or 64)) + 0.5)
            mapped = math.max(minimum, math.min(maximum, mapped))
            self.syncingSetting = true
            self:SetValue(mapped)
            if self.FormatValue then self:FormatValue(mapped) end
            self.syncingSetting = false
        end
        slider:OnSettingChanged(function(value)
            value = math.max(minimum, math.min(maximum, value))
            addon:SetSetting(key, isAlpha and (1 - value / 100) or value)
            if isAlpha then
                -- Update only this surface's fill color; avoid rebuilding the
                -- entire theme and every control on each slider drag tick.
                if addon.ApplyThemeSurfaceColor then
                    addon:ApplyThemeSurfaceColor(prefix)
                end
                RefreshAppearanceSwatch(prefix)
                addon:SetSetting("theme", "custom")
                RefreshThemeDropdownText()
            else
                if addon.ApplyFloatingButtonSize then addon:ApplyFloatingButtonSize() end
            end
        end)
        frame.appearanceSliders[#frame.appearanceSliders + 1] = slider
        yOffset = yOffset - 80
    end

    local function OnColorSettingChanged(prefix)
        if addon.ApplyThemeSurfaceColor then
            addon:ApplyThemeSurfaceColor(prefix)
        end
        RefreshAppearanceSwatch(prefix)
        RefreshThemeDropdownText()
    end

    -- Window Background
    frame.windowBg = CreateColorAlphaPicker(scrollChild, "Window Background:", "windowBackgroundColor",
        "windowBackgroundAlpha", 10, yOffset, function() OnColorSettingChanged("windowBackground") end)
    frame.colorSwatches.windowBackground = frame.windowBg
    yOffset = yOffset - 35
    
    -- Title Bar
    frame.titleBar = CreateColorAlphaPicker(scrollChild, "Title Bar:", "titleBarColor",
        "titleBarAlpha", 10, yOffset, function() OnColorSettingChanged("titleBar") end)
    frame.colorSwatches.titleBar = frame.titleBar
    yOffset = yOffset - 35
    
    -- Input Box
    frame.inputBox = CreateColorAlphaPicker(scrollChild, "Input Box:", "inputBoxColor",
        "inputBoxAlpha", 10, yOffset, function() OnColorSettingChanged("inputBox") end)
    frame.colorSwatches.inputBox = frame.inputBox
    yOffset = yOffset - 35
    
    -- Recent Chat Window
    frame.recentChat = CreateColorAlphaPicker(scrollChild, "Recent Chat Window:", "recentChatBackgroundColor",
        "recentChatBackgroundAlpha", 10, yOffset, function() OnColorSettingChanged("recentChatBackground") end)
    frame.colorSwatches.recentChatBackground = frame.recentChat
    yOffset = yOffset - 60
    
    yOffset = yOffset - 12
    
    -- Update scroll child height
    scrollChild:SetHeight(-yOffset + 20)
    
    -- Reset button (at bottom of frame)
    local resetBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    resetBtn:SetSize(100, 25)
    resetBtn:SetPoint("BOTTOM", 0, 10)
    resetBtn:SetText("Reset Defaults")
    resetBtn:SetScript("OnClick", function()
        for key, value in pairs(DEFAULT_SETTINGS) do
            addon:SetSetting(key, CopyValue(value))
        end

        -- Update UI controls
        taskbarCheckbox:SetChecked(DEFAULT_SETTINGS.enableTaskbarAlert == true)
        trp3Checkbox:SetChecked(DEFAULT_SETTINGS.enableTRP3Button == true)
        ginviteCheckbox:SetChecked(DEFAULT_SETTINGS.enableGinviteButton == true)
        addon:InitializeSilentModeState()
        addon:RefreshWindowFeatureButtons()
        messageSizeSlider:RefreshSetting(DEFAULT_SETTINGS.messageFontSize)
        inputSizeSlider:RefreshSetting(DEFAULT_SETTINGS.inputFontSize)
        for _, dropdown in ipairs({themeDropdown, fontDropdown, soundDropdown, channelDropdown,
            defaultBehaviorDropdown, settingBehaviorDropdown, retentionDropdown}) do
            dropdown:RefreshSelectedText()
        end

        local preview = addon.spawnPreviewWindow
        if preview then
            local function ResetPreview()
                if not addon:CanChangeAddonFrame(preview) then
                    addon:QueueWindowAction("reset-preview", ResetPreview)
                    return
                end
                preview:ClearAllPoints()
                preview:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER",
                    DEFAULT_SETTINGS.spawnAnchorX, DEFAULT_SETTINGS.spawnAnchorY)
                preview:SetSize(DEFAULT_SETTINGS.defaultWindowWidth, DEFAULT_SETTINGS.defaultWindowHeight)
            end
            ResetPreview()
        end
        addon:UpdateSpawnPreviewStatus()

        addon:ApplyFontSettings()
        addon:ApplyAppearanceSettings()
        addon:DebugMessage("Settings reset to defaults.")
    end)
    
    function frame:RefreshThemeSwatches()
        for _, slider in ipairs(self.appearanceSliders or {}) do slider:RefreshSetting() end
        for prefix, swatch in pairs(self.colorSwatches or {}) do
            if swatch then
                local c = addon:GetSetting(prefix .. "Color") or {}
                swatch:SetBackdropColor(tonumber(c.r) or 0, tonumber(c.g) or 0, tonumber(c.b) or 0,
                    tonumber(addon:GetSetting(prefix .. "Alpha")) or 0.9)
            end
        end
        for _, dropdown in ipairs({self.themeDropdown, self.fontDropdown, self.soundDropdown, self.channelDropdown,
            self.defaultBehaviorDropdown, self.settingBehaviorDropdown, self.retentionDropdown}) do
            if dropdown and dropdown.RefreshSelectedText then dropdown:RefreshSelectedText() end
        end
        if self.taskbarCheckbox then self.taskbarCheckbox:SetChecked(addon:GetSetting("enableTaskbarAlert") == true) end
        if self.trp3Checkbox then self.trp3Checkbox:SetChecked(addon:GetSetting("enableTRP3Button") == true) end
        if self.ginviteCheckbox then self.ginviteCheckbox:SetChecked(addon:GetSetting("enableGinviteButton") == true) end
    end
    addon:RegisterThemeFrame(frame, "settings")
    addon.settingsFrame = frame
    return frame
end

function addon:ToggleSettingsFrame()
    if not self.settingsFrame then
        self:CreateSettingsFrame()
    end
    local frame = self.settingsFrame

    if frame:IsShown() then
        if self:CanChangeAddonFrame(frame) then
            frame:Hide()
        else
            self:QueueWindowAction("settings-visibility", function()
                if frame:IsShown() then frame:Hide() end
            end)
        end
    else
        local function ShowSettings()
            if not frame:IsShown() then frame:Show() end
            self:UpdateSpawnPreviewStatus()
            -- Refresh all window buttons when settings frame is shown
            self:RefreshWindowFeatureButtons()
        end
        if self:CanChangeAddonFrame(frame) then
            ShowSettings()
        else
            self:QueueWindowAction("settings-visibility", ShowSettings)
        end
    end
end
