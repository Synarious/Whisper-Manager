local addon = WhisperManager;
local SCHEMA_VERSION = 1
local WINDOW_INITIAL_HISTORY_LIMIT = 100
-- The per-conversation and account limits apply even when age cleanup is disabled.
local MAX_ACCOUNT_HISTORY_LINES = 50000
local HISTORY_CLEANUP_CONVERSATIONS_PER_TICK = 256
local HISTORY_CLEANUP_MESSAGES_PER_TICK = 12000
local HISTORY_CLEANUP_EVICTIONS_PER_TICK = 100
local HISTORY_CLEANUP_BUDGET_MS = 4
local historyIndex
local activeHistoryCleanup
local recentSweepDB, recentSweepTime

local function IsHistoryTimestamp(timestamp)
    return type(timestamp) == "number" and timestamp > 0 and timestamp < math.huge
end

-- Read both saved formats; unknown timestamps must never be treated as ancient.
local function HistoryTimestamp(entry)
    if type(entry) ~= "table" then return nil end
    local timestamp = entry.t
    if type(timestamp) ~= "number" then timestamp = entry.timestamp end
    if IsHistoryTimestamp(timestamp) then return timestamp end
end
addon.GetHistoryTimestamp = HistoryTimestamp

local function HistoryNow()
    if type(GetServerTime) == "function" then
        local now = GetServerTime()
        if IsHistoryTimestamp(now) then return now, true end
        -- Accept live messages while server time is unavailable, but defer age-based deletion.
        return time(), false
    end
    return time(), true
end
addon.GetHistoryTime = HistoryNow

local function PruneHistory(history, keep, limit)
    local count = #history
    local ordered, dated, previous = true, true, 0
    for index = 1, count do
        local timestamp = HistoryTimestamp(history[index])
        if not timestamp then
            dated = false
            break
        end
        if timestamp < previous then ordered = false end
        previous = timestamp
    end

    local source = history
    -- Most conversations are in timestamp order. Sort only legacy out-of-order
    -- data and keep the original order of entries with the same timestamp.
    if dated and not ordered then
        local indices = {}
        for index = 1, count do indices[index] = index end
        table.sort(indices, function(a, b)
            local first, second = HistoryTimestamp(history[a]), HistoryTimestamp(history[b])
            if first == second then return a < b end
            return first < second
        end)
        source = {}
        for index = 1, count do source[index] = history[indices[index]] end
    end

    local retained = 0
    local changed = source ~= history
    for index = math.max(1, count - limit + 1), count do
        local entry = source[index]
        if not dated or not keep or keep(HistoryTimestamp(entry), count - index + 1) then
            retained = retained + 1
            if changed or retained ~= index then history[retained] = entry end
        end
    end
    for index = retained + 1, count do history[index] = nil end
    return count - retained, changed or retained ~= count, dated and HistoryTimestamp(history[retained]) or nil
end

local function LatestHistoryTimestamp(history)
    local latest
    for i = 1, #history do
        local timestamp = HistoryTimestamp(history[i])
        if timestamp and (not latest or timestamp > latest) then latest = timestamp end
    end
    return latest
end

-- Rank conversations by their most recent message. A write can update one
-- candidate and evict the least recently active conversation from the heap.
local function OlderConversation(a, b)
    if a.timestamp == b.timestamp then return a.name < b.name end
    return a.timestamp < b.timestamp
end

local function SwapConversations(heap, a, b)
    heap[a], heap[b] = heap[b], heap[a]
    heap[a].position, heap[b].position = a, b
end

local function SinkConversation(heap, position)
    while position * 2 <= #heap do
        local child = position * 2
        if heap[child + 1] and OlderConversation(heap[child + 1], heap[child]) then
            child = child + 1
        end
        if not OlderConversation(heap[child], heap[position]) then break end
        SwapConversations(heap, child, position)
        position = child
    end
end

local function RepositionConversation(heap, position)
    while position > 1 do
        local parent = math.floor(position / 2)
        if not OlderConversation(heap[position], heap[parent]) then break end
        SwapConversations(heap, position, parent)
        position = parent
    end
    SinkConversation(heap, position)
end

