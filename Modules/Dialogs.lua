-- Dialogs.lua - Popup dialogs and context menus
local addon = WhisperManager;

local function FocusWindowInputIfChatMode(playerKey)
    if not playerKey then return end
    if not (addon.IsChatModeEnabled and addon:IsChatModeEnabled()) then return end

    C_Timer.After(0, function()
        local win = addon.windows and addon.windows[playerKey]
        if win and win:IsShown() then
            addon:FocusWindow(win)
        end
    end)
end

local function GetBNetAccountInfo(accountID)
    if addon:IsSecretValue(accountID) or accountID == nil then return nil end
    if not C_BattleNet or type(C_BattleNet.GetAccountInfoByID) ~= "function" then return nil end
    local ok, accountInfo = pcall(C_BattleNet.GetAccountInfoByID, accountID)
    if not ok then return nil end
    return accountInfo
end

--- Open a context menu for a player
function addon:OpenPlayerContextMenu(owner, playerName, displayName, isBNet, bnSenderID)
    if type(owner) == "string" or owner == nil then
        owner, playerName, displayName, isBNet, bnSenderID = nil, owner, playerName, displayName, isBNet
    end

    if not isBNet and (addon:IsSecretValue(playerName) or type(playerName) ~= "string" or playerName == "") then
        return
    end
    if isBNet and addon:IsSecretValue(bnSenderID) then return end
    if not playerName and not isBNet then return end

    local function menuGenerator(ownerFrame, rootDescription)
        local label = displayName or addon.StripRealmFromName(playerName) or playerName
        if label and label ~= "" then
            rootDescription:CreateTitle(label)
        end

        if not isBNet and playerName and playerName ~= "" then
            rootDescription:CreateButton(WHISPER, function()
                local opened = addon:OpenConversation(playerName)
                if opened then
                    local playerKey = addon:ResolvePlayerIdentifiers(playerName)
                    FocusWindowInputIfChatMode(playerKey)
                end
            end)
            rootDescription:CreateButton(INVITE, function()
                if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(playerName) end
            end)
            rootDescription:CreateButton("Export Chat", function()
                local playerKey = addon:ResolvePlayerIdentifiers(playerName)
                if playerKey then
                    addon:ShowChatExportDialog(playerKey, displayName or playerName)
                end
            end)
            rootDescription:CreateButton(ADD_FRIEND, function()
                if C_FriendList and C_FriendList.AddFriend then C_FriendList.AddFriend(playerName) end
            end)
        elseif isBNet and bnSenderID ~= nil then
            rootDescription:CreateButton(WHISPER, function()
                local opened = addon:OpenBNetConversation(bnSenderID, displayName)
                if opened then
                    local accountInfo = GetBNetAccountInfo(bnSenderID)
                    local battleTag = addon:GetReadableBNetField(accountInfo, "battleTag")
                    if type(battleTag) == "string" and battleTag ~= "" then
                        FocusWindowInputIfChatMode("bnet_" .. battleTag)
                    end
                end
            end)
            rootDescription:CreateButton("Export Chat", function()
                local accountInfo = GetBNetAccountInfo(bnSenderID)
                local battleTag = addon:GetReadableBNetField(accountInfo, "battleTag")
                if type(battleTag) == "string" and battleTag ~= "" then
                    local playerKey = "bnet_" .. battleTag
                    addon:ShowChatExportDialog(playerKey, displayName)
                else
                    addon:Print("|cffff0000Could not export chat: BattleTag not found.|r")
                end
            end)
            rootDescription:CreateButton(INVITE, function()
                if BNInviteFriend then BNInviteFriend(bnSenderID) end
            end)
        end

        rootDescription:CreateButton(CANCEL, function() end)
    end

    local function TryCreate(menuOwner)
        local menu = nil
        pcall(function() menu = MenuUtil.CreateContextMenu(menuOwner, menuGenerator) end)
        if menu and type(menu.Show) == "function" then
            pcall(function() menu:Show() end)
            return true
        end
        return false
    end

    local createOwner = owner or UIParent
    if createOwner and TryCreate(createOwner) then return end
    -- Modern clients expose hovered frames through GetMouseFoci; GetMouseFocus
    -- was removed. Keep this only as a best-effort fallback.
    if type(GetMouseFoci) == "function" then
        local okFoci, foci = pcall(GetMouseFoci)
        local mouseFrame = okFoci and type(foci) == "table" and foci[1] or nil
        if mouseFrame and TryCreate(mouseFrame) then return end
    end
end

