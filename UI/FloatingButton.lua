-- Floating button UI
_G["WhisperManager"] = _G["WhisperManager"] or {}
local addon = _G["WhisperManager"];

function addon:CreateFloatingButton()
    -- Reuse the existing launcher instead of creating a duplicate named frame.
    if addon.floatingButton then
        if not addon.floatingButton:IsShown() then
            if self:CanChangeAddonFrame(addon.floatingButton) then
                addon.floatingButton:Show()
            else
                self:QueueWindowAction("floating-button-show", function()
                    if addon.floatingButton and not addon.floatingButton:IsShown() then
                        addon.floatingButton:Show()
                    end
                end)
            end
        end
        return addon.floatingButton
    end
    
    local btn = CreateFrame("Button", "WhisperManager_FloatingButton", addon:GetOverlayParent())
    local size = addon:GetSetting("floatingButtonSize") or 64
    btn:SetSize(size, size)
    btn:SetPoint("CENTER", addon:GetOverlayParent(), "CENTER", 0, 0)
    btn:SetFrameStrata("DIALOG")
    btn:SetToplevel(true)
    btn:SetMovable(true)
    btn:EnableMouse(true)
    btn:RegisterForDrag("LeftButton")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    
    -- Background
    btn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-Chat-Up")
    btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight")
    btn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-Chat-Down")
    
    -- Tooltip
    btn:SetScript("OnEnter", function(self)
        local modeLabel = addon.GetDefaultBehaviorLabel and addon:GetDefaultBehaviorLabel() or "Silent OFF | Chat OFF"
        addon:ShowAddonTooltip(self, "ANCHOR_RIGHT", {
            {"WhisperManager", 1, 0.82, 0},
            {"Left Click: Recent Chats", 1, 1, 1},
            {"Right Click: Chat History", 1, 1, 1},
            {"SHIFT+Left Click: Rotate Default Behavior", 0.7, 0.9, 1},
            {"Current: " .. modeLabel, 0.8, 0.8, 0.8},
            {"ALT+Right Click: Settings", 0.7, 0.7, 1},
            {"ALT+Left Click: Move", 0.5, 0.5, 0.5},
        })
    end)
    btn:SetScript("OnLeave", function(self)
        addon:HideAddonTooltip()
    end)
    
    -- Drag to move with ALT held
    btn:SetScript("OnDragStart", function(self)
        if IsAltKeyDown() then
            self:StartMoving()
        end
    end)
    btn:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        addon:EnsureFrameOverlay(self)
        addon:SaveFloatingButtonPosition()
    end)
    
    -- Click handlers
    btn:SetScript("OnClick", function(self, button)
        if IsShiftKeyDown() and button == "LeftButton" then
            if addon.CycleDefaultBehaviorPreset then
                addon:CycleDefaultBehaviorPreset()
            end
            return
        end

        if IsAltKeyDown() and button == "RightButton" then
            addon:ToggleSettingsFrame()
            return
        end

        if IsAltKeyDown() then
            return
        end
        
        if button == "LeftButton" then
            addon:ToggleRecentChatsFrame()
        elseif button == "RightButton" then
            addon:ToggleHistoryFrame()
        end
    end)
    
    btn:SetScript("OnShow", function(self)
        addon:EnsureFrameOverlay(self)
    end)

    addon:EnsureFrameOverlay(btn)
    addon.floatingButton = btn
    addon:LoadFloatingButtonPosition()
    addon:EnsureFrameOverlay(btn)
end

function addon:SaveFloatingButtonPosition()
    if not self.floatingButton then return end
    if not WhisperManager_Config then WhisperManager_Config = {} end
    
    local point, _, relativePoint, xOfs, yOfs = self.floatingButton:GetPoint(1)
    if not point then return end
    WhisperManager_Config.buttonPos = {
        point = point,
        relativePoint = relativePoint or point,
        xOfs = tonumber(xOfs) or 0,
        yOfs = tonumber(yOfs) or 0,
    }
