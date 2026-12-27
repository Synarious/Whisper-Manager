-- Chat window implementation
local addon = WhisperManager

local censoredLineIDs = setmetatable({}, {__mode = "k"})

-- Window behavior has one implementation; UI/Window.lua handles lifecycle events.

local function UpdateWindowFrameLevels(win, baseLevel)
    for _, frame in pairs({win, win.titleBar, win.History, win.InputContainer, win.Input,
        win.closeBtn, win.copyBtn, win.resizeBtn, win.trp3Btn, win.ginviteBtn}) do
        if not addon:CanChangeAddonFrame(frame) then
            addon:QueueWindowAction("levels:" .. tostring(win), function() UpdateWindowFrameLevels(win, baseLevel) end)
            return
        end
    end
    addon:EnsureFrameOverlay(win)
    if win.InputContainer then
        addon:EnsureFrameOverlay(win.InputContainer)
    end

    addon:DebugMessage("UpdateWindowFrameLevels fired for window: " .. tostring(win:GetName() or "<unnamed>") .. " baseLevel=" .. tostring(baseLevel))
    win:SetFrameLevel(baseLevel)
    
    if win.titleBar then win.titleBar:SetFrameLevel(baseLevel + 1) end
    if win.History then win.History:SetFrameLevel(baseLevel + 10) end
    if win.InputContainer then win.InputContainer:SetFrameLevel(baseLevel + 30) end
    if win.Input then win.Input:SetFrameLevel(baseLevel + 31) end
    if win.closeBtn then win.closeBtn:SetFrameLevel(baseLevel + 50) end
    if win.copyBtn then win.copyBtn:SetFrameLevel(baseLevel + 49) end
    if win.resizeBtn then win.resizeBtn:SetFrameLevel(baseLevel + 48) end
    if win.trp3Btn then win.trp3Btn:SetFrameLevel(baseLevel + 49) end
    if win.ginviteBtn then win.ginviteBtn:SetFrameLevel(baseLevel + 49) end
end

local function UpdateInputHeight(inputBox)
    if not inputBox or not inputBox:IsVisible() or inputBox.__wm_heightUpdatePending then return end

    local container = inputBox:GetParent()
    if not container then return end

    inputBox.__wm_heightUpdatePending = true
    C_Timer.After(0, function()
        inputBox.__wm_heightUpdatePending = nil
        if not inputBox:IsVisible() then return end
        if not addon:CanChangeAddonFrame(container) or not addon:CanChangeAddonFrame(inputBox) then
            addon:QueueWindowAction("input-height:" .. tostring(inputBox), function() UpdateInputHeight(inputBox) end)
            return
        end

        local _, fontSize = inputBox:GetFont()
        fontSize = fontSize or 14

        local topBottomPadding = 4
        local minInputHeight = math.ceil(fontSize) + 4

        -- Multiline EditBoxes calculate their own height, including hard wraps,
        -- blank lines and font spacing. Keep both anchors at the top so the
        -- container follows that height instead of constraining it from below.
        local inputHeight = math.max(minInputHeight, math.ceil(inputBox:GetHeight()))
        local containerHeight = inputHeight + (2 * topBottomPadding)
        if container:GetHeight() ~= containerHeight then
            container:SetHeight(containerHeight)
        end
    end)
end

local function CreateTitleBar(win, displayName, baseLevel)
    win.titleBar = CreateFrame("Frame", nil, win, "BackdropTemplate")
    win.titleBar:SetPoint("TOPLEFT", 3, -3)
    win.titleBar:SetPoint("TOPRIGHT", -3, -3)
    win.titleBar:SetHeight(30)
    win.titleBar:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        tile = false
    })
    win.titleBar:SetBackdropColor(0, 0, 0, 0.8)
    win.titleBar:SetFrameLevel(baseLevel + 1)
    
    win.title = win.titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    win.title:SetPoint("TOP", win.titleBar, "TOP", 0, -7)
    win.title:SetText(addon:EscapeWhisperText(displayName))
end

local function CreateButtons(win, baseLevel)
    -- Copy Button
    win.copyBtn = CreateFrame("Button", nil, win, "BackdropTemplate")
    win.copyBtn:SetPoint("TOPLEFT", 6, -6)
    win.copyBtn:SetSize(20, 20)
    win.copyBtn:SetFrameLevel(baseLevel + 49)
    win.copyBtn:SetScript("OnClick", function(self)
        addon:DebugMessage("[Chat] Copy Chat History button clicked")
        addon:ShowChatExportDialog(win.playerKey, win.displayName, win)
    end)
    win.copyBtn:SetScript("OnEnter", function(self)
        addon:ShowAddonTooltip(self, "ANCHOR_RIGHT", {
            {"Copy Chat History", 1, 1, 1},
            {"Click to copy all messages to clipboard", 0.8, 0.8, 0.8, true},
        })
    end)
    win.copyBtn:SetScript("OnLeave", function(self) addon:HideAddonTooltip() end)

    -- TRP3 Button
    win.trp3Btn = CreateFrame("Button", nil, win, "BackdropTemplate")
    win.trp3Btn:SetPoint("LEFT", win.copyBtn, "RIGHT", 4, 0)
    win.trp3Btn:SetSize(20, 20)
    win.trp3Btn:SetFrameLevel(baseLevel + 49)
    win.trp3Btn:Hide()
    
    win.trp3Btn:SetScript("OnClick", function(self)
        if addon.settings and addon.settings.enableTRP3Button then
            local charRealm = win.playerTarget
            if charRealm and not charRealm:find("-") then
                local realm = addon:GetRealmNameSafe()
                if realm ~= "" then
                    charRealm = charRealm .. "-" .. realm
                end
            end
            if charRealm then
                local command = "/trp3 open " .. charRealm
                -- securecallfunction: OpenChat activates the protected chat frame;
                -- called from this addon's click handler, it would taint the chat
                -- window, breaking later protected actions on it (ADDON_ACTION_FORBIDDEN).
                securecallfunction(ChatFrameUtil.OpenChat, command)
                addon:Print("Press |cff00ff00Enter|r to open the TRP3 profile.")
            end
        end
    end)
    win.trp3Btn:SetScript("OnEnter", function(self)
        addon:ShowAddonTooltip(self, "ANCHOR_RIGHT", {
            {"Open TRP3", 1, 1, 1},
            {"Click to open Total RP3 profile for this character.", 0.8, 0.8, 0.8, true},
        })
    end)
    win.trp3Btn:SetScript("OnLeave", function(self) addon:HideAddonTooltip() end)

    -- GInvite Button
    win.ginviteBtn = CreateFrame("Button", nil, win, "BackdropTemplate")
    win.ginviteBtn:SetPoint("LEFT", win.trp3Btn, "RIGHT", 4, 0)
    win.ginviteBtn:SetSize(20, 20)
    win.ginviteBtn:SetFrameLevel(baseLevel + 49)
    win.ginviteBtn:Hide()

    win.ginviteBtn:SetScript("OnClick", function(self)
        if addon.settings and addon.settings.enableGinviteButton then
            local charName = win.playerTarget
            if charName then
                local command = "/ginvite " .. charName
                -- securecallfunction: OpenChat activates the protected chat frame;
                -- called from this addon's click handler, it would taint the chat
                -- window, breaking later protected actions on it (ADDON_ACTION_FORBIDDEN).
                securecallfunction(ChatFrameUtil.OpenChat, command)
                addon:Print("Press |cff00ff00Enter|r to send the guild invite.")
            end
        end
    end)
    win.ginviteBtn:SetScript("OnEnter", function(self)
        addon:ShowAddonTooltip(self, "ANCHOR_RIGHT", {
            {"Send Guild Invite", 1, 1, 1},
            {"Click to send a guild invite to this player.", 0.8, 0.8, 0.8, true},
        })
    end)
    win.ginviteBtn:SetScript("OnLeave", function(self) addon:HideAddonTooltip() end)

    -- Close Button
    win.closeBtn = CreateFrame("Button", nil, win, "BackdropTemplate")
    win.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    win.closeBtn:SetSize(24, 24)
    win.closeBtn:SetFrameLevel(baseLevel + 50)
    win.closeBtn:SetScript("OnClick", function(self) addon:CloseWindow(win.playerKey) end)
    
    -- Resize Button
    win.resizeBtn = CreateFrame("Button", nil, win)
    win.resizeBtn:SetSize(16, 16)
    win.resizeBtn:SetPoint("BOTTOMRIGHT")
    win.resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    win.resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    win.resizeBtn:SetFrameLevel(baseLevel + 48)
    win.resizeBtn:SetScript("OnMouseDown", function()
        win:StartSizing("BOTTOMRIGHT")
        addon:FocusWindow(win)
    end)
    win.resizeBtn:SetScript("OnMouseUp", function()
        win:StopMovingOrSizing()
        addon:SaveWindowPosition(win, true)
    end)

    -- Update visibility based on settings
    if addon.settings and addon.settings.enableTRP3Button then win.trp3Btn:Show() end
    if addon.settings and addon.settings.enableGinviteButton then win.ginviteBtn:Show() end