--- Show URL copy dialog with extracted URL
function addon:ShowURLCopyDialog(url)
    if not url or url == "" then return end
    
    url = url:gsub('%%%%', '%%')
    local urlToShow = url
    
    StaticPopupDialogs["WHISPERMANAGER_SHOW_URL"] = {
        text = "URL: ( CTRL+C to Copy )",
        button1 = OKAY,
        hasEditBox = 1,
        hasWideEditBox = 1,
        editBoxWidth = 400,
        OnShow = function(self)
            local editBox = self.wideEditBox or self.editBox or _G[self:GetName().."WideEditBox"] or _G[self:GetName().."EditBox"]
            
            if editBox then
                editBox:SetText(urlToShow)
                editBox:SetFocus()
                editBox:HighlightText(0)
                editBox:SetMaxLetters(0)
            else
                for i = 1, self:GetNumChildren() do
                    local child = select(i, self:GetChildren())
                    if child and child:GetObjectType() == "EditBox" then
                        editBox = child
                        editBox:SetText(urlToShow)
                        editBox:SetFocus()
                        editBox:HighlightText(0)
                        break
                    end
                end
            end
        end,
        OnHide = function(self)
            local editBox = self.wideEditBox or self.editBox or _G[self:GetName().."WideEditBox"] or _G[self:GetName().."EditBox"]
            if editBox then
                editBox:SetText("")
            end
        end,
        OnAccept = function() end,
        EditBoxOnEscapePressed = function(self)
            self:GetParent():Hide()
        end,
        timeout = 0,
        whileDead = 1,
        hideOnEscape = 1,
        preferredIndex = 3,
    }
    
    StaticPopup_Show("WHISPERMANAGER_SHOW_URL")
end

-- Never put Battle.net name tokens or chat markup into the copy editbox.
local function PlainExportText(text, bnetName)
    text = tostring(text or "")
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("|K.-|k", function() return bnetName or "BNet Friend" end)
    text = text:gsub("|n", "\n")
    return text
end

--- Format chat history for export (plain text)
local function FormatChatHistoryForExport(playerKey)
    if not WhisperManager_HistoryDB or not playerKey then
        return "No chat history found."
    end
    
    local history = WhisperManager_HistoryDB[playerKey]
    if not history or #history == 0 then
        return "No messages found for this conversation."
    end

    local MAX_LINES = 2500
    local totalMessages = #history
    local startIndex = 1
    local wasTruncated = false
    if totalMessages > MAX_LINES then
        startIndex = totalMessages - MAX_LINES + 1
        wasTruncated = true
    end

    local lines = {}
    local displayName = PlainExportText(addon:GetDisplayNameFromKey(playerKey))
    
    table.insert(lines, "Chat History Export")
    table.insert(lines, "Conversation with: " .. displayName)
    table.insert(lines, "Player Key: " .. playerKey)
    if wasTruncated then
        table.insert(lines, string.format("Showing last %d messages (of %d total)", MAX_LINES, totalMessages))
    else
        table.insert(lines, "Total Messages: " .. totalMessages)
    end
    table.insert(lines, "========================================")
    table.insert(lines, "")
    
    local playerName, fullPlayerName
    if addon.GetFullPlayerName then
        fullPlayerName = addon:GetFullPlayerName()
        playerName = fullPlayerName and fullPlayerName:match("^([^%-]+)") or nil
    else
        local okName, name, realm = pcall(UnitName, "player")
        if okName then playerName = name end
        local realmName = realm
        if not realmName and type(GetRealmName) == "function" then
            local okRealm, value = pcall(GetRealmName)
            if okRealm then realmName = value end
        end
        if playerName then
            fullPlayerName = playerName
            if type(realmName) == "string" and realmName ~= "" then
                fullPlayerName = playerName .. "-" .. realmName:gsub("%s+", "")
            end
        end
    end
    
    local function IsPlayerCharacter(authorName)
        if not authorName then return false end
        if authorName == "Me" then return true end
        
        if not WhisperManager_CharacterDB then WhisperManager_CharacterDB = {} end
        
        if WhisperManager_CharacterDB[authorName] then return true end
        
        if (playerName and authorName == playerName) or (fullPlayerName and authorName == fullPlayerName) then
            return true
        end
        
        return false
    end
    
    for i = startIndex, totalMessages do
        local entry = history[i]
        if not entry then
            -- safety
        else
            local timestamp = entry.t or entry.timestamp
            local author = entry.a or entry.author
            local message = entry.m or entry.message
            
            if timestamp and author and message then
                local timeString = date("%Y-%m-%d %H:%M:%S", timestamp)
                
                local authorDisplay
                if IsPlayerCharacter(author) then
                    authorDisplay = author:match("^([^%-]+)") or author
                else
                    if playerKey:match("^bnet_") and author:match("^|Kp%d+|k$") then
                        authorDisplay = addon:ResolveBNetID(author, playerKey)
                    else
                        authorDisplay = author:match("^([^%-]+)") or author
                    end
                end
                
                authorDisplay = PlainExportText(authorDisplay, displayName)
                local plainMessage = PlainExportText(message, displayName)

                local line = string.format("[%s] %s: %s", timeString, authorDisplay, plainMessage)
                table.insert(lines, line)
            end
        end
    end
    
    return table.concat(lines, "\n")
