local addon = WhisperManager

function addon:IsSecretValue(value)
    if not issecretvalue then return false end
    local ok, result = pcall(function()
        if issecretvalue(value) == true then return "yes" end
        return "no"
    end)
    if not ok then return true end
    return result == "yes"
end

-- Secret booleans cannot safely be compared or used in conditionals. Only an
-- explicit, non-secret true/false is treated as a readable answer. Normalize
-- inside pcall to plain strings so a secret result never escapes to callers.
local function PlainBoolean(value)
    local ok, normalized = pcall(function()
        if issecretvalue and issecretvalue(value) == true then return nil end
        if type(value) ~= "boolean" then return nil end
        if value == true then return "true" end
        if value == false then return "false" end
        return nil
    end)
    if not ok then return nil end
    if normalized == "true" then return true end
    if normalized == "false" then return false end
    return nil
end

function addon:IsPlainTrue(value)
    return PlainBoolean(value) == true
end

function addon:IsPlainFalse(value)
    return PlainBoolean(value) == false
end

local MethodReturnsTrueSafe
local MethodReturnsFalseSafe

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

function addon:GetReadableBNetField(accountInfo, key)
    if not accountInfo or type(key) ~= "string" or self:IsSecretValue(accountInfo) then return nil end
    local ok, value = pcall(function() return accountInfo[key] end)
    if not ok or self:IsSecretValue(value) then return nil end
    return value
end

function addon:GetReadableBNetName(accountInfo, fallback)
    local name = self:GetReadableBNetField(accountInfo, "accountName")
    if IsReadableBNetName(self, name) then return name end
    if IsReadableBNetName(self, fallback) then return fallback end
    local tag = self:GetReadableBNetField(accountInfo, "battleTag")
    return (IsReadableBNetName(self, tag) and tag:match("^([^#]+)")) or "BNet Friend"
end

-- Ask the current client about this object instead of assuming all UI is locked.
function addon:CanChangeAddonFrame(frame)
    if not frame then return false end
    if C_RestrictedActions and C_RestrictedActions.CheckAllowProtectedFunctions then
        local ok, allowed = pcall(C_RestrictedActions.CheckAllowProtectedFunctions, frame, true)
        return ok and self:IsPlainTrue(allowed)
    end
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, combat = pcall(InCombatLockdown)
    if not ok then return false end
    local inCombat = PlainBoolean(combat)
    if inCombat == nil then return false end
    if inCombat == false then return true end
    -- In combat only an explicit, readable IsProtected()==false permits edits.
    return MethodReturnsFalseSafe(frame, "IsProtected")
end

function addon:GetRealmNameSafe()
    local realm
    if type(GetNormalizedRealmName) == "function" then
        local ok, value = pcall(GetNormalizedRealmName)
        if ok and not self:IsSecretValue(value) and type(value) == "string" and value ~= "" then
            realm = value
        end
    end
    if not realm and type(GetRealmName) == "function" then
        local ok, value = pcall(GetRealmName)
        if ok and not self:IsSecretValue(value) and type(value) == "string" and value ~= "" then
            realm = value
        end
    end
    if not realm then return "" end
    return (realm:gsub("%s+", ""))
end

function addon:GetFullPlayerName()
    local name, unitRealm
    if type(UnitName) == "function" then
        local ok, value, realm = pcall(UnitName, "player")
        if ok then
            if not self:IsSecretValue(value) and type(value) == "string" and value ~= "" then
                name = value
            end
            if not self:IsSecretValue(realm) and type(realm) == "string" and realm ~= "" then
                unitRealm = realm
            end
        end
    end
    if not name then return nil end
    local realm = unitRealm or self:GetRealmNameSafe()
    if not realm or realm == "" then return name end
    realm = realm:gsub("%s+", "")
    if realm == "" then return name end
    return name .. "-" .. realm
end

function addon:GetPlayerClassFromGUID(guid)
    if self:IsSecretValue(guid) or type(guid) ~= "string" or guid == ""
        or type(GetPlayerInfoByGUID) ~= "function" then
        return nil
    end
    local ok, _, classToken = pcall(GetPlayerInfoByGUID, guid)
    if not ok or self:IsSecretValue(classToken) or type(classToken) ~= "string"
        or classToken == "" then
        return nil
    end
    return classToken
