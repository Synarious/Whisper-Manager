-- Shared visual language. Palettes are independent of GuildHelper being installed.
local addon = WhisperManager
local unpack = unpack or table.unpack

addon.THEME_OPTIONS = {
    {value = "guildhelper", name = "GuildHelper (Default)"},
    {value = "midnight", name = "Midnight"},
    {value = "forest", name = "Emerald"},
    {value = "classic", name = "Classic Dark"},
    {value = "custom", name = "Custom Colors"},
}
local themes = {
    guildhelper = {surface = {0.085, 0.075, 0.060, 0.80}, raised = {0.16, 0.135, 0.095, 0.42}, border = {0.62, 0.48, 0.25, 0.65}, accent = {1, 0.82, 0.30, 1}, text = {0.94, 0.87, 0.70, 1}, button = {0.26, 0.21, 0.12, 0.92}},
    midnight = {surface = {0.035, 0.055, 0.10, 0.94}, raised = {0.08, 0.13, 0.23, 0.75}, border = {0.28, 0.46, 0.70, 0.8}, accent = {0.55, 0.78, 1, 1}, text = {0.84, 0.91, 1, 1}, button = {0.12, 0.22, 0.36, 0.95}},
    forest = {surface = {0.035, 0.075, 0.055, 0.92}, raised = {0.09, 0.18, 0.12, 0.65}, border = {0.30, 0.55, 0.36, 0.8}, accent = {0.62, 0.91, 0.65, 1}, text = {0.85, 0.94, 0.83, 1}, button = {0.14, 0.27, 0.17, 0.95}},
    classic = {surface = {0, 0, 0, 0.90}, raised = {0.10, 0.10, 0.10, 0.8}, border = {0.45, 0.45, 0.45, 1}, accent = {1, 0.82, 0, 1}, text = {0.90, 0.90, 0.90, 1}, button = {0.18, 0.18, 0.18, 0.95}},
}
local surfaces = {windowBackground = "surface", titleBar = "raised", inputBox = "surface", recentChatBackground = "surface"}
local registered = setmetatable({}, {__mode = "k"})

local function SafeColor(color, fallback)
    local base = type(fallback) == "table" and fallback or {0, 0, 0, 1}
    if type(color) ~= "table" then
        return {
            tonumber(base[1]) or 0,
            tonumber(base[2]) or 0,
            tonumber(base[3]) or 0,
            tonumber(base[4]) or 1,
        }
    end
    local alpha = tonumber(color[4] or color.a)
    if alpha == nil then alpha = tonumber(base[4]) or 1 end
    return {
        tonumber(color[1] or color.r) or tonumber(base[1]) or 0,
        tonumber(color[2] or color.g) or tonumber(base[2]) or 0,
        tonumber(color[3] or color.b) or tonumber(base[3]) or 0,
        alpha,
    }
end

local function ThemeRole(theme, role)
    local fallback = themes.guildhelper[role] or {0, 0, 0, 1}
    local color = type(theme) == "table" and theme[role] or nil
    return SafeColor(color, fallback)
end

function addon:GetTheme()
    local theme = themes[self:GetSetting("theme")]
    if type(theme) ~= "table" then theme = themes.guildhelper end
    return theme
end

function addon:WriteThemeColors(settings, id)
    local theme = themes[id]
    if type(theme) ~= "table" or type(settings) ~= "table" then return end
    for prefix, role in pairs(surfaces) do
        local color = theme[role]
        if type(color) == "table" then
            settings[prefix .. "Color"] = {
                r = tonumber(color[1]) or 0,
                g = tonumber(color[2]) or 0,
                b = tonumber(color[3]) or 0,
            }
            settings[prefix .. "Alpha"] = tonumber(color[4]) or 1
        end
    end
end

function addon:SelectTheme(id)
    self:SetSetting("theme", id)
    self:WriteThemeColors(self.settings, id)
    self:ApplyAppearanceSettings()
end