end

local function CreateHistoryFrame(win)
    win.History = CreateFrame("ScrollingMessageFrame", nil, win)
    win.History:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -40)
    win.History:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 12)
    win.History:SetMaxLines(addon.MAX_HISTORY_LINES)
    win.History:SetFading(false)
    
    local messageFontPath = addon:GetSetting("fontFamily") or "Fonts\\FRIZQT__.TTF"
    local messageSize = addon:GetSetting("messageFontSize") or 14
    local _, _, messageFlags = ChatFontNormal:GetFont()
    win.History:SetFont(messageFontPath, messageSize, messageFlags or "")
    win.History:SetJustifyH("LEFT")
    win.History:SetHyperlinksEnabled(true)
    win.History:EnableMouse(true)
    win.History:SetMouseMotionEnabled(true)
    win.History:SetMouseClickEnabled(true)
    win.History:EnableMouseWheel(true)
    
    win.History:SetScript("OnMouseWheel", function(self, delta)
        if delta > 0 then
            self:ScrollUp()

            if self.AtTop and self:AtTop() and win.playerKey and WhisperManager_HistoryDB and WhisperManager_HistoryDB[win.playerKey] then
                local totalMessages = #WhisperManager_HistoryDB[win.playerKey]
                local currentLimit = math.max(win.__wm_historyLoadedCount or 0, 100)

                if currentLimit < totalMessages and not win.__wm_loadingOlderHistory then
                    win.__wm_loadingOlderHistory = true
                    local previousOffset = self.GetScrollOffset and self:GetScrollOffset() or 0
                    local previousCount = self.GetNumMessages and self:GetNumMessages() or nil
                    win.__wm_historyRenderLimit = math.min(totalMessages, currentLimit + 50)
                    addon:DisplayHistory(win, win.playerKey, true)
                    local added = 0
                    if previousCount and self.GetNumMessages then
                        added = math.max(0, (self:GetNumMessages() or previousCount) - previousCount)
                    end
                    local targetOffset = previousOffset + added
                    local maxRange = self.GetMaxScrollRange and self:GetMaxScrollRange() or targetOffset
                    if self.SetScrollOffset then
                        self:SetScrollOffset(math.min(targetOffset, maxRange))
                    end

                    C_Timer.After(0, function()
                        win.__wm_loadingOlderHistory = nil
                    end)
                end
            end
        else
            self:ScrollDown()
        end
    end)
    
    win.History:SetScript("OnHyperlinkClick", function(self, link, text, button)
        if addon:IsSecretValue(link) or addon:IsSecretValue(text) or type(link) ~= "string" then return end
        addon:DebugMessage("Hyperlink clicked in window:", link, text, button)
        
        local consumed, revealed = addon:HandleCensoredWhisperLink(win.playerKey, link)
        if consumed then
            if revealed then addon:DisplayHistory(win, win.playerKey) end
            return
        end

        -- Handle addon URLs locally so they never enter Blizzard's hyperlink system.
        if link:match("^wm_url:") then
            addon:HandleURLClick(link, text, button)
            return
        end
        -- MUST run through securecallfunction: SetItemRef synchronously opens the
        -- Blizzard unit popup menu (right-click) or the whisper chat window (left-click)
        -- via LinkUtil/UnitPopup. Called from this addon handler, the menu data and the
        -- chat frame inherit Whisper-Manager's taint hash, so every later Blizzard-only
        -- action on them (e.g. the menu's "Copy Character Name" -> protected
        -- CopyToClipboard) fails with ADDON_ACTION_FORBIDDEN blamed on this addon.
        securecallfunction(SetItemRef, link, text, button, self)
    end)
    
    win.History:SetScript("OnHyperlinkEnter", function(self, link, text, button)
        if addon:IsSecretValue(link) or not addon:CanShowWhisperLinkTooltip(link) then return end
        addon:ShowAddonHyperlinkTooltip(self, link)
    end)
    win.History:SetScript("OnHyperlinkLeave", function(self) addon:HideAddonTooltip() end)
end

function addon:FocusWindow(window)
    if not window or not window:IsShown() then return end

    self:EnsureFrameOverlay(window)
    
    if not self:CanChangeAddonFrame(window) then
        self:QueueWindowAction("focus", function() self:FocusWindow(window) end)
        return
    end
    
    if window.playerKey and WhisperManager_Config and WhisperManager_Config.windowPositions then
        local pos = WhisperManager_Config.windowPositions[window.playerKey]
        if pos then pos.lastFocus = time() end
    end
    
    for _, win in pairs(self.windows) do
        if win ~= window and win:IsShown() and self:CanChangeAddonFrame(win) then
            win:SetAlpha(self.UNFOCUSED_ALPHA)
        end
    end
    
    window:SetAlpha(self.FOCUSED_ALPHA)
    self.nextFrameLevel = self.nextFrameLevel + 100
    
    if self.nextFrameLevel > 9000 then
        self:DebugMessage("Frame level counter exceeded 9000, resetting to base level")
        self.nextFrameLevel = 1000
    end
    
    UpdateWindowFrameLevels(window, self.nextFrameLevel)
    window:Raise()
end

function addon:IsRestrictedChatModeInstance()
    if type(IsInInstance) ~= "function" then return false end
    local ok, inInstance, instanceType = pcall(IsInInstance)
    if not ok then return true end
    if self:IsSecretValue(inInstance) then return true end
    if self:IsPlainFalse(inInstance) then return false end
    if not self:IsPlainTrue(inInstance) then return true end

    -- Delves and other scenarios use the "scenario" instance type. Treat them
    -- like dungeons/raids/PvP: keep Whisper Manager windows closed and leave
    -- whispers in Blizzard's default chat while inside.
    if self:IsSecretValue(instanceType) or type(instanceType) ~= "string" then
        return true
    end
    return instanceType == "party"
        or instanceType == "raid"
        or instanceType == "arena"
        or instanceType == "pvp"
        or instanceType == "scenario"
end

function addon:IsChatModeEnabled()
    return self:GetSetting("chatModeEnabled") == true and not self:GetWhisperRestrictionReason()
end

