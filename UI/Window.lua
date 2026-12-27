-- Window lifecycle only. Conversation construction and behavior live in Modules/Chat.lua.
local addon = WhisperManager
addon.deferredWindowActions = {}
addon.deferredWindowActionSerial = 0

function addon:QueueWindowAction(key, action)
    self.deferredWindowActionSerial = self.deferredWindowActionSerial + 1
    self.deferredWindowActions[key] = {action = action, order = self.deferredWindowActionSerial}
end

function addon:CancelWindowAction(key)
    self.deferredWindowActions[key] = nil
end

function addon:CancelDeferredWindowActions()
    -- Cancel only queued window visibility changes. Unrelated refreshes (theme,
    -- unread indicators, history lists) are harmless and should still flush.
    for key in pairs(self.deferredWindowActions) do
        if type(key) == "string" and key:match("^visibility:") then
            self.deferredWindowActions[key] = nil
        end
    end
end

function addon:FlushDeferredWindowActions()
    if type(InCombatLockdown) == "function" then
        local ok, combat = pcall(InCombatLockdown)
        if not ok or not self:IsPlainFalse(combat) then return end
    end
    local pending = {}
    for key, entry in pairs(self.deferredWindowActions) do
        pending[#pending + 1] = {key = key, entry = entry}
    end
    table.sort(pending, function(a, b) return a.entry.order < b.entry.order end)
    for _, item in ipairs(pending) do
        -- Earlier actions may cancel or replace later work in this batch.
        if self.deferredWindowActions[item.key] == item.entry then
            self.deferredWindowActions[item.key] = nil
            local ok, err = pcall(item.entry.action)
            if not ok then self:DebugMessage("Deferred window action failed:", err) end
        end
    end
end

local lifecycle = CreateFrame("Frame")
lifecycle:RegisterEvent("PLAYER_REGEN_ENABLED")
lifecycle:RegisterEvent("PLAYER_REGEN_DISABLED")
lifecycle:RegisterEvent("PLAYER_ENTERING_WORLD")
lifecycle:RegisterEvent("ZONE_CHANGED_NEW_AREA")
lifecycle:RegisterEvent("ADDON_ACTION_BLOCKED")
lifecycle:RegisterEvent("ADDON_ACTION_FORBIDDEN")
if C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState then
    lifecycle:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
end
-- Only available on clients that expose the event; never break loading older clients.
pcall(lifecycle.RegisterEvent, lifecycle, "CHAT_MSG_RESTRICTED")
local function PayloadStateActive(addon, state, stateIsSecret, inactive)
    if stateIsSecret then return true end
    if addon:IsPlainFalse(state) then return false end
    if addon:IsPlainTrue(state) then return true end
    -- Known numeric enum states (Inactive/Activating/Active) compare against
    -- the Inactive value; unknown values are treated as active (fail closed).
    if inactive ~= nil then
        local ok, isInactive = pcall(function() return state == inactive end)
        if ok and isInactive == true then return false end
    end
    return true
end

lifecycle:SetScript("OnEvent", function(_, event, restrictionType, state)
    if not addon.initialized then return end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local blockedAddon, blockedFunction = restrictionType, state
        local ours = false
        if addon:IsSecretValue(blockedAddon) then
            -- Cannot identify the source; fail closed for in-flight chat work.
            ours = true
        elseif type(blockedAddon) == "string" then
            local normalized = blockedAddon:lower()
            ours = blockedAddon == addon._tocName or normalized:find("whisper", 1, true) ~= nil
        end
        if ours then
            local reason = (event == "ADDON_ACTION_BLOCKED"
                and "Whisper Manager action was blocked by the client's protected action restrictions."
                or "Whisper Manager action was forbidden by the client's protected action restrictions.")
            if type(blockedFunction) == "string" and not addon:IsSecretValue(blockedFunction) then
                reason = reason .. " (" .. blockedFunction .. ")"
            end
            if addon.HandleRestrictedChatAction then
                addon:HandleRestrictedChatAction(reason)
            elseif addon.CancelRestrictedWhispers then
                addon:CancelRestrictedWhispers(reason)
            end
        end
        return
    end
    if event == "CHAT_MSG_RESTRICTED" then
        local reason = "Chat messaging was restricted by the client's protected action rules."
        if addon.HandleRestrictedChatAction then
            addon:HandleRestrictedChatAction(reason)
        elseif addon.CancelRestrictedWhispers then
            addon:CancelRestrictedWhispers(reason)
        end
        if addon.CheckRuntimeRestrictions then addon:CheckRuntimeRestrictions() end
        return
    end
    -- This event fires BEFORE enforcement. Honor Activating from its payload;
    -- querying IsAddOnRestrictionActive here would incorrectly report false.
    if event == "ADDON_RESTRICTION_STATE_CHANGED" then
        local types = Enum and Enum.AddOnRestrictionType
        local states = Enum and Enum.AddOnRestrictionState
        if types and states then
            local stateSecret = addon:IsSecretValue(state)
            local typeSecret = addon:IsSecretValue(restrictionType)
            local active = PayloadStateActive(addon, state, stateSecret, states.Inactive)
            addon.restrictionTransitions = addon.restrictionTransitions or {}
            if typeSecret then
                -- Unknown restriction type: conservatively treat as chat.
                addon.chatRestrictionTransition = active
                if active and addon.CancelRestrictedWhispers then
                    addon:CancelRestrictedWhispers("Chat messaging restrictions became active.")
                end
            else
                if restrictionType ~= nil then
                    addon.restrictionTransitions[restrictionType] = active
                end
                local watchedType = restrictionType == types.Chat
                    or restrictionType == types.Encounter
                    or restrictionType == types.ChallengeMode
                    or restrictionType == types.PvPMatch
                if types.Chat ~= nil and restrictionType == types.Chat then
                    addon.chatRestrictionTransition = active
                    if active and addon.CancelRestrictedWhispers then
                        addon:CancelRestrictedWhispers("Chat messaging restrictions became active.")
                    end
                elseif watchedType and addon.CheckRuntimeRestrictions then
                    addon:CheckRuntimeRestrictions()
                end
            end
        end
        -- Re-evaluate after Blizzard has finished the security transition and
        -- reconcile the optimistic payload latch with the live API answer.
        C_Timer.After(0, function()
            local liveTypes = Enum and Enum.AddOnRestrictionType
            local liveStates = Enum and Enum.AddOnRestrictionState
            if liveTypes and liveStates and C_RestrictedActions
                and C_RestrictedActions.GetAddOnRestrictionState then
                local function LiveActive(restrictionType)
                    local ok, liveState = pcall(C_RestrictedActions.GetAddOnRestrictionState, restrictionType)
                    if not ok or addon:IsSecretValue(liveState) or liveStates.Inactive == nil then
                        return nil
                    end
                    return liveState ~= liveStates.Inactive
                end
                if liveTypes.Chat ~= nil then
                    local liveActive = LiveActive(liveTypes.Chat)
                    if liveActive == nil then
                        addon.chatRestrictionTransition = nil
                    else
                        addon.chatRestrictionTransition = liveActive
                    end
                end
                addon.restrictionTransitions = addon.restrictionTransitions or {}
                for _, key in ipairs({"Encounter", "ChallengeMode", "PvPMatch"}) do
                    local restrictionType = liveTypes[key]
                    if restrictionType ~= nil then
                        local liveActive = LiveActive(restrictionType)
                        if liveActive ~= nil then
                            addon.restrictionTransitions[restrictionType] = liveActive
                        end
                    end
                end
            end
            if addon.CheckRuntimeRestrictions then addon:CheckRuntimeRestrictions() end
            addon:FlushDeferredWindowActions()
        end)
        return
    end
    -- PLAYER_REGEN_*, PLAYER_ENTERING_WORLD and ZONE_CHANGED_NEW_AREA all
    -- funnel through one lifecycle path. CheckRuntimeRestrictions notifies on
    -- entering/leaving restricted content (see EnforceChatModeRestrictions).
    if addon.CheckRuntimeRestrictions then addon:CheckRuntimeRestrictions() end
    addon:FlushDeferredWindowActions()
end)