-- The same fixed-radius corner geometry as GuildHelper, using local assets.
local function roundedShape(frame, outline, squareBottom)
    local shape = {textures = {}}
    local radius = 8
    local function texture()
        local t = frame:CreateTexture(nil, outline and "BORDER" or "BACKGROUND", nil, outline and 0 or -7)
        shape.textures[#shape.textures + 1] = t
        return t
    end
    for _, corner in ipairs({
        {"TOPLEFT", 0, 1, 0, 1}, {"TOPRIGHT", 1, 0, 0, 1},
        {"BOTTOMLEFT", 0, 1, 1, 0}, {"BOTTOMRIGHT", 1, 0, 1, 0},
    }) do
        local t = texture()
        if squareBottom and corner[1]:find("BOTTOM") then
            t:SetTexture("Interface\\Buttons\\WHITE8X8")
        else
            t:SetTexture("Interface\\AddOns\\Whisper-Manager\\Media\\" .. (outline and "RoundedOutline8.tga" or "RoundedCorner.tga"))
        end
        t:SetSize(radius, radius)
        t:SetPoint(corner[1], frame, corner[1], 0, 0)
        t:SetTexCoord(corner[2], corner[3], corner[4], corner[5])
    end
    for _, side in ipairs({"TOP", "BOTTOM"}) do
        local t = texture()
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetPoint(side .. "LEFT", frame, side .. "LEFT", radius, 0)
        t:SetPoint(side .. "RIGHT", frame, side .. "RIGHT", -radius, 0)
        t:SetHeight(outline and 1 or radius)
    end
    if outline then
        for _, side in ipairs({"LEFT", "RIGHT"}) do
            local t = texture()
            t:SetTexture("Interface\\Buttons\\WHITE8X8")
            t:SetPoint("TOP" .. side, frame, "TOP" .. side, 0, -radius)
            t:SetPoint("BOTTOM" .. side, frame, "BOTTOM" .. side, 0, radius)
            t:SetWidth(1)
        end
    else
        local t = texture()
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        t:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -radius)
        t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, radius)
    end
    function shape:SetColor(color)
        local r, g, b, a = unpack(SafeColor(color, {0, 0, 0, 1}))
        for _, t in ipairs(self.textures) do t:SetVertexColor(r, g, b, a) end
    end
    return shape
end

local function panel(frame, color, border)
    if not frame then return end
    if frame.SetBackdrop then frame:SetBackdrop(nil) end
    frame.wmRoundedFill = frame.wmRoundedFill or roundedShape(frame, false)
    frame.wmRoundedBorder = frame.wmRoundedBorder or roundedShape(frame, true)
    frame.wmRoundedFill:SetColor(SafeColor(color, {0, 0, 0, 1}))
    frame.wmRoundedBorder:SetColor(SafeColor(border, themes.guildhelper.border))
end

function addon:StyleThemeRow(row, index, unread, hidden)
    local t = self:GetTheme()
    local raised = ThemeRole(t, "raised")
    local accent = ThemeRole(t, "accent")
    local text = ThemeRole(t, "text")
    row.bg:SetColorTexture(raised[1], raised[2], raised[3], unread and 0.85 or (index % 2 == 0 and 0.42 or 0.20))
    row.highlight:SetColorTexture(accent[1], accent[2], accent[3], 0.15)
    if row.unreadIndicator then row.unreadIndicator:SetColorTexture(accent[1], accent[2], accent[3], accent[4]) end
    if row.nameText then
        local color = (unread or hidden) and accent or text
        row.nameText:SetTextColor(color[1], color[2], color[3], color[4])
    end
end

function addon:StyleThemeControls(root)
    local t = self:GetTheme()
    local accent = ThemeRole(t, "accent")
    local border = ThemeRole(t, "border")
    local button = ThemeRole(t, "button")
    local text = ThemeRole(t, "text")
    for _, region in ipairs({root:GetRegions()}) do
        if region:GetObjectType() == "FontString" then
            local r, g, b = region:GetTextColor()
            if region.wmThemeHeading or (r == 1 and math.abs((g or 0) - 0.82) < 0.01 and (b or 0) == 0) then
                region.wmThemeHeading = true
                region:SetTextColor(accent[1], accent[2], accent[3], accent[4])
            end
        end
    end
    for _, child in ipairs({root:GetChildren()}) do
        -- Only replace labeled action buttons; preserve icon buttons and checkboxes.
        if child:GetObjectType() == "Button" and child.GetText and child:GetText() and child:GetText() ~= "" then
            child:SetNormalTexture("")
            child:SetPushedTexture("")
            child:SetHighlightTexture("")
            for _, name in ipairs({"Left", "Middle", "Right"}) do
                if child[name] then child[name]:Hide() end
            end
            panel(child, button, border)
            if child:GetFontString() then child:GetFontString():SetTextColor(text[1], text[2], text[3], text[4]) end
            if not child.wmThemeHover then
                child.wmThemeHover = true
                child:HookScript("OnEnter", function(buttonFrame)
                    if buttonFrame.wmRoundedBorder then
                        buttonFrame.wmRoundedBorder:SetColor(ThemeRole(addon:GetTheme(), "accent"))
                    end
                end)
                child:HookScript("OnLeave", function(buttonFrame)
                    if buttonFrame.wmRoundedBorder then
                        buttonFrame.wmRoundedBorder:SetColor(ThemeRole(addon:GetTheme(), "border"))
                    end
                end)
            end
        end
        self:StyleThemeControls(child)
    end