end

--- Show chat export dialog with formatted history
function addon:ShowChatExportDialog(playerKey, displayName, parentWindow)
    if not playerKey then
        addon:Print("|cffff0000Cannot export chat: Invalid player key.|r")
        return
    end
    
    local exportText = FormatChatHistoryForExport(playerKey)
    displayName = PlainExportText(displayName or addon:GetDisplayNameFromKey(playerKey),
        PlainExportText(addon:GetDisplayNameFromKey(playerKey)))
    
    local frame = addon.chatExportFrame
    if not frame then
        frame = CreateFrame("Frame", "WhisperManager_ChatExportFrame", addon:GetOverlayParent(),
            "BackdropTemplate,WhisperManager_KeyboardInputTemplate")
        frame:SetSize(600, 500)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetFrameLevel(200)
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
        frame:SetToplevel(true)
        
        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        frame.title:SetPoint("TOP", 0, -10)
        frame.title:SetText("Export Chat History")
        
        frame.closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)
        frame.closeBtn:SetSize(24, 24)
        frame.closeBtn:SetScript("OnClick", function(self)
            self:GetParent():Hide()
        end)
        
        frame.infoText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.infoText:SetPoint("TOP", 0, -35)
        frame.infoText:SetText("Press CTRL+A to select all, then CTRL+C to copy")
        frame.infoText:SetTextColor(0.8, 0.8, 0.8)
        
        frame.playerLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.playerLabel:SetPoint("TOPLEFT", 15, -60)
        frame.playerLabel:SetJustifyH("LEFT")
        
        frame.scrollFrame = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        frame.scrollFrame:SetPoint("TOPLEFT", 15, -80)
        frame.scrollFrame:SetPoint("BOTTOMRIGHT", -30, 15)
        frame.scrollFrame:EnableMouse(true)
        
        frame.editBox = CreateFrame("EditBox", nil, frame.scrollFrame)
        frame.editBox:SetMultiLine(true)
        frame.editBox:SetMaxLetters(0)
        frame.editBox:SetMaxBytes(0)
        frame.editBox:SetFontObject(ChatFontNormal)
        frame.editBox:SetWidth(550)
        frame.editBox:SetAutoFocus(false)
        frame.editBox:EnableMouse(true)
        frame.editBox:EnableMouseWheel(true)
        frame.editBox:SetScript("OnEscapePressed", function(self)
            frame:Hide()
        end)
        frame.scrollFrame:SetScrollChild(frame.editBox)
        
        frame:SetScript("OnKeyDown", function(self, key)
            if key == "ESCAPE" then
                self:Hide()
            end
        end)
        
        addon.chatExportFrame = frame
    end
    
    if parentWindow and parentWindow:IsShown() then
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", parentWindow, "CENTER", 0, 0)
    else
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER")
    end
    
    -- Conversation windows can be thousands of levels above UIParent.
    -- Raise above the owner, its independent reply field, and other visible windows.
    local highestLevel = addon.nextDialogLevel or 200
    local function include(window)
        if window and window:IsShown() then
            highestLevel = math.max(highestLevel, window:GetFrameLevel() + 100)
            if window.InputContainer then
                highestLevel = math.max(highestLevel, window.InputContainer:GetFrameLevel())
            end
        end
    end
    include(parentWindow)
    include(addon.historyFrame)
    for _, window in pairs(addon.windows) do include(window) end
    addon.nextDialogLevel = highestLevel + 20
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(addon.nextDialogLevel)
    
    if frame.title then
        frame.title:SetDrawLayer("OVERLAY", 7)
    end
    if frame.closeBtn then
        frame.closeBtn:SetFrameStrata("DIALOG")
        frame.closeBtn:SetFrameLevel(addon.nextDialogLevel + 10)
    end
    if frame.scrollFrame then
        frame.scrollFrame:SetFrameStrata("DIALOG")
        frame.scrollFrame:SetFrameLevel(addon.nextDialogLevel + 5)
    end
    if frame.editBox then
        frame.editBox:SetFrameStrata("DIALOG")
        frame.editBox:SetFrameLevel(addon.nextDialogLevel + 6)
    end
    
    frame.playerLabel:SetText("Conversation with: " .. displayName)
    frame.editBox:SetText(exportText)
    frame.editBox:SetCursorPosition(0)
    
    addon:RegisterThemeFrame(frame, "export")
    frame:Show()
    frame:Raise()
    frame.editBox:SetFocus()
    frame.editBox:HighlightText(0)
end