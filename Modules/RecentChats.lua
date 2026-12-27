-- RecentChats.lua - Recent chats UI frame
local addon = WhisperManager;

function addon:SetupConversationList(frame, scrollFrame, scrollChild, rowStep, createRow, bindRow)
    local items, rows = {}, {}
    local firstVisible, lastVisible
    frame.rows = rows

    local function Render()
        local height = scrollFrame:GetHeight()
        if height <= 0 or not addon:CanChangeAddonFrame(scrollChild) then return end

        local offset = scrollFrame:GetVerticalScroll()
        local maxOffset = math.max(0, #items * rowStep - height)
        if offset > maxOffset then
            offset = maxOffset
            scrollFrame:SetVerticalScroll(offset)
        end

        local first = math.floor(offset / rowStep) + 1
        local last = math.min(#items, math.ceil((offset + height) / rowStep))
        if first == firstVisible and last == lastVisible then return end
        firstVisible, lastVisible = first, last

        local visibleCount = last - first + 1
        for slot = 1, visibleCount do
            local index = first + slot - 1
            local row = rows[slot]
            if not row then
                row = createRow(scrollChild)
                rows[slot] = row
            end
            row.conversation = items[index]
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -(index - 1) * rowStep)
            bindRow(row, items[index], index)
            row:Show()
        end
        for slot = visibleCount + 1, #rows do
            rows[slot].conversation = nil
            rows[slot]:Hide()
        end
    end

    -- Preserve the native scrollbar and rebind rows after scroll or layout changes.
    scrollFrame:HookScript("OnVerticalScroll", Render)
    scrollFrame:HookScript("OnSizeChanged", Render)
    scrollFrame:HookScript("OnShow", Render)
    frame.SetConversationListItems = function(results, resetScroll)
        items = results
        firstVisible, lastVisible = nil, nil
        if resetScroll and scrollFrame:GetVerticalScroll() ~= 0 then
            scrollFrame:SetVerticalScroll(0)
        end
        scrollChild:SetHeight(math.max(#items * rowStep, 1))
        Render()
    end
end

local function OpenRecentChat(row, button)
    local chat = row.conversation
    if not chat then return end
    if button == "RightButton" then
        local newState = not addon:IsChatAutoHidden(chat.playerKey)
        addon:SetChatAutoHidden(chat.playerKey, newState)
        local name = addon:EscapeWhisperText(chat.displayName or "Unknown")
        if newState then
            addon:Print("|cffffff00Auto-hide enabled|r for " .. name .. ".")
        else
            addon:Print("|cff00ff00Auto-hide disabled|r for " .. name .. ".")
        end
        return
    end

    addon:DebugMessage("[RecentChats] Click handler called for playerKey:", chat.playerKey)

    -- Opening a conversation sends the read acknowledgement and can pull in a
    -- window; do not consume the unread state when chat is restricted.
    local restriction = addon:GetWhisperRestrictionReason()
    if restriction then
        addon:Print("|cffff8800" .. tostring(restriction) .. "|r")
        addon:RefreshRecentChatsRestrictionStatus()
        return
    end

    addon:MarkChatAsRead(chat.playerKey)

    local ok, opened = pcall(function()
        if not chat.isBNet then
            return addon:OpenConversation(chat.playerKey)
        end
        local battleTag = chat.playerKey:match("bnet_(.+)")
        if not battleTag then return false end
        local friendCount = BNGetNumFriends() or 0
        for i = 1, friendCount do
            local accountInfo = C_BattleNet.GetFriendAccountInfo(i)
            local tag = addon:GetReadableBNetField(accountInfo, "battleTag")
            local accountID = addon:GetReadableBNetField(accountInfo, "bnetAccountID")
            if type(tag) == "string" and tag == battleTag and accountID ~= nil then
                return addon:OpenBNetConversation(accountID, chat.displayName)
            end
        end
        addon:Print("|cffff8800BattleNet friend not found. They may have been removed from your friends list.|r")
        return false
    end)

    if not ok then
        addon:Print("|cffff0000Error opening conversation: " .. tostring(opened) .. "|r")
    end
    if opened or not ok then
        addon.recentChatsFrame:Hide()
    end
end

local function CreateRecentChatRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(260, 40)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.unreadIndicator = row:CreateTexture(nil, "OVERLAY")
    row.unreadIndicator:SetPoint("LEFT", 0, 0)
    row.unreadIndicator:SetSize(4, 40)
    row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.nameText:SetPoint("TOPLEFT", 10, -5)
    row.nameText:SetJustifyH("LEFT")
    row.timeText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.timeText:SetPoint("BOTTOMLEFT", 10, 5)
    row.timeText:SetTextColor(0.7, 0.7, 0.7)
    row:SetScript("OnClick", OpenRecentChat)
    return row
end

local function BindRecentChatRow(row, chat, index)
    local unread = chat.isRead == false and not chat.autoHideWindow
    row.nameText:SetText(addon:EscapeWhisperText(chat.displayName or "Unknown"))
    row.timeText:SetText(addon.GetTimeAgo(chat.lastMessageTime))
    row.unreadIndicator:SetShown(unread)
    addon:StyleThemeRow(row, index, unread, chat.autoHideWindow)
end

function addon:CreateRecentChatsFrame()
    local frame = CreateFrame("Frame", "WhisperManager_RecentChatsFrame", addon:GetOverlayParent(),
        "BackdropTemplate,WhisperManager_KeyboardInputTemplate")
    frame:SetSize(300, 400)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        addon:SaveRecentChatsPosition()
    end)
    frame:SetScript("OnHide", function(self)
        addon:SaveRecentChatsPosition()
    end)
    frame:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    local recentColor = addon:GetSetting("recentChatBackgroundColor") or {r = 0, g = 0, b = 0}
    local recentAlpha = addon:GetSetting("recentChatBackgroundAlpha") or 0.9
    frame:SetBackdropColor(recentColor.r, recentColor.g, recentColor.b, recentAlpha)
    frame:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    frame:Hide()

    frame:SetScript("OnShow", function(self)
        addon:EnsureFrameOverlay(self)
    end)
    
    frame:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            self:Hide()
        end
    end)
    
    -- Title
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOP", 0, -10)
    frame.title:SetText("Recent Chats")

    -- Search box for player name filtering
    frame.searchBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    frame.searchBox:SetSize(200, 24)
    frame.searchBox:SetPoint("TOPLEFT", 10, -52)
    frame.searchBox:SetAutoFocus(false)
    frame.searchBox:SetScript("OnTextChanged", function()
        addon:RefreshRecentChats()
    end)
    frame.searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    frame.searchLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.searchLabel:SetPoint("LEFT", frame.searchBox, "RIGHT", 8, 0)
    frame.searchLabel:SetText("Search")

    -- Session-only toggle for older conversations.
    if addon.__recentChatsShowAll == nil then
        addon.__recentChatsShowAll = false
    end

    frame.showAllCheckbox = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    frame.showAllCheckbox:SetSize(24, 24)
    frame.showAllCheckbox:SetPoint("TOPRIGHT", -24, -50)
    frame.showAllCheckbox:SetChecked(addon.__recentChatsShowAll)
    frame.showAllCheckbox:SetScript("OnClick", function(self)
        addon.__recentChatsShowAll = self:GetChecked() == true
        addon:RefreshRecentChats()
    end)
    frame.showAllCheckbox:SetScript("OnEnter", function(self)
        addon:ShowAddonTooltip(self, "ANCHOR_RIGHT", {
            {"Show All"},
            {"When unchecked: only last 7 days are shown.", 0.8, 0.8, 0.8, true},
        })
    end)
    frame.showAllCheckbox:SetScript("OnLeave", function(self)
        addon:HideAddonTooltip()
    end)

    frame.showAllLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.showAllLabel:SetPoint("LEFT", frame.showAllCheckbox, "RIGHT", 2, 0)
    frame.showAllLabel:SetText("All")
    
    -- Chat restriction indicator. Updated by restriction events, not polling.
    frame.combatWarning = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.combatWarning:SetPoint("TOP", 0, -30)
    frame.combatWarning:SetTextColor(1, 0.5, 0)
    frame.combatWarning:SetText("Chat restricted - use default chat")
    frame.combatWarning:Hide()

    -- Close button
    frame.closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.closeBtn:SetPoint("TOPRIGHT", -2, -2)
    frame.closeBtn:SetSize(24, 24)
    
    -- Scroll frame for chat list (adjust top to account for combat warning)
    frame.scrollFrame = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    frame.scrollFrame:SetPoint("TOPLEFT", 10, -80)
    frame.scrollFrame:SetPoint("BOTTOMRIGHT", -30, 10)
    
    frame.scrollChild = CreateFrame("Frame", nil, frame.scrollFrame)
    frame.scrollChild:SetSize(260, 1)
    frame.scrollFrame:SetScrollChild(frame.scrollChild)
    addon:SetupConversationList(frame, frame.scrollFrame, frame.scrollChild, 45, CreateRecentChatRow, BindRecentChatRow)
    
    -- Enable mouse wheel scrolling for recent chats
    frame.scrollFrame:EnableMouseWheel(true)
    frame.scrollFrame:SetScript("OnMouseWheel", function(self, delta)
        local scrollBar = self.ScrollBar
        if scrollBar then
            local current = scrollBar:GetValue()
            local _, maxValue = scrollBar:GetMinMaxValues()
            local step = 40 * delta  -- Scroll amount per wheel tick
            scrollBar:SetValue(math.max(0, math.min(maxValue, current - step)))
        end
    end)
    
    addon:RegisterThemeFrame(frame, "recent")
    addon.recentChatsFrame = frame
    
    -- Initial population
    addon:RefreshRecentChats()
    addon:RefreshRecentChatsRestrictionStatus()
    
    return frame
end

function addon:RefreshRecentChatsRestrictionStatus()
    local frame = self.recentChatsFrame
    if not frame or not frame.combatWarning then return end
    local reason = self:GetWhisperRestrictionReason()
    if reason then
        frame.combatWarning:SetText("Chat restricted - use default chat")
        frame.combatWarning:Show()
    else
        frame.combatWarning:Hide()
    end
end

function addon:RefreshRecentChats()
    local frame = self.recentChatsFrame
    if not frame then return end
    local scrollChild = frame.scrollChild
    if not self:CanChangeAddonFrame(frame) or not self:CanChangeAddonFrame(scrollChild) then
        self:QueueWindowAction("recent-chats", function() self:RefreshRecentChats() end)
        return
    end

    if not WhisperManager_RecentChats then
        WhisperManager_RecentChats = {}
    end
    
    -- Convert to sorted array using both recent chat data and history data
    local chatsByKey = {}

    for playerKey, data in pairs(WhisperManager_RecentChats) do
        if playerKey and data and data.lastMessageTime then
            local displayName = self:GetDisplayNameFromKey(playerKey) or "Unknown"
            chatsByKey[playerKey] = {
                playerKey = playerKey,
                displayName = displayName,
                lastMessageTime = data.lastMessageTime,
                isRead = data.isRead, -- Can be nil, false, or true
                isBNet = data.isBNet or false,
                autoHideWindow = data.autoHideWindow == true,
            }
        end
    end

    if WhisperManager_HistoryDB then
        for playerKey, history in pairs(WhisperManager_HistoryDB) do
            if playerKey ~= "__schema" and type(history) == "table" and #history > 0 then
                local existing = chatsByKey[playerKey]
                local lastEntry = history[#history]
                local lastMessageTime = (lastEntry and (lastEntry.t or lastEntry.timestamp)) or 0

                if existing then
                    if existing.lastMessageTime == nil or existing.lastMessageTime < lastMessageTime then
                        existing.lastMessageTime = lastMessageTime
                    end
                else
                    chatsByKey[playerKey] = {
                        playerKey = playerKey,
                        displayName = self:GetDisplayNameFromKey(playerKey) or "Unknown",
                        lastMessageTime = lastMessageTime,
                        isRead = true,
                        isBNet = playerKey:match("^bnet_") ~= nil,
                        autoHideWindow = false,
                    }
                end
            end
        end
    end

    local filterText = (frame.searchBox:GetText() or ""):lower()

    local showAll = addon.__recentChatsShowAll == true
    local cutoffTime = self:GetHistoryTime() - (7 * 24 * 60 * 60)

    local chats = {}
    for _, chat in pairs(chatsByKey) do
        local name = (chat.displayName or ""):lower()
        local withinWindow = showAll or ((chat.lastMessageTime or 0) >= cutoffTime)
        if withinWindow and (filterText == "" or name:find(filterText, 1, true)) then
            table.insert(chats, chat)
        end
    end
    
    -- Sort by most recent first
    table.sort(chats, function(a, b)
        if a.lastMessageTime == b.lastMessageTime then return a.playerKey < b.playerKey end
        return a.lastMessageTime > b.lastMessageTime
    end)
    
    frame.SetConversationListItems(chats, frame.listFilter ~= filterText or frame.listShowAll ~= showAll)
    frame.listFilter, frame.listShowAll = filterText, showAll
    self:RefreshRecentChatsRestrictionStatus()
end

function addon:SaveRecentChatsPosition()
    if not self.recentChatsFrame then return end
    if not WhisperManager_Config then WhisperManager_Config = {} end
    
    local point, _, relativePoint, xOfs, yOfs = self.recentChatsFrame:GetPoint(1)
    if point then
        WhisperManager_Config.recentChatsPos = {
            point = point,
            relativePoint = relativePoint,
            xOfs = xOfs,
            yOfs = yOfs,
        }
    end
end

function addon:LoadRecentChatsPosition()
    if not self.recentChatsFrame then return end
    if not WhisperManager_Config or not WhisperManager_Config.recentChatsPos then return end
    
    local pos = WhisperManager_Config.recentChatsPos
    self.recentChatsFrame:ClearAllPoints()
    self.recentChatsFrame:SetPoint(pos.point, addon:GetOverlayParent(), pos.relativePoint, pos.xOfs, pos.yOfs)
end

function addon:ToggleRecentChatsFrame()
    if self.recentChatsFrame and not self:CanChangeAddonFrame(self.recentChatsFrame) then
        self:QueueWindowAction("recent-chats", function() self:ToggleRecentChatsFrame() end)
        return
    end

    local chatModeEnabled = self.IsChatModeEnabled and self:IsChatModeEnabled()
    if not chatModeEnabled then
        self:CloseAllWindows()
    end

    if not self.recentChatsFrame then
        self:CreateRecentChatsFrame()
        self:LoadRecentChatsPosition()
    end
    
    if self.recentChatsFrame:IsShown() then
        self.recentChatsFrame:Hide()
    else
        self:RefreshRecentChats()
        self:RefreshRecentChatsRestrictionStatus()
        self.recentChatsFrame:Show()
    end
end