function addon:ApplyChatModeToWindows()
    local modeEnabled = self:IsChatModeEnabled()
    for _, win in pairs(self.windows) do
        if win and win.InputContainer then
            if not self:CanChangeAddonFrame(win.InputContainer) then
                self:QueueWindowAction("chat-mode", function() self:ApplyChatModeToWindows() end)
            elseif (modeEnabled or win.__wm_recoveryInput == true) and win:IsShown()
                and not self:GetWhisperRestrictionReason() then
                win.InputContainer:Show()
                win.InputContainer:ClearAllPoints()
                win.InputContainer:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 0, 1)
                win.InputContainer:SetPoint("TOPRIGHT", win, "BOTTOMRIGHT", 0, 1)
                if win.Input then UpdateInputHeight(win.Input) end
            else
                if win.Input and win.Input.HasFocus and win.Input:HasFocus() then win.Input:ClearFocus() end
                win.InputContainer:Hide()
            end
        end
    end
end

function addon:EnforceChatModeRestrictions(silent)
    local isRestricted = self:GetWhisperRestrictionReason() ~= nil
    local wasRestricted = self.__chatModeRestricted == true
    self.__chatModeRestricted = isRestricted

    if isRestricted then
        -- CancelRestrictedWhispers saves in-flight drafts. Also preserve any
        -- composer drafts before restrictions close the conversation windows.
        if self.SaveRecoveryDraft then
            for _, win in pairs(self.windows) do
                if win and win:IsShown() and win.Input and win.Input.GetText then
                    local ok, text = pcall(win.Input.GetText, win.Input)
                    if ok and not self:IsSecretValue(text) and type(text) == "string"
                        and text:find("%S") then
                        self:SaveRecoveryDraft(win, text)
                    end
                end
            end
        end
        self:CloseAllWindows()
    end

    -- Restrictions affect runtime availability, never the saved preference.
    if isRestricted ~= wasRestricted then
        self:ApplyChatModeToWindows()
        if not silent then
            if self:GetSetting("chatModeEnabled") == true then
                if isRestricted then
                    self:Print("|cffff8800Chat Mode disabled while chat restrictions are active.|r")
                else
                    self:Print("|cff00ff00Chat Mode re-enabled after chat restrictions ended.|r")
                end
            elseif isRestricted then
                self:Print("|cffff8800Chat restrictions are active; Whisper Manager is using the default chat frame.|r")
            else
                self:Print("|cff00ff00Chat restrictions ended; Whisper Manager is available again.|r")
            end
        end
    end

    return not isRestricted
end

function addon:ToggleChatMode()
    if self:GetSetting("chatModeEnabled") == true then
        self:SetSetting("chatModeEnabled", false)
        self:SaveSettings()
        self:ApplyChatModeToWindows()
        self:Print("|cffff8800Chat Mode disabled.|r |cffffff00Monitor Mode is now active.|r")
        return false
    end

    if self:GetWhisperRestrictionReason() then
        self:Print("|cffff8800" .. self:GetWhisperRestrictionReason() .. "|r")
        return false
    end

    self:SetSetting("chatModeEnabled", true)
    self:SaveSettings()
    self:ApplyChatModeToWindows()
    self:Print("|cff00ff00Chat Mode enabled.|r")
    return true
end

function addon:OpenConversation(playerName, skipHistory)
    if self:IsSecretValue(playerName) or self:GetWhisperRestrictionReason() then return false end
    
    self:DebugMessage("OpenConversation called for:", playerName)
    local playerKey, playerTarget, displayName = self:ResolvePlayerIdentifiers(playerName)
    if not playerKey then
        self:DebugMessage("|cffff0000ERROR: Unable to resolve player identifiers for|r", playerName)
        return false
    end

    displayName = self:GetDisplayNameFromKey(playerKey)
    local win = self.windows[playerKey]
    self:CancelWindowAction("visibility:" .. playerKey)

    self:EnforceChatModeRestrictions(true)

    -- Instance protection: never open windows inside dungeons/raids/pvp/arenas.
    if self:GetWhisperRestrictionReason() then
        self:DebugMessage("Chat restrictions active - leaving whispers in default chat")
        return false
    end

    local isNewWindow = false
    if not win then
        win = self:CreateWindow(playerKey, playerTarget, displayName, false)
        if not win then return false end
        self.windows[playerKey] = win
        isNewWindow = true
    else
        win.playerTarget = playerTarget
        win.displayName = displayName
        win.playerKey = playerKey
    end

    if not self:IsChatModeEnabled() then
        for _, otherWin in pairs(self.windows) do
            if otherWin and otherWin ~= win and otherWin:IsShown() then
                self:CloseWindow(otherWin.playerKey)
            end
        end
    end

    if not self:CanChangeAddonFrame(win) or not self:CanChangeAddonFrame(win.InputContainer) then
        self:QueueWindowAction("visibility:" .. playerKey, function() self:OpenConversation(playerName, skipHistory) end)
        return false
    end
    if not skipHistory and not isNewWindow then self:DisplayHistory(win, playerKey) end
    if win.title then win.title:SetText("Whisper: " .. self:EscapeWhisperText(displayName or playerTarget)) end
    if isNewWindow then
        self:LoadWindowPosition(win)
    end
    win:Show()

    self:FocusWindow(win)
    return true
end

function addon:OpenBNetConversation(bnSenderID, displayName, skipHistory)
    if self:IsSecretValue(bnSenderID) or self:GetWhisperRestrictionReason() then return false end
    self:DebugMessage("OpenBNetConversation called for BNet ID:", bnSenderID)
    
    local accountInfo
    if C_BattleNet and C_BattleNet.GetAccountInfoByID then
        local ok, info = pcall(C_BattleNet.GetAccountInfoByID, bnSenderID)
        if ok then accountInfo = info end
    end
    if not accountInfo or self:IsSecretValue(accountInfo) then
        self:DebugMessage("|cffff0000ERROR: Could not get BattleTag for BNet ID:|r", bnSenderID)
        return false
    end
    local battleTag = self:GetReadableBNetField(accountInfo, "battleTag")
    if type(battleTag) ~= "string" or battleTag == "" then
        self:DebugMessage("|cffff0000ERROR: Could not get BattleTag for BNet ID:|r", bnSenderID)
        return false
    end
    
    local playerKey = "bnet_" .. battleTag
    displayName = self:GetReadableBNetName(accountInfo, displayName)
    local win = self.windows[playerKey]
    self:CancelWindowAction("visibility:" .. playerKey)

    self:EnforceChatModeRestrictions(true)

    -- Instance protection: never open windows inside dungeons/raids/pvp/arenas.
    if self:GetWhisperRestrictionReason() then
        self:DebugMessage("Chat restrictions active - leaving Battle.net whispers in default chat")
        return false
    end

    local isNewWindow = false
    if not win then
        win = self:CreateWindow(playerKey, bnSenderID, displayName, true)
        if not win then return false end
        self.windows[playerKey] = win
        isNewWindow = true
    else
        win.bnSenderID = bnSenderID
        win.displayName = displayName
        win.playerKey = playerKey
    end

    if not self:IsChatModeEnabled() then
        for _, otherWin in pairs(self.windows) do
            if otherWin and otherWin ~= win and otherWin:IsShown() then
                self:CloseWindow(otherWin.playerKey)
            end
        end
    end
    
    if not self:CanChangeAddonFrame(win) or not self:CanChangeAddonFrame(win.InputContainer) then
        self:QueueWindowAction("visibility:" .. playerKey, function() self:OpenBNetConversation(bnSenderID, displayName, skipHistory) end)
        return false
    end
    if not skipHistory and not isNewWindow then self:DisplayHistory(win, playerKey) end
    if win.title then
        local titleName = self:EscapeWhisperText(displayName)
        local accountName = self:GetReadableBNetField(accountInfo, "accountName")
        -- WoW renders a complete account-name token directly in a FontString.
        if type(accountName) == "string" and accountName:match("^|K[^|%c]+|k$") then
            titleName = accountName
        end
        win.title:SetText("BNet: " .. titleName)
    end
    if isNewWindow then
        self:LoadWindowPosition(win)
    end
    win:Show()
    self:FocusWindow(win)
    return true