end

function addon:GetWhisperRestrictionReason()
    local transition = self.chatRestrictionTransition
    if PlainBoolean(transition) == true then
        return "Chat messaging is currently restricted."
    end
    if self:IsSecretValue(transition) then
        return "Chat messaging is currently restricted."
    end
    local types = Enum and Enum.AddOnRestrictionType
    local states = Enum and Enum.AddOnRestrictionState
    if types and states and types.Chat ~= nil and C_RestrictedActions
        and C_RestrictedActions.GetAddOnRestrictionState then
        local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, types.Chat)
        if not ok or self:IsSecretValue(state) or state ~= states.Inactive then
            return "Chat messaging is currently restricted."
        end
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, restricted = pcall(C_ChatInfo.InChatMessagingLockdown)
        if not ok or PlainBoolean(restricted) ~= false then
            return "Chat messaging is currently restricted."
        end
    end
    -- Encounter/ChallengeMode/PvPMatch transitions fire before IsInInstance
    -- reflects the zone change; honor the active latch until reconciled.
    local transitions = self.restrictionTransitions
    local restrictionTypes = Enum and Enum.AddOnRestrictionType
    if transitions and restrictionTypes then
        for _, key in ipairs({"Encounter", "ChallengeMode", "PvPMatch"}) do
            local restrictionType = restrictionTypes[key]
            if restrictionType ~= nil then
                local active = transitions[restrictionType]
                if self:IsSecretValue(active) or PlainBoolean(active) == true then
                    return "Whisper Manager chat is disabled in this instance. Use default chat."
                end
            end
        end
    end
    -- Preserve the user's existing policy for dungeons, raids and PvP.
    if self.IsRestrictedChatModeInstance and self:IsRestrictedChatModeInstance() then
        return "Whisper Manager chat is disabled in this instance. Use default chat."
    end
end

function MethodReturnsTrueSafe(object, method)
    if not object or not object[method] then return false end
    local ok, result = pcall(object[method], object)
    return ok and PlainBoolean(result) == true
end

function MethodReturnsFalseSafe(object, method)
    if not object or not object[method] then return false end
    local ok, result = pcall(object[method], object)
    return ok and PlainBoolean(result) == false
end

-- 12.2.0: tainted code cannot call most APIs on protected Tooltip frames while
-- in combat lockdown. Skip addon tooltips instead of throwing protected errors.
function addon:CanUseGameTooltip()
    if not GameTooltip then return false end
    if MethodReturnsTrueSafe(GameTooltip, "IsForbidden") then return false end
    if type(InCombatLockdown) == "function" then
        local ok, inCombat = pcall(InCombatLockdown)
        local combat
        if ok then combat = PlainBoolean(inCombat) end
        -- If combat state cannot be read, assume the tooltip must not be touched.
        if combat == nil then return false end
        if combat then
            if MethodReturnsTrueSafe(GameTooltip, "IsProtected")
                or MethodReturnsTrueSafe(GameTooltip, "IsAnchoringRestricted")
                or MethodReturnsTrueSafe(GameTooltip, "IsAnchoringSecret") then
                return false
            end
        end
    end
    return true
end

function addon:HideAddonTooltip()
    if not GameTooltip or not GameTooltip.Hide or not self:CanUseGameTooltip() then return end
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

function addon:CheckRuntimeRestrictions(silent)
    if not self.initialized then return end
    local reason = self:GetWhisperRestrictionReason()
    if reason then
        if self.CancelRestrictedWhispers then self:CancelRestrictedWhispers(reason) end
        if self.CancelDeferredWindowActions then self:CancelDeferredWindowActions() end
    else
        self.__wmSecretWhisperNoticeShown = false
    end
    if self.EnforceChatModeRestrictions then
        self:EnforceChatModeRestrictions(silent == true)
    end
    if self.RefreshRecentChatsRestrictionStatus then
        self:RefreshRecentChatsRestrictionStatus()
    end
end
