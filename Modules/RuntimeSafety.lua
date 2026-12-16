local addon = WhisperManager

function addon:IsSecretValue(value)
    return issecretvalue and issecretvalue(value) == true
end

function addon:AreConversationKeysEqual(left, right)
    if self:IsSecretValue(left) or self:IsSecretValue(right)
        or type(left) ~= "string" or type(right) ~= "string" then return false end
    if left == right then return true end
    if strcmputf8i then return strcmputf8i(left, right) == 0 end
    return left:lower() == right:lower()
end

local function IsReadableBNetName(self, name)
    return not self:IsSecretValue(name) and type(name) == "string" and name ~= ""
        and not name:find("|K", 1, true)
end

function addon:GetReadableBNetName(accountInfo, fallback)
    local name = accountInfo and accountInfo.accountName
    if IsReadableBNetName(self, name) then return name end
    if IsReadableBNetName(self, fallback) then return fallback end
    local tag = accountInfo and accountInfo.battleTag
    return (IsReadableBNetName(self, tag) and tag:match("^([^#]+)")) or "BNet Friend"
end

-- Ask the current client about this object instead of assuming all UI is locked.
function addon:CanChangeAddonFrame(frame)
    if not frame then return false end
    if C_RestrictedActions and C_RestrictedActions.CheckAllowProtectedFunctions then
        local ok, allowed = pcall(C_RestrictedActions.CheckAllowProtectedFunctions, frame, true)
        return ok and allowed == true
    end
    return not (InCombatLockdown() and frame.IsProtected and frame:IsProtected())
end

function addon:GetWhisperRestrictionReason()
    if self.chatRestrictionTransition then return "Chat messaging is currently restricted." end
    local types = Enum and Enum.AddOnRestrictionType
    local states = Enum and Enum.AddOnRestrictionState
    if types and states and types.Chat ~= nil and C_RestrictedActions
        and C_RestrictedActions.GetAddOnRestrictionState then
        local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, types.Chat)
        if not ok or state ~= states.Inactive then return "Chat messaging is currently restricted." end
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, restricted = pcall(C_ChatInfo.InChatMessagingLockdown)
        if not ok or restricted then return "Chat messaging is currently restricted." end
    end
    -- Preserve the user's existing policy for dungeons, raids and PvP.
    if self.IsRestrictedChatModeInstance and self:IsRestrictedChatModeInstance() then
        return "Whisper Manager chat is disabled in this instance. Use default chat."
    end
end

local function MethodReturnsTrueSafe(object, method)
    if not object or not object[method] then return false end
    local ok, result = pcall(object[method], object)
    return ok and result == true
end

-- 12.2.0: tainted code cannot call most APIs on protected Tooltip frames while
-- in combat lockdown. Skip addon tooltips instead of throwing protected errors.
function addon:CanUseGameTooltip()
    if not GameTooltip then return false end
    if MethodReturnsTrueSafe(GameTooltip, "IsForbidden") then return false end
    if InCombatLockdown and InCombatLockdown() then
        if MethodReturnsTrueSafe(GameTooltip, "IsProtected")
            or MethodReturnsTrueSafe(GameTooltip, "IsAnchoringRestricted")
            or MethodReturnsTrueSafe(GameTooltip, "IsAnchoringSecret") then
            return false
        end
    end
    return true
end

function addon:HideAddonTooltip()
    if not GameTooltip or not GameTooltip.Hide then return end
    pcall(GameTooltip.Hide, GameTooltip)
end

-- lines: array of {text, r, g, b, wrap}; the first line uses SetText, the rest AddLine.
function addon:ShowAddonTooltip(owner, anchor, lines)
    if not self:CanUseGameTooltip() then return false end
    local ok = pcall(function()
        GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
        for i = 1, #lines do
            local line = lines[i]
            if type(line) == "string" then line = {line} end
            local text, r, g, b, wrap = line[1], line[2], line[3], line[4], line[5]
            if i == 1 then
                GameTooltip:SetText(text, r or 1, g or 1, b or 1, wrap)
            else
                GameTooltip:AddLine(text, r or 1, g or 1, b or 1, wrap)
            end
        end
        GameTooltip:Show()
    end)
    if not ok then self:HideAddonTooltip() end
    return ok
end

function addon:ShowAddonHyperlinkTooltip(owner, link)
    if self:IsSecretValue(link) or not self:CanUseGameTooltip() then return false end
    local ok = pcall(function()
        GameTooltip:SetOwner(owner, "ANCHOR_CURSOR")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    end)
    if not ok then self:HideAddonTooltip() end
    return ok
end

function addon:CheckRuntimeRestrictions()
    if not self.initialized then return end
    local reason = self:GetWhisperRestrictionReason()
    if reason then
        if self.CancelRestrictedWhispers then self:CancelRestrictedWhispers(reason) end
        if self.CancelDeferredWindowActions then self:CancelDeferredWindowActions() end
    end
    if self.EnforceChatModeRestrictions then self:EnforceChatModeRestrictions(true) end
end