end

function addon:ShowWindow(playerKey, displayName)
    if playerKey:match("^bnet_") then
        local battleTag = playerKey:match("bnet_(.+)")
        if battleTag then
            local numBNetTotal = BNGetNumFriends()
            for i = 1, numBNetTotal do
                local accountInfo = C_BattleNet.GetFriendAccountInfo(i)
                if accountInfo and not self:IsSecretValue(accountInfo) then
                    local infoTag = self:GetReadableBNetField(accountInfo, "battleTag")
                    local infoID = self:GetReadableBNetField(accountInfo, "bnetAccountID")
                    if type(infoTag) == "string" and infoTag == battleTag
                        and not self:IsSecretValue(infoID) and infoID ~= nil then
                        return self:OpenBNetConversation(infoID, displayName)
                    end
                end
            end
        end
    else
        return self:OpenConversation(playerKey)
    end
    return false
end

function addon:CreateWindow(playerKey, playerTarget, displayName, isBNet)
    if self.windows[playerKey] then return self.windows[playerKey] end

    -- Monotonic IDs avoid global frame-name collisions for non-ASCII names.
    addon.windowFrameSerial = (addon.windowFrameSerial or 0) + 1
    local frameName = "WhisperManager_Window_" .. tostring(addon.windowFrameSerial)
    local win = CreateFrame("Frame", frameName, addon:GetOverlayParent(), "BackdropTemplate")
    
    local defaultWidth = addon:GetSetting("defaultWindowWidth") or 340
    local defaultHeight = addon:GetSetting("defaultWindowHeight") or 200
    win:SetSize(defaultWidth, defaultHeight)
    
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:SetMovable(true)
    win:SetResizable(true)
    win:SetResizeBounds(250, 100, 800, 600)
    win:EnableMouse(true)
    win:SetToplevel(true)
    win:RegisterForDrag("LeftButton")
    
    win.playerKey = playerKey
    win.playerTarget = playerTarget
    win.displayName = displayName
    win.isBNet = isBNet or false
    if isBNet then win.bnSenderID = playerTarget end
    
    win:SetScript("OnDragStart", function(self)
        self:StartMoving()
        addon:FocusWindow(self)
    end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        addon:SaveWindowPosition(self, false)
    end)
    
    win:SetScript("OnMouseDown", function(self, button)
        if self.History and self.History:IsMouseOver() then return end
        addon:FocusWindow(self)
        if self.playerKey then addon:MarkChatAsRead(self.playerKey) end
    end)
    
    win:SetScript("OnHide", function(self)
        addon:SaveWindowPosition(self, false)
        if self.Input then
            self.Input:ClearFocus()
            if addon.GetEditBoxFocus and addon:GetEditBoxFocus() == self.Input then
                addon:SetEditBoxFocus(nil)
            end
        end
        if self.InputContainer then
            self.InputContainer:Hide()
        end
        if not InCombatLockdown() then
            for _, w in pairs(addon.windows) do
                if w:IsShown() and w ~= self then
                    addon:FocusWindow(w)
                    break
                end
            end
        end
    end)
    
    win:SetScript("OnShow", function(self)
        addon:EnsureFrameOverlay(self)
        addon:FocusWindow(self)
        if self.playerKey then addon:MarkChatAsRead(self.playerKey) end
        if self.InputContainer then
            if (addon:IsChatModeEnabled() or self.__wm_recoveryInput == true)
                and not addon:GetWhisperRestrictionReason() then
                self.InputContainer:Show()
                self.InputContainer:ClearAllPoints()
                self.InputContainer:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, 1)
                self.InputContainer:SetPoint("TOPRIGHT", self, "BOTTOMRIGHT", 0, 1)
                if self.Input then
                    UpdateInputHeight(self.Input)
                end
            else
                self.InputContainer:Hide()
            end
        end
    end)
    
    win:SetScript("OnSizeChanged", function(self) UpdateWindowFrameLevels(self, addon.nextFrameLevel) end)
    
    win:SetScript("OnEnter", function(self)
        if self.playerKey then addon:MarkChatAsRead(self.playerKey) end
    end)
    
    win:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    win:SetBackdropColor(0, 0, 0, 0.9)
    win:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    win:Hide()
    
    addon.nextFrameLevel = (addon.nextFrameLevel or 1000) + 100
    local baseLevel = addon.nextFrameLevel
    
    -- Initialize Components
    CreateTitleBar(win, displayName, baseLevel)
    CreateButtons(win, baseLevel)
    CreateHistoryFrame(win)

    local containerName = frameName .. "InputContainer"
    win.InputContainer = CreateFrame("Frame", containerName, addon:GetOverlayParent(), "BackdropTemplate")
    win.InputContainer:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 0, 1)
    win.InputContainer:SetPoint("TOPRIGHT", win, "BOTTOMRIGHT", 0, 1)
    win.InputContainer:SetFrameStrata("DIALOG")
    win.InputContainer:SetFrameLevel(baseLevel + 30)
    win.InputContainer:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false,
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    local inputColor = addon:GetSetting("inputBoxColor") or {r = 0, g = 0, b = 0}
    local inputAlpha = addon:GetSetting("inputBoxAlpha") or 0.9
    win.InputContainer:SetBackdropColor(inputColor.r, inputColor.g, inputColor.b, inputAlpha)
    win.InputContainer:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.8)
    win.InputContainer:SetToplevel(true)

    local inputName = frameName .. "Input"
    win.Input = CreateFrame("EditBox", inputName, win.InputContainer)
    win.Input._WhisperManagerInput = true
    win.Input:SetFrameLevel(baseLevel + 31)
    win.Input:SetPoint("TOPLEFT", win.InputContainer, "TOPLEFT", 6, 0)
    win.Input:SetPoint("TOPRIGHT", win.InputContainer, "TOPRIGHT", -64, 0)
    win.Input:SetMultiLine(true)
    win.Input:SetAutoFocus(false)
    win.Input:SetHistoryLines(32)
    win.Input:SetMaxLetters(addon.CHAT_MAX_LETTERS)
    win.Input:SetMaxBytes(0) -- The sender validates each transmitted UTF-8 chunk.
    win.Input:SetAltArrowKeyMode(true)

    local inputFontPath = addon:GetSetting("fontFamily") or "Fonts\\FRIZQT__.TTF"
    local inputSize = addon:GetSetting("inputFontSize") or 14
    local _, _, inputFlags = ChatFontNormal:GetFont()
    win.Input:SetFont(inputFontPath, inputSize, inputFlags or "")
    win.Input:SetTextColor(1, 1, 1, 1)

    local _, fontHeight = win.Input:GetFont()
    fontHeight = fontHeight or 14
    local topBottomPadding = 4
    local initialInputHeight = math.ceil(fontHeight) + 4
    local initialContainerHeight = initialInputHeight + (2 * topBottomPadding)
    win.Input:SetHeight(initialInputHeight)
    win.InputContainer:SetHeight(initialContainerHeight)
    win.Input.__wm_topBottomPadding = topBottomPadding
    win.Input:ClearAllPoints()
    win.Input:SetPoint("TOPLEFT", win.InputContainer, "TOPLEFT", 6, -topBottomPadding)
    win.Input:SetPoint("TOPRIGHT", win.InputContainer, "TOPRIGHT", -64, -topBottomPadding)

    win.Input:SetScript("OnHyperlinkLeave", function(self)
        addon:HideAddonTooltip()
    end)

    win.Input:SetScript("OnMouseDown", function(self)
        addon:FocusWindow(win)
    end)
    win.Input:SetScript("OnEditFocusGained", function(self)
        addon:SetEditBoxFocus(self)
        if win.playerKey then
            addon:MarkChatAsRead(win.playerKey)
        end
    end)
    win.Input:SetScript("OnEditFocusLost", function(self)
        addon:SetEditBoxFocus(nil)
    end)

    local inputCount = win.InputContainer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local countYOffset = -math.max(4, math.floor((win.Input.__wm_topBottomPadding or 7) / 2))
    inputCount:SetPoint("TOPRIGHT", win.InputContainer, "TOPRIGHT", -6, countYOffset)
    inputCount:SetTextColor(0.6, 0.6, 0.6)
    inputCount:SetText("0/" .. addon.CHAT_MAX_LETTERS)
    win.inputCount = inputCount

    local function RefreshInputCounter(editBox)
        if win.whisperSendPending then
            local progress = win.__wm_sendProgress
            inputCount:SetText(progress and ("Sending... " .. progress) or "Sending...")
            inputCount:SetTextColor(1.0, 0.82, 0)
            return
        end
        local len = editBox:GetNumLetters() or 0
        local suffix = ""
        if not win.isBNet and len > 0 then
            local chunks = addon:SplitWhisperMessage(editBox:GetText())
            suffix = chunks and (#chunks > 1 and (" / " .. #chunks .. " parts") or "") or " / link too long"
        end
        inputCount:SetText(len .. "/" .. addon.CHAT_MAX_LETTERS .. suffix)
        if len >= addon.CHAT_MAX_LETTERS - 15 then
            inputCount:SetTextColor(1.0, 0.3, 0.3)
        elseif len >= addon.CHAT_MAX_LETTERS - 50 then
            inputCount:SetTextColor(1.0, 0.82, 0)
        else
            inputCount:SetTextColor(0.6, 0.6, 0.6)
        end
    end
    win.UpdateInputCounter = function() RefreshInputCounter(win.Input) end

    win.Input:SetScript("OnEnterPressed", function(self)
        if addon:SendComposedWhisper(win, self:GetText()) then
            -- Delivery recovery retains its own copy of the submitted draft.
            self:ClearFocus()
            addon:SetEditBoxFocus(nil)
        end
    end)
    win.Input:SetScript("OnTextChanged", function(self)
        RefreshInputCounter(self)
        UpdateInputHeight(self)
    end)

    win.Input:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        addon:CloseWindow(win.playerKey)
    end)

    win.Input:SetScript("OnSizeChanged", function(self)
        UpdateInputHeight(self)
    end)
    win.Input:SetScript("OnShow", function(self)
        UpdateInputHeight(self)
    end)

    if _G.Misspelled and _G.Misspelled.WireUpEditBox then
        _G.Misspelled:WireUpEditBox(win.Input)
    end

    win.InputContainer:Hide()
    addon:LoadWindowPosition(win)
    addon:LoadWindowHistory(win)

    if not addon:IsChatModeEnabled() then
        win.InputContainer:Hide()
    end
    
    UpdateWindowFrameLevels(win, baseLevel)

    -- Chat.lua is the active window constructor (loaded after UI/Window.lua).
    addon:RegisterThemeFrame(win, "whisper")
    self.windows[playerKey] = win
    
    return win