local function IndexConversation(index, key, history, latest, deferPosition)
    local count = type(history) == "table" and #history or 0
    local node, heap = index.conversations[key], index.heap
    index.total = index.total + count - (node and node.count or 0)
    if count == 0 then
        if node then
            local position, last = node.position, #heap
            if position < last then SwapConversations(heap, position, last) end
            heap[last] = nil
            index.conversations[key] = nil
            if position < last then RepositionConversation(heap, position) end
        end
        return
    end

    -- Histories without a known date are kept until dated histories are exhausted.
    local timestamp = latest or LatestHistoryTimestamp(history) or math.huge
    if node then
        node.count = count
        if node.timestamp == timestamp then return end
        node.timestamp = timestamp
    else
        node = { key = key, name = tostring(key), count = count, timestamp = timestamp, position = #heap + 1 }
        index.conversations[key] = node
        heap[node.position] = node
    end
    if not deferPosition then RepositionConversation(heap, node.position) end
end

local function GetHistoryIndex(db)
    if not historyIndex or historyIndex.db ~= db then
        historyIndex = { db = db, total = 0, conversations = {}, heap = {} }
    end
    return historyIndex
end

-- A live write must see the entire account if it arrives before the first
-- background cleanup finishes indexing it. Only that first write does this.
local function EnsureHistoryIndex(db)
    local index = GetHistoryIndex(db)
    if index.complete then return index end
    for key, history in pairs(db) do
        if key ~= "__schema" then IndexConversation(index, key, history, nil, true) end
    end
    local heap = index.heap
    for position = math.floor(#heap / 2), 1, -1 do
        SinkConversation(heap, position)
    end
    index.complete = true
    return index
end

local function EvictOldestConversation(index, protectedKey)
    local heap = index.heap
    local node = heap[1]
    if not node then return nil end
    if node.key == protectedKey then
        -- The second-oldest entry is the earlier of the heap root's children.
        node = heap[2]
        if heap[3] and (not node or OlderConversation(heap[3], node)) then node = heap[3] end
        if not node then return nil end
    end
    index.db[node.key] = nil
    IndexConversation(index, node.key, nil)
    return node.key, node.count
end

local function RefreshHistoryWindow(self, key)
    local window = self.windows and self.windows[key]
    if window and window:IsVisible() then self:DisplayHistory(window, key, true) end
end

-- Helper: insert a gray date divider line when messages cross day boundaries
local function GetDayKey(timestamp)
    if not timestamp then return nil end
    return date("%Y%m%d", timestamp)
end

local function GetRelativeDateLabel(timestamp)
    local diff = math.max(0, HistoryNow() - timestamp)
    local dateStr = date("%m/%d/%y", timestamp)
    
    local relative = ""
    if diff < 3600 then
        relative = math.floor(diff / 60) .. "m ago"
    elseif diff < 86400 then
        relative = math.floor(diff / 3600) .. "h ago"
    elseif diff < 604800 then
        relative = math.floor(diff / 86400) .. "d ago"
    elseif diff < 2592000 then
        relative = math.floor(diff / 604800) .. "w ago"
    else
        relative = math.floor(diff / 2592000) .. "mo ago"
    end
    
    return string.format("----- (%s) %s -----", relative, dateStr)
end

local function AddDateFooter(window, timestamp)
    if not window or not window.History or not timestamp then return end
    local label = GetRelativeDateLabel(timestamp)
    window.History:AddMessage(label, 0.8078, 0.4863, 0.0)
end

function addon:AddMessageToHistory(playerKey, displayName, author, message, classToken)
    -- SCHEMA PROTECTION: Block if validation failed
    if not addon:IsSafeToOperate() then return end
    -- Note: InCombatLockdown() does NOT restrict SavedVariables table writes, only secure UI frame
    -- operations. History must always be recorded outside instances so messages aren't lost in combat.
    
    if type(playerKey) ~= "string" or playerKey == "__schema" then return end
    if not WhisperManager_HistoryDB then WhisperManager_HistoryDB = {} end
    local index = EnsureHistoryIndex(WhisperManager_HistoryDB)
    local totalBefore = index.total
    WhisperManager_HistoryDB.__schema = SCHEMA_VERSION  -- Updated schema version (per-message class storage)
    if type(WhisperManager_HistoryDB[playerKey]) ~= "table" then
        WhisperManager_HistoryDB[playerKey] = {}
    end
    local history = WhisperManager_HistoryDB[playerKey]
    
    -- Use optimized format: m = message, a = author, t = timestamp, c = class token (optional)
    -- Use actual character name with realm (normalized, no spaces)
    local fullPlayerName = self:GetFullPlayerName() or "Me"
    local authorName = (author == "Me") and fullPlayerName or author
    
    -- Build entry with class ID if available (convert token to numeric ID for compact storage)
    local entry = { m = message, a = authorName, t = HistoryNow() }
    if classToken and addon.CLASS_TOKEN_TO_ID[classToken] then
        entry.c = addon.CLASS_TOKEN_TO_ID[classToken]  -- Store numeric class ID (1-13)
    end
    
    local node = index.conversations[playerKey]
    local latest = node and node.timestamp
    if latest == math.huge then latest = nil end
    local timestamp = HistoryTimestamp(entry)
    local rebuild = #history > self.MAX_HISTORY_LINES
    if rebuild then
        local _, _, newestRetained = PruneHistory(history, nil, self.MAX_HISTORY_LINES - 1)
        latest = newestRetained
    elseif #history == self.MAX_HISTORY_LINES then
        if latest and (not timestamp or timestamp < latest) and HistoryTimestamp(history[1]) == latest then
            latest = nil
        end
        table.remove(history, 1)
    end
    table.insert(history, entry)
    if latest then latest = math.max(latest, timestamp or 0) end
    IndexConversation(index, playerKey, history, latest)
    -- An oversized legacy database is reduced in batches. While that work is
    -- pending, live messages can replace existing ones without growing it.
    if index.total > MAX_ACCOUNT_HISTORY_LINES and index.total > totalBefore then
        local evicted = EvictOldestConversation(index, playerKey)
        if evicted then
            RefreshHistoryWindow(self, evicted)
            if self.RefreshVisibleHistoryBrowser then self:RefreshVisibleHistoryBrowser() end
        end
    end
    
    -- Update recent chats
    local isBNet = playerKey:match("^bnet_") ~= nil
    self:UpdateRecentChat(playerKey, displayName, isBNet, authorName)
    return entry, rebuild
end

local function ColorCode(color, fallback)
    if not color then return fallback end
    return string.format("|cff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
end

function addon:FormatHistoryLine(window, playerKey, entry, playerName, fullPlayerName)
    local self = self
    if not window or type(entry) ~= "table" then return end
    local timestamp = HistoryTimestamp(entry)
    if not timestamp then return end
    local author = entry.a or entry.author
    local message = entry.m or entry.message
    if type(author) ~= "string" or type(message) ~= "string" then return end
    if self:IsSecretValue(author) or self:IsSecretValue(message) then return end
    if window.isBNet then author = self:ResolveBNetID(author, playerKey) end
    if not author then return end

    local settings = self.settings
    local isCurrent = author == playerName or author == fullPlayerName
    local isSelf = isCurrent or author == "Me" or (WhisperManager_CharacterDB and WhisperManager_CharacterDB[author])
    local color
    if window.isBNet then
        color = isSelf and ColorCode(settings.bnetSendColor, "|cff00a8ff")
            or ColorCode(settings.bnetReceiveColor, "|cff00a8ff")
    else
        color = isSelf and ColorCode(settings.whisperSendColor, "|cffff7fff")
            or ColorCode(settings.whisperReceiveColor, "|cffff7fff")
    end

    local coloredAuthor
    if window.isBNet and not isSelf then
        local name = window.playerDisplay or self:GetDisplayNameFromKey(playerKey) or author
        coloredAuthor = "|cff00ddff" .. self:EscapeWhisperText(name) .. "|r"
    else
        local classToken = self.CLASS_ID_TO_TOKEN[entry.c]
        local classColor = ColorCode(classToken and RAID_CLASS_COLORS[classToken], "|cffffd100")
        local shortName = author:match("^([^%-]+)") or author
        local label = classColor .. self:EscapeWhisperText(shortName) .. "|r"
        local getRPName = isCurrent and self.TRP3_GetMyRPNameWithColor
        if not isSelf then getRPName = self.TRP3_GetRPNameWithColor end
        local rpName
        if type(getRPName) == "function" then
            local ok, name = pcall(getRPName, author)
            if ok then rpName = name end
        end
        if rpName then label = rpName end

        local target = author == "Me" and fullPlayerName or author
        if target:match("^[^|:%c]+$") then
            if isSelf then
                coloredAuthor = color .. "[|Hplayer:" .. target .. "|h" .. label .. "|h" .. color .. "]:|r"
            else
                coloredAuthor = "|Hplayer:" .. target .. "|h" .. color .. "[|r" .. label .. color .. "]:|h"
            end
        else
            coloredAuthor = color .. "[" .. label .. color .. "]:|r"
        end
    end

    local timeString = ColorCode(settings.timestampColor, "|cffce7c00") .. date("%H:%M", timestamp) .. "|r"
    local body = self:FormatWhisperBody(message)
    return timeString .. " " .. coloredAuthor .. " " .. color .. body .. "|r", timestamp
end

local function PlayerNames(self)
    local full = self:GetFullPlayerName()
    if not full then return nil, nil end
    local name = full:match("^([^%-]+)") or full
    return name, full
end

local function AppendHistoryLine(self, window, playerKey, entry, playerName, fullPlayerName)
    local formatted, timestamp = self:FormatHistoryLine(window, playerKey, entry, playerName, fullPlayerName)
    if not formatted then return 0 end
    local added = 1
    local previous = window.__wm_lastMessageTimestamp
    if previous and not window.__wm_historyHasFooter and GetDayKey(previous) ~= GetDayKey(timestamp) then
        AddDateFooter(window, previous)
        added = added + 1
    end
    window.History:AddMessage(formatted)
    window.__wm_lastMessageTimestamp = timestamp
    window.__wm_historyHasFooter = false
    return added
end

function addon:DisplayHistory(window, playerKey, preserveScroll)
    if not window or not window.History then return end
    local frame = window.History
    if not self:CanChangeAddonFrame(frame) then
        self:QueueWindowAction("history:" .. playerKey, function() self:DisplayHistory(window, playerKey, preserveScroll) end)
        return
    end
    local offset = preserveScroll and frame.GetScrollOffset and frame:GetScrollOffset() or 0
    local history = WhisperManager_HistoryDB and WhisperManager_HistoryDB[playerKey]
    frame:Clear()
    window.__wm_historyTail = nil
    window.__wm_lastMessageTimestamp = nil
    window.__wm_historyHasFooter = false
    window.__wm_historyLoadedCount = 0
    if not history or #history == 0 then
        frame:AddMessage("No message history found.")
        return
    end

    if window.title then
        local displayName = self:GetDisplayNameFromKey(playerKey)
        window.playerDisplay = displayName
        window.title:SetText((window.isBNet and "BNet: " or "Whisper: ") .. self:EscapeWhisperText(displayName))
    end

    local count = #history
    local limit = math.max(WINDOW_INITIAL_HISTORY_LIMIT, window.__wm_historyRenderLimit or 0)
    local startIndex = math.max(1, count - limit + 1)
    -- Allow subsequent whispers to append without repeatedly resizing the buffer.
    -- A message may use one line for its text and one for a date divider.
    frame:SetMaxLines(math.max(self.MAX_HISTORY_LINES, limit) * 2 + 1)
    frame:AddMessage(startIndex > 1 and "== Scroll up for older messages ==" or "== Start of saved history ==", 1, 0.82, 0)

    local playerName, fullPlayerName = PlayerNames(self)
    for i = startIndex, count do
        AppendHistoryLine(self, window, playerKey, history[i], playerName, fullPlayerName)
    end
    local lastTimestamp = window.__wm_lastMessageTimestamp
    if lastTimestamp and HistoryNow() - lastTimestamp > 6 * 3600 then
        AddDateFooter(window, lastTimestamp)
        window.__wm_historyHasFooter = true
    end
    window.__wm_historyTail = history[count]
    window.__wm_historyLoadedCount = count - startIndex + 1
    if offset > 0 then
        frame:SetScrollOffset(math.min(offset, frame:GetMaxScrollRange()))
    else
        frame:ScrollToBottom()
    end
end

function addon:AddMessageToWindow(playerKey, entry, rebuild)
    local window = self.windows[playerKey]
    if not entry or not window or not window.History or not window:IsShown() then return end
    local frame = window.History
    local history = WhisperManager_HistoryDB and WhisperManager_HistoryDB[playerKey]
    if not history or history[#history] ~= entry then return end
    if window.__wm_historyTail == entry then return end
    if rebuild or not window.__wm_historyTail or window.__wm_historyTail ~= history[#history - 1]
        or not self:CanChangeAddonFrame(frame) then
        self:DisplayHistory(window, playerKey, true)
        return
    end

    local offset = frame.GetScrollOffset and frame:GetScrollOffset() or 0
    local playerName, fullPlayerName = PlayerNames(self)
    local added = AppendHistoryLine(self, window, playerKey, entry, playerName, fullPlayerName)
    window.__wm_historyTail = entry
    window.__wm_historyLoadedCount = math.min(#history, window.__wm_historyLoadedCount + 1)
    if offset > 0 and added > 0 then
        frame:SetScrollOffset(math.min(offset + added, frame:GetMaxScrollRange()))
    end
end

-- Recent Chat Management
function addon:UpdateRecentChat(playerKey, displayName, isBNet, author)
    -- SCHEMA PROTECTION: Block if validation failed
    if not addon:IsSafeToOperate() then return end
    
    if not playerKey then return end
    
    if not WhisperManager_RecentChats then
        WhisperManager_RecentChats = {}
    end
    
    local now, canExpire = HistoryNow()
    
    -- Sweep activity at most once a minute. An auto-hide preference outlives
    -- the activity record and should not leave a stale unread indicator.
    if canExpire and (recentSweepDB ~= WhisperManager_RecentChats or now < recentSweepTime or now - recentSweepTime >= 60) then
        recentSweepDB, recentSweepTime = WhisperManager_RecentChats, now
        for key, data in pairs(WhisperManager_RecentChats) do
            if type(data) == "table" and type(data.lastMessageTime) == "number"
                and now - data.lastMessageTime > self.RECENT_CHAT_EXPIRY then
                if data.autoHideWindow == true then
                    data.isRead = true
                else
                    WhisperManager_RecentChats[key] = nil
                end
            end
        end
    end
    
    -- Determine if message is unread
    local isRead = false
    local fullPlayerName = self:GetFullPlayerName()
    local playerName = fullPlayerName and fullPlayerName:match("^([^%-]+)") or nil
    
    if author == "Me" or (playerName and author == playerName) or (fullPlayerName and author == fullPlayerName) then
        isRead = true
    else
        -- Check if window is focused
        local win = addon.windows[playerKey]
        if win and win:IsShown() then
            isRead = true
        end
    end
    
    -- Update or create entry
    if not WhisperManager_RecentChats[playerKey] then
        WhisperManager_RecentChats[playerKey] = {
            lastMessageTime = now,
            isRead = isRead,
            isBNet = isBNet or false,
        }
    else
        WhisperManager_RecentChats[playerKey].lastMessageTime = now
        if not isRead then
            WhisperManager_RecentChats[playerKey].isRead = false
        end
    end
    
    addon:UpdateFloatingButtonUnreadStatus()
    if addon.recentChatsFrame and addon.recentChatsFrame:IsShown() then
        addon:RefreshRecentChats()
    end
end

--- Mark a conversation as read
-- @param playerKey string Canonical player key
function addon:MarkChatAsRead(playerKey)
    if WhisperManager_RecentChats and WhisperManager_RecentChats[playerKey] then
        WhisperManager_RecentChats[playerKey].isRead = true
        addon:UpdateFloatingButtonUnreadStatus()
        if addon.recentChatsFrame and addon.recentChatsFrame:IsShown() then
            addon:RefreshRecentChats()
        end
    end
end

function addon:IsChatAutoHidden(playerKey)
    if not playerKey or not WhisperManager_RecentChats then
        return false
    end

    local chatData = WhisperManager_RecentChats[playerKey]
    return chatData and chatData.autoHideWindow == true or false
end

function addon:SetChatAutoHidden(playerKey, shouldHide)
    if not playerKey then return end

    if not WhisperManager_RecentChats then
        WhisperManager_RecentChats = {}
    end

    if not WhisperManager_RecentChats[playerKey] then
        WhisperManager_RecentChats[playerKey] = {
            lastMessageTime = HistoryNow(),
            isRead = true,
            isBNet = playerKey:match("^bnet_") ~= nil,
        }
    end

    WhisperManager_RecentChats[playerKey].autoHideWindow = shouldHide == true

    if shouldHide then
        addon:CloseWindow(playerKey)
    end

    if addon.recentChatsFrame and addon.recentChatsFrame:IsShown() then
        addon:RefreshRecentChats()
    end
end

-- Utility Functions
local function GetTimeAgo(timestamp)
    local now = HistoryNow()
    local diff = now - timestamp
    
    if diff < 60 then
        return "Just now"
    elseif diff < 3600 then
        local minutes = math.floor(diff / 60)
        return minutes .. " minute" .. (minutes ~= 1 and "s" or "") .. " ago"
    elseif diff < 86400 then
        local hours = math.floor(diff / 3600)
        return hours .. " hour" .. (hours ~= 1 and "s" or "") .. " ago"
    else
        local days = math.floor(diff / 86400)
        return days .. " day" .. (days ~= 1 and "s" or "") .. " ago"
    end
end

-- Export GetTimeAgo for use in other modules
addon.GetTimeAgo = GetTimeAgo;

-- History Retention Cleanup
local function GetRetentionPredicate(options, mode)
    local now, canPruneByAge = HistoryNow()
    if not canPruneByAge then return nil end
    for _, option in ipairs(options or {}) do
        if option.value == mode then
            local secondsPerMonth = 30 * 24 * 60 * 60
            local ordinaryCutoff = now - option.deleteMonths * secondsPerMonth
            local recentCutoff = option.keepMonths and now - option.keepMonths * secondsPerMonth or 0
            return function(timestamp, newestIndex)
                return timestamp > ordinaryCutoff
                    or (newestIndex <= option.keepCount and timestamp >= recentCutoff)
            end
        end
    end
end

function addon:RunHistoryRetentionCleanup(deferred)
    if not self:IsSafeToOperate() then return end
    local db = WhisperManager_HistoryDB
    if not db then return end
    local settings = (WhisperManager_Config or {}).settings or {}
    local mode = settings.historyRetentionMode or "none"
    if deferred and activeHistoryCleanup and activeHistoryCleanup.db == db
        and activeHistoryCleanup.mode == mode then return end

    local job = { db = db, mode = mode }
    activeHistoryCleanup = job
    local keys, index, keep
    local cursor, deleted, removedConversations = 1, 0, 0
    local function Step()
        if activeHistoryCleanup ~= job then return end
        if db ~= WhisperManager_HistoryDB or not self:IsSafeToOperate() then
            activeHistoryCleanup = nil
            return
        end

        if not keys then
            index = GetHistoryIndex(db)
            keep = GetRetentionPredicate(self.RETENTION_OPTIONS, mode)
            keys = {}
            for key in pairs(db) do
                if key ~= "__schema" then keys[#keys + 1] = key end
            end
        end

        local started = deferred and debugprofilestop and debugprofilestop()
        local function OutOfTime()
            return started and debugprofilestop() - started >= HISTORY_CLEANUP_BUDGET_MS
        end
        local last = deferred and math.min(#keys, cursor + HISTORY_CLEANUP_CONVERSATIONS_PER_TICK - 1) or #keys
        local messagesChecked = 0
        while cursor <= last do
            local key = keys[cursor]
            local history = db[key]
            local changed, latest
            if type(history) == "table" and #history > 0 then
                messagesChecked = messagesChecked + #history
                local removed
                removed, changed, latest = PruneHistory(history, keep, self.MAX_HISTORY_LINES)
                deleted = deleted + removed
            end
            IndexConversation(index, key, history, latest)
            if history ~= nil and (type(history) ~= "table" or #history == 0) then
                db[key] = nil
                removedConversations = removedConversations + 1
                changed = true
            end
            if changed then RefreshHistoryWindow(self, key) end
            cursor = cursor + 1
            if deferred and (messagesChecked >= HISTORY_CLEANUP_MESSAGES_PER_TICK or OutOfTime()) then break end
        end

        local evicted = 0
        local affectedWindows
        if cursor > #keys then
            index.complete = true
            while index.total > MAX_ACCOUNT_HISTORY_LINES do
                if deferred and (evicted >= HISTORY_CLEANUP_EVICTIONS_PER_TICK or (evicted > 0 and OutOfTime())) then break end
                local key, removed = EvictOldestConversation(index)
                if not key then break end
                if self.windows and self.windows[key] then
                    affectedWindows = affectedWindows or {}
                    affectedWindows[key] = true
                end
                deleted = deleted + removed
                removedConversations = removedConversations + 1
                evicted = evicted + 1
            end
        end
        if affectedWindows then
            for key in pairs(affectedWindows) do RefreshHistoryWindow(self, key) end
        end

        if deferred and (cursor <= #keys or index.total > MAX_ACCOUNT_HISTORY_LINES) then
            C_Timer.After(0, Step)
            return
        end
        activeHistoryCleanup = nil
        if keep then self:CleanupWindowPositions() end
        if removedConversations > 0 then
            if self.RefreshVisibleHistoryBrowser then self:RefreshVisibleHistoryBrowser() end
            if self.recentChatsFrame and self.recentChatsFrame:IsShown() and self.RefreshRecentChats then
                self:RefreshRecentChats()
            end
        end
        if deleted > 0 or removedConversations > 0 then
            self:Print(string.format("History cleanup complete: Removed %d messages and %d conversations (%d conversations checked).",
                deleted, removedConversations, #keys))
        end
    end
    if deferred and C_Timer and C_Timer.After then C_Timer.After(0, Step) else
        deferred = false
        Step()
    end
end

function addon:RunDebugRetentionCleanup()
    if not self:IsSafeToOperate() then return end
    local now, deleted, changed = HistoryNow(), 0, false
    local db = WhisperManager_HistoryDB or {}
    local index = EnsureHistoryIndex(db)
    for key, history in pairs(db) do
        if key ~= "__schema" and type(history) == "table" and #history > 0 then
            local removed, reordered, latest = PruneHistory(history, function(timestamp, newestIndex)
                return newestIndex <= 3 or now - timestamp < 120
            end, self.MAX_HISTORY_LINES)
            IndexConversation(index, key, history, latest)
            deleted, changed = deleted + removed, changed or reordered
        end
    end
    local emptyRemoved = self:CleanupEmptyHistoryEntries()
    if changed or emptyRemoved > 0 then self:RefreshAllOpenWindows() end
    self:Print(string.format("Debug cleanup complete: Removed %d messages and %d empty conversations.", deleted, emptyRemoved))
end

--- Refresh all currently open whisper windows to display updated history
-- This is called after retention cleanup to show updated messages to the user
function addon:RefreshAllOpenWindows()
    if not addon.windows then return end
    
    for playerKey, window in pairs(addon.windows) do
        if window and window:IsVisible() then
            addon:DebugMessage("Refreshing window for: " .. tostring(playerKey))
            addon:DisplayHistory(window, playerKey, true)
        end
    end
end

-- Clean up empty history entries
function addon:CleanupEmptyHistoryEntries()
    if not self:IsSafeToOperate() then return 0 end
    local historyDB = WhisperManager_HistoryDB or {}
    local removedCount = 0
    
    -- Find and remove empty entries
    local keysToRemove = {}
    for playerKey, history in pairs(historyDB) do
        -- Skip the schema version key
        if playerKey ~= "__schema" then
            -- Check if history is empty or not a table
            if type(history) ~= "table" or #history == 0 then
                table.insert(keysToRemove, playerKey)
            end
        end
    end
    
    -- Remove the empty entries
    for _, key in ipairs(keysToRemove) do
        historyDB[key] = nil
        if historyIndex and historyIndex.db == historyDB then IndexConversation(historyIndex, key, nil) end
        removedCount = removedCount + 1
    end
    
    if removedCount > 0 then
        if addon.debugEnabled then
            addon:DebugMessage(string.format("[Data] Removed %d empty history entr%s",
                removedCount, removedCount ~= 1 and "ies" or "y"))
        end
    end
    
    return removedCount
end

-- Clean up window positions not accessed in over 7 days
function addon:CleanupWindowPositions()
    if not WhisperManager_Config or not WhisperManager_Config.windowPositions then
        return 0
    end
    
    local positions = WhisperManager_Config.windowPositions
    local currentTime = time()
    local sevenDaysInSeconds = 7 * 24 * 60 * 60
    local keysToRemove = {}
    
    -- Find positions that haven't been focused in over 7 days
    for playerKey, pos in pairs(positions) do
        if type(pos) == "table" then
            local lastFocus = pos.lastFocus
            if lastFocus and (currentTime - lastFocus) > sevenDaysInSeconds then
                table.insert(keysToRemove, playerKey)
                addon:DebugMessage(string.format("[Data] Removing window position for %s (last focused %.1f days ago)", 
                    playerKey, (currentTime - lastFocus) / (24 * 60 * 60)))
            end
        end
    end
    
    -- Remove the old positions
    for _, key in ipairs(keysToRemove) do
        positions[key] = nil
    end
    
    if #keysToRemove > 0 then
        addon:DebugMessage(string.format("[Data] Removed %d window position(s) not used in 7 days", #keysToRemove))
    end
    
    return #keysToRemove
end

-- Reuse saved/session keys instead of rewriting historical identifiers. Cache
-- aliases so ordinary ASCII case changes do not rescan the saved history.
function addon:ResolveConversationKey(key)
    if self:IsSecretValue(key) or type(key) ~= "string" then return nil end
    if self.conversationKeyHistoryDB ~= WhisperManager_HistoryDB then
        self.conversationKeyAliases = {}
        self.conversationKeyHistoryDB = WhisperManager_HistoryDB
    end
    local aliases = self.conversationKeyAliases or {}
    self.conversationKeyAliases = aliases
    local folded = key:lower()
    if aliases[folded] then return aliases[folded] end
    local resolved
    -- strcmputf8i also matches non-ASCII character names on the client.
    for _, existing in pairs(aliases) do
        if self:AreConversationKeysEqual(existing, key) then resolved = existing; break end
    end
    if not resolved then
        for _, source in ipairs({self.windows or {}, WhisperManager_HistoryDB or {}, WhisperManager_RecentChats or {}}) do
            for existing in pairs(source) do
                if self:AreConversationKeysEqual(existing, key) then resolved = existing; break end
            end
            if resolved then break end
        end
    end
    aliases[folded] = resolved or key
    return aliases[folded]
end

local function SafeAmbiguate(self, name, rule)
    if type(Ambiguate) ~= "function" or self:IsSecretValue(name) or type(name) ~= "string" then
        return nil
    end
    local ok, result = pcall(Ambiguate, name, rule)
    if not ok or self:IsSecretValue(result) or type(result) ~= "string" or result == "" then
        return nil
    end
    return result
end

function addon:ResolvePlayerIdentifiers(playerName)
    if self:IsSecretValue(playerName) or type(playerName) ~= "string" then return nil end
    local trimmed = self:TrimWhitespace(playerName)
    if not trimmed or trimmed == "" then return nil end

    local okPrefixed, isCharacterKey = pcall(string.match, trimmed, "^c_")
    local okBnetPrefixed, isBnetKey = pcall(string.match, trimmed, "^bnet_")
    if not okPrefixed or not okBnetPrefixed then
        if self.IsRestrictedChatModeInstance and self:IsRestrictedChatModeInstance() then
            return nil
        end
        return nil
    end

    if isCharacterKey or isBnetKey then
        trimmed = self:ResolveConversationKey(trimmed)
        local display = self:GetDisplayNameFromKey(trimmed)
        local okCharTarget, charTarget = pcall(string.match, trimmed, "^c_(.+)")
        local okBnetTarget, bnetTarget = pcall(string.match, trimmed, "^bnet_(.+)")
        local target = (okCharTarget and charTarget) or (okBnetTarget and bnetTarget) or trimmed
        return trimmed, target, display
    end

    local target = trimmed
    local ambiguatedTarget = SafeAmbiguate(self, trimmed, "none")
    if ambiguatedTarget then
        target = ambiguatedTarget
    end

    local okMatchNameRealm, namePart, realmPart = pcall(string.match, target, "^([^%-]+)%-(.+)$")
    if not okMatchNameRealm then
        if self.IsRestrictedChatModeInstance and self:IsRestrictedChatModeInstance() then
            return nil
        end
        return nil
    end

    local baseName = namePart or target
    local canonicalKey
    if realmPart and realmPart ~= "" then
        local okRealm, normalizedRealm = pcall(string.gsub, realmPart, "%s+", "")
        if not okRealm then return nil end
        canonicalKey = "c_" .. baseName .. "-" .. normalizedRealm
    else
        local currentRealm = self:GetRealmNameSafe()
        canonicalKey = "c_" .. baseName .. "-" .. currentRealm
    end

    canonicalKey = self:ResolveConversationKey(canonicalKey)
    target = canonicalKey:sub(3)
    local display = baseName
    local ambiguatedDisplay = SafeAmbiguate(self, trimmed, "short")
    if ambiguatedDisplay then
        display = ambiguatedDisplay
    end

    return canonicalKey, target, display
end

function addon:GetDisplayNameFromKey(playerKey)
    if not playerKey then return "Unknown" end
    if playerKey:match("^bnet_") then
        local battleTag = playerKey:match("^bnet_(.+)")
        if battleTag then
            local name = battleTag:match("^([^#]+)") or battleTag
            return name or "Unknown"
        end
    end
    if playerKey:match("^c_") then
        local fullName = playerKey:match("^c_(.+)")
        if fullName then
            local name = fullName:match("^([^-]+)")
            return name or fullName
        end
    end
    return playerKey
end

function addon:ResolveBNetID(authorString, playerKey)
    if not authorString or authorString == "" then return "Unknown" end

    -- Saved session tokens can expire. Use the conversation's stable BattleTag.
    if authorString:find("|K", 1, true) then
        local battleTag = playerKey and playerKey:match("^bnet_(.+)$")
        return self:GetReadableBNetName({battleTag = battleTag})
    end

    return authorString
end
