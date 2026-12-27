local addon = WhisperManager

local MAX_WHISPER_BYTES = 255

local function copy(list)
    local result = {}
    for i, value in ipairs(list) do result[i] = value end
    return result
end

-- Hyperlinks and color escapes are atomic; everything else is a UTF-8 codepoint.
local function tokenize(text)
    local tokens, pos = {}, 1
    while pos <= #text do
        local rest = text:sub(pos)
        local link = rest:match("^|c%x%x%x%x%x%x%x%x|H.-|h.-|h|r")
            or rest:match("^|cn[^:|]+:|H.-|h.-|h|r")
            or rest:match("^|H.-|h.-|h")
        local value, atomic
        if link then
            value, atomic = link, true
        else
            -- Keep Midnight's new color escapes (|cnIQ4:, |cn...:) intact even
            -- when they are not followed by a hyperlink.
            local color = rest:match("^|c%x%x%x%x%x%x%x%x")
                or rest:match("^|cn[^:|]+:")
            if color then
                value, atomic = color, true
            else
                local byte = text:byte(pos)
                local width = byte < 128 and 1 or (byte < 224 and 2 or (byte < 240 and 3 or 4))
                value, atomic = text:sub(pos, pos + width - 1), false
            end
        end
        tokens[#tokens + 1] = {
            text = value,
            atomic = atomic,
            startPos = pos,
            endPos = pos + #value - 1,
        }
        pos = pos + #value
    end
    -- Only matched markers participate. Unmatched user punctuation is untouched.
    local parentheses, star = {}, nil
    for i, token in ipairs(tokens) do
        local value = token.text
        if value == "*" then
            if star then
                tokens[star].open, token.close = true, "*"
                star = nil
            else
                star = i
            end
        elseif value == "(" then
            parentheses[#parentheses + 1] = i
        elseif value == ")" and #parentheses > 0 then
            tokens[table.remove(parentheses)].open, token.close = true, "("
        end
    end
    return tokens
end

local function markers(active, closing)
    local result = {}
    if closing then
        for i = #active, 1, -1 do result[#result + 1] = active[i] == "(" and ")" or "*" end
    else
        for i, value in ipairs(active) do result[i] = value end
    end
    return table.concat(result)
end

local function splitWhisperInternal(text, limit)
    limit = limit or addon.WHISPER_CHUNK_BYTES or MAX_WHISPER_BYTES
    -- The client accepts one whisper up to 255 bytes; do not split a short
    -- message merely because the multi-part target is smaller.
    if #text <= MAX_WHISPER_BYTES then
        return {{text = text, rawStart = 1}}
    end
    local tokens, entries, active = tokenize(text), {}, {}
    local start = 1
    while start <= #tokens do
        local prefix = markers(active, false)
        local state, bytes, last, lastState = copy(active), #prefix, nil, nil
        local space, spaceState
        for i = start, #tokens do
            local token = tokens[i]
            local nextState = copy(state)
            if token.open then nextState[#nextState + 1] = token.text end
            if token.close then
                for j = #nextState, 1, -1 do
                    if nextState[j] == token.close then table.remove(nextState, j); break end
                end
            end
            if bytes + #token.text + #markers(nextState, true) > limit then break end
            if token.text:match("^%s$") and i > start then
                space, spaceState = i, copy(state)
            end
            bytes, state, last, lastState = bytes + #token.text, nextState, i, copy(nextState)
        end
        if not last then return nil, "A link or formatting span is too large for one whisper." end
        local finish, nextStart = last, last + 1
        if last < #tokens and space then
            finish, nextStart, lastState = space - 1, space + 1, spaceState
            while tokens[nextStart] and tokens[nextStart].text:match("^%s$") do nextStart = nextStart + 1 end
        end
        local body = {}
        for i = start, finish do body[#body + 1] = tokens[i].text end
        local rawStart = tokens[start] and tokens[start].startPos or (#text + 1)
        entries[#entries + 1] = {
            text = prefix .. table.concat(body) .. markers(lastState, true),
            rawStart = rawStart,
        }
        active, start = lastState, nextStart
    end
    return entries
end

function addon:SplitWhisperMessage(text, limit)
    if self:IsSecretValue(text) or type(text) ~= "string" then
        return nil, "Whisper text is unavailable."
    end
    local entries, err = splitWhisperInternal(text, limit)
    if not entries then return nil, err end
    local chunks = {}
    for i, entry in ipairs(entries) do chunks[i] = entry.text end
    return chunks
end

local function TrimText(text)
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function CanonicalizeWhisperText(text)
    text = TrimText(text)
    -- The server may rewrite a colored |H link into its normalized |cn color
    -- form. Presentation escapes must not prevent delivery acknowledgement.
    text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
        :gsub("|cn[^:|]+:", "")
        :gsub("|r", "")
    return text
end

local function WhisperTextMatches(expected, received)
    if type(expected) ~= "string" or type(received) ~= "string" then return false end
    if expected == received then return true end
    if TrimText(expected) == TrimText(received) then return true end
    return CanonicalizeWhisperText(expected) == CanonicalizeWhisperText(received)
end

local queue, current = {}, nil
local recoveryQueue = {}
local pump
local queuePaused = false

local function pauseQueue()
    queuePaused = true
    C_Timer.After(0.5, function()
        queuePaused = false
        pump()
    end)
end

local function RefreshWindowRecoveryState(win)
    win.unsentWhisperDraft = nil
    for i = #recoveryQueue, 1, -1 do
        if recoveryQueue[i].win == win then
            win.unsentWhisperDraft = recoveryQueue[i].text
            break
        end
    end
end

local function RefreshLastFailedWindow()
    addon.lastFailedWhisperWindow = recoveryQueue[#recoveryQueue] and recoveryQueue[#recoveryQueue].win or nil
end

local function UpdateSendStatus(win)
    if not win then return end
    if type(win.UpdateInputCounter) == "function" then
        pcall(win.UpdateInputCounter, win)
    end
end

local function RecipientLabel(win)
    local label = win and win.displayName
    if not label or label == "" or addon:IsSecretValue(label) then
        if win and win.isBNet then
            label = win.playerKey and type(win.playerKey) == "string"
                and win.playerKey:match("^bnet_(.+)") or "Battle.net friend"
        else
            label = win and (win.playerTarget or win.playerKey) or "recipient"
        end
    end
    if addon:IsSecretValue(label) or type(label) ~= "string" or label == "" then
        return "recipient"
    end
    return label
end

function addon:SaveRecoveryDraft(win, text)
    if not win or type(text) ~= "string" or self:IsSecretValue(text) or not text:find("%S") then return end
    for i = #recoveryQueue, 1, -1 do
        if recoveryQueue[i].win == win and recoveryQueue[i].text == text then
            win.unsentWhisperDraft = text
            addon.lastFailedWhisperWindow = win
            return
        end
    end
    recoveryQueue[#recoveryQueue + 1] = {
        win = win, text = text, label = RecipientLabel(win),
    }
    win.unsentWhisperDraft = text
    addon.lastFailedWhisperWindow = win
end

local function FailMessage(job, reason)
    local progress = ""
    if job.chunks and #job.chunks > 1 then
        progress = string.format(" (part %d of %d)", job.index or 1, #job.chunks)
    end
    return string.format("Whisper to %s%s: %s", RecipientLabel(job.win), progress, tostring(reason))
end

local function fail(job, reason, forceRecovery)
    if job.finished then return end
    job.finished = true
    job.awaitingConfirmation = false
    if current == job then
        current = nil
        pauseQueue()
    end
    local win = job.win
    win.whisperSendPending = nil
    win.__wm_sendProgress = nil
    UpdateSendStatus(win)

    local unsent
    if job.index == 1 or not job.ranges or not job.ranges[job.index] then
        unsent = job.original
    else
        unsent = job.original:sub(job.ranges[job.index])
    end
    local message = FailMessage(job, reason)

    if forceRecovery then
        -- Restrictions may hide or close the conversation. Always retain the
        -- draft outside the window so Monitor Mode can recover it later.
        recoveryQueue[#recoveryQueue + 1] = {
            win = win, text = unsent, label = RecipientLabel(win),
            recipient = job.target, part = job.index, totalParts = #job.chunks,
        }
        win.unsentWhisperDraft = unsent
        addon.lastFailedWhisperWindow = win
        if win.Input and win.Input.GetText and win.Input:GetText() == ""
            and addon:CanChangeAddonFrame(win.Input) then
            win.Input:SetText(unsent)
        end
        addon:Print("|cffff8800" .. message .. " Unconfirmed text was saved; use /wmgr recover to restore it when chat is available. Check chat before retrying.|r")
    elseif win.Input and win.Input.GetText and win.Input:GetText() == ""
        and addon:CanChangeAddonFrame(win.Input) then
        win.Input:SetText(unsent)
        addon:Print("|cffff8800" .. message .. " Unconfirmed text remains in the composer; check chat before retrying.|r")
    else
        recoveryQueue[#recoveryQueue + 1] = {
            win = win, text = unsent, label = RecipientLabel(win),
            recipient = job.target, part = job.index, totalParts = #job.chunks,
        }
        win.unsentWhisperDraft = unsent
        addon.lastFailedWhisperWindow = win
        addon:Print("|cffff8800" .. message .. " Clear the new draft, then use /wmgr recover to restore unconfirmed text. Check chat before retrying.|r")
    end
end

local function DraftMatchesQuery(draft, needle)
    local candidates = {draft.label, draft.text}
    local win = draft.win
    if win then
        candidates[#candidates + 1] = win.displayName
        candidates[#candidates + 1] = win.playerTarget
        candidates[#candidates + 1] = win.playerKey
        if win.playerKey and type(win.playerKey) == "string" then
            candidates[#candidates + 1] = win.playerKey:gsub("^bnet_", "")
        end
    end
    for _, value in ipairs(candidates) do
        if type(value) == "string" and not addon:IsSecretValue(value)
            and value:lower():find(needle, 1, true) then
            return true
        end
    end
    return false
end

function addon:RecoverUnsentWhisper(query)
    if type(query) == "string" then
        query = TrimText(query)
        if query == "" then query = nil end
    else
        query = nil
    end

    local index
    if query then
        local needle = query:lower()
        for i = #recoveryQueue, 1, -1 do
            if DraftMatchesQuery(recoveryQueue[i], needle) then index = i; break end
        end
        if not index then
            self:Print("No saved unsent whisper matches '" .. query .. "'.")
            return
        end
    else
        index = #recoveryQueue
    end

    local draft = recoveryQueue[index]
    if not draft then self:Print("No saved unsent whisper."); return end
    local win = draft.win
    if not win or not win.Input then
        table.remove(recoveryQueue, index)
        RefreshLastFailedWindow()
        self:Print("No saved unsent whisper.")
        return
    end
    local reason = self:GetWhisperRestrictionReason()
    if reason then self:Print(reason); return end
    if not self:CanChangeAddonFrame(win) or not self:CanChangeAddonFrame(win.Input)
        or (win.InputContainer and not self:CanChangeAddonFrame(win.InputContainer)) then
        self:Print("This window is temporarily protected. Restore the draft after combat.")
        return
    end
    local currentText = win.Input.GetText and win.Input:GetText() or ""
    if win.whisperSendPending then
        self:Print("This conversation is still sending. Wait for confirmation, then restore the unsent whisper.")
        return
    end
    if currentText ~= "" and currentText ~= draft.text then
        self:Print("Clear the draft in " .. RecipientLabel(win) .. " before restoring the unsent whisper.")
        return
    end

    if currentText ~= draft.text and win.Input.SetText then
        win.Input:SetText(draft.text)
    end
    table.remove(recoveryQueue, index)
    RefreshWindowRecoveryState(win)
    RefreshLastFailedWindow()

    -- Recovery must work in Monitor Mode and when the window was hidden.
    win.__wm_recoveryInput = true
    if win.Show then win:Show() end
    if win.InputContainer and self:CanChangeAddonFrame(win.InputContainer) then
        win.InputContainer:Show()
        win.InputContainer:ClearAllPoints()
        win.InputContainer:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 0, 1)
        win.InputContainer:SetPoint("TOPRIGHT", win, "BOTTOMRIGHT", 0, 1)
    end
    if self.FocusWindow then self:FocusWindow(win) end
    if self.SetEditBoxFocus then self:SetEditBoxFocus(win.Input) end
    if win.Input.SetFocus and self:CanChangeAddonFrame(win.Input) then
        pcall(win.Input.SetFocus, win.Input)
    end
    self:Print("Restored the unconfirmed whisper draft for " .. RecipientLabel(win) .. ".")
end

local function foreverWhisperName(target)
    -- Forever exposes backend realm IDs in character names but routes whispers by name alone.
    return target:match("^(.+)[%- ]CAMWOW%u+%d+Realm%d+%u*$")
end

local function dispatch(job)
    local reason = addon:GetWhisperRestrictionReason()
    if reason then fail(job, reason, true); return end
    local index = job.index
    job.awaitingConfirmation = true
    if job.win.whisperSendPending then
        job.win.__wm_sendProgress = #job.chunks > 1 and (index .. "/" .. #job.chunks) or nil
        UpdateSendStatus(job.win)
    end
    local ok, result = pcall(function()
        if job.win.isBNet then return C_BattleNet.SendWhisper(job.target, job.chunks[index]) end
        local recipient = foreverWhisperName(job.target) or job.target
        return C_ChatInfo.SendChatMessage(job.chunks[index], "WHISPER", nil, recipient)
    end)
    if not ok or (not addon:IsSecretValue(result) and result == false) then
        fail(job, "Whisper could not be sent.")
        return
    end
    C_Timer.After(10, function()
        if current == job and job.index == index and job.awaitingConfirmation then
            local warning = ""
            if #job.chunks > 1 then
                warning = " The game may require a key press or click (hardware event) for each part of a multi-part whisper; press Enter to send the restored remainder manually."
            end
            fail(job, "Whisper delivery was not confirmed." .. warning)
        end
    end)
end

pump = function()
    if current or queuePaused or #queue == 0 then return end
    current = table.remove(queue, 1)
    dispatch(current)
end

function addon:SendComposedWhisper(win, text)
    if self.IsSafeToOperate and not self:IsSafeToOperate() then return false end
    local reason = self:GetWhisperRestrictionReason()
    if reason then self:Print(reason); return false end
    if self:IsSecretValue(text) then return false end
    if win.whisperSendPending then
        self:Print("This conversation is still sending. Wait for confirmation before sending again.")
        return false
    end
    if not text or not text:find("%S") then return false end
    if (strlenutf8(text) or 0) > self.CHAT_MAX_LETTERS then
        self:Print("Messages can contain up to " .. self.CHAT_MAX_LETTERS .. " characters.")
        return false
    end
    local target = win.isBNet and win.bnSenderID or win.playerTarget
    if self:IsSecretValue(target) or not target or target == "" then
        self:Print("Unable to determine the whisper recipient.")
        return false
    end
    local chunks, err, ranges
    if win.isBNet then
        chunks, ranges = {text}, {1}
    else
        local entries
        entries, err = splitWhisperInternal(text)
        if not entries then self:Print(err); return false end
        chunks, ranges = {}, {}
        for i, entry in ipairs(entries) do
            chunks[i] = entry.text
            ranges[i] = entry.rawStart
        end
    end
    if not chunks then self:Print(err); return false end
    if not self:CanChangeAddonFrame(win.Input) then return false end
    win.Input:SetText("")
    win.__wm_recoveryInput = nil
    win.whisperSendPending = true
    win.__wm_sendProgress = #chunks > 1 and "1/" .. #chunks or nil
    UpdateSendStatus(win)
    if #chunks > 1 then
        self:Print("|cffff8800This whisper will be sent in " .. #chunks .. " parts. If the client blocks automatic continuation, the unconfirmed remainder will be restored; press Enter to send it manually.|r")
    end
    queue[#queue + 1] = {
        win = win, target = target, original = text,
        chunks = chunks, ranges = ranges, index = 1,
    }
    pump()
    return true
end

function addon:ConfirmQueuedWhisper(playerKey, text)
    if self:IsSecretValue(playerKey) or self:IsSecretValue(text) then return end
    local job = current
    if not job or not job.awaitingConfirmation
        or not WhisperTextMatches(job.chunks[job.index], text) then return end
    local matches = self:AreConversationKeysEqual(job.win.playerKey, playerKey)
    if not matches and not job.win.isBNet and type(playerKey) == "string" then
        local recipient = foreverWhisperName(job.target)
        matches = recipient and self:AreConversationKeysEqual(
            "c_" .. recipient, foreverWhisperName(playerKey) or playerKey)
    end
    if not matches then return end
    job.awaitingConfirmation = false
    job.index = job.index + 1
    if job.index > #job.chunks then
        job.win.whisperSendPending = nil
        job.win.__wm_sendProgress = nil
        UpdateSendStatus(job.win)
        current = nil
        pauseQueue()
    else
        local index = job.index
        if job.win.whisperSendPending then
            job.win.__wm_sendProgress = #job.chunks > 1 and (index .. "/" .. #job.chunks) or nil
            UpdateSendStatus(job.win)
        end
        C_Timer.After(0.5, function()
            if current == job and job.index == index then dispatch(job) end
        end)
    end
end

function addon:FailPendingWhisperForSecretInform()
    local job = current
    if not job then return end
    fail(job, "Whisper delivery could not be verified because the confirmation contained protected data.")
end

function addon:FailQueuedWhisper(target)
    local job = current
    if not job or self:IsSecretValue(target) or type(target) ~= "string" then return end
    local cleaned = target:gsub("|c%x%x%x%x%x%x%x%x", "")
        :gsub("|cn[^:|]+:", "")
        :gsub("|r", "")
    cleaned = TrimText(cleaned)
    local matched = false
    if job.win.isBNet then
        local battleTag = type(job.win.playerKey) == "string"
            and job.win.playerKey:match("^bnet_(.+)") or nil
        local display = job.win.displayName
        if type(display) == "string" and self:AreConversationKeysEqual(cleaned, display) then
            matched = true
        end
        if not matched and battleTag then
            if self:AreConversationKeysEqual(cleaned, battleTag)
                or self:AreConversationKeysEqual(cleaned, battleTag:match("^([^#]+)")) then
                matched = true
            end
        end
        if not matched and C_BattleNet and C_BattleNet.GetAccountInfoByID
            and job.target and not self:IsSecretValue(job.target) then
            local ok, accountInfo = pcall(C_BattleNet.GetAccountInfoByID, job.target)
            if ok and accountInfo and not self:IsSecretValue(accountInfo) then
                local tag = self:GetReadableBNetField(accountInfo, "battleTag")
                local name = self:GetReadableBNetName(accountInfo)
                if (type(tag) == "string" and self:AreConversationKeysEqual(cleaned, tag))
                    or (type(name) == "string" and self:AreConversationKeysEqual(cleaned, name)) then
                    matched = true
                end
            end
        end
    else
        local _, resolvedTarget = self:ResolvePlayerIdentifiers(cleaned)
        local recipient = foreverWhisperName(job.target)
        if self:AreConversationKeysEqual(resolvedTarget, job.target)
            or (recipient and self:AreConversationKeysEqual(foreverWhisperName(cleaned) or cleaned, recipient)) then
            matched = true
        end
    end
    if matched then fail(job, "Whisper recipient is offline or unavailable.") end
end

function addon:FailCurrentQueuedWhisper(reason)
    if current then fail(current, reason or "Whisper delivery failed.") end
end

-- Stop instead of automatically resuming text whose delivery may be ambiguous.
function addon:CancelRestrictedWhispers(reason)
    reason = reason or self:GetWhisperRestrictionReason()
    if not reason then return end
    local pending = queue
    queue = {}
    if current then fail(current, reason, true) end
    for _, job in ipairs(pending) do fail(job, reason, true) end
end

function addon:HandleRestrictedChatAction(reason)
    reason = reason or self:GetWhisperRestrictionReason()
        or "Chat messaging was blocked by the client's protected action restrictions."
    if current or #queue > 0 then
        self:CancelRestrictedWhispers(reason)
    else
        self:Print("|cffff8800" .. reason .. "|r")
    end
end