end

function addon:LoadWindowHistory(win)
    if win then self:DisplayHistory(win, win.playerKey) end
end

function addon:SaveWindowPosition(window, saveSize)
    if not addon:IsSafeToOperate() then return end
    if not window then return end
    
    -- Initialize session storage if needed
    if not addon.sessionWindowSizes then addon.sessionWindowSizes = {} end
    if not addon.sessionWindowPositions then addon.sessionWindowPositions = {} end

    local playerKey = window.playerKey
    local width, height = window:GetSize()

    -- Save current position to session storage
    local parent = addon:GetOverlayParent()
    local centerX, centerY = window:GetCenter()
    local parentCenterX, parentCenterY
    if parent then parentCenterX, parentCenterY = parent:GetCenter() end
    if centerX and centerY and parentCenterX and parentCenterY and playerKey then
        addon.sessionWindowPositions[playerKey] = {
            x = centerX - parentCenterX,
            y = centerY - parentCenterY,
        }
    end

    -- Save size to session storage only if explicitly requested
    if saveSize then
        addon.sessionWindowSizes[playerKey] = {
            width = width,
            height = height
        }
    end
end

function addon:LoadWindowPosition(window)
    if not window then return end
    if not self:CanChangeAddonFrame(window) then
        self:QueueWindowAction("position:" .. tostring(window), function() self:LoadWindowPosition(window) end)
        return
    end
    
    local playerKey = window.playerKey
    local spawnX = addon:GetSetting("spawnAnchorX") or 0
    local spawnY = addon:GetSetting("spawnAnchorY") or 200

    -- Prefer session position for this window; fallback to configured spawn point
    local posX, posY = spawnX, spawnY
    if addon.sessionWindowPositions and addon.sessionWindowPositions[playerKey] then
        posX = addon.sessionWindowPositions[playerKey].x or spawnX
        posY = addon.sessionWindowPositions[playerKey].y or spawnY
    end

    window:ClearAllPoints()
    window:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER", posX, posY)

    -- 2. Restore Size (Session > Default)
    local width, height
    
    -- Check session storage first
    if addon.sessionWindowSizes and addon.sessionWindowSizes[playerKey] then
        width = addon.sessionWindowSizes[playerKey].width
        height = addon.sessionWindowSizes[playerKey].height
    else
        -- Fallback to default settings
        width = addon:GetSetting("defaultWindowWidth") or 340
        height = addon:GetSetting("defaultWindowHeight") or 200
    end
    
    if width and height then
        window:SetSize(width, height)
    end
end

function addon:CloseWindow(playerKey)
    self:CancelWindowAction("visibility:" .. playerKey)
    local win = self.windows[playerKey]
    if win then
        if not self:CanChangeAddonFrame(win) or (win.InputContainer and not self:CanChangeAddonFrame(win.InputContainer)) then
            self:QueueWindowAction("visibility:" .. playerKey, function() self:CloseWindow(playerKey) end)
            return false
        end
        win:Hide()
        return true
    end
    return false
end

function addon:CloseAllWindows()
    local closed = 0
    for playerKey, win in pairs(self.windows) do
        if win:IsShown() and self:CloseWindow(playerKey) then closed = closed + 1 end
    end
    return closed > 0
end

-- Chat Utilities
function addon:ExtractWhisperTarget(text)
    if type(text) ~= "string" then return nil end
    local trimmed = self:TrimWhitespace(text)
    if not trimmed or trimmed == "" then return nil end
    local _, target = trimmed:match("^/([Ww][Hh][Ii][Ss][Pp][Ee][Rr])%s+([^%s]+)")
    if not target then
        _, target = trimmed:match("^/([Ww])%s+([^%s]+)")
    end
    return target and target:gsub("[,.;:]+$", "") or nil
end