end

local function SurfaceColor(addon, prefix)
    local c = addon:GetSetting(prefix .. "Color")
    local fallback = themes.guildhelper.surface or {0, 0, 0, 0.9}
    local color = SafeColor(c, fallback)
    color[4] = tonumber(addon:GetSetting(prefix .. "Alpha")) or fallback[4] or 0.9
    return color
end

function addon:StyleThemeFrame(frame, role)
    if not self:CanChangeAddonFrame(frame) then
        self:QueueWindowAction("theme:" .. tostring(frame), function() self:StyleThemeFrame(frame, role) end)
        return
    end
    local t = self:GetTheme()
    local border = ThemeRole(t, "border")
    local raised = ThemeRole(t, "raised")
    local accent = ThemeRole(t, "accent")
    local text = ThemeRole(t, "text")
    local prefix = role == "recent" and "recentChatBackground" or "windowBackground"
    panel(frame, SurfaceColor(self, prefix), border)
    if not frame.wmHeader then
        frame.wmHeader = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
        frame.wmHeader:SetPoint("TOPLEFT", 5, -5)
        frame.wmHeader:SetPoint("TOPRIGHT", -5, -5)
        frame.wmHeader:SetHeight(30)
        frame.wmDivider = frame:CreateTexture(nil, "ARTWORK")
        frame.wmDivider:SetPoint("TOPLEFT", 12, -36)
        frame.wmDivider:SetPoint("TOPRIGHT", -12, -36)
        frame.wmDivider:SetHeight(1)
    end
    frame.wmHeader:SetColorTexture(raised[1], raised[2], raised[3], raised[4])
    frame.wmDivider:SetColorTexture(border[1], border[2], border[3], border[4])
    -- Conversation windows already have a separate title bar and history spacing.
    frame.wmHeader:SetShown(role ~= "whisper" and role ~= "preview")
    frame.wmDivider:SetShown(role ~= "whisper" and role ~= "preview")
    if frame.title then
        frame.title:SetTextColor(accent[1], accent[2], accent[3], accent[4])
        frame.title:ClearAllPoints()
        frame.title:SetFontObject(role == "whisper" and "GameFontNormalLarge" or "GameFontNormal")
        frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -9)
        frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", role == "whisper" and -62 or -32, -9)
        frame.title:SetJustifyH("LEFT")
        frame.title:SetWordWrap(false)
    end
    if frame.searchBox then
        for _, name in ipairs({"Left", "Middle", "Right"}) do
            if frame.searchBox[name] then frame.searchBox[name]:Hide() end
        end
        panel(frame.searchBox, ThemeRole(t, "surface"), border)
        frame.searchBox:SetTextInsets(8, 8, 0, 0)
        frame.searchBox:SetTextColor(text[1], text[2], text[3], text[4])
    end
    if role == "whisper" or role == "preview" then
        if frame.titleBar then
            frame.titleBar:SetBackdrop(nil)
            frame.titleBar:ClearAllPoints()
            frame.titleBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
            frame.titleBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
            frame.titleBar:SetHeight(32)
            frame.titleBar.wmRoundedFill = frame.titleBar.wmRoundedFill or roundedShape(frame.titleBar, false, true)
            frame.titleBar.wmRoundedFill:SetColor(SurfaceColor(self, "titleBar"))
        end
        if frame.InputContainer then
            panel(frame.InputContainer, SurfaceColor(self, "inputBox"), border)
        end
        if role == "whisper" then
            -- Put the name first and group utility icons beside the close button.
            for _, spec in ipairs({{frame.closeBtn, -5}, {frame.copyBtn, -31}, {frame.trp3Btn, -57}, {frame.ginviteBtn, -83}}) do
                if spec[1] then
                    spec[1]:ClearAllPoints()
                    spec[1]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", spec[2], -5)
                end
            end
            local function updateTitleInsets()
                local rightInset = frame.ginviteBtn and frame.ginviteBtn:IsShown() and 113
                    or (frame.trp3Btn and frame.trp3Btn:IsShown() and 87 or 61)
                frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -rightInset, -9)
            end
            updateTitleInsets()
            if not frame.wmTitleInsetHooks then
                frame.wmTitleInsetHooks = true
                for _, button in pairs({trp3 = frame.trp3Btn, invite = frame.ginviteBtn}) do
                    if button then
                        button:HookScript("OnShow", updateTitleInsets)
                        button:HookScript("OnHide", updateTitleInsets)
                    end
                end
            end
            frame.wmDivider:Hide()
            if frame.wmHistoryPanel then frame.wmHistoryPanel:Hide() end
            frame.History:ClearAllPoints()
            frame.History:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -34)
            frame.History:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
            for name, button in pairs({Copy = frame.copyBtn, Profile = frame.trp3Btn, Invite = frame.ginviteBtn, Close = frame.closeBtn}) do
                button:SetSize(22, 22)
                button:SetNormalTexture("")
                button:SetPushedTexture("")
                button:SetHighlightTexture("")
                -- Native button states can re-show their regions on click. Clear the
                -- region itself and make it transparent, rather than only hiding it.
                for _, getter in ipairs({"GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture"}) do
                    local texture = button[getter] and button[getter](button)
                    if texture then
                        texture:SetTexture("")
                        texture:SetAlpha(0)
                        texture:Hide()
                    end
                end
                button:SetBackdrop(nil)
                if not button.wmIcon then
                    button.wmIcon = button:CreateTexture(nil, "ARTWORK")
                    button.wmIcon:SetSize(18, 18)
                    button.wmIcon:SetPoint("CENTER", button, "CENTER", 0, 0)
                    button.wmHover = button:CreateTexture(nil, "BACKGROUND")
                    button.wmHover:SetAllPoints(button)
                    button.wmHover:Hide()
                    button:HookScript("OnEnter", function(b)
                        local color = ThemeRole(addon:GetTheme(), "accent")
                        b.wmHover:SetColorTexture(color[1], color[2], color[3], 0.14)
                        b.wmHover:Show()
                        if b == frame.closeBtn then b.wmIcon:SetVertexColor(1, 0.35, 0.3, 1)
                        else b.wmIcon:SetVertexColor(1, 1, 1, 1) end
                    end)
                    button:HookScript("OnLeave", function(b)
                        b.wmHover:Hide()
                        b.wmIcon:SetPoint("CENTER", b, "CENTER", 0, 0)
                        local color = ThemeRole(addon:GetTheme(), "accent")
                        b.wmIcon:SetVertexColor(color[1], color[2], color[3], color[4])
                    end)
                    button:HookScript("OnMouseDown", function(b) b.wmIcon:SetPoint("CENTER", b, "CENTER", 1, -1) end)
                    button:HookScript("OnMouseUp", function(b) b.wmIcon:SetPoint("CENTER", b, "CENTER", 0, 0) end)
                end
                button.wmIcon:SetTexture("Interface\\AddOns\\Whisper-Manager\\Media\\Icon" .. name .. ".tga")
                button.wmIcon:SetVertexColor(accent[1], accent[2], accent[3], accent[4])
            end
        end
    end
    if frame.detailFrame then panel(frame.detailFrame, raised, border) end
    self:StyleThemeControls(frame)