end

function addon:LoadFloatingButtonPosition()
    if not self.floatingButton then return end
    if not WhisperManager_Config or not WhisperManager_Config.buttonPos then return end
    if not self:CanChangeAddonFrame(self.floatingButton) then
        self:QueueWindowAction("floating-button-position", function() self:LoadFloatingButtonPosition() end)
        return
    end
    
    local pos = WhisperManager_Config.buttonPos
    local parent = addon:GetOverlayParent() or self.floatingButton:GetParent()
    self.floatingButton:ClearAllPoints()
    self.floatingButton:SetPoint(pos.point or "CENTER", parent, pos.relativePoint or pos.point or "CENTER",
        tonumber(pos.xOfs) or 0, tonumber(pos.yOfs) or 0)
end

function addon:UpdateFloatingButtonUnreadStatus()
    if not self.floatingButton then return end
    if not self:CanChangeAddonFrame(self.floatingButton) then
        self:QueueWindowAction("unread-status", function() self:UpdateFloatingButtonUnreadStatus() end)
        return
    end
    
    local hasUnread = false
    local unreadCount = 0
    if WhisperManager_RecentChats then
        for key, data in pairs(WhisperManager_RecentChats) do
            if data.isRead == false then
                hasUnread = true
                unreadCount = unreadCount + 1
                -- Don't break, count them for debug
            end
        end
    end
    
    if unreadCount > 0 then
        addon:DebugMessage("UpdateFloatingButtonUnreadStatus: Found " .. unreadCount .. " unread conversations.")
    end
    
    if hasUnread then
        -- Create glow if not exists
        if not self.floatingButton.glow then
            self.floatingButton.glow = self.floatingButton:CreateTexture(nil, "OVERLAY")
            self.floatingButton.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            self.floatingButton.glow:SetBlendMode("ADD")
            self.floatingButton.glow:SetAlpha(0.8)
            self.floatingButton.glow:SetPoint("CENTER", 0, 0)
            local size = self:GetSetting("floatingButtonSize") or 64
            self.floatingButton.glow:SetSize(size * 70 / 64, size * 70 / 64)
            self.floatingButton.glow:SetVertexColor(0, 1, 0) -- Green glow
            
            -- Animation group
            self.floatingButton.glow.animGroup = self.floatingButton.glow:CreateAnimationGroup()
            self.floatingButton.glow.animGroup:SetLooping("REPEAT")
            
            local alpha = self.floatingButton.glow.animGroup:CreateAnimation("Alpha")
            alpha:SetFromAlpha(0.2)
            alpha:SetToAlpha(1.0)
            alpha:SetDuration(0.8)
            alpha:SetSmoothing("IN_OUT")
            alpha:SetOrder(1)
            
            local alpha2 = self.floatingButton.glow.animGroup:CreateAnimation("Alpha")
            alpha2:SetFromAlpha(1.0)
            alpha2:SetToAlpha(0.2)
            alpha2:SetDuration(0.8)
            alpha2:SetSmoothing("IN_OUT")
            alpha2:SetOrder(2)
        end
        
        self.floatingButton.glow:Show()
        if not self.floatingButton.glow.animGroup:IsPlaying() then
            self.floatingButton.glow.animGroup:Play()
        end
    else
        if self.floatingButton.glow then
            self.floatingButton.glow:Hide()
            self.floatingButton.glow.animGroup:Stop()
        end
    end
end

function addon:ApplyFloatingButtonSize()
    local button = self.floatingButton
    if not button then return end
    if not self:CanChangeAddonFrame(button) then
        self:QueueWindowAction("floating-button-size", function() self:ApplyFloatingButtonSize() end)
        return
    end
    local size = math.max(24, math.min(96, tonumber(self:GetSetting("floatingButtonSize")) or 64))
    button:SetSize(size, size)
    if button.glow then button.glow:SetSize(size * 70 / 64, size * 70 / 64) end
end