function addon:FormatEmotesAndSpeech(message)
    if not message or message == "" then return message end
    local emoteColor = ChatTypeInfo["EMOTE"]
    local emoteHex = string.format("|cff%02x%02x%02x", emoteColor.r * 255, emoteColor.g * 255, emoteColor.b * 255)
    local sayColor = ChatTypeInfo["SAY"]
    local sayHex = string.format("|cff%02x%02x%02x", sayColor.r * 255, sayColor.g * 255, sayColor.b * 255)
    local oocHex = "|cff888888"
    message = message:gsub("(%*[^%*|]+%*)", function(emote) return emoteHex .. emote .. "|r" end)
    message = message:gsub('("[^"|]+")' , function(speech) return sayHex .. speech .. "|r" end)
    -- Balanced matching handles both (OOC) and ((OOC)) with a single color wrap.
    message = message:gsub("(%b())", function(ooc) return oocHex .. ooc .. "|r" end)
    return message
end

function addon:TriggerTaskbarAlert()
    FlashClientIcon()
end

function addon:StopTaskbarAlert()
    -- FlashClientIcon stops automatically when the client is focused
end

-- Chat Event Handlers
local function ChatMessageEventFilter(self, event, msg, ...)
    -- Don't filter our own frames (History display)
    if self and self._WhisperManager then
        return false
    end
    -- We no longer suppress messages from the default chat frame.
    -- Always allow messages through.
    return false
end

local function RecordWhisper(playerKey, displayName, author, message, classToken, lineID)
    local entry, rebuild = addon:AddMessageToHistory(playerKey, displayName, author, message, classToken)
    if entry and not addon:IsSecretValue(lineID) and type(lineID) == "number"
        and (message:find("|Hcensoredmessage:", 1, true) or message:find("|Hchatfilter:censoredmessage:", 1, true)) then
        censoredLineIDs[entry] = lineID
    end
    return entry, rebuild
end

local function CurrentTimeSeconds()
    if type(GetTime) == "function" then
        local ok, value = pcall(GetTime)
        if ok and type(value) == "number" then return value end
    end
    if type(time) == "function" then
        local ok, value = pcall(time)
        if ok and type(value) == "number" then return value end
    end
    return 0
end

function addon:HandleSecretIncomingWhisper()
    local now = CurrentTimeSeconds()
    local last = self.__wmSecretWhisperSoundAt
    if last == nil or (now > 0 and (now - last >= 3 or now < last)) then
        self.__wmSecretWhisperSoundAt = now
        if self.PlayNotificationSound then pcall(self.PlayNotificationSound, self) end
        if self.GetSetting and self:GetSetting("enableTaskbarAlert") and self.TriggerTaskbarAlert then
            pcall(self.TriggerTaskbarAlert, self)
        end
    end
    if not self.__wmSecretWhisperNoticeShown then
        self.__wmSecretWhisperNoticeShown = true
        self:Print("|cffff8800An incoming whisper is protected by chat restrictions and cannot be displayed by Whisper Manager. Use the default chat frame to view it.|r")
    end
end