end

-- Lightweight color/alpha update used while dragging appearance controls so a
-- slider tick does not rebuild every control in every themed window.
function addon:ApplyThemeSurfaceColor(prefix)
    local color = SurfaceColor(self, prefix)
    local border = ThemeRole(self:GetTheme(), "border")
    local queued = false
    for frame, role in pairs(registered) do
        local target, matches
        if prefix == "recentChatBackground" then
            matches = role == "recent"
            target = frame
        elseif prefix == "windowBackground" then
            matches = role ~= "recent"
            target = frame
        elseif prefix == "titleBar" then
            matches = role == "whisper" or role == "preview"
            target = frame.titleBar
        elseif prefix == "inputBox" then
            matches = role == "whisper" or role == "preview"
            target = frame.InputContainer
        end
        if matches and target then
            if self:CanChangeAddonFrame(target) then
                if target.wmRoundedFill then
                    target.wmRoundedFill:SetColor(color)
                else
                    panel(target, color, border)
                end
            elseif not queued then
                queued = true
                self:QueueWindowAction("theme-surface:" .. tostring(prefix), function()
                    self:ApplyThemeSurfaceColor(prefix)
                end)
            end
        end
    end
end

function addon:RegisterThemeFrame(frame, role)
    registered[frame] = role
    self:StyleThemeFrame(frame, role)
end

function addon:RefreshTheme()
    for frame, role in pairs(registered) do self:StyleThemeFrame(frame, role) end
    if self.settingsFrame and self.settingsFrame.RefreshThemeSwatches then self.settingsFrame:RefreshThemeSwatches() end
    if self.recentChatsFrame then self:RefreshRecentChats() end
    if self.historyFrame then self:RefreshHistoryList(self.historyFrame.searchBox:GetText() or "") end
end