local function EscapeLuaPattern(text)
    return (text:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

local function BuildTemplatePattern(template)
    if type(template) ~= "string" or template == "" then return nil end
    local result, pos = {}, 1
    while true do
        local firstPos, lastPos = template:find("%%[sd]", pos)
        if not firstPos then
            result[#result + 1] = EscapeLuaPattern(template:sub(pos))
            break
        end
        result[#result + 1] = EscapeLuaPattern(template:sub(pos, firstPos - 1))
        result[#result + 1] = "(.+)"
        pos = lastPos + 1
    end
    return "^" .. table.concat(result) .. "$"
end

function addon:RegisterChatEvents()
    -- Filtering of default chat is disabled per user request; do not register filters.
    local eventFrame = CreateFrame("Frame")

    -- 12.x: in protected content (dungeons, encounters, PvP matches) Blizzard can
    -- deliver chat payloads as secret values. Addons cannot read, compare, or
    -- store those, so notify safely without touching the protected payload.
    local function IsSecretValue(value)
        return addon:IsSecretValue(value)
    end
    
    eventFrame:RegisterEvent("CHAT_MSG_WHISPER")
    eventFrame:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
    eventFrame:RegisterEvent("CHAT_MSG_BN_WHISPER")
    eventFrame:RegisterEvent("CHAT_MSG_BN_WHISPER_INFORM")
    eventFrame:RegisterEvent("CHAT_MSG_SYSTEM")

    eventFrame:SetScript("OnEvent", function(self, event, ...)
        if event == "CHAT_MSG_WHISPER" then
            local message, author, _, _, _, _, _, _, _, _, lineID, guid = ...
            if IsSecretValue(message) or IsSecretValue(author) then
                addon:HandleSecretIncomingWhisper()
                return
            end
            if not message or not author then return end
            local playerKey, _, displayName = addon:ResolvePlayerIdentifiers(author)
            if not playerKey then return end

            local classToken = addon:GetPlayerClassFromGUID(guid)
            local entry, rebuild = RecordWhisper(playerKey, displayName or author, author, message, classToken, lineID)
            
            addon:PlayNotificationSound()
            if addon:GetSetting("enableTaskbarAlert") then
                addon:TriggerTaskbarAlert()
            end

            if addon:IsSilentModeEnabled() then
                addon:DebugMessage("Silent Mode active; suppressing auto-open for incoming whisper:", tostring(author))
            elseif not addon:IsChatAutoHidden(playerKey) then
                addon:OpenConversation(author, true)
            end
            addon:AddMessageToWindow(playerKey, entry, rebuild)
        elseif event == "CHAT_MSG_WHISPER_INFORM" then
            local message, target, _, _, _, _, _, _, _, _, lineID, guid = ...
            if IsSecretValue(message) or IsSecretValue(target) then
                if addon.FailPendingWhisperForSecretInform then addon:FailPendingWhisperForSecretInform() end
                return
            end
            if not message or not target then return end
            local playerKey, resolvedTarget, displayName = addon:ResolvePlayerIdentifiers(target)
            if not playerKey then return end
            addon:ConfirmQueuedWhisper(playerKey, message)

            local classToken = addon:GetPlayerClassFromGUID(guid)
            local fullPlayerName = addon:GetFullPlayerName() or "Me"
            local _, playerClass = UnitClass("player")
            if IsSecretValue(playerClass) or type(playerClass) ~= "string" then playerClass = nil end
            
            if not WhisperManager_CharacterDB then WhisperManager_CharacterDB = {} end
            WhisperManager_CharacterDB[fullPlayerName] = true
            
            local entry, rebuild = RecordWhisper(playerKey, displayName or resolvedTarget, fullPlayerName, message, playerClass, lineID)

            if addon:IsSilentModeEnabled() then
                addon:DebugMessage("Silent Mode active; suppressing auto-open for outgoing whisper:", tostring(resolvedTarget))
            elseif not addon:IsChatAutoHidden(playerKey) then
                addon:OpenConversation(resolvedTarget, true)
            end
            addon:AddMessageToWindow(playerKey, entry, rebuild)
        elseif event == "CHAT_MSG_BN_WHISPER" then
            local message, author, _, _, _, _, _, _, _, _, lineID, _, bnSenderID = ...
            if IsSecretValue(message) or IsSecretValue(author) or IsSecretValue(bnSenderID) then
                addon:HandleSecretIncomingWhisper()
                return
            end
            if not message or not author or bnSenderID == nil then return end
            
            local okInfo, accountInfo = pcall(C_BattleNet.GetAccountInfoByID, bnSenderID)
            if not okInfo or not accountInfo or IsSecretValue(accountInfo) then
                addon:HandleSecretIncomingWhisper()
                return
            end
            local battleTag = addon:GetReadableBNetField(accountInfo, "battleTag")
            if type(battleTag) ~= "string" or battleTag == "" then
                addon:DebugMessage("|cffff0000ERROR: Could not get BattleTag for incoming BNet whisper|r")
                return
            end
            
            local playerKey = "bnet_" .. battleTag
            local displayName = addon:GetReadableBNetName(accountInfo, author)
            local entry, rebuild = RecordWhisper(playerKey, displayName, displayName, message, nil, lineID)
            
            addon:PlayNotificationSound()
            if addon:GetSetting("enableTaskbarAlert") then
                addon:TriggerTaskbarAlert()
            end

            if addon:IsSilentModeEnabled() then
                addon:DebugMessage("Silent Mode active; suppressing auto-open for incoming BNet whisper:", tostring(displayName))
            elseif not addon:IsChatAutoHidden(playerKey) then
                addon:OpenBNetConversation(bnSenderID, displayName, true)
            end
            addon:AddMessageToWindow(playerKey, entry, rebuild)
        elseif event == "CHAT_MSG_BN_WHISPER_INFORM" then
            local message, _, _, _, _, _, _, _, _, _, lineID, _, bnSenderID = ...
            if IsSecretValue(message) or IsSecretValue(bnSenderID) then
                if addon.FailPendingWhisperForSecretInform then addon:FailPendingWhisperForSecretInform() end
                return
            end
            if not message or bnSenderID == nil then return end
            
            local okInfo, accountInfo = pcall(C_BattleNet.GetAccountInfoByID, bnSenderID)
            if not okInfo or not accountInfo or IsSecretValue(accountInfo) then
                if addon.FailPendingWhisperForSecretInform then addon:FailPendingWhisperForSecretInform() end
                return
            end
            local battleTag = addon:GetReadableBNetField(accountInfo, "battleTag")
            if type(battleTag) ~= "string" or battleTag == "" then
                addon:DebugMessage("|cffff0000ERROR: Could not get BattleTag for outgoing BNet whisper|r")
                return
            end
            
            local playerKey = "bnet_" .. battleTag
            addon:ConfirmQueuedWhisper(playerKey, message)
            local displayName = addon:GetReadableBNetName(accountInfo)
            local fullPlayerName = addon:GetFullPlayerName() or "Me"
            local _, playerClass = UnitClass("player")
            if IsSecretValue(playerClass) or type(playerClass) ~= "string" then playerClass = nil end
            
            if not WhisperManager_CharacterDB then WhisperManager_CharacterDB = {} end
            WhisperManager_CharacterDB[fullPlayerName] = true
            
            local entry, rebuild = RecordWhisper(playerKey, displayName, fullPlayerName, message, playerClass, lineID)
            if addon:IsSilentModeEnabled() then
                addon:DebugMessage("Silent Mode active; suppressing auto-open for outgoing BNet whisper:", tostring(displayName))
            elseif not addon:IsChatAutoHidden(playerKey) then
                addon:OpenBNetConversation(bnSenderID, displayName, true)
            end
            addon:AddMessageToWindow(playerKey, entry, rebuild)
        elseif event == "CHAT_MSG_SYSTEM" then
            local message = ...
            if IsSecretValue(message) or type(message) ~= "string" or message == "" then
                return
            end
            local plain = message:gsub("|c%x%x%x%x%x%x%x%x", "")
                :gsub("|cn[^:|]+:", "")
                :gsub("|r", "")
            local handled = false
            local failureStringNames = {
                "ERR_CHAT_PLAYER_NOT_FOUND_S",
                "ERR_FRIEND_OFFLINE_S",
                "ERR_IGNORING_YOU_S",
                -- Battle.net-specific failure strings (localized by the client).
                "ERR_BN_TARGET_OFFLINE",
                "ERR_BNET_IS_NOT_YOUR_FRIEND",
                "BN_UNABLE_TO_RESOLVE_NAME",
            }
            for _, globalName in ipairs(failureStringNames) do
                local template = _G[globalName]
                local pattern = BuildTemplatePattern(template)
                if pattern then
                    local errorTarget = plain:match(pattern)
                    if errorTarget then
                        local trimmed = addon:TrimWhitespace(errorTarget)
                        if trimmed and trimmed ~= "" then
                            addon:FailQueuedWhisper(trimmed)
                            handled = true
                            break
                        end
                    end
                end
            end
            if not handled then
                local errorTarget = plain:match("No player named '(.+)' is currently playing%.")
                    or plain:match("^(.+) is not online%.$")
                    or plain:match("^(.+) is offline%.$")
                    or plain:match("^(.+) is ignoring you%.$")
                if errorTarget then
                    addon:FailQueuedWhisper(errorTarget)
                    handled = true
                end
            end
            if not handled then
                local throttlePattern = BuildTemplatePattern(_G.ERR_CHAT_THROTTLED)
                local throttled = throttlePattern and plain:match(throttlePattern)
                    or plain:find("sending messages too quickly", 1, true)
                    or plain:find("sending messages too fast", 1, true)
                if throttled then
                    if addon.FailCurrentQueuedWhisper then
                        addon:FailCurrentQueuedWhisper("You are sending messages too quickly.")
                    end
                end
            end
        end
    end)
end

-- URL Handling
local URL_PATTERNS = {
    -- X://Y url
    "^(%a[%w+.-]+://%S+)",
    "%f[%S](%a[%w+.-]+://%S+)",
    -- www.X.Y url
    "^(www%.[-%w_%%]+%.(%a%a+))",
    "%f[%S](www%.[-%w_%%]+%.(%a%a+))",
    -- X@Y.Z email
    "(%S+@[%w_.-%%]+%.(%a%a+))",
    -- XXX.YYY.ZZZ.WWW:VVVV/UUUUU IPv4 with port and path
    "^([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d:[0-6]?%d?%d?%d?%d/%S+)",
    "%f[%S]([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d:[0-6]?%d?%d?%d?%d/%S+)",
    -- XXX.YYY.ZZZ.WWW:VVVV IPv4 with port
    "^([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d:[0-6]?%d?%d?%d?%d)%f[%D]",
    "%f[%S]([0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d%.[0-2]?%d?%d:[0-6]?%d?%d?%d?%d)%f[%D]",
    -- X.Y.Z:WWWW/VVVVV url with port and path
    "^([%w_.-%%]+[%w_-%%]%.(%a%a+):[0-6]?%d?%d?%d?%d/%S+)",
    "%f[%S]([%w_.-%%]+[%w_-%%]%.(%a%a+):[0-6]?%d?%d?%d?%d/%S+)",
    -- X.Y.Z/WWWWW url with path
    "^([%w_.-%%]+[%w_-%%]%.(%a%a+)/%S+)",
    "%f[%S]([%w_.-%%]+[%w_-%%]%.(%a%a+)/%S+)",
    -- X.Y.Z url
    "^([-%w_%%]+%.[-%w_%%]+%.(%a%a+))",
    "%f[%S]([-%w_%%]+%.[-%w_%%]+%.(%a%a+))",
}

function addon:EscapeWhisperText(text)
    return (text:gsub("||", "|"):gsub("|", "||"):gsub("[%z\1-\8\11-\31\127]", ""))
end

local function FormatPlainWhisperText(self, text)
    text = self:EscapeWhisperText(text)

    local parts
    local plainStart = 1
    for position, word in text:gmatch("()(%S+)") do
        if not word:find("[|%c]") and word:find("[.:@]") then
            for _, pattern in ipairs(URL_PATTERNS) do
                local first, last, url = word:find(pattern)
                if first then
                    parts = parts or {}
                    parts[#parts + 1] = self:FormatEmotesAndSpeech(text:sub(plainStart, position + first - 2))
                    parts[#parts + 1] = "|cff00ffff|Hwm_url:" .. url .. "|h[" .. url .. "]|h|r"
                    plainStart = position + last
                    break
                end
            end
        end
    end
    if not parts then return self:FormatEmotesAndSpeech(text) end
    parts[#parts + 1] = self:FormatEmotesAndSpeech(text:sub(plainStart))
    return table.concat(parts)
end

local dataLinkTypes = {
    achievement = true, azessence = true, battlepet = true, battlePetAbil = true, currency = true,
    enchant = true, garrfollower = true, garrmission = true, housingdecor = true,
    illusion = true, instancelock = true, item = true, journal = true, keystone = true,
    mount = true, quest = true, spell = true, talent = true, transmogappearance = true,
    transmogillusion = true, transmogset = true, worldmap = true, worldquest = true,
    talentbuild = true, outfit = true, trade = true, dungeonScore = true,
    clubFinder = true, clubTicket = true, perksActivity = true,
}

local function CensoredLineID(link)
    return tonumber(link:match("^censoredmessage:(%d+)$")
        or link:match("^chatfilter:censoredmessage:(%d+)$"))
end

local function IsDataLink(kind, payload)
    if not dataLinkTypes[kind] or type(payload) ~= "string" or payload == "" then
        return false
    end
    if kind == "trade" then
        -- Trade links start with a player GUID (e.g. Player-1234-0ABCDEF0)
        -- followed by optional colon-separated parameters.
        return payload:match("^[%w_%-]+:[%w_.%-:]*$") ~= nil
            or payload:match("^[%w_%-]+$") ~= nil
    end
    if payload:match("^%d+$") or payload:match("^%d+:[%w_:.%-]*$") then
        return true
    end
    -- Newer link kinds carry opaque alphanumeric/colon payloads instead of a
    -- single numeric ID.
    if kind == "talentbuild" or kind == "outfit" or kind == "dungeonScore"
        or kind == "clubFinder" or kind == "clubTicket" or kind == "perksActivity" then
        return payload:match("^[%w_%-]+[%w_.%-:]*$") ~= nil
    end
    return false
end

local function IsSupportedLink(kind, payload)
    if kind == "player" then
        return payload:match("^[^%s|:]+$") or payload:match("^[^%s|:]+:%d+:[%w_]+:[^|%c]*$")
    end
    if kind == "censoredmessage" or kind == "chatfilter" then
        return CensoredLineID(kind .. ":" .. payload) ~= nil
    end
    return IsDataLink(kind, payload)
end

function addon:CanShowWhisperLinkTooltip(link)
    if type(link) ~= "string" then return false end
    local kind, payload = link:match("^([%w_]+):([^|%c]+)$")
    return kind and IsDataLink(kind, payload)
end

local function ReadWhisperToken(text, position)
    local privacyEnd = text:match("^|K[qp]%d+|k()", position)
    if privacyEnd then return privacyEnd end

    -- Preserve presentation-only color markup so Blizzard notices (like the
    -- censored whisper warning) keep their formatting instead of showing raw codes.
    local colorEnd = text:match("^|c%x%x%x%x%x%x%x%x()", position)
        or text:match("^|cn[%w_]+:()", position)
        or text:match("^|r()", position)
    if colorEnd then return colorEnd end

    -- Hyperlink display text may contain its own formatting escapes, e.g. the
    -- censored message link "|Hcensoredmessage:123|h |W[Show Message]|w|h".
    -- The display text is wrapped in its own capture; the trailing "()" returns
    -- the position just past the link.
    local kind, payload, _, linkEnd = text:match("^|H([%w_]+):([^|%c]+)|h([^%c]-)|h()", position)
    if not kind or not IsSupportedLink(kind, payload) then return end
    return linkEnd
end

function addon:FormatWhisperBody(message)
    message = message:gsub("^%s+", "")
    local position = message:find("|", 1, true)
    if not position then return FormatPlainWhisperText(self, message) end
    local pieces = {}
    local plainStart = 1
    while position do
        if message:sub(position, position + 1) == "||" then
            position = message:find("|", position + 2, true)
        else
            local nextPosition = ReadWhisperToken(message, position)
            if nextPosition then
                if position > plainStart then
                    pieces[#pieces + 1] = FormatPlainWhisperText(self, message:sub(plainStart, position - 1))
                end
                pieces[#pieces + 1] = message:sub(position, nextPosition - 1)
                plainStart = nextPosition
            end
            position = message:find("|", nextPosition or position + 1, true)
        end
    end
    pieces[#pieces + 1] = FormatPlainWhisperText(self, message:sub(plainStart))
    return table.concat(pieces)
end

function addon:HandleCensoredWhisperLink(playerKey, link)
    if self:IsSecretValue(playerKey) or self:IsSecretValue(link) or type(link) ~= "string" then
        return false
    end
    local lineID = CensoredLineID(link)
    if not lineID then return false end
    local history = WhisperManager_HistoryDB and WhisperManager_HistoryDB[playerKey]
    for i = history and #history or 0, 1, -1 do
        local entry = history[i]
        local text = censoredLineIDs[entry] == lineID and (entry.m or entry.message)
        if type(text) == "string" and not self:IsSecretValue(text)
            and text:find("|H" .. link .. "|h", 1, true) then
            if C_ChatInfo and C_ChatInfo.UncensorChatLine then
                pcall(C_ChatInfo.UncensorChatLine, lineID)
            end
            local revealed
            if C_ChatInfo and C_ChatInfo.GetChatLineText then
                local ok, value = pcall(C_ChatInfo.GetChatLineText, lineID)
                if ok then revealed = value end
            end
            if not self:IsSecretValue(revealed) and type(revealed) == "string" and revealed ~= "" then
                entry.m = revealed
                censoredLineIDs[entry] = nil
                return true, true
            end
            break
        end
    end
    self:Print("Unable to reveal message: the original text is no longer available in this session.")
    return true, false
end

--- Extract plain URL from hyperlink
-- @param link string Hyperlink string (e.g., "wm_url:http://example.com")
-- @return string|nil Plain URL or nil if extraction fails
local function ExtractURL(link)
    if type(link) ~= "string" then return nil end
    
    if link:match("^wm_url:(.+)") then
        return link:match("^wm_url:(.+)")
    end
    
    return nil
end

--- Handle URL hyperlink clicks
-- @param link string The hyperlink that was clicked
-- @param text string Link text (optional)
-- @param button string Mouse button used (optional)
-- @return boolean True if handled, false otherwise
function addon:HandleURLClick(link, text, button)
    addon:DebugMessage("HandleURLClick called with link:", tostring(link))
    
    local url = ExtractURL(link)
    addon:DebugMessage("Extracted URL:", tostring(url))
    
    if url then
        self:ShowURLCopyDialog(url)
        return true
    else
        addon:Print("|cffff0000Failed to extract URL from link|r")
    end
    return false
end

-- NOTE: Do NOT install global hooks on ItemRefTooltip.SetHyperlink or SetItemRef
-- for wm_url links. Those hooks execute inside every other addon's (and Blizzard's)
-- hyperlink processing. When another addon (e.g. WIM) opens the unit popup menu from
-- its own tainted click handler, our post-hook becomes the last addon code in the
-- tainted execution path, so the taint engine blames Whisper-Manager for later
-- protected calls on that menu (ADDON_ACTION_FORBIDDEN on CopyToClipboard).
-- wm_url links only ever exist in WhisperManager's own windows, where the
-- OnHyperlinkClick handlers below intercept them directly.
