local ADDON_NAME, SpellStyler = ...
SpellStyler.IconSettingsRenderer = SpellStyler.IconSettingsRenderer or {}
local IconSettingsRenderer = SpellStyler.IconSettingsRenderer
local State = SpellStyler.State

local settingsScrollChild  -- Reference to the scroll child so we can update its height
local selectedIconHeader
local settingsMenuIconList = {}
local _lastSelectedIcon = nil  -- { uniqueID, trackerType } persists across menu open/close
-- Persisted expand/collapse state for individual Special Visibility Condition entries
-- keyed by tostring(uniqueID), value is a table { [conditionIndex] = "collapsed"/nil }
local _conditionEntryStates = {}

-- Direct position-shifter functions, set each render pass from RenderConfigControlsForSpecificIcon
local _shiftIconPosition = nil  -- function(axis, delta)
local _shiftBarPosition  = nil  -- function(axis, delta)
IconSettingsRenderer.keyboardFrame = nil

-- References to position input fields so arrow keys can update them
local _iconPositionInputs = { x = nil, y = nil }
local _barPositionInputs = { x = nil, y = nil }
local _iconSizeInputs = { width = nil, height = nil }
local _iconSizeInputsByTracker = {}
local _selectedSpellVariations = {}
local _selectedSoundSpellIDs = {}

local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, child in pairs(value) do
        copy[DeepCopy(key)] = DeepCopy(child)
    end
    return copy
end

-- Callback for when frames are clicked in layout mode
local onFrameClickCallback = nil

local function GetCurrentSpellDisplay(trackerConfig)
    local baseSpellID = trackerConfig and trackerConfig.baseSpellID
    local currentSpellID = baseSpellID and C_Spell.GetOverrideSpell(baseSpellID) or baseSpellID
    local spellInfo = currentSpellID and C_Spell.GetSpellInfo(currentSpellID)
    return (spellInfo and spellInfo.name) or (trackerConfig and trackerConfig.name),
        (spellInfo and spellInfo.iconID) or (trackerConfig and trackerConfig.defaultIconTexturePath)
end

function IconSettingsRenderer:RenderSoundSection(container, lastControl, uniqueID, trackerType, rerender, config)
    local trackerConfig = State:GetSpecificTrackerValue(uniqueID, trackerType)
    local associatedSpellIDs = trackerConfig and trackerConfig.associatedSpellIDs or {}
    local isItem = trackerType == "items" or (trackerConfig and trackerConfig.isItem)
    local soundSpellIDs = {}
    if isItem then
        local itemSpellID = config.getValue(uniqueID, "baseSpellID")
        if itemSpellID then
            soundSpellIDs[1] = tonumber(itemSpellID) or itemSpellID
        end
    else
        for spellID in pairs(associatedSpellIDs) do
            soundSpellIDs[#soundSpellIDs + 1] = tonumber(spellID) or spellID
        end
    end
    if #soundSpellIDs == 0 then
        local baseSpellID = config.getValue(uniqueID, "baseSpellID")
        if baseSpellID then soundSpellIDs[1] = tonumber(baseSpellID) or baseSpellID end
    end
    table.sort(soundSpellIDs, function(left, right) return tostring(left) < tostring(right) end)

    local soundSelectionKey = tostring(trackerType) .. ":" .. tostring(uniqueID)
    local selectedSpellID = _selectedSoundSpellIDs[soundSelectionKey] or soundSpellIDs[1]
    if not _selectedSoundSpellIDs[soundSelectionKey] then
        local currentSpellID = config.getValue(uniqueID, "baseSpellID")
            and C_Spell.GetOverrideSpell(config.getValue(uniqueID, "baseSpellID"), GetSpecialization(), true)
        if currentSpellID then
            currentSpellID = tonumber(currentSpellID) or currentSpellID
            for _, spellID in ipairs(soundSpellIDs) do
                if tostring(spellID) == tostring(currentSpellID) then
                    selectedSpellID = spellID
                    break
                end
            end
        end
    end

    local function SoundPath(key)
        return "sound." .. tostring(selectedSpellID) .. "." .. key
    end

    local soundConfig = config.getValue(uniqueID, "sound." .. tostring(selectedSpellID)) or {}
    local currentAnchor = lastControl

    local function AddRow(labelText, height)
        local row = CreateFrame("Frame", nil, container)
        row:SetSize(290, height or 30)
        row:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -5)
        local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("LEFT")
        label:SetText(labelText)
        label:SetTextColor(0.8, 0.8, 0.8)
        currentAnchor = row
        return row
    end

    if not isItem then
        local associatedRow = AddRow("Configure sounds for:")
        local associatedDropdown = CreateFrame("Frame", nil, associatedRow, "UIDropDownMenuTemplate")
        associatedDropdown:SetPoint("RIGHT", 18, -2)
        UIDropDownMenu_SetWidth(associatedDropdown, 135)
        UIDropDownMenu_Initialize(associatedDropdown, function(self, level)
            for _, spellID in ipairs(soundSpellIDs) do
                local info = UIDropDownMenu_CreateInfo()
                local spellInfo = C_Spell.GetSpellInfo(spellID)
                info.text = (spellInfo and spellInfo.name or tostring(spellID))
                    .. " (" .. tostring(spellID) .. ")"
                info.value = spellID
                info.checked = tostring(selectedSpellID) == tostring(spellID)
                info.func = function()
                    selectedSpellID = spellID
                    _selectedSoundSpellIDs[soundSelectionKey] = spellID
                    rerender()
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        local selectedInfo = C_Spell.GetSpellInfo(selectedSpellID)
        UIDropDownMenu_SetText(
            associatedDropdown,
            (selectedInfo and selectedInfo.name or tostring(selectedSpellID))
                .. " (" .. tostring(selectedSpellID) .. ")"
        )
    end

    local pathRow = AddRow("Custom Sound Path:")
    local pathInput = CreateFrame("EditBox", nil, pathRow, "InputBoxTemplate")
    pathInput:SetSize(165, 20)
    pathInput:SetPoint("RIGHT")
    pathInput:SetAutoFocus(false)
    pathInput:SetMaxLetters(1000)
    pathInput:SetText(tostring(soundConfig.targetSoundPath or ""))
    local function CommitPath(self)
        config.setValue(uniqueID, SoundPath("targetSoundPath"), self:GetText())
        SpellStyler.State:AddCustomSound(self:GetText())
    end
    pathInput:SetScript("OnEnterPressed", function(self) self:ClearFocus(); CommitPath(self) end)
    pathInput:SetScript("OnEditFocusLost", CommitPath)

    local chooseRow = AddRow(" ")
    local chooseButton = CreateFrame("Button", nil, chooseRow, "UIPanelButtonTemplate")
    chooseButton:SetSize(185, 22)
    chooseButton:SetPoint("RIGHT")
    chooseButton:SetText("Choose pre-existing sound")
    chooseButton:SetScript("OnClick", function()
        SpellStyler.SoundPreviewRenderer:Show(function(soundPath)
            config.setValue(uniqueID, SoundPath("targetSoundPath"), soundPath)
            if type(soundPath) == "string" then
                SpellStyler.State:AddCustomSound(soundPath)
            end
            rerender()
        end)
    end)

    local channelRow = AddRow("Channel:")
    local channelDropdown = CreateFrame("Frame", nil, channelRow, "UIDropDownMenuTemplate")
    channelDropdown:SetPoint("RIGHT", 18, -2)
    UIDropDownMenu_SetWidth(channelDropdown, 135)
    local channels = { "Master", "SFX", "Music", "Ambience", "Dialog" }
    UIDropDownMenu_Initialize(channelDropdown, function(self, level)
        for _, channel in ipairs(channels) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = channel
            info.value = channel
            info.checked = soundConfig.channel == channel
            info.func = function()
                config.setValue(uniqueID, SoundPath("channel"), channel)
                soundConfig.channel = channel
                UIDropDownMenu_SetText(channelDropdown, channel)
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    UIDropDownMenu_SetText(channelDropdown, soundConfig.channel or "Master")

    local triggerRow = AddRow("Trigger:")
    local triggerDropdown = CreateFrame("Frame", nil, triggerRow, "UIDropDownMenuTemplate")
    triggerDropdown:SetPoint("RIGHT", 18, -2)
    UIDropDownMenu_SetWidth(triggerDropdown, 135)
    local triggers = {
        { label = "On Cast", value = "onCast" },
        { label = "On Charge Gain/Cooldown Complete", value = "onChargeGain" },
    }
    UIDropDownMenu_Initialize(triggerDropdown, function(self, level)
        for _, trigger in ipairs(triggers) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = trigger.label
            info.value = trigger.value
            info.checked = soundConfig.trigger == trigger.value
            info.func = function()
                config.setValue(uniqueID, SoundPath("trigger"), trigger.value)
                soundConfig.trigger = trigger.value
                UIDropDownMenu_SetText(triggerDropdown, trigger.label)
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    local triggerLabel = soundConfig.trigger == "onChargeGain" and triggers[2].label or triggers[1].label
    UIDropDownMenu_SetText(triggerDropdown, triggerLabel)

    local delayRow = AddRow("Delay after trigger:")
    local delayInput = CreateFrame("EditBox", nil, delayRow, "InputBoxTemplate")
    delayInput:SetSize(80, 20)
    delayInput:SetPoint("RIGHT")
    delayInput:SetAutoFocus(false)
    delayInput:SetNumeric(true)
    delayInput:SetText(tostring(soundConfig.delay or 0))
    local function CommitDelay(self)
        config.setValue(uniqueID, SoundPath("delay"), math.max(0, tonumber(self:GetText()) or 0))
    end
    delayInput:SetScript("OnEnterPressed", function(self) self:ClearFocus(); CommitDelay(self) end)
    delayInput:SetScript("OnEditFocusLost", CommitDelay)

    local muteRow = AddRow("Mute spell:")
    local muteButton = CreateFrame("Button", nil, muteRow, "UIPanelButtonTemplate")
    muteButton:SetSize(100, 22)
    muteButton:SetPoint("RIGHT")
    muteButton:SetText("Mute spell")
    muteButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Add all sounds associated to this spell to the mute list below")
        GameTooltip:Show()
    end)
    muteButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    muteButton:SetScript("OnClick", function()
        local values = config.getValue(uniqueID, "sound.manuallyMutedSounds")
        if type(values) ~= "table" then values = {} end
        local existing = {}
        for _, value in ipairs(values) do
            existing[tostring(value)] = true
        end
        local sounds = SpellStyler.SpellSoundMap[tonumber(selectedSpellID) or selectedSpellID]
        if type(sounds) ~= "table" then sounds = { sounds } end
        local added = false
        for _, soundID in ipairs(sounds) do
            local soundKey = soundID and tostring(soundID)
            if soundKey and not existing[soundKey]
                and not State:IsSoundManuallyMutedElsewhere(uniqueID, trackerType, soundKey)
            then
                table.insert(values, soundKey)
                existing[soundKey] = true
                added = true
            end
        end
        if added then
            config.setValue(uniqueID, "sound.manuallyMutedSounds", values)
            rerender()
        end
    end)

    local additionalRow = AddRow("Additional spell sounds to mute:", 30)
    local muteInput = CreateFrame("EditBox", nil, additionalRow, "InputBoxTemplate")
    muteInput:SetSize(100, 20)
    muteInput:SetPoint("RIGHT")
    muteInput:SetAutoFocus(false)
    muteInput:SetMaxLetters(1000)
    muteInput:SetScript("OnEnterPressed", function(self)
        local values = config.getValue(uniqueID, "sound.manuallyMutedSounds")
        if type(values) ~= "table" then values = {} end
        local existing = {}
        for _, value in ipairs(values) do
            existing[tostring(value)] = true
        end

        local added = false
        local text = string.gsub(self:GetText(), ",", " ")
        for token in string.gmatch(text, "%S+") do
            local soundID = token:match("^%d+$") and token
            if soundID and not existing[soundID]
                and not State:IsSoundManuallyMutedElsewhere(uniqueID, trackerType, soundID)
            then
                table.insert(values, soundID)
                existing[soundID] = true
                added = true
            end
        end
        if added then
            config.setValue(uniqueID, "sound.manuallyMutedSounds", values)
            rerender()
        end
        self:SetText("")
    end)
    currentAnchor = additionalRow
    local manuallyMutedSounds = config.getValue(uniqueID, "sound.manuallyMutedSounds")
    if type(manuallyMutedSounds) ~= "table" then manuallyMutedSounds = {} end
    if #manuallyMutedSounds > 0 then
        local muteNote = CreateFrame("Frame", nil, container)
        muteNote:SetSize(290, 18)
        muteNote:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -2)
        local muteNoteText = muteNote:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        muteNoteText:SetPoint("LEFT")
        muteNoteText:SetText("Click play to check what sound is muted")
        muteNoteText:SetTextColor(0.7, 0.7, 0.7)
        currentAnchor = muteNote

        local divider = container:CreateTexture(nil, "ARTWORK")
        divider:SetSize(290, 1)
        divider:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -2)
        divider:SetColorTexture(0.4, 0.4, 0.4, 1)
        currentAnchor = divider
    end
    local mutedListScroll
    local mutedListChild
    local mutedListY = 0
    local mutedListWidth = 290
    if #manuallyMutedSounds > 5 then
        mutedListScroll = CreateFrame("ScrollFrame", nil, container, "UIPanelScrollFrameTemplate")
        mutedListScroll:SetSize(290, 110)
        mutedListScroll:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -2)
        for _, scrollChild in ipairs({ mutedListScroll:GetChildren() }) do
            scrollChild:Hide()
            scrollChild:SetAlpha(0)
        end
        mutedListScroll:EnableMouseWheel(true)
        mutedListScroll:SetScript("OnMouseWheel", function(frame, delta)
            frame:SetVerticalScroll(math.max(0, math.min(
                frame:GetVerticalScrollRange(),
                frame:GetVerticalScroll() - delta * 30
            )))
        end)
        mutedListChild = CreateFrame("Frame", nil, mutedListScroll)
        mutedListChild:SetSize(mutedListWidth, 1)
        mutedListScroll:SetScrollChild(mutedListChild)
        currentAnchor = mutedListScroll
    end
    for _, soundID in ipairs(manuallyMutedSounds) do
        local valueRow = CreateFrame("Frame", nil, mutedListChild or container)
        valueRow:SetSize(mutedListWidth, 22)
        if mutedListScroll then
            valueRow:SetPoint("TOPLEFT", 0, -mutedListY)
        else
            valueRow:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -2)
        end
        local valueLabel = valueRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        valueLabel:SetPoint("TOPLEFT")
        valueLabel:SetSize(mutedListWidth - 70, 22)
        local fileName = SpellStyler.SpellSoundFileNames
            and SpellStyler.SpellSoundFileNames[tonumber(soundID)]
            or ("unknown filename (" .. tostring(soundID) .. ")")
        local displayName = tostring(fileName):match("([^\\/]*)$") or tostring(fileName)
        displayName = displayName:gsub("%.[^%.]+$", "")
        valueLabel:SetText(displayName)
        valueLabel:SetJustifyH("LEFT")
        valueLabel:SetWordWrap(true)
        local rowHeight = math.max(22, valueLabel:GetStringHeight() + 2)
        valueRow:SetHeight(rowHeight)
        valueLabel:SetHeight(rowHeight)
        valueLabel:SetTextColor(0.7, 0.7, 0.7)
        local play = CreateFrame("Button", nil, valueRow, "UIPanelButtonTemplate")
        play:SetSize(42, 18)
        play:SetPoint("RIGHT", -22, 0)
        play:SetText("Play")
        local isHeld = false
        local function Remute()
            if not isHeld then return end
            isHeld = false
            if SpellStyler.SoundManager then
                SpellStyler.SoundManager:MuteSounds({ [soundID] = true })
            else
                MuteSoundFile(soundID)
            end
        end
        play:SetScript("OnMouseDown", function()
            if isHeld then return end
            isHeld = true
            if SpellStyler.SoundManager then
                SpellStyler.SoundManager:UnmuteSounds({ [soundID] = true })
            else
                UnmuteSoundFile(soundID)
            end
            pcall(PlaySoundFile, soundID, "Master")
        end)
        play:SetScript("OnMouseUp", Remute)
        play:SetScript("OnHide", Remute)

        local remove = CreateFrame("Button", nil, valueRow)
        remove:SetSize(18, 18)
        remove:SetPoint("RIGHT")
        remove:SetText("X")
        remove:SetNormalFontObject("GameFontNormalSmall")
        remove:SetScript("OnClick", function()
            local values = {}
            local currentValues = config.getValue(uniqueID, "sound.manuallyMutedSounds")
            if type(currentValues) ~= "table" then currentValues = {} end
            for _, value in ipairs(currentValues) do
                if value ~= soundID then table.insert(values, value) end
            end
            if SpellStyler.SoundManager then
                SpellStyler.SoundManager:UnmuteSounds({ [soundID] = true })
            end
            config.setValue(uniqueID, "sound.manuallyMutedSounds", values)
            rerender()
        end)
        if mutedListScroll then
            mutedListY = mutedListY + rowHeight + 2
        else
            currentAnchor = valueRow
        end
    end
    if mutedListScroll then
        mutedListChild:SetHeight(math.max(mutedListY, 1))
    end
    return currentAnchor
end

local function GetTrackerInputKey(trackerKey, trackerType)
    return tostring(trackerType) .. ":" .. tostring(trackerKey)
end

local function GetSortedAssociatedSpellIDs(trackerConfig)
    local spellIDs = {}
    for spellID in pairs(State:GetAssociatedSpellIDs(trackerConfig)) do
        table.insert(spellIDs, spellID)
    end
    local baseSpellID = trackerConfig and (tonumber(trackerConfig.baseSpellID) or trackerConfig.baseSpellID)
    table.sort(spellIDs, function(left, right)
        if left == baseSpellID then return right ~= baseSpellID end
        if right == baseSpellID then return false end
        if type(left) == "number" and type(right) == "number" then return left < right end
        return tostring(left) < tostring(right)
    end)
    return spellIDs
end

local function RefreshTrackerVisuals(trackerKey, trackerType)
    if trackerType == "buffs" then
        local buffManager = SpellStyler.BuffManager
        local containerData = buffManager and buffManager.buffContainers[trackerKey]
        local trackerConfig = State:GetSpecificTrackerValue(trackerKey, trackerType)
        if containerData and trackerConfig then
            buffManager:UpdateAura(containerData, trackerConfig)
        end
        return
    end

    if SpellStyler.FrameTrackerManager then
        SpellStyler.FrameTrackerManager.frameController.ApplyStaticFrameProperties(trackerKey, trackerType)
    end
end

function IconSettingsRenderer:SetConsistentScrollingBehavior(scrollFrame)
    scrollFrame:SetScript("OnMouseWheel", function(self, delta)
        local current = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        
        local scrollAmount = self:GetHeight() * 0.025
        
        self:SetVerticalScroll(math.max(0, math.min(maxScroll, current - (delta * scrollAmount))))
    end)
end


local function EnsureKeyboardFrame()
    if IconSettingsRenderer.keyboardFrame then return end
    IconSettingsRenderer.keyboardFrame = CreateFrame("Frame", "SpellStylerArrowKeyCapture", UIParent)
    IconSettingsRenderer.keyboardFrame:SetSize(1, 1)
    IconSettingsRenderer.keyboardFrame:SetPoint("CENTER")
    IconSettingsRenderer.keyboardFrame:EnableKeyboard(false)
    IconSettingsRenderer.keyboardFrame:SetScript("OnKeyDown", function(self, key)
        if key ~= "UP" and key ~= "DOWN" and key ~= "LEFT" and key ~= "RIGHT" then
            self:SetPropagateKeyboardInput(true)
            return
        end
        self:SetPropagateKeyboardInput(false)
        local fn = IsShiftKeyDown() and _shiftBarPosition or _shiftIconPosition
        if not fn then return end
        if key == "UP"    then fn("y",  1)
        elseif key == "DOWN"  then fn("y", -1)
        elseif key == "LEFT"  then fn("x", -1)
        elseif key == "RIGHT" then fn("x",  1)
        end
    end)
end

-- Called each time the settings menu is shown so keyboard stays active
-- across close/reopen without needing a full re-render.
function IconSettingsRenderer:ReactivateKeyboard()
    if _lastSelectedIcon and self.keyboardFrame then
        self.keyboardFrame:EnableKeyboard(true)
    end
end

-- Programmatically select an icon by trackerKey/trackerType.
-- Scrolls the icon column to make the button visible, opens its config panel,
-- and enables arrow-key position shifting for it.
function IconSettingsRenderer:SelectIcon(uniqueID, trackerType)
    if SpellStyler.SoundPreviewRenderer then
        SpellStyler.SoundPreviewRenderer:Hide()
    end
    -- Update selection state and render the config panel
    _lastSelectedIcon = { trackerKey = uniqueID, trackerType = trackerType }
    self:RenderConfigControlsForSpecificIcon({ 
        trackerKey = uniqueID, 
        trackerType = trackerType,
        onHeightUpdated = function(newHeight)
            if settingsScrollChild then
                settingsScrollChild:SetHeight(math.max(newHeight, 600))
            end
        end
    })

    -- Briefly highlight the frame in the game world so the user can locate it
    self:BrieflyHighlightFrame(uniqueID, trackerType)
end

-- ============================================================================
-- INPUT FACTORY METHODS
-- ============================================================================

local function CreateIconButton(parent, iconPath, spellName, trackerKey, trackerType, size, devNotes, itemID)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size or 40, size or 40)
	local tex = btn:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints(btn)
	tex:SetTexture(iconPath)
	btn.trackerType = trackerType
	btn.trackerKey = trackerKey
	btn.texture = tex
	if trackerType == "items" then
		local config = State:GetSpecificTrackerValue(trackerKey, trackerType)
		tex:SetTexture(SpellStyler.State.items.GetOwnedItemIcon(itemID, config and config.associatedItemQualities, iconPath))
		SpellStyler.FrameTrackerManager.utils.ApplyItemQualityOverlay(
            itemID,
            btn,
            config and config.associatedItemQualities,
            config and config.shouldShowQualityEmblem
        )
	end
	-- Glow border shown when a section header is dragged over this button
	local glowBorder = CreateFrame("Frame", nil, btn, "BackdropTemplate")
	glowBorder:SetPoint("TOPLEFT", btn, "TOPLEFT", -3, 3)
	glowBorder:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 3, -3)
	glowBorder:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
	glowBorder:SetBackdropBorderColor(1, 0.8, 0, 1)
	glowBorder:Hide()
	btn.glowBorder = glowBorder
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText((spellName or ("ID: "..tostring(trackerKey))) .. " - " .. (trackerType or "?"), 1, 1, 1)
		GameTooltip:AddLine("ID: "..tostring(trackerKey), 0.7, 0.7, 0.7)
		local keyInfo = C_Spell.GetSpellInfo(trackerKey)
        local keyName = keyInfo and keyInfo.name or nil
        GameTooltip:AddLine("State Key: " .. trackerKey .. (keyName and (" - " .. keyName) or ""), 0.8, 0.8, 0.8, true)
		-- Add devNotes if they exist
		if devNotes and type(devNotes) == "table" and #devNotes > 0 then
			GameTooltip:AddLine(" ", 1, 1, 1)
			GameTooltip:AddLine("Errors:", 1, 0.2, 0.2)
			for _, note in ipairs(devNotes) do
				GameTooltip:AddLine(note, 1, 0.5, 0.5, true)
			end
		end
		
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return btn
end
-- Creates: Label + Text Input (EditBox) inside a 290px row frame
-- Returns: row frame (for anchoring next control)
local function CreateTextInput(parent, config, anchor)
    config = config or {}

    -- Row container Ã¢â‚¬â€ anchors where the old label did, returned for chaining
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(290, 30)
    row:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or -1)

    local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(config.label)
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")

    local input = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    input:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    input:SetSize(config.width or 80, 18)
    input:SetAutoFocus(false)
    input:SetMaxLetters(config.maxLetters or 1000)

    input:SetText(tostring(config:getValue()))

    if config.tooltip then
        input:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText((config.tooltip), 1, 1, 1)
            GameTooltip:Show()
        end)
        input:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    config.min = config.min or (config.allowNegative and -5000 or 0)
    config.max = config.max or 5000
    input:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local value = config.numeric and tonumber(self:GetText()) or self:GetText()
        if config.numeric then
            if not value then
                value = config.min or 0
            end
            value = math.max(config.min, math.min(config.max, value))
            self:SetText(tostring(value))
        end
        config:setValue(value)
    end)
    input:SetScript("OnEditFocusLost", function(self)
        local value = config.numeric and tonumber(self:GetText()) or self:GetText()
        if config.numeric then
            if not value then
                value = config.min or 0
            end
            value = math.max(config.min, math.min(config.max, value))
            self:SetText(tostring(value))
        end
        config:setValue(value)
    end)

    return row, input
end

-- Creates: Label + Dropdown inside a 290px row frame
-- Returns: row frame (for anchoring next control)
function IconSettingsRenderer:CreateDropdown(parent, config, anchor)
    config = config or {}

    -- Row container Ã¢â‚¬â€ anchors where the old label did, returned for chaining
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(290, 30)
    row:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or -1)

    local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(config.label)
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")

    local dropdown = CreateFrame("Frame", nil, row, "UIDropDownMenuTemplate")
    dropdown:SetPoint("RIGHT", row, "RIGHT", 18, 0)
    UIDropDownMenu_SetWidth(dropdown, config.width or 140)

    -- Check if this is a font dropdown and if global override is enabled
    local isFontDropdown = config.label and config.label:match("Font:")
    local isGlobalOverride = false
    if isFontDropdown and State and State.GetGlobalSettings then
        local gs = State:GetGlobalSettings()
        isGlobalOverride = gs and gs.fontSettings and gs.fontSettings.overrideAllFonts or false
    end

    UIDropDownMenu_Initialize(dropdown, function(self, level)
        local LSM = isFontDropdown and LibStub and LibStub("LibSharedMedia-3.0", true) or nil
        for _, opt in ipairs(config.options) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = opt.label
            info.value = opt.value
            info.func = function()
                config:setValue(opt.value)
                UIDropDownMenu_SetText(dropdown, opt.label)
            end
            info.checked = (config:getValue() == opt.value)
            
            -- Apply font preview if this is a font dropdown and not "Use Global Default"
            if isFontDropdown and LSM and opt.value ~= "default" then
                local fontPath = LSM:Fetch("font", opt.value)
                if fontPath then
                    -- Create a custom font string for this option
                    local customFont = CreateFont("SpellStyler_FontPreview_" .. opt.value:gsub("[^%w]", ""))
                    customFont:SetFont(fontPath, 12, "OUTLINE")
                    info.fontObject = customFont
                end
            end
            
            UIDropDownMenu_AddButton(info, level)
        end
    end)

    -- Set initial text from current value
    local currentValue = config:getValue()
    if isGlobalOverride then
        -- Force display "Use Global Default" when global override is active
        UIDropDownMenu_SetText(dropdown, "Use Global Default")
        UIDropDownMenu_DisableDropDown(dropdown)
    else
        for _, opt in ipairs(config.options) do
            if opt.value == currentValue then
                UIDropDownMenu_SetText(dropdown, opt.label)
                break
            end
        end
    end
    
    -- Add tooltip if global override is active
    if isGlobalOverride then
        dropdown:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Font Override Active", 1, 1, 1)
            GameTooltip:AddLine("Font settings are currently overwritten with the global values from the utility tab", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        dropdown:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end

    return row, dropdown
end

-- Creates: Label + Color Picker Button inside a 290px row frame
-- Returns: row frame (for anchoring next control)
local function CreateColorPicker(parent, config, anchor)
    config = config or {}

    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(290, 30)
    row:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or -1)

    local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(config.label)
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")

    local btn = CreateFrame("Button", nil, row, "BackdropTemplate")
    btn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    btn:SetSize(24, 16)
    btn:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
    local color = config:getValue()
    btn:SetBackdropColor(color.r, color.g, color.b, color.a or 1)
    btn:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

    btn:SetScript("OnClick", function()
        local currentColor = config:getValue()
        local r, g, b, a = currentColor.r or 1, currentColor.g or 1, currentColor.b or 1, currentColor.a or 1

        local info = {
            swatchFunc = function()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                local na = ColorPickerFrame:GetColorAlpha() or 1
                btn:SetBackdropColor(nr, ng, nb, na)
                config:setValue({r = nr, g = ng, b = nb, a = na})
            end,
            opacityFunc = function()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                local na = ColorPickerFrame:GetColorAlpha() or 1
                btn:SetBackdropColor(nr, ng, nb, na)
                config:setValue({r = nr, g = ng, b = nb, a = na})
            end or nil,
            cancelFunc = function(prev)
                btn:SetBackdropColor(prev.r, prev.g, prev.b, prev.a or 1)
                config:setValue({r = prev.r, g = prev.g, b = prev.b, a = prev.a or 1})
            end,
            hasOpacity = 1,
            opacity = a,
            r = r,
            g = g,
            b = b,
        }
        ColorPickerFrame:SetupColorPickerAndShow(info)
    end)

    return row, btn
end

-- Creates: Checkbox + Label
-- Returns: checkbox frame (for anchoring next control)
local function CreateCheckbox(parent, config, anchor)
    config = config or {}
    
    local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    checkbox:SetSize(24, 24)
    checkbox:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or -5)
    
    checkbox:SetChecked(config:getValue())
    
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", checkbox, "RIGHT", 2, 0)
    label:SetText(config.label)
    label:SetTextColor(0.8, 0.8, 0.8)
    
    if config.setValue then
        checkbox:SetScript("OnClick", function(self)
            config:setValue(self:GetChecked())
        end)
    end

    if config.tooltip then
        local function showTooltip(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(config.label, 1, 1, 1, 1, true)
            GameTooltip:AddLine(config.tooltip, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
        local function hideTooltip() GameTooltip:Hide() end
        checkbox:SetScript("OnEnter", showTooltip)
        checkbox:SetScript("OnLeave", hideTooltip)
        label:SetScript("OnEnter", showTooltip)
        label:SetScript("OnLeave", hideTooltip)
    end
    
    return checkbox, label
end

-- Creates: Position input fields (X and Y) with arrow-key support
-- Returns: container frame (for anchoring next control) and input references
local function CreatePositionInputs(parent, config, anchor, isBarPosition)
    config = config or {}
    
    -- Container frame (increased height to account for hint text below)
    local container = CreateFrame("Frame", nil, parent)
    container:SetSize(290, 65)
    container:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or 0)
    
    -- Main label - vertically centered, left-aligned
    local label = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(config.label or "Position:")
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", container, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")
    
    -- Input row - positioned on the right side
    local inputRow = CreateFrame("Frame", nil, container)
    inputRow:SetSize(290, 20)
    inputRow:SetPoint("RIGHT", container, "RIGHT", 0, 0)
    
    -- Y input (rightmost)
    local yInput = CreateFrame("EditBox", nil, inputRow, "InputBoxTemplate")
    yInput:SetPoint("RIGHT", inputRow, "RIGHT", 0, 0)
    yInput:SetSize(50, 18)
    yInput:SetAutoFocus(false)
    yInput:SetNumeric(false)
    yInput:SetMaxLetters(6)
    
    -- Y label
    local yLabel = inputRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    yLabel:SetText("Y:")
    yLabel:SetTextColor(0.7, 0.7, 0.7)
    yLabel:SetPoint("RIGHT", yInput, "LEFT", -3, 0)
    
    -- X input (to the left of Y label)
    local xInput = CreateFrame("EditBox", nil, inputRow, "InputBoxTemplate")
    xInput:SetPoint("RIGHT", yLabel, "LEFT", -8, 0)
    xInput:SetSize(50, 18)
    xInput:SetAutoFocus(false)
    xInput:SetNumeric(false)
    xInput:SetMaxLetters(6)
    
    -- X label
    local xLabel = inputRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    xLabel:SetText("X:")
    xLabel:SetTextColor(0.7, 0.7, 0.7)
    xLabel:SetPoint("RIGHT", xInput, "LEFT", -3, 0)
    
    -- Hint text (positioned below the inputs)
    local hint = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetText(config.hintText)
    hint:SetTextColor(0.8, 0.8, 0.8)
    hint:SetPoint("TOPRIGHT", inputRow, "BOTTOMRIGHT", 0, -2)
    hint:SetJustifyH("RIGHT")
    
    -- Set initial values from config
    xInput:SetText(tostring(config.getX and config:getX() or 0))
    yInput:SetText(tostring(config.getY and config:getY() or 0))
    
    -- Handle X input changes
    local function updateX()
        local value = tonumber(xInput:GetText())
        if not value then value = 0 end
        value = math.max(-5000, math.min(5000, value))
        xInput:SetText(tostring(value))
        if config.setX then config:setX(value) end
    end
    
    xInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        updateX()
    end)
    xInput:SetScript("OnEditFocusLost", updateX)
    
    -- Handle Y input changes
    local function updateY()
        local value = tonumber(yInput:GetText())
        if not value then value = 0 end
        value = math.max(-5000, math.min(5000, value))
        yInput:SetText(tostring(value))
        if config.setY then config:setY(value) end
    end
    
    yInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        updateY()
    end)
    yInput:SetScript("OnEditFocusLost", updateY)
    
    -- Store references for arrow key updates
    if isBarPosition then
        _barPositionInputs.x = xInput
        _barPositionInputs.y = yInput
    else
        _iconPositionInputs.x = xInput
        _iconPositionInputs.y = yInput
    end
    
    return container, { x = xInput, y = yInput }
end

-- Creates: Button with state (no label)
-- Returns: button frame (for anchoring next control)
local function CreateButton(parent, config, anchor)
    config = config or {}
    
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or -25)
    btn:SetSize(config.width or 120, config.height or 24)
    btn:SetText(config.buttonText or "Button")
    
    if config.onClick then
        btn:SetScript("OnClick", function(self)
            config.onClick(self, btn)
        end)
    end
    
    -- Store button reference for state updates
    if config.onStateGet then
        btn.getState = config.onStateGet
    end
    
    return btn
end

-- Creates: Label + Value Label (read-only)
-- Returns: label frame (for anchoring next control)
local function CreateLabel(parent, config, anchor)
    config = config or {}
    
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText(config.label or "")
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint(config.anchorPoint or "TOPLEFT", anchor, config.relativePoint or "BOTTOMLEFT", config.offsetX or 0, config.offsetY or -10)
    
    local valueLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valueLabel:SetPoint("LEFT", label, "RIGHT", 4, 0)
    valueLabel:SetTextColor(1, 1, 0.5)
    
    if config.getValue then
        valueLabel:SetText(config:getValue() or "")
    end
    
    label.valueLabel = valueLabel
    
    return label, valueLabel
end


-- ============================================================================
-- CONFIG INPUT DEFINITIONS
-- ============================================================================

--- Helper function to get available font options from LibSharedMedia
--- @return table Array of font option tables for dropdowns
local function GetFontOptions()
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    local options = {{ label = "Use Global Default", value = "default" }}
    
    if LSM then
        local fonts = LSM:List("font")
        for _, fontName in ipairs(fonts) do
            table.insert(options, { label = fontName, value = fontName })
        end
    end
    
    return options
end

--- Creates font flags dropdown
--- @param parent frame The parent frame
--- @param config table Config object with getValue/setValue
--- @param anchor frame The frame to anchor to
--- @param configPath string The config path (e.g., "cooldownText.fontFlags")
--- @param uniqueID number The unique tracker ID
--- @param trackerType string The tracker type
--- @return frame The row frame
local function CreateFontFlagsCheckboxes(parent, config, anchor, configPath, uniqueID, trackerType)
    -- Row container
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(290, 30)
    row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -1)
    
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText("Font Flags:")
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")
    
    local dropdown = CreateFrame("Frame", nil, row, "UIDropDownMenuTemplate")
    dropdown:SetPoint("RIGHT", row, "RIGHT", 18, 0)
    UIDropDownMenu_SetWidth(dropdown, 140)
    
    -- Get current flags and migrate old comma-separated format to new single-value format
    local currentFlags = config.getValue(uniqueID, configPath) or "default"
    
    -- Migration: Convert old comma-separated format to new single-value format
    if currentFlags:find(",") then
        -- Prioritize THICKOUTLINE > OUTLINE > MONOCHROME
        if currentFlags:find("THICKOUTLINE") then
            currentFlags = "THICKOUTLINE"
        elseif currentFlags:find("OUTLINE") then
            currentFlags = "OUTLINE"
        elseif currentFlags:find("MONOCHROME") then
            currentFlags = "MONOCHROME"
        else
            currentFlags = "default"
        end
        config.setValue(uniqueID, configPath, currentFlags)
    end
    
    -- Validate that currentFlags is one of the valid options
    if currentFlags ~= "default" and currentFlags ~= "OUTLINE" and currentFlags ~= "THICKOUTLINE" and currentFlags ~= "MONOCHROME" then
        currentFlags = "default"
        config.setValue(uniqueID, configPath, currentFlags)
    end
    
    -- Check if global font override is enabled
    local isGlobalOverride = false
    if State and State.GetGlobalSettings then
        local gs = State:GetGlobalSettings()
        isGlobalOverride = gs and gs.fontSettings and gs.fontSettings.overrideAllFonts or false
    end
    
    -- Define dropdown options
    local options = {
        { label = "Use Global Default", value = "default" },
        { label = "Outline", value = "OUTLINE" },
        { label = "Thick Outline", value = "THICKOUTLINE" },
        { label = "Monochrome", value = "MONOCHROME" },
    }
    
    UIDropDownMenu_Initialize(dropdown, function(self, level)
        for _, opt in ipairs(options) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = opt.label
            info.value = opt.value
            info.func = function()
                config.setValue(uniqueID, configPath, opt.value)
                UIDropDownMenu_SetText(dropdown, opt.label)
            end
            info.checked = (currentFlags == opt.value)
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    
    -- Set initial text from current value
    if isGlobalOverride then
        -- Force display "Use Global Default" when global override is active
        UIDropDownMenu_SetText(dropdown, "Use Global Default")
        UIDropDownMenu_DisableDropDown(dropdown)
    else
        for _, opt in ipairs(options) do
            if opt.value == currentFlags then
                UIDropDownMenu_SetText(dropdown, opt.label)
                break
            end
        end
    end
    
    -- Add tooltip if global override is active
    if isGlobalOverride then
        dropdown:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Font Override Active", 1, 1, 1)
            GameTooltip:AddLine("Font settings are currently overwritten with the global values from the utility tab", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        dropdown:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end
    
    return row
end

--- Creates status bar configuration inputs that can be reused for different bar types
--- @param pathPrefix string The config path prefix (e.g., "statusBar" or "visualChargeBar")
--- @param config table The config object with getValue/setValue methods
--- @param options table Optional configuration: { includeMockCooldown: boolean, includeDisplayState: boolean, isBarPosition: boolean }
--- @return table Array of input definitions
local function CreateStatusBarInputs(pathPrefix, config, options)
    options = options or {}
    local includeMockCooldown = options.includeMockCooldown ~= false  -- default true
    local includeDisplayState = options.includeDisplayState ~= false  -- default true
    local isBarPosition = options.isBarPosition or false
    local rerender = options.rerender
    
    local RADIAL_DISPLAY_OPTIONS = {}
    if config.trackerType == 'buffs' then
        RADIAL_DISPLAY_OPTIONS = {
            { label = "Show when active", value = "available" },
            { label = "Show Never", value = "never" },
        }
    else
        RADIAL_DISPLAY_OPTIONS = {
            { label = "Show Always", value = "always" },
            { label = "Show Only on Cooldown", value = "cooldown" },
            { label = "Show Only when Available", value = "available" },
            { label = "Show Never", value = "never" },
        }
    end
    
    local ANCHOR_OPTIONS = {
        { label = "TOP", value = "TOP" },
        { label = "BOTTOM", value = "BOTTOM" },
        { label = "LEFT", value = "LEFT" },
        { label = "RIGHT", value = "RIGHT" },
        { label = "CENTER", value = "CENTER" },
        { label = "TOPLEFT", value = "TOPLEFT" },
        { label = "TOPRIGHT", value = "TOPRIGHT" },
        { label = "BOTTOMLEFT", value = "BOTTOMLEFT" },
        { label = "BOTTOMRIGHT", value = "BOTTOMRIGHT" },
    }
    
    local inputs = {}
    
    -- Mock Cooldown button (only for statusBar)
    if includeMockCooldown then
        table.insert(inputs, {
            type = "button",
            buttonText = "Mock Cooldown",
            width = 120,
            offsetY = -15,
            onClick = function(btn, btnFrame)
                if btn.trackerType == "buffs" then
                    -- For buffs, call BuffManager's mock cooldown method
                    if SpellStyler.BuffManager and SpellStyler.BuffManager.ToggleMockCooldown then
                        local isNowActive = SpellStyler.BuffManager:ToggleMockCooldown(btn.uniqueID)
                        btnFrame:SetText(isNowActive and "Stop Cooldown" or "Mock Cooldown")
                    end
                else
                    -- For spells/items, call IconSettingsRenderer's mock cooldown method
                    SpellStyler.IconSettingsRenderer:ToggleMockCooldown(btn.uniqueID, btn.trackerType)
                    local frames = SpellStyler.FrameTrackerManager.SpellStyler_frames[btn.trackerType]
                    local isNowActive = frames and frames[btn.uniqueID] and frames[btn.uniqueID].meta.mockCooldownActive
                    btnFrame:SetText(isNowActive and "Stop Cooldown" or "Mock Cooldown")
                end
            end,
            onStateGet = function(self)
                if self.trackerType == "buffs" then
                    -- For buffs, check BuffManager placeholder meta
                    if SpellStyler.BuffManager and SpellStyler.BuffManager.buffContainers then
                        local container = SpellStyler.BuffManager.buffContainers[self.uniqueID]
                        local isMockActive = container and container.placeHolder and container.placeHolder.meta and container.placeHolder.meta.mockCooldownActive or false
                        return isMockActive and "Stop Cooldown" or "Mock Cooldown"
                    end
                    return "Mock Cooldown"
                else
                    -- For spells/items, check FrameTrackerManager meta
                    local trackerFrame = SpellStyler.FrameTrackerManager:GetTrackerFrame(self.uniqueID, self.trackerType)
                    local isMockActive = trackerFrame and trackerFrame._spellStyler_mockCooldownActive or false
                    return isMockActive and "Stop Cooldown" or "Mock Cooldown"
                end
            end,
        })
    end
    
    -- Display State dropdown
    if includeDisplayState then
        table.insert(inputs, {
            type = "dropdown",
            label = "Bar Display State:",
            options = RADIAL_DISPLAY_OPTIONS,
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".displayState") or "always" end,
            setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".displayState", value) end,
        })
    end
    
    table.insert(inputs, {
        type = "textinput",
        label = "Custom Texture Path:",
        width = 160,
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".customBarTexture") or "" end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".customBarTexture", value) end,
    })
    
    table.insert(inputs, {
        type = "dropdown",
        label = "Bar Orientation:",
        options = {
            { label = "Horizontal", value = "horizontal" },
            { label = "Vertical",   value = "vertical" },
        },
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".barOrientation") or "horizontal" end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".barOrientation", value) end,
    })
    
    table.insert(inputs, {
        type = "dropdown",
        label = "Fill or Empty:",
        options = {
            { label = "Empty", value = "regular" },
            { label = "Fill", value = "inverse" },
        },
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".fillOrEmpty") or "regular" end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".fillOrEmpty", value) end,
    })
    
    table.insert(inputs, {
        type = "checkbox",
        label = "Reverse Fill:",
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".reverseFill") or false end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".reverseFill", value) end,
    })
    
    table.insert(inputs, {
        type = "dropdown",
        label = "Texture Rotation:",
        options = {
            { label = "0 degrees", value = 0 },
            { label = "90 degrees",  value = math.pi / 2 },
            { label = "180 degrees",  value = math.pi },
            { label = "270 degrees",  value = (math.pi / 2) * 3 },
        },
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".textureRotation") or 0 end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".textureRotation", value) end,
    })
    
    if config.trackerType ~= 'buffs' then
        table.insert(inputs, {
            type = "dropdown",
            label = "Default Fill Value:",
            options = {
                { label = "Empty", value = "empty" },
                { label = "Full",  value = "full" },
            },
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".defaultFillValue") or "empty" end,
            setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".defaultFillValue", value) end,
        })
    end
    
    table.insert(inputs, {
        type = "colorpicker",
        label = "Bar Color:",
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".color") or {r=1, g=1, b=1, a=1} end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".color", value) end,
    })
    
    -- Skip background, glow, border colors and border scale for buffs
    if config.trackerType ~= 'buffs' then
        table.insert(inputs, {
            type = "checkbox",
            label = "Only Render Bar (no border/background):",
            rerenderOnChange = true,
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".onlyRenderBar") or false end,
            setValue = function(self, value)
                config.setValue(self.uniqueID, pathPrefix .. ".onlyRenderBar", value)
                if rerender then
                    rerender()
                elseif self.rerender then
                    self.rerender()
                end
            end,
        })

        local function shouldRenderBarDecoration(self)
            return not config.getValue(self.uniqueID, pathPrefix .. ".onlyRenderBar")
        end

        table.insert(inputs, {
            type = "colorpicker",
            label = "Background Color:",
            shouldRender = shouldRenderBarDecoration,
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".backgroundColor") or {r=0.2, g=0.2, b=0.2, a=0.6} end,
            setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".backgroundColor", value) end,
        })
        
        table.insert(inputs, {
            type = "colorpicker",
            label = "Glow Color:",
            shouldRender = shouldRenderBarDecoration,
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".glowColor") or {r=0.5, g=0.8, b=1, a=0.4} end,
            setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".glowColor", value) end,
        })
        
        table.insert(inputs, {
            type = "colorpicker",
            label = "Border Color:",
            shouldRender = shouldRenderBarDecoration,
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".borderColor") or {r=1, g=1, b=1, a=1} end,
            setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".borderColor", value) end,
        })
    end
    
    table.insert(inputs, {
        type = "textinput",
        label = "Scale:",
        numeric = true,
        min = 0.0001,
        max = 10000,
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".scale") or 1.0 end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".scale", value) end,
    })

    if config.trackerType ~= 'buffs' then
        table.insert(inputs, {
            type = "textinput",
            label = "Border Scale:",
            numeric = true,
            shouldRender = function(self) return not config.getValue(self.uniqueID, pathPrefix .. ".onlyRenderBar") end,
            getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".borderScale") or 1.0 end,
            setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".borderScale", value) end,
        })
    end
    
    table.insert(inputs, {
        type = "positionbuttons",
        label = "Position:",
        hintText = "You can also use shift + arrow keys",
        isBarPosition = isBarPosition,
        pathPrefix = pathPrefix,  -- Pass pathPrefix so RenderCountTextSection knows which config path to use
    })
    
    table.insert(inputs, {
        type = "textinput",
        label = "Width:",
        numeric = true,
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".width") or (config.getValue(self.uniqueID, "size")) or 20 end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".width", value) end,
    })
    
    table.insert(inputs, {
        type = "textinput",
        label = "Height:",
        numeric = true,
        getValue = function(self) return config.getValue(self.uniqueID, pathPrefix .. ".height") or config.getValue(self.uniqueID, "size") or 20 end,
        setValue = function(self, value) config.setValue(self.uniqueID, pathPrefix .. ".height", value) end,
    })
    
    return inputs
end

-- ============================================================================
-- TARGET ANCHOR DROPDOWN RENDERER
-- Dynamically generates anchor options including all tracked frames
-- ============================================================================

function IconSettingsRenderer:RenderTargetAnchorDropdown(container, lastControl, uniqueID, trackerType, config)
    -- Row container for the dropdown
    local row = CreateFrame("Frame", nil, container)
    row:SetSize(290, 30)
    row:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -1)
    
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText("Target anchor:")
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetJustifyH("LEFT")
    
    local dropdown = CreateFrame("Frame", nil, row, "UIDropDownMenuTemplate")
    dropdown:SetPoint("RIGHT", row, "RIGHT", 18, 0)
    UIDropDownMenu_SetWidth(dropdown, 140)
    
    -- Store reference to config and IDs for the selected tracker.
    dropdown.uniqueID = uniqueID
    dropdown.trackerType = trackerType
    dropdown.config = config
    
    local lookupID = uniqueID
    
    UIDropDownMenu_Initialize(dropdown, function(self, level)
        local currentValue = config.getValue(lookupID, "position.relativeToFrame")
        
        -- UIParent option
        do
            local info = UIDropDownMenu_CreateInfo()
            info.text = "UIParent"
            info.value = "UIParent"
            info.checked = (currentValue == nil or currentValue == UIParent or (type(currentValue) == "string" and currentValue == "UIParent"))
            info.func = function(btn)
                config.setValue(lookupID, "position.relativeToFrame", "UIParent")
                UIDropDownMenu_SetSelectedValue(dropdown, "UIParent")
                UIDropDownMenu_SetText(dropdown, "UIParent")
                -- Apply the change immediately to cancel mouse ticker and reposition
                if uniqueID and trackerType then
                    RefreshTrackerVisuals(uniqueID, trackerType)
                end
            end
            UIDropDownMenu_AddButton(info, level)
        end
        
        -- Mouse option (special case for cursor positioning)
        do
            local info = UIDropDownMenu_CreateInfo()
            info.text = "Mouse"
            info.value = "Mouse"
            info.checked = (currentValue == "Mouse")
            info.func = function(btn)
                config.setValue(lookupID, "position.relativeToFrame", "Mouse")
                UIDropDownMenu_SetSelectedValue(dropdown, "Mouse")
                UIDropDownMenu_SetText(dropdown, "Mouse")
                -- Apply the change immediately to start mouse ticker
                if uniqueID and trackerType then
                    RefreshTrackerVisuals(uniqueID, trackerType)
                end
            end
            UIDropDownMenu_AddButton(info, level)
        end
        
        -- Separator
        do
            local info = UIDropDownMenu_CreateInfo()
            info.text = ""
            info.isTitle = true
            info.notCheckable = true
            UIDropDownMenu_AddButton(info, level)
        end
        
        -- Get all tracked frames
        if SpellStyler.State and SpellStyler.State.getTrackerValuesListForSettings then
            local trackerList = SpellStyler.State:getTrackerValuesListForSettings()
            local FTM = SpellStyler.FrameTrackerManager
            
            for _, entry in ipairs(trackerList) do
                if not entry.isHeader then
                    -- Get the actual frame
                    local frame = FTM and FTM.SpellStyler_frames[entry.trackerType] 
                                  and FTM.SpellStyler_frames[entry.trackerType][entry.uniqueID]
                    
                    if frame then
                        local info = UIDropDownMenu_CreateInfo()
                        info.text = entry.name or tostring(entry.uniqueID) 
                        info.value = entry.uniqueID -- This is the baseSpellID or the key that the trackerConfig is saved to in state
                        -- Compare stored baseSpellID against entry's uniqueID
                        info.checked = (tostring(currentValue) == tostring(entry.uniqueID))
                        info.func = function(btn)
                            -- Save as numeric baseSpellID

                            config.setValue(lookupID, "position.relativeToFrame", entry.uniqueID)
                            UIDropDownMenu_SetSelectedValue(dropdown, entry.uniqueID)
                            UIDropDownMenu_SetText(dropdown, entry.name or tostring(entry.uniqueID))
                            -- Apply the change immediately to cancel mouse ticker and reposition
                            if uniqueID and trackerType then
                                RefreshTrackerVisuals(uniqueID, trackerType)
                            end
                        end
                        UIDropDownMenu_AddButton(info, level)
                    end
                end
            end
        end
    end)
    
    -- Set initial display text
    local currentValue = config.getValue(lookupID, "position.relativeToFrame")
    if currentValue == nil or currentValue == UIParent or (type(currentValue) == "string" and currentValue == "UIParent") then
        UIDropDownMenu_SetText(dropdown, "UIParent")
    elseif currentValue == "Mouse" then
        UIDropDownMenu_SetText(dropdown, "Mouse")
    elseif type(currentValue) == "number" then
        -- currentValue is a baseSpellID, look it up
        local foundName = nil
        if SpellStyler.State and SpellStyler.State.getTrackerValuesListForSettings then
            local trackerList = SpellStyler.State:getTrackerValuesListForSettings()
            
            for _, entry in ipairs(trackerList) do
                if not entry.isHeader and entry.uniqueID == currentValue then
                    foundName = entry.name or tostring(entry.uniqueID)
                    break
                end
            end
        end
        
        UIDropDownMenu_SetText(dropdown, foundName or "UIParent")
    else
        UIDropDownMenu_SetText(dropdown, "UIParent")
    end
    
    return row
end

function IconSettingsRenderer:GetIconConfigInputs(config)
    local RADIAL_DISPLAY_OPTIONS = {}
    if config.trackerType == 'buffs' then
        RADIAL_DISPLAY_OPTIONS = {
            { label = "Show when active", value = "available" },
            { label = "Show Never", value = "never" },
        }
    else
        RADIAL_DISPLAY_OPTIONS = {
            { label = "Show Always", value = "always" },
            { label = "Show Only on Cooldown", value = "cooldown" },
            { label = "Show Only when Available", value = "available" },
            { label = "Show Never", value = "never" },
        }
    end
	local ANCHOR_OPTIONS = {
		{ label = "TOP", value = "TOP" },
		{ label = "BOTTOM", value = "BOTTOM" },
		{ label = "LEFT", value = "LEFT" },
		{ label = "RIGHT", value = "RIGHT" },
		{ label = "CENTER", value = "CENTER" },
		{ label = "TOPLEFT", value = "TOPLEFT" },
		{ label = "TOPRIGHT", value = "TOPRIGHT" },
		{ label = "BOTTOMLEFT", value = "BOTTOMLEFT" },
		{ label = "BOTTOMRIGHT", value = "BOTTOMRIGHT" },
	}
    local COMPARISON_OPTIONS = {
        { label = "less than",             value = "<"  },
        { label = "greater than",          value = ">"  },
    }
    local configSections = {}
    table.insert(configSections, {
        type = "header",
        text = "Templates",
        state = "collapsed",
        sectionContent = {
            {
                type = "customRender",
                render = function(container, lastControl, uid, tType, rerender)
                    local templates = SpellStyler_DB and SpellStyler_DB.trackerTemplates
                    if not templates then
                        SpellStyler_DB = SpellStyler_DB or {}
                        SpellStyler_DB.trackerTemplates = {}
                        templates = SpellStyler_DB.trackerTemplates
                    end

                    local block = CreateFrame("Frame", nil, container)
                    block:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -8)
                    block:SetPoint("RIGHT", container, "RIGHT", -8, 0)
                    block:SetHeight(56)

                    local nameInput = CreateFrame("EditBox", nil, block, "InputBoxTemplate")
                    nameInput:SetPoint("TOPLEFT", block, "TOPLEFT", 8, -4)
                    nameInput:SetSize(120, 20)
                    nameInput:SetAutoFocus(false)
                    nameInput:SetMaxLetters(100)

                    local createButton = CreateFrame("Button", nil, block, "UIPanelButtonTemplate")
                    createButton:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, -2)
                    createButton:SetSize(130, 24)
                    createButton:SetText("Create Template")

                    local createButtonTooltip = CreateFrame("Frame", nil, block)
                    createButtonTooltip:SetAllPoints(createButton)
                    createButtonTooltip:SetFrameStrata(createButton:GetFrameStrata())
                    createButtonTooltip:SetFrameLevel(createButton:GetFrameLevel() + 10)
                    createButtonTooltip:EnableMouse(true)

                    local selectedName
                    local applyButton
                    local deleteButton
                    local dropdown

                    local function Trim(value)
                        return (value or ""):match("^%s*(.-)%s*$")
                    end

                    local function HasTemplateName(name)
                        return name ~= "" and templates[name] ~= nil
                    end

                    local function UpdateButtonStates()
                        local name = Trim(nameInput:GetText())
                        local duplicate = HasTemplateName(name)
                        createButton:SetEnabled(name ~= "" and not duplicate)
                        applyButton:SetEnabled(selectedName ~= nil)
                        deleteButton:SetEnabled(selectedName ~= nil)
                        if duplicate then
                            createButtonTooltip:Show()
                            createButtonTooltip:SetScript("OnEnter", function(self)
                                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                                GameTooltip:SetText(
                                    "This template name already exists, pick a new one",
                                    1, 1, 1
                                )
                                GameTooltip:Show()
                            end)
                        else
                            createButtonTooltip:Hide()
                            createButtonTooltip:SetScript("OnEnter", nil)
                        end
                    end

                    nameInput:SetScript("OnTextChanged", UpdateButtonStates)

                    createButton:SetScript("OnClick", function()
                        local name = Trim(nameInput:GetText())
                        if name == "" or HasTemplateName(name) then
                            UpdateButtonStates()
                            return
                        end

                        local trackerConfig = State:GetSpecificTrackerValue(uid, tType)
                        if not trackerConfig then
                            return
                        end

                        local factory = SpellStyler.TrackerConfigFactory
                        if not factory then
                            return
                        end

                        templates[name] = factory:ExtractTemplate(tType, trackerConfig)
                        nameInput:SetText("")
                        if rerender then
                            rerender()
                        end
                    end)

                    createButtonTooltip:SetScript("OnLeave", function()
                        GameTooltip:Hide()
                    end)

                    dropdown = CreateFrame("Frame", nil, block, "UIDropDownMenuTemplate")
                    dropdown:SetPoint("TOPLEFT", block, "TOPLEFT", -16, -30)
                    UIDropDownMenu_SetWidth(dropdown, 120)

                    local templateNames = {}
                    for name in pairs(templates) do
                        table.insert(templateNames, name)
                    end
                    table.sort(templateNames)

                    UIDropDownMenu_Initialize(dropdown, function(self, level)
                        for _, name in ipairs(templateNames) do
                            local info = UIDropDownMenu_CreateInfo()
                            info.text = name
                            info.value = name
                            info.checked = selectedName == name
                            info.func = function()
                                selectedName = name
                                UIDropDownMenu_SetText(dropdown, name)
                                UpdateButtonStates()
                            end
                            UIDropDownMenu_AddButton(info, level)
                        end
                    end)
                    UIDropDownMenu_SetText(dropdown, "Select template")

                    applyButton = CreateFrame("Button", nil, block, "UIPanelButtonTemplate")
                    applyButton:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, -32)
                    applyButton:SetSize(60, 24)
                    applyButton:SetText("Apply")
                    applyButton:SetScript("OnClick", function()
                        local template = selectedName and templates[selectedName]
                        if template and State then
                            State:CopySettings(
                                { template = template },
                                nil,
                                {
                                    {
                                        trackerKey = uid,
                                        trackerType = tType,
                                    },
                                }
                            )
                            if rerender then
                                rerender()
                            end
                        end
                    end)

                    deleteButton = CreateFrame("Button", nil, block, "UIPanelButtonTemplate")
                    deleteButton:SetPoint("TOPRIGHT", applyButton, "TOPLEFT", -6, 0)
                    deleteButton:SetSize(70, 24)
                    deleteButton:SetText("Delete")
                    deleteButton:SetScript("OnClick", function()
                        if selectedName then
                            templates[selectedName] = nil
                            selectedName = nil
                            if rerender then
                                rerender()
                            end
                        end
                    end)

                    UpdateButtonStates()
                    return block
                end,
            },
        },
    })
    table.insert(configSections, {
        type = "header",
        text = "Icon Settings",
        state = 'expanded',
        sectionContent = (function()
            local sections = {}
            table.insert(sections, {
                type = "dropdown",
                label = "Icon Display State:",
                options = RADIAL_DISPLAY_OPTIONS,
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.iconDisplayState") or "available" end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.iconDisplayState", value) end,
            })
            table.insert(sections, {
                type = "customRender",
                render = function(container, lastControl, uid, tType)
                    if tType ~= "spells" then
                        return nil
                    end

                    local trackerConfig = SpellStyler.State:GetSpecificTrackerValue(uid, tType)
                    local associatedIDs = GetSortedAssociatedSpellIDs(trackerConfig)
                    local block = CreateFrame("Frame", nil, container)
                    block:SetSize(420, 14 + (#associatedIDs * 24))
                    block:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -8)

                    local versionLabel = block:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    versionLabel:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
                    versionLabel:SetText("Enabled for:")
                    versionLabel:SetTextColor(0.8, 0.8, 0.8)

                    for index, spellID in ipairs(associatedIDs) do
                        local checkbox = CreateFrame("CheckButton", nil, block, "UICheckButtonTemplate")
                        checkbox:SetSize(24, 24)
                        checkbox:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -14 - ((index - 1) * 24))
                        local association = State:GetAssociatedSpellID(trackerConfig, spellID)
                        checkbox:SetChecked(association ~= nil and association.enabled == true)

                        local spellInfo = spellID and C_Spell.GetSpellInfo(spellID)
                        local label = block:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        label:SetPoint("LEFT", checkbox, "RIGHT", 4, 0)
                        label:SetText((spellInfo and spellInfo.name or tostring(spellID)) .. " (" .. tostring(spellID) .. ")")
                        label:SetTextColor(0.8, 0.8, 0.8)

                        checkbox:SetScript("OnClick", function(self)
                            local previousSoundMeta = trackerConfig.sound
                                and DeepCopy(trackerConfig.sound)
                            State:SetTrackerSpellEnabled(uid, tType, spellID, self:GetChecked() == true)
                            local hasEnabledVersion = State:IsSpellTrackerEnabled(trackerConfig)
                            local frame = SpellStyler.FrameTrackerManager:GetTrackerFrame(uid, tType)
                            if SpellStyler.SoundManager then
                                if hasEnabledVersion then
                                    SpellStyler.SoundManager:RefreshTrackerSounds(trackerConfig, previousSoundMeta)
                                else
                                    SpellStyler.SoundManager:UnmuteTrackerSounds(previousSoundMeta)
                                end
                            end
                            if hasEnabledVersion and frame then
                                RefreshTrackerVisuals(uid, tType)
                            elseif frame then
                                SpellStyler.FrameTrackerManager.utils.ApplyTrackerAlpha(
                                    frame,
                                    trackerConfig,
                                    trackerConfig.iconSettings and trackerConfig.iconSettings.opacity or 1
                                )
                            end
                        end)
                    end

                    return block
                end,
            })
            table.insert(sections, {
                type = "customRender",
                render = function(container, lastControl, uid, tType, rerender)
                    local trackerConfig = SpellStyler.State:GetSpecificTrackerValue(uid, tType)
                    local isAura = tType == "buffs"
                    local isItem = tType == "items" or trackerConfig.isItem
                    local usesTrackerConfig = isAura or isItem
                    local associationIDs = usesTrackerConfig and {} or GetSortedAssociatedSpellIDs(trackerConfig)

                    local selectionKey = tostring(uid) .. ":" .. tType
                    local selectedSpellID = _selectedSpellVariations[selectionKey]
                        or trackerConfig.baseSpellID

                    local function getVariation(spellID)
                        return SpellStyler.State:GetAssociatedSpellID(trackerConfig, spellID, true)
                    end

                    local function spellName(spellID)
                        local spellInfo = spellID and C_Spell.GetSpellInfo(spellID)
                        return spellInfo and spellInfo.name or tostring(spellID)
                    end

                    local block = CreateFrame("Frame", nil, container)
                    block:SetSize(500, 115)
                    block:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -12)

                    if not usesTrackerConfig then
                        local associationLabel = block:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        associationLabel:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
                        associationLabel:SetText("Choose associated spell:")
                        associationLabel:SetTextColor(0.8, 0.8, 0.8)

                        local associationDropdown = CreateFrame("Frame", nil, block, "UIDropDownMenuTemplate")
                        associationDropdown:SetPoint("LEFT", associationLabel, "RIGHT", 8, 0)
                        UIDropDownMenu_SetWidth(associationDropdown, 120)
                        UIDropDownMenu_Initialize(associationDropdown, function(self, level)
                            for index, spellID in ipairs(associationIDs) do
                                local info = UIDropDownMenu_CreateInfo()
                                local spellInfo = spellID and C_Spell.GetSpellInfo(spellID)
                                info.text = spellName(spellID)
                                info.icon = spellInfo and (spellInfo.originalIconID or spellInfo.iconID)
                                info.iconWidth = 32
                                info.iconHeight = 32
                                info.topPadding = 4
                                info.padding = 10
                                info.iconXOffset = -10
                                info.value = spellID
                                info.checked = selectedSpellID == spellID
                                info.func = function(button)
                                    _selectedSpellVariations[selectionKey] = button.value
                                    UIDropDownMenu_SetText(associationDropdown, spellName(button.value))
                                    rerender()
                                end
                                UIDropDownMenu_AddButton(info)
                            end
                        end)
                        UIDropDownMenu_SetText(associationDropdown, spellName(selectedSpellID))
                        associationDropdown:SetScript("OnEnter", function(self)
                            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                            GameTooltip:AddLine("Choose an associated spell for this tracker to apply a custom icon texture and custom icon color. Upon being overwritten to a new spell, the value will be included.", 0.8, 0.8, 0.8, true)
                            GameTooltip:Show()
                        end)
                        associationDropdown:SetScript("OnLeave", function() GameTooltip:Hide() end)
                    end

                    local variation = usesTrackerConfig and trackerConfig or getVariation(selectedSpellID)
                    local function getTexturePath()
                        if usesTrackerConfig then
                            return trackerConfig.iconSettings
                                and trackerConfig.iconSettings.iconTexturePath
                        end
                        return variation.iconTexturePath
                    end
                    local function setTexturePath(texturePath)
                        if usesTrackerConfig then
                            trackerConfig.iconSettings = trackerConfig.iconSettings or {}
                            trackerConfig.iconSettings.iconTexturePath = texturePath
                        else
                            variation.iconTexturePath = texturePath
                        end
                    end
                    local function getIconColor()
                        return usesTrackerConfig and trackerConfig.iconColor or variation.iconColor
                    end
                    local function setIconColor(color)
                        if usesTrackerConfig then
                            trackerConfig.iconColor = color
                        else
                            variation.iconColor = color
                        end
                    end
                    local pathLabel = block:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    pathLabel:SetPoint("TOPLEFT", block, "TOPLEFT", 0, usesTrackerConfig and 0 or -16)
                    pathLabel:SetText("Custom Texture Path:")
                    pathLabel:SetTextColor(0.8, 0.8, 0.8)

                    local pathInput = CreateFrame("EditBox", nil, block, "InputBoxTemplate")
                    pathInput:SetSize(190, 18)
                    pathInput:SetPoint("TOPLEFT", pathLabel, "BOTTOMLEFT", 4, -4)
                    pathInput:SetAutoFocus(false)
                    pathInput:SetMaxLetters(1000)
                    pathInput:SetText(tostring(getTexturePath() or ""))
                    local function commitTexturePath(self)
                        setTexturePath(self:GetText())
                        SpellStyler.State:AddCustomTexture(self:GetText())
                        RefreshTrackerVisuals(uid, tType)
                    end
                    pathInput:SetScript("OnEnterPressed", function(self)
                        self:ClearFocus()
                        commitTexturePath(self)
                    end)
                    pathInput:SetScript("OnEditFocusLost", commitTexturePath)

                    local chooseLabel = block:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    chooseLabel:SetPoint("TOPLEFT", pathInput, "BOTTOMLEFT", -4, -6)
                    chooseLabel:SetText("or choose from:")
                    chooseLabel:SetTextColor(0.8, 0.8, 0.8)

                    local viewButton = CreateFrame("Button", nil, block, "UIPanelButtonTemplate")
                    viewButton:SetSize(120, 20)
                    viewButton:SetPoint("TOPLEFT", chooseLabel, "BOTTOMLEFT", 0, -4)
                    viewButton:SetText("Preset Textures")
                    viewButton:SetScript("OnClick", function()
                        SpellStyler.TexturePreviewRenderer:Show(function(texturePath)
                            setTexturePath(texturePath)
                            SpellStyler.State:AddCustomTexture(texturePath)
                            RefreshTrackerVisuals(uid, tType)
                            rerender()
                        end)
                    end)

                    local customButton = CreateFrame("Button", nil, block, "UIPanelButtonTemplate")
                    customButton:SetSize(120, 20)
                    customButton:SetPoint("LEFT", viewButton, "RIGHT", 8, 0)
                    customButton:SetText("Custom Textures")
                    customButton:SetScript("OnClick", function()
                        SpellStyler.TexturePreviewRenderer:Show(function(texturePath)
                            setTexturePath(texturePath)
                            SpellStyler.State:AddCustomTexture(texturePath)
                            RefreshTrackerVisuals(uid, tType)
                            rerender()
                        end, SpellStyler.State:GetCustomTextures())
                    end)

                    local colorLabel = block:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    colorLabel:SetPoint("TOPLEFT", viewButton, "BOTTOMLEFT", 0, -8)
                    colorLabel:SetText("Icon Color:")
                    colorLabel:SetTextColor(0.8, 0.8, 0.8)

                    local colorButton = CreateFrame("Button", nil, block, "BackdropTemplate")
                    colorButton:SetPoint("TOPLEFT", colorLabel, "BOTTOMLEFT", 0, -4)
                    colorButton:SetSize(24, 16)
                    colorButton:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
                    local color = getIconColor() or {r = 1, g = 1, b = 1, a = 1}
                    colorButton:SetBackdropColor(color.r, color.g, color.b, color.a or 1)
                    colorButton:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
                    colorButton:SetScript("OnClick", function()
                        local current = getIconColor() or {r = 1, g = 1, b = 1, a = 1}
                        local r, g, b, a = current.r or 1, current.g or 1, current.b or 1, current.a or 1
                        ColorPickerFrame:SetupColorPickerAndShow({
                            swatchFunc = function()
                                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                                local na = ColorPickerFrame:GetColorAlpha() or 1
                                colorButton:SetBackdropColor(nr, ng, nb, na)
                                setIconColor({r = nr, g = ng, b = nb, a = na})
                                RefreshTrackerVisuals(uid, tType)
                            end,
                            opacityFunc = function()
                                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                                local na = ColorPickerFrame:GetColorAlpha() or 1
                                colorButton:SetBackdropColor(nr, ng, nb, na)
                                setIconColor({r = nr, g = ng, b = nb, a = na})
                                RefreshTrackerVisuals(uid, tType)
                            end,
                            cancelFunc = function(previous)
                                colorButton:SetBackdropColor(previous.r, previous.g, previous.b, previous.a or 1)
                                setIconColor({r = previous.r, g = previous.g, b = previous.b, a = previous.a or 1})
                                RefreshTrackerVisuals(uid, tType)
                            end,
                            hasOpacity = 1,
                            opacity = a,
                            r = r, g = g, b = b,
                        })
                    end)

                    return block
                end
            })
            table.insert(sections, {
                type = "positionbuttons",
                label = "Position:",
                hintText = "You can also use arrow keys or mouse drag",
                isBarPosition = false,
            })
            table.insert(sections, {
                type = "textinput",
                label = "Width:",
                path = "iconSettings.width",
                numeric = true,
                min = 0,
                max = 10000,
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.width") or 48 end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.width", value) end,
            })
            table.insert(sections, {
                type = "textinput",
                label = "Height:",
                path = "iconSettings.height",
                numeric = true,
                min = 0,
                max = 10000,
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.height") or 48 end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.height", value) end,
            })
            table.insert(sections, {
                type = "textinput",
                label = "Texture Zoom:",
                tooltip = "Use values between 0 and 100",
                numeric = true,
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.zoom") or 0 end,
                setValue = function(self, value) 
                    -- Validate and transform the zoom value
                    local numValue = tonumber(value)
                    if not numValue then
                        numValue = 0
                    else
                        -- Clamp to 0-100 range
                        numValue = math.max(0, math.min(100, numValue))
                    end
                    -- Transform: divide by 2, then divide by 100 (equivalent to dividing by 200)
                    local transformedValue = numValue / 200
                    config.setValue(self.uniqueID, "iconSettings.zoom", transformedValue)
                end,
            })
            table.insert(sections, {
                type = "textinput",
                label = "Opacity:",
                numeric = true,
                max = 1,
                min = 0,
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.opacity") or 1.0 end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.opacity", value) end,
            })
            table.insert(sections, {
                type = "textinput",
                label = "Scale:",
                numeric = true,
                min = 0.0001,
                max = 10000,
                getValue = function(self) return config.getValue(self.uniqueID, "scale") or 1.0 end,
                setValue = function(self, value) config.setValue(self.uniqueID, "scale", value) end,
            })
            table.insert(sections, {
                type = "dropdown",
                label = "Frame Strata:",
                options = {
                    { label = "BACKGROUND",       value = "BACKGROUND" },
                    { label = "LOW",              value = "LOW" },
                    { label = "MEDIUM",           value = "MEDIUM" },
                    { label = "HIGH",             value = "HIGH" },
                    { label = "DIALOG",           value = "DIALOG" },
                    { label = "FULLSCREEN",       value = "FULLSCREEN" },
                    { label = "FULLSCREEN_DIALOG",value = "FULLSCREEN_DIALOG" },
                    { label = "TOOLTIP",          value = "TOOLTIP" },
                },
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.frameStrataLevel") or "MEDIUM" end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.frameStrataLevel", value) end,
            })
            table.insert(sections, {
                type = "customRender",
                render = function(container, lastControl, uid, tType, rerender)
                    return IconSettingsRenderer:RenderTargetAnchorDropdown(container, lastControl, uid, tType, config)
                end
            })
            table.insert(sections, {
                type = "textinput",
                label = "Frame Level:",
                numeric = true,
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.frameStrataValue") or 100 end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.frameStrataValue", value) end,
            })
            if config.trackerType ~= 'buffs' then
                table.insert(sections, {
                    type = "textinput",
                    label = "Border Size:",
                    tooltip = "Negative values render the border inside the icon. Positive Values render the border outside the icon",
                    numeric = true,
                    min = -5000,
                    getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.borderSize") or 0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.borderSize", value) end,
                })
            end
            if config.trackerType ~= 'buffs' then
                table.insert(sections, {
                    type = "colorpicker",
                    label = "Border Color:",
                    getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.borderColor") or {r=1, g=1, b=1, a=0} end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.borderColor", value) end,
                })
            end
            if config.trackerType ~= 'buffs' then
                table.insert(sections, {
                    type = "checkbox",
                    label = "Desaturate when on cooldown",
                    getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.desaturated") or false end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.desaturated", value) end,
                })
            end
            if config.trackerType == "items" then
                table.insert(sections, {
                    type = "checkbox",
                    label = "Show quality emblem",
                    getValue = function(self)
                        return config.getValue(self.uniqueID, "shouldShowQualityEmblem") ~= false
                    end,
                    setValue = function(self, value)
                        config.setValue(self.uniqueID, "shouldShowQualityEmblem", value)
                        local frame = SpellStyler.FrameTrackerManager
                            and SpellStyler.FrameTrackerManager:GetTrackerFrame(
                                self.uniqueID,
                                "items"
                            )
                        if frame and frame.iconContainer then
                            SpellStyler.FrameTrackerManager.utils.ApplyItemQualityOverlay(
                                frame.meta.itemID or config.getValue(self.uniqueID, "itemID"),
                                frame.iconContainer,
                                config.getValue(self.uniqueID, "associatedItemQualities"),
                                value
                            )
                            if frame.variantFrame and frame.variantFrame.iconContainer then
                                SpellStyler.FrameTrackerManager.utils.ApplyItemQualityOverlay(
                                    frame.meta.itemID or config.getValue(self.uniqueID, "itemID"),
                                    frame.variantFrame.iconContainer,
                                    config.getValue(self.uniqueID, "associatedItemQualities"),
                                    value
                                )
                            end
                        end
                    end,
                })
            end
            table.insert(sections, {
                type = "checkbox",
                label = "Hide default swipe animation",
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.hideDefaultSweep") == true end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.hideDefaultSweep", value) end,
            })
            table.insert(sections, {
                type = "checkbox",
                label = "Hide cooldown bling",
                tooltip = "Enabling this will hide the leading gold slice on the cooldown animation swipe",
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.hideCooldownBling") == true end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.hideCooldownBling", value) end,
            })
            table.insert(sections, {
                type = "checkbox",
                label = "Disable Dragging",
                getValue = function(self) return config.getValue(self.uniqueID, "iconSettings.disableDragging") == true end,
                setValue = function(self, value) config.setValue(self.uniqueID, "iconSettings.disableDragging", value) end,
            })
            if config.trackerType == 'buffs' then
                table.insert(sections, {
                    type = "customRender",
                    render = function(container, lastControl, uid, tType, rerender)
                        return IconSettingsRenderer:RenderAuraForSpecInput(container, lastControl, uid, tType, rerender, config)
                    end
                })
            end
            return sections
            
        end)()
    })

    if config.trackerType == 'buffs' then
        table.insert(configSections, {
            type = "header",
            text = "Aura configuration",
            state = 'collapsed',
            section = {
                {
                    type = "customRender",
                    render = function(container, lastControl, uid, tType, rerender)
                        return IconSettingsRenderer:RenderAuraConfigurationSection(container, lastControl, uid, tType, rerender, config)
                    end
                }
            }
        })
    end

    if config.trackerType ~= 'buffs' then
        table.insert(configSections, {
            type = "header",
            text = "Sounds",
            state = 'collapsed',
            section = {
                {
                    type = "customRender",
                    render = function(container, lastControl, uid, tType, rerender)
                        return IconSettingsRenderer:RenderSoundSection(container, lastControl, uid, tType, rerender, config)
                    end
                }
            }
        })
    end
    
    table.insert(configSections, {
        type = "header",
        text = config.trackerType == 'buffs' and "Aura Duration" or "Cooldown Duration",
        state = 'collapsed',
        section = (function()
            local section = {
                {
                    type = "checkbox",
                    label = "Display Cooldown Text",
                    getValue = function(self) return config.getValue(self.uniqueID, "cooldownText.display") or false end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "cooldownText.display", value) end,
                },
                {
                    type = "dropdown",
                    label = "Font:",
                    options = GetFontOptions(),
                    getValue = function(self) return config.getValue(self.uniqueID, "cooldownText.font") or "default" end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "cooldownText.font", value) end,
                },
                {
                    type = "customRender",
                    render = function(container, lastControl, uid, tType)
                        return CreateFontFlagsCheckboxes(container, config, lastControl, "cooldownText.fontFlags", uid, tType)
                    end
                },
                {
                    type = "textinput",
                    label = "Size:",
                    numeric = true,
                    getValue = function(self) return config.getValue(self.uniqueID, "cooldownText.size") or 14 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "cooldownText.size", value) end,
                },
                {
                    type = "colorpicker",
                    label = "Color:",
                    getValue = function(self) return config.getValue(self.uniqueID, "cooldownText.color") or {r=1, g=1, b=1, a=1} end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "cooldownText.color", value) end,
                },
                {
                    type = "textinput",
                    label = "Offset X:",
                    numeric = true,
                    min = -5000,
                    getValue = function(self) return config.getValue(self.uniqueID, "cooldownText.x") or 0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "cooldownText.x", value) end,
                },
                {
                    type = "textinput",
                    label = "Offset Y:",
                    numeric = true,
                    min = -5000,
                    getValue = function(self) return config.getValue(self.uniqueID, "cooldownText.y") or 0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "cooldownText.y", value) end,
                },
            }
            
            -- Only add "Attempt to track totem duration" checkbox for non-buffs
            if config.trackerType ~= 'buffs' then
                table.insert(section, {
                    type = "checkbox",
                    label = "Attempt to track totem duration",
                    getValue = function(self) return config.getValue(self.uniqueID, "statusBar.includeTotemDuration") or false end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "statusBar.includeTotemDuration", value) end,
                })
            end
            
            -- Spread the status bar inputs into the section (JavaScript: [...array])
            local statusBarInputs = CreateStatusBarInputs("statusBar", config, { 
                includeMockCooldown = true, 
                includeDisplayState = true, 
                isBarPosition = true,
                rerender = rerender
            })
            for _, input in ipairs(statusBarInputs) do
                table.insert(section, input)
            end
            
            return section
        end)()
    })
    if config.trackerType ~= 'buffs' then
        table.insert(configSections, {
            type = "header",
            text = "Conditional Property Overrides",
            state = 'collapsed',
            section = {
                {
                    type = "customRender",
                    render = function(container, lastControl, uid, tType, rerender)
                        return IconSettingsRenderer:RenderPropertyOverrideCreator(container, lastControl, uid, tType, rerender)
                    end
                }
            }
        })
    end
    if config.trackerType ~= 'buffs' then
        table.insert(configSections, {
            type = "header",
            text = "Charge based display",
            state = 'collapsed',
            section = {
                {
                    type = "checkbox",
                    label = "Enable charge based display",
                    getValue = function(self) return config.getValue(self.uniqueID, "chargeBasedDisplay.enabled") or false end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "chargeBasedDisplay.enabled", value) end,
                },
                {
                    type = "dropdown",
                    label = "Display State",
                    options = {
                        { label = "Show", value = true },
                        { label = "Hide",  value = false },
                    },
                    getValue = function(self) return config.getValue(self.uniqueID, "chargeBasedDisplay.displayState") or true end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "chargeBasedDisplay.displayState", value) end,
                },
                {
                    type = "dropdown",
                    label = "comparison operator",
                    options = COMPARISON_OPTIONS,
                    getValue = function(self) return config.getValue(self.uniqueID, "chargeBasedDisplay.displayOperator") or true end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "chargeBasedDisplay.displayOperator", value) end,
                },
                {
                    type = "textinput",
                    label = "Value",
                    numeric = true,
                    getValue = function(self) return config.getValue(self.uniqueID, "chargeBasedDisplay.chargeValue") or 0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "chargeBasedDisplay.chargeValue", value) end,
                },
            }
        })
    end
    if config.trackerType ~= 'buffs' then
        table.insert(configSections, {
            type = "header",
            text = "Glow notification",
            state = 'collapsed',
            section = {
                {
                    type = "checkbox",
                    label = "Display icon glow when spell\nbecomes available to cast",
                    getValue = function(self) return config.getValue(self.uniqueID, "glowNotification.shouldDisplay") or false end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "glowNotification.shouldDisplay", value) end,
                },
                {
                    type = "dropdown",
                    label = "Glow Style",
                    options = {
                        { label = "Thin", value = "thin" },
                        { label = "Thick", value = "thick" }
                    },
                    getValue = function(self) return config.getValue(self.uniqueID, "glowNotification.glowStyle") or "thin" end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "glowNotification.glowStyle", value) end,
                },
                {
                    type = "textinput",
                    label = "Duration",
                    getValue = function(self) return config.getValue(self.uniqueID, "glowNotification.duration") or 1.0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "glowNotification.duration", value) end,
                },
                {
                    type = "colorpicker",
                    label = "Glow Color:",
                    getValue = function(self) return config.getValue(self.uniqueID, "glowNotification.glowColor") or {r=1, g=1, b=1, a=1} end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "glowNotification.glowColor", value) end,
                },
            }
        })
    end
    table.insert(configSections, {
        type = "header",
        text = config.trackerType == 'buffs' and "Aura stacks" or "Charges",
        state = 'collapsed',
        section = {
            {
                type = "customRender",
                render = function(container, lastControl, uid, tType, rerender)
                    return IconSettingsRenderer:RenderCountTextSection(container, lastControl, uid, tType, rerender, config)
                end
            },
            {
                type = "customRender",
                render = function(container, lastControl, uid, tType, rerender)
                    return IconSettingsRenderer:RenderChargeBarSection(container, lastControl, uid, tType, rerender, config)
                end
            }
        }
    })
    if config.trackerType ~= 'buffs' then
        table.insert(configSections, {
            type = "header",
            text = "Custom Label (Accessibility)",
            state = 'collapsed',
            section = {
                {
                    type = "checkbox",
                    label = "Show Custom Label",
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.display") or false end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.display", value) end,
                },
                {
                    type = "textinput",
                    label = "Text:",
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.text") or "" end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.text", value) end,
                },
                {
                    type = "textinput",
                    label = "Font Size:",
                    numeric = true,
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.size") or 14 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.size", value) end,
                },
                {
                    type = "dropdown",
                    label = "Font:",
                    options = GetFontOptions(),
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.font") or "default" end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.font", value) end,
                },
                {
                    type = "customRender",
                    render = function(container, lastControl, uid, tType)
                        return CreateFontFlagsCheckboxes(container, config, lastControl, "customLabel.fontFlags", uid, tType)
                    end
                },
                {
                    type = "colorpicker",
                    label = "Color:",
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.color") or {r=1, g=1, b=1, a=1} end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.color", value) end,
                },
                {
                    type = "textinput",
                    label = "Offset X:",
                    numeric = true,
                    min = -5000,
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.x") or 0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.x", value) end,
                },
                {
                    type = "textinput",
                    label = "Offset Y:",
                    numeric = true,
                    min = -5000,
                    getValue = function(self) return config.getValue(self.uniqueID, "customLabel.y") or 0 end,
                    setValue = function(self, value) config.setValue(self.uniqueID, "customLabel.y", value) end,
                },
            }
        })
    end
    
    return configSections
end

-- ============================================================================
-- SPECIAL VISIBILITY CONDITIONS SECTION RENDERER
-- Called from the customRender control inside the "Special Visibility Conditions"
-- header section.  Returns the last frame created so the outer layout loop can
-- chain subsequent controls from it.
-- ============================================================================

-- ============================================================================
-- SPECIAL VISIBILITY CONDITIONS SECTION RENDERER
-- Called from the customRender control inside the "Special Visibility Conditions"
-- header section.  Returns the last frame created so the outer layout loop can
-- chain subsequent controls from it.
-- ============================================================================

-- Maps each user-visible property label to its dot-path in the tracker config
-- and the type of value input needed.
local PROPERTY_DEFS = {
    { label = "Offset X",              path = "position.x",                     inputType = "text",  default = 0 }, --SetPoint does not accept secret values, so to implement youd need two statusBars for the x and y shift
    { label = "Offset Y",              path = "position.y",                     inputType = "text",  default = 0  }, --SetPoint does not accept secret values, so to implement youd need two statusBars for the x and y shift
    { label = "Icon Color",            path = "iconColor",                      inputType = "color", default = { r = 1, g = 1, b = 1, a = 1 } },
    { label = "Set Desaturated",       path = "iconSettings.desaturated",       inputType = "checkbox", default = false },
    { label = "Icon Custom Texture",   path = "iconSettings.iconTexturePath",   inputType = "text",  inputLabel = "Texture path:",  default = ""  },
    { label = "Icon Width",            path = "iconSettings.width",             inputType = "text",  default = 48  },
    { label = "Icon Height",           path = "iconSettings.height",            inputType = "text",  default = 48  },
    { label = "Opacity",               path = "iconSettings.opacity",           inputType = "text",  default = 1  },
    { label = "Trigger Glow",          path = "glowNotification.glowColor",     inputType = "color", default = { r = 1, g = 1, b = 1, a = 1 } }, -- This is an unusual one, its assumed that if this property is present then it SHOULD should the glow notification when its associated condition passes
    -- { label = "Custom Label",          path = "customLabel.text",               inputType = "text"  },
    { label = "Custom Label Size",     path = "customLabel.size",               inputType = "text", default = 10 },
    { label = "Custom Label X",        path = "customLabel.x",                  inputType = "text", default = 0 },
    { label = "Custom Label Y",        path = "customLabel.y",                  inputType = "text", default = 0  },
    { label = "Custom Label Color",    path = "customLabel.color",              inputType = "color", default = { r = 1, g = 1, b = 1, a = 1 } },
    { label = "Cooldown Text Size",    path = "cooldownText.size",              inputType = "text", default = 10  },
    { label = "Cooldown Text Color",   path = "cooldownText.color",             inputType = "color", default = { r = 1, g = 1, b = 1, a = 1 } },
    { label = "Cooldown Text X",       path = "cooldownText.x",                 inputType = "text", default = 0  },
    { label = "Cooldown Text Y",       path = "cooldownText.y",                 inputType = "text", default = 0  },
    { label = "Count Text Size",       path = "countText.size",                 inputType = "text", default = 0  },
    { label = "Count Text X",          path = "countText.x",                    inputType = "text", default = 0  },
    { label = "Count Text Y",          path = "countText.y",                    inputType = "text", default = 0  },
    { label = "Count Text Color",      path = "countText.color",                inputType = "color", default = { r = 1, g = 1, b = 1, a = 1 } },
    -- { label = "CD Bar Texture",        path = "statusBar.customBarTexture",     inputType = "text"  },
    { label = "CD Bar Color",          path = "statusBar.color",                inputType = "color", default = { r = 1, g = 1, b = 1, a = 1 } },
    -- { label = "CD Bar BG Color",       path = "statusBar.backgroundColor",      inputType = "color" },
    -- { label = "CD Bar Border Color",   path = "statusBar.borderColor",          inputType = "color" },
    -- { label = "CD Bar Border Scale",   path = "statusBar.borderScale",          inputType = "text"  },
    { label = "CD Bar Scale",          path = "statusBar.scale",                inputType = "text", default = 1  },
    { label = "CD Bar X",              path = "statusBar.x",                    inputType = "text", default = 0  },
    { label = "CD Bar Y",              path = "statusBar.y",                    inputType = "text", default = 0  },
    { label = "CD Bar Width",          path = "statusBar.width",                inputType = "text", default = 0  },
    { label = "CD Bar Height",         path = "statusBar.height",               inputType = "text", default = 0  },
}

local _PROP_DEF_BY_PATH = {}
for _, def in ipairs(PROPERTY_DEFS) do _PROP_DEF_BY_PATH[def.path] = def end

local PLUS_ICON_PATH_SVC = "Interface\\AddOns\\SpellStyler\\Media\\Textures\\PlusIcon.tga"


function IconSettingsRenderer:RenderAuraForSpecInput(container, lastControl, uniqueID, trackerType, rerender, config)
    -- Get class and spec info
    local classSpecInfo = SpellStyler.State:GetClassAndSpecInfo()
    
    -- Create header row
    local headerRow = CreateFrame("Frame", nil, container)
    headerRow:SetSize(290, 25)
    headerRow:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -5)
    
    local label = headerRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText("Enable for these specializations:")
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", headerRow, "LEFT", 0, 0)
    
    local currentAnchor = headerRow
    
    -- Create a row for each spec
    for i, specInfo in ipairs(classSpecInfo.specs) do
        local specRow = CreateFrame("Frame", nil, container)
        specRow:SetSize(290, 24)
        specRow:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -2)
        
        -- Create checkbox
        local checkbox = CreateFrame("CheckButton", nil, specRow, "UICheckButtonTemplate")
        checkbox:SetSize(20, 20)
        checkbox:SetPoint("LEFT", specRow, "LEFT", 0, 0)
        
        -- Store references for getValue/setValue
        checkbox.uniqueID = uniqueID
        checkbox.specID = specInfo.specId
        
        -- Set initial state
        local auraSpecs = config.getValue(uniqueID, "auraSpecs") or {}
        checkbox:SetChecked(auraSpecs[specInfo.specId] or false)
        
        -- Handle checkbox click
        checkbox:SetScript("OnClick", function(self)
            local isChecked = self:GetChecked()
            local currentAuraSpecs = config.getValue(self.uniqueID, "auraSpecs") or {}
            currentAuraSpecs[self.specID] = isChecked or false
            config.setValue(self.uniqueID, "auraSpecs", currentAuraSpecs)
        end)
        
        -- Create spec icon
        local iconTexture = specRow:CreateTexture(nil, "ARTWORK")
        iconTexture:SetSize(20, 20)
        iconTexture:SetPoint("LEFT", checkbox, "RIGHT", 5, 0)
        iconTexture:SetTexture(specInfo.icon)
        
        -- Create spec name label
        local specNameLabel = specRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        specNameLabel:SetText(specInfo.name)
        specNameLabel:SetTextColor(0.8, 0.8, 0.8)
        specNameLabel:SetPoint("LEFT", iconTexture, "RIGHT", 5, 0)
        
        currentAnchor = specRow
    end
    
    return currentAnchor
end
-- ============================================================================
-- AURA FILTER DEFINITIONS
-- Each entry maps a user-visible label to an AuraUtil.AuraFilters component.
-- Stored per-tracker under auraConfig.filters as true / false / nil.
-- ============================================================================
local AURA_FILTER_DEFS = {
    {
        label = "Raid Player\nDispellable",
        value = AuraUtil.AuraFilters.RaidPlayerDispellable,
        tooltip = "with HELPFUL	Include only auras someone in the player's raid can purge/steal \n with HARMFUL	Include only auras someone in the player's raid can dispel"
    },
    {
        label = "Raid In\nCombat",
        value = AuraUtil.AuraFilters.RaidInCombat,
        tooltip = "Include only auras flagged to show on raid frames in combat. Combine with HELPFUL & PLAYER to return self-cast HoTs"
    },
    {
        label = "Raid",
        value = AuraUtil.AuraFilters.Raid,
        tooltip = "with HELPFUL	Include only auras the player can apply \n with HARMFUL	Include only auras the player can dispel"
    },
    {
        label = "Player",
        value = AuraUtil.AuraFilters.Player,
        tooltip = "Include only auras that were cast by the player, or by the player's pet or vehicle"
    },
    {
        label = "Include\nNameplate Only",
        value = AuraUtil.AuraFilters.IncludeNameplateOnly,
        tooltip = "When set, auras that are flagged as being nameplate-only will be included. When not set, nameplate-only auras will be filtered out."
    },
    {
        label = "Important",
        value = AuraUtil.AuraFilters.Important,
        tooltip = "Include only auras that are flagged as important (helpful auras that show on enemy nameplates even if non-stealable)"
    },
    {
        label = "Helpful",
        value = AuraUtil.AuraFilters.Helpful,
        tooltip = "Include only helpful auras (buffs)"
    },
    {
        label = "Harmful",
        value = AuraUtil.AuraFilters.Harmful,
        tooltip = "Include only harmful auras (debuffs)"
    },
    {
        label = "External\nDefensive",
        value = AuraUtil.AuraFilters.ExternalDefensive,
        tooltip = "Include only auras that are external defensives"
    },
    {
        label = "Dispellable",
        value = AuraUtil.AuraFilters.Dispellable,
        tooltip = "Include only auras that are dispellable/purgeable/stealable, regardless of whether the player or someone in the player's raid can"
    },
    {
        label = "Crowd\nControl",
        value = AuraUtil.AuraFilters.CrowdControl,
        tooltip = "Include only auras that have a crowd control effect (stun, fear, silence, slow, etc.)"
    },
    {
        label = "Cancelable",
        value = AuraUtil.AuraFilters.Cancelable,
        tooltip = "Include only auras that can be canceled by the player"
    },
    {
        label = "BigDefensive",
        value = AuraUtil.AuraFilters.BigDefensive,
        tooltip = "Include only auras that are big defensives"
    }
}

local AURA_FILTER_CHECK_TEXTURE   = "Interface\\Buttons\\UI-CheckBox-Check"
local AURA_FILTER_EXCLUDE_TEXTURE = "Interface\\RaidFrame\\ReadyCheck-NotReady"

-- ============================================================================
-- ADDITIONAL SPELL IDS INPUT RENDERER (Buffs only)
-- Renders an input field for adding spell IDs to track alongside the main buff
-- ============================================================================
function IconSettingsRenderer:RenderAdditionalSpellIDsInput(container, lastControl, uniqueID, trackerType, rerender, config)
    -- Get existing additional spell IDs
    local additionalIDs = config.getValue(uniqueID, "additionalBuffIDs") or {}
    
    -- Create input row
    local inputRow = CreateFrame("Frame", nil, container)
    inputRow:SetSize(290, 30)
    inputRow:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -5)
    
    local label = inputRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetText("Additional Spell IDs:")
    label:SetTextColor(0.8, 0.8, 0.8)
    label:SetPoint("LEFT", inputRow, "LEFT", 0, 0)
    
    local input = CreateFrame("EditBox", nil, inputRow, "InputBoxTemplate")
    input:SetSize(120, 20)
    input:SetPoint("RIGHT", inputRow, "RIGHT", -10, 0)
    input:SetAutoFocus(false)
    input:SetMaxLetters(10)
    input:SetNumeric(true)
    
    input:SetScript("OnEnterPressed", function(self)
        local spellID = tonumber(self:GetText())
        if spellID then
            -- Get current list
            local ids = config.getValue(uniqueID, "additionalBuffIDs") or {}
            
            -- Check if ID already exists
            local exists = false
            for _, id in ipairs(ids) do
                if id == spellID then
                    exists = true
                    break
                end
            end
            
            if not exists then
                table.insert(ids, spellID)
                config.setValue(uniqueID, "additionalBuffIDs", ids)
                self:SetText("")
                
                -- Force re-render to show the new ID in the list
                if rerender then
                    rerender()
                end
            else
                self:SetText("")
            end
        end
    end)
    
    input:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    
    local currentAnchor = inputRow
    
    -- Render list of added IDs with remove buttons
    for i, spellID in ipairs(additionalIDs) do
        local idRow = CreateFrame("Frame", nil, container)
        idRow:SetSize(290, 24)
        idRow:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -2)
        
        local idText = idRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        idText:SetText("Spell ID: " .. tostring(spellID))
        idText:SetTextColor(0.7, 0.7, 0.7)
        idText:SetPoint("LEFT", idRow, "LEFT", 0, 0)
        
        local removeBtn = CreateFrame("Button", nil, idRow)
        removeBtn:SetSize(16, 16)
        removeBtn:SetPoint("RIGHT", idRow, "RIGHT", 0, 0)
        
        local removeText = removeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        removeText:SetText("X")
        removeText:SetTextColor(1, 0.3, 0.3)
        removeText:SetAllPoints(removeBtn)
        
        removeBtn:SetScript("OnEnter", function(self)
            removeText:SetTextColor(1, 0, 0)
        end)
        
        removeBtn:SetScript("OnLeave", function(self)
            removeText:SetTextColor(1, 0.3, 0.3)
        end)
        
        removeBtn:SetScript("OnClick", function(self)
            -- Remove this spell ID from the list
            local ids = config.getValue(uniqueID, "additionalBuffIDs") or {}
            local newIds = {}
            for _, id in ipairs(ids) do
                if id ~= spellID then
                    table.insert(newIds, id)
                end
            end
            config.setValue(uniqueID, "additionalBuffIDs", newIds)
            
            -- Force re-render to update the list
            if rerender then
                rerender()
            end
        end)
        
        currentAnchor = idRow
    end
    
    return currentAnchor
end

-- ============================================================================
-- AURA CONFIGURATION SECTION RENDERER (Buffs only)
-- Renders the additional spell ID list, the tri-state aura filter checkboxes
-- and the unit token input.
-- ============================================================================
function IconSettingsRenderer:RenderAuraConfigurationSection(container, lastControl, uniqueID, trackerType, rerender, config)
    local currentAnchor = IconSettingsRenderer:RenderAdditionalSpellIDsInput(container, lastControl, uniqueID, trackerType, rerender, config)

    -- Ã¢â€â‚¬Ã¢â€â‚¬ Aura filters (tri-state) Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
    local filtersHeader = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    filtersHeader:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -10)
    filtersHeader:SetText("Aura Filters:")
    filtersHeader:SetTextColor(0.8, 0.8, 0.8)

    local filtersHint = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    filtersHint:SetPoint("TOPLEFT", filtersHeader, "BOTTOMLEFT", 0, -2)
    filtersHint:SetWidth(280)
    filtersHint:SetWordWrap(true)
    filtersHint:SetJustifyH("LEFT")
    filtersHint:SetText("Click once to include, twice to exclude, a third time to clear.")
    filtersHint:SetTextColor(0.5, 0.5, 0.5)

    local hintAnchor = CreateFrame("Frame", nil, container)
    hintAnchor:SetSize(290, 1)
    hintAnchor:SetPoint("TOPLEFT", filtersHint, "BOTTOMLEFT", 0, -4)
    currentAnchor = hintAnchor

    local function GetFilterState(filterValue)
        local filters = config.getValue(uniqueID, "auraConfig.filters") or {}
        return filters[filterValue]
    end

    local function SetFilterState(filterValue, state)
        local filters = config.getValue(uniqueID, "auraConfig.filters") or {}
        if state == nil then
            filters[filterValue] = nil
        else
            filters[filterValue] = state
        end
        config.setValue(uniqueID, "auraConfig.filters", filters)
    end

    local function GetNextFilterState(state)
        if state == nil then
            return true
        elseif state == true then
            return false
        end
        return nil
    end

    local filtersPerRow = 3
    local filterRowHeight = 25
    local filterColumnOffsets = { 0, 96, 192 }
    local filterRow

    for index, def in ipairs(AURA_FILTER_DEFS) do
        local zeroBasedIndex = index - 1
        local rowIndex = math.floor(zeroBasedIndex / filtersPerRow)
        local columnIndex = zeroBasedIndex % filtersPerRow

        if columnIndex == 0 then
            filterRow = CreateFrame("Frame", nil, container)
            filterRow:SetSize(290, filterRowHeight)
            filterRow:SetPoint("TOPLEFT", hintAnchor, "BOTTOMLEFT", 0, -(rowIndex * (filterRowHeight + 2) + 2))
            currentAnchor = filterRow
        end

        local filterCell = CreateFrame("Frame", nil, filterRow)
        filterCell:SetSize(96, filterRowHeight)
        filterCell:SetPoint("TOPLEFT", filterRow, "TOPLEFT", filterColumnOffsets[columnIndex + 1], 0)

        local checkbox = CreateFrame("CheckButton", nil, filterCell, "UICheckButtonTemplate")
        checkbox:SetSize(20, 20)
        checkbox:SetPoint("LEFT", filterCell, "LEFT", 0, 0)

        local stateLabel = filterCell:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        stateLabel:SetPoint("LEFT", checkbox, "RIGHT", 4, 0)
        stateLabel:SetWidth(70)
        stateLabel:SetJustifyH("LEFT")

        local function ApplyState(state)
            if state == true then
                checkbox:SetCheckedTexture(AURA_FILTER_CHECK_TEXTURE)
                checkbox:SetChecked(true)
                stateLabel:SetText(def.label)
                stateLabel:SetTextColor(0.4, 1, 0.4)
            elseif state == false then
                checkbox:SetCheckedTexture(AURA_FILTER_EXCLUDE_TEXTURE)
                checkbox:SetChecked(true)
                stateLabel:SetText("!" .. def.label)
                stateLabel:SetTextColor(1, 0.4, 0.4)
            else
                checkbox:SetChecked(false)
                stateLabel:SetText(def.label)
                stateLabel:SetTextColor(0.8, 0.8, 0.8)
            end
        end

        ApplyState(GetFilterState(def.value))

        checkbox:SetScript("OnClick", function()
            local nextState = GetNextFilterState(GetFilterState(def.value))
            SetFilterState(def.value, nextState)
            ApplyState(nextState)
        end)

        if def.tooltip then
            local function showTooltip(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(def.label, 1, 1, 1)
                GameTooltip:AddLine(def.tooltip, 0.8, 0.8, 0.8, true)
                GameTooltip:Show()
            end
            local function hideTooltip() GameTooltip:Hide() end
            checkbox:SetScript("OnEnter", showTooltip)
            checkbox:SetScript("OnLeave", hideTooltip)
            filterCell:EnableMouse(true)
            filterCell:SetScript("OnEnter", showTooltip)
            filterCell:SetScript("OnLeave", hideTooltip)
        end
    end

    -- Ã¢â€â‚¬Ã¢â€â‚¬ Unit token input Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
    local unitRow = CreateFrame("Frame", nil, container)
    unitRow:SetSize(290, 30)
    unitRow:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -10)

    local unitLabel = unitRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    unitLabel:SetText("Unit to apply to:")
    unitLabel:SetTextColor(0.8, 0.8, 0.8)
    unitLabel:SetPoint("LEFT", unitRow, "LEFT", 0, 0)

    local unitInput = CreateFrame("EditBox", nil, unitRow, "InputBoxTemplate")
    unitInput:SetSize(120, 18)
    unitInput:SetPoint("RIGHT", unitRow, "RIGHT", 0, 0)
    unitInput:SetAutoFocus(false)
    unitInput:SetMaxLetters(32)
    unitInput:SetText(config.getValue(uniqueID, "auraConfig.unit") or "")

    local function showUnitTooltip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Unit to apply to", 1, 1, 1)
        GameTooltip:AddLine("To find available unit token values, check https://warcraft.wiki.gg/wiki/UnitToken", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    local function hideUnitTooltip() GameTooltip:Hide() end
    unitInput:SetScript("OnEnter", showUnitTooltip)
    unitInput:SetScript("OnLeave", hideUnitTooltip)
    unitLabel:SetScript("OnEnter", showUnitTooltip)
    unitLabel:SetScript("OnLeave", hideUnitTooltip)

    local function commitUnit(self)
        config.setValue(uniqueID, "auraConfig.unit", self:GetText())
    end
    unitInput:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        commitUnit(self)
    end)
    unitInput:SetScript("OnEditFocusLost", commitUnit)
    unitInput:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    return unitRow
end

-- ============================================================================
-- COUNT/CHARGE TEXT SECTION RENDERER
-- Called from the customRender control inside the "Count/Charge Text" header.
-- Renders text-based count/charge display settings.
-- ============================================================================

function IconSettingsRenderer:RenderCountTextSection(container, lastControl, uniqueID, trackerType, rerender, config)
    -- Build section inputs array for text display
    local sectionInputs = {
        {
            type = "checkbox",
            label = "Display Charge/Count Text",
            getValue = function(self) return config.getValue(self.uniqueID, "countText.display") or false end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.display", value) end,
        },
        {
            type = "checkbox",
            label = "Replace with Spell Display Count",
            tooltip = "This will render the display count for the spell. This is different than charges and stacks. An example is Expel Harm showing the count of healing Spheres. The value is pulled from the action bar and the spell must be on the bar for it to work.",
            getValue = function(self) return config.getValue(self.uniqueID, "countText.useSpellDisplayCount") or false end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.useSpellDisplayCount", value) end,
        },
        {
            type = "textinput",
            label = "Size:",
            numeric = true,
            getValue = function(self) return config.getValue(self.uniqueID, "countText.size") or 14 end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.size", value) end,
        },
        {
            type = "dropdown",
            label = "Font:",
            options = GetFontOptions(),
            getValue = function(self) return config.getValue(self.uniqueID, "countText.font") or "default" end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.font", value) end,
        },
        {
            type = "customRender",
            render = function(container, lastControl, uid, tType)
                return CreateFontFlagsCheckboxes(container, config, lastControl, "countText.fontFlags", uid, tType)
            end
        },
        {
            type = "colorpicker",
            label = "Color:",
            getValue = function(self) return config.getValue(self.uniqueID, "countText.color") or {r=1, g=1, b=1, a=1} end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.color", value) end,
        },
        {
            type = "textinput",
            label = "Offset X:",
            numeric = true,
            min = -5000,
            getValue = function(self) return config.getValue(self.uniqueID, "countText.x") or 0 end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.x", value) end,
        },
        {
            type = "textinput",
            label = "Offset Y:",
            numeric = true,
            min = -5000,
            getValue = function(self) return config.getValue(self.uniqueID, "countText.y") or 0 end,
            setValue = function(self, value) config.setValue(self.uniqueID, "countText.y", value) end,
        },
    }
    
    -- Now render all the inputs using the existing rendering logic
    local currentAnchor = lastControl
    for _, inputDef in ipairs(sectionInputs) do
        -- Set uniqueID and trackerType on the input definition so getValue/setValue can access them
        inputDef.uniqueID = uniqueID
        inputDef.trackerType = trackerType

        if not inputDef.shouldRender or inputDef:shouldRender() then
            if inputDef.type == "checkbox" then
            currentAnchor = CreateCheckbox(container, inputDef, currentAnchor)
            elseif inputDef.type == "textinput" then
            currentAnchor = CreateTextInput(container, inputDef, currentAnchor)
            elseif inputDef.type == "colorpicker" then
            currentAnchor = CreateColorPicker(container, inputDef, currentAnchor)
            elseif inputDef.type == "dropdown" then
            currentAnchor = self:CreateDropdown(container, inputDef, currentAnchor)
            elseif inputDef.type == "positionbuttons" then
            -- Set up getX/setX/getY/setY methods based on pathPrefix
            local pathPrefix = inputDef.pathPrefix or (inputDef.isBarPosition and "statusBar" or "position")
            inputDef.getX = function(self)
                return config.getValue(self.uniqueID, pathPrefix .. ".x") or 0
            end
            inputDef.getY = function(self)
                return config.getValue(self.uniqueID, pathPrefix .. ".y") or 0
            end
            inputDef.setX = function(self, value)
                config.setValue(self.uniqueID, pathPrefix .. ".x", value)
            end
            inputDef.setY = function(self, value)
                config.setValue(self.uniqueID, pathPrefix .. ".y", value)
            end
            currentAnchor = CreatePositionInputs(container, inputDef, currentAnchor, inputDef.isBarPosition)
            end
        end
    end
    
    return currentAnchor
end

-- ============================================================================
-- COUNT/CHARGE BAR SECTION RENDERER
-- Called from the customRender control inside the "Count/Charge Bar" header.
-- Renders status bar display settings for charge/count visualization.
-- ============================================================================

-- Helper function to build charge bar input definitions
-- Used by the single-icon renderer.
local function GetChargeBarInputDefinitions(config, rerender)
    local options = config.trackerType ~= buffs and {
        { label = "Always", value = "always" },
        { label = "Only when >= 1", value = "available" },
        { label = "Never", value = "never" },
    } or {
        { label = "Always", value = "always" },
        { label = "Never", value = "never" },
    }
    local sectionInputs = {
        {
            type = "dropdown",
            label = "Charge Bar Display:",
            options = options,
            getValue = function(self) 
                local val = config.getValue(self.uniqueID, "visualChargeBar.displayState")
                return val or "never"
            end,
            setValue = function(self, value) 
                config.setValue(self.uniqueID, "visualChargeBar.displayState", value) 
            end,
        },
    }
    
    -- Add bar configuration inputs
    local barInputs = CreateStatusBarInputs("visualChargeBar", config, { 
        includeMockCooldown = false, 
        includeDisplayState = false,
        isBarPosition = false,
        rerender = rerender
    })
    for _, input in ipairs(barInputs) do
        table.insert(sectionInputs, input)
    end
    
    -- Add min/max value inputs for bar range configuration
    -- auras dont currently support settings a min value
    if config.trackerType ~= buffs then
        table.insert(sectionInputs, {
            type = "textinput",
            label = "Min Value:",
            numeric = true,
            min = 0,
            getValue = function(self) return config.getValue(self.uniqueID, "visualChargeBar.minValue") or 0 end,
            setValue = function(self, value) config.setValue(self.uniqueID, "visualChargeBar.minValue", value) end,
        })
    end
    table.insert(sectionInputs, {
        type = "textinput",
        label = "Max Value:",
        numeric = true,
        min = 1,
        getValue = function(self) return config.getValue(self.uniqueID, "visualChargeBar.maxValue") or 5 end,
        setValue = function(self, value) config.setValue(self.uniqueID, "visualChargeBar.maxValue", value) end,
    })
    
    return sectionInputs
end

function IconSettingsRenderer:RenderChargeBarSection(container, lastControl, uniqueID, trackerType, rerender, config)
    -- Build section inputs array for bar display
    local sectionInputs = GetChargeBarInputDefinitions(config, rerender)
    
    -- Now render all the inputs using the existing rendering logic
    local currentAnchor = lastControl
    for _, inputDef in ipairs(sectionInputs) do
        -- Set uniqueID and trackerType on the input definition so getValue/setValue can access them
        inputDef.uniqueID = uniqueID
        inputDef.trackerType = trackerType

        if not inputDef.shouldRender or inputDef:shouldRender() then
            if inputDef.type == "checkbox" then
            currentAnchor = CreateCheckbox(container, inputDef, currentAnchor)
            elseif inputDef.type == "textinput" then
            currentAnchor = CreateTextInput(container, inputDef, currentAnchor)
            elseif inputDef.type == "colorpicker" then
            currentAnchor = CreateColorPicker(container, inputDef, currentAnchor)
            elseif inputDef.type == "dropdown" then
            currentAnchor = self:CreateDropdown(container, inputDef, currentAnchor)
            elseif inputDef.type == "positionbuttons" then
            -- Set up getX/setX/getY/setY methods based on pathPrefix
            local pathPrefix = inputDef.pathPrefix or (inputDef.isBarPosition and "statusBar" or "position")
            inputDef.getX = function(self)
                return config.getValue(self.uniqueID, pathPrefix .. ".x") or 0
            end
            inputDef.getY = function(self)
                return config.getValue(self.uniqueID, pathPrefix .. ".y") or 0
            end
            inputDef.setX = function(self, value)
                config.setValue(self.uniqueID, pathPrefix .. ".x", value)
            end
            inputDef.setY = function(self, value)
                config.setValue(self.uniqueID, pathPrefix .. ".y", value)
            end
            currentAnchor = CreatePositionInputs(container, inputDef, currentAnchor, inputDef.isBarPosition)
            end
        end
    end
    
    return currentAnchor
end

-- ============================================================================
-- PROPERTY OVERRIDE CREATOR
-- Called from the customRender control inside the "Property Overrides"
-- header section.  Returns the last frame created so the outer layout loop can
-- chain subsequent controls from it.
-- ============================================================================

function IconSettingsRenderer:RenderPropertyOverrideCreator(container, lastControl, uniqueID, trackerType, rerender)
    local conditions = SpellStyler.State:GetSpecialVisibilityConditions(uniqueID, trackerType)

    -- Ã¢â€â‚¬Ã¢â€â‚¬ "Add" row Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
    local addRow = CreateFrame("Frame", nil, container)
    addRow:SetSize(290, 28)
    addRow:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, -10)

    local nameInput = CreateFrame("EditBox", nil, addRow, "InputBoxTemplate")
    nameInput:SetSize(150, 18)
    nameInput:SetPoint("LEFT", addRow, "LEFT", 14, 0)
    nameInput:SetAutoFocus(false)
    nameInput:SetMaxLetters(64)
    nameInput:SetText("New Condition")

    local addBtn = CreateFrame("Button", nil, addRow, "UIPanelButtonTemplate")
    addBtn:SetSize(76, 22)
    addBtn:SetPoint("LEFT", nameInput, "RIGHT", 6, 0)
    addBtn:SetText("Add")
    addBtn:SetScript("OnClick", function()
        local name = nameInput:GetText()
        if name and name ~= "" then
            SpellStyler.State:AddSpecialVisibilityCondition(uniqueID, trackerType, name)
            rerender()
        end
    end)

    -- Thin divider beneath the Add row
    local divider = container:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(0.4, 0.4, 0.4, 0.4)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT",  addRow, "BOTTOMLEFT",  0, -6)
    divider:SetPoint("TOPRIGHT", addRow, "BOTTOMRIGHT", 0, -6)

    local dividerAnchor = CreateFrame("Frame", nil, container)
    dividerAnchor:SetSize(290, 1)
    dividerAnchor:SetPoint("TOPLEFT", addRow, "BOTTOMLEFT", 0, -6)

    local currentAnchor = dividerAnchor

    local uidKey = tostring(uniqueID)
    _conditionEntryStates[uidKey] = _conditionEntryStates[uidKey] or {}

    for i, cond in ipairs(conditions) do
        local isExpanded = (_conditionEntryStates[uidKey][i] ~= "collapsed")
        local conditionIndex  = i

        -- Sub-header bar
        local subHeaderBg = CreateFrame("Frame", nil, container)
        subHeaderBg:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -8)
        subHeaderBg:SetSize(258, 22)
        local subHeaderTexture = subHeaderBg:CreateTexture(nil, "BACKGROUND")
        subHeaderTexture:SetAllPoints(subHeaderBg)
        subHeaderTexture:SetTexture(isExpanded
            and "Interface\\AddOns\\SpellStyler\\Media\\Textures\\bar_full_minus_green"
            or  "Interface\\AddOns\\SpellStyler\\Media\\Textures\\bar_full_plus_green")

        local subHeaderBtn = CreateFrame("Button", nil, subHeaderBg)
        subHeaderBtn:SetAllPoints(subHeaderBg)

        local condLabel = (cond.customName and cond.customName ~= "") and cond.customName or ("Condition " .. i)
        local subHeaderText = subHeaderBg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        subHeaderText:SetPoint("LEFT", subHeaderBg, "LEFT", 8, 0)
        subHeaderText:SetText(condLabel)

        subHeaderText:SetTextColor(86/255, 160/255, 130/255)

        local delBtn = CreateFrame("Button", nil, container, "UIPanelCloseButton")
        delBtn:SetSize(22, 22)
        delBtn:SetPoint("LEFT", subHeaderBg, "RIGHT", 4, 0)
        delBtn:SetScript("OnClick", function()
            -- Get the frame and conditional key before removing from state
            local customFrame = SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType] and SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType][uniqueID]
            local conditionalKey = (cond.customName and cond.customName ~= "") and cond.customName or (cond.conditionalName or ("Condition " .. conditionIndex))
            
            -- Remove from state
            SpellStyler.State:RemoveSpecialVisibilityCondition(uniqueID, trackerType, conditionIndex)
            _conditionEntryStates[uidKey][conditionIndex] = nil
            
            -- Explicitly clear this conditional's cached overrides and update the frame
            if customFrame and SpellStyler.ConditionalEngine then
                SpellStyler.ConditionalEngine:ClearFramePropertyOverrides(customFrame, conditionalKey)
                if SpellStyler.FrameTrackerManager then
                    RefreshTrackerVisuals(uniqueID, trackerType)
                end
            end
            
            -- Now rerender the UI to show the deletion
            rerender()
        end)

        subHeaderBtn:SetScript("OnClick", function()
            if _conditionEntryStates[uidKey][conditionIndex] == "collapsed" then
                _conditionEntryStates[uidKey][conditionIndex] = nil
            else
                _conditionEntryStates[uidKey][conditionIndex] = "collapsed"
            end
            rerender()
        end)

        currentAnchor = subHeaderBg

        if isExpanded then
            -- Ã¢â€â‚¬Ã¢â€â‚¬ Property overrides Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
            local overrides = cond.propertyOverrides or {}

            local BOX_W    = 252  -- bordered box width; delete btn floats to the right
            local BOX_PAD  = 6   -- inner horizontal/vertical padding
            local ROW_H    = 24  -- height of each inner row
            local ROW_GAP  = 4   -- gap between the rows
            local BOX_H    = BOX_PAD + ROW_H + ROW_GAP + ROW_H + ROW_GAP + ROW_H + (BOX_PAD * 2)  -- 92

            for j, override in ipairs(overrides) do
                local propertyOverrideIndex = j
                local propDef   = _PROP_DEF_BY_PATH[override.property]

                -- Ã¢â€â‚¬Ã¢â€â‚¬ Bordered container for this override Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
                local overrideBox = CreateFrame("Frame", nil, container, "BackdropTemplate")
                overrideBox:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -6)
                overrideBox:SetSize(290, BOX_H)
                overrideBox:SetBackdrop({
                    bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    tile = true, tileSize = 16, edgeSize = 10,
                    insets = { left = 3, right = 3, top = 3, bottom = 3 },
                })
                overrideBox:SetBackdropColor(0.07, 0.07, 0.14, 0.75)
                overrideBox:SetBackdropBorderColor(0.32, 0.32, 0.52, 0.85)

                -- Delete button Ã¢â‚¬â€œ floats to the right of the box (matches sub-header pattern)
                local delOverrideBtn = CreateFrame("Button", nil, container, "UIPanelCloseButton")
                delOverrideBtn:SetSize(20, 20)
                delOverrideBtn:SetPoint("TOPRIGHT", overrideBox, "TOPRIGHT", -4, -4)
                delOverrideBtn:SetScript("OnClick", function()
                    -- Get the frame and conditional key before removing from state
                    local customFrame = SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType] and SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType][uniqueID]
                    local conditionalKey = (cond.customName and cond.customName ~= "") and cond.customName or (cond.conditionalName or ("Condition " .. conditionIndex))
                    
                    -- Remove the property override from state
                    SpellStyler.State:RemovePropertyOverride(uniqueID, trackerType, conditionIndex, propertyOverrideIndex)
                    
                    -- Explicitly clear this conditional's cached overrides and update the frame
                    if customFrame and SpellStyler.ConditionalEngine then
                        SpellStyler.ConditionalEngine:ClearFramePropertyOverrides(customFrame, conditionalKey)
                        SpellStyler.ConditionalEngine:EvaluateAll()
                        RefreshTrackerVisuals(uniqueID, trackerType)
                    end
                    
                    -- Now rerender the UI to show the deletion
                    rerender()
                end)

                -- Ã¢â€â‚¬Ã¢â€â‚¬ Row 1: "Set property:" Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
                local propLabel = overrideBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                propLabel:SetPoint("TOPLEFT", overrideBox, "TOPLEFT", BOX_PAD, -BOX_PAD)
                propLabel:SetText("Set property:")
                propLabel:SetTextColor(0.65, 0.65, 0.65)

                -- Dropdown anchored to the right edge of the box
                -- UIDropDownMenuTemplate has ~16px right dead-zone; +14 corrects for it
                local propDropdown = CreateFrame("Frame", nil, overrideBox, "UIDropDownMenuTemplate")
                propDropdown:SetPoint("TOPRIGHT", delOverrideBtn, "TOPLEFT", 10, 0)
                UIDropDownMenu_SetWidth(propDropdown, 130)

                local function RefreshPropDropdown()
                    local def = _PROP_DEF_BY_PATH[override.property]
                    UIDropDownMenu_SetText(propDropdown, def and def.label or "|cFF888888(pick one)|r")
                end

                UIDropDownMenu_Initialize(propDropdown, function(self, level)
                    for _, def in ipairs(PROPERTY_DEFS) do
                        local info   = UIDropDownMenu_CreateInfo()
                        info.text    = def.label
                        info.value   = def.path
                        info.checked = (override.property == def.path)
                        info.func    = function(btn)
                            -- TODO: If the property is the glow notification call a method to add or update the glowNotification to work via alpha rather than duration
                            local updatePayload = {
                                {
                                    condIndex = conditionIndex,
                                    overrideIndex = propertyOverrideIndex,
                                    field = "property",
                                    value = btn.value
                                }
                            }
                            -- SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, conditionIndex, propertyOverrideIndex, "property", btn.value)
                            local selectedPropertyConfig = _PROP_DEF_BY_PATH[btn.value]
                            if selectedPropertyConfig then
                                table.insert(updatePayload, {
                                    condIndex = conditionIndex,
                                    overrideIndex = propertyOverrideIndex,
                                    field = "value",
                                    value = selectedPropertyConfig.default
                                })
                            end
                            SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, updatePayload)
                            rerender()
                        end
                        UIDropDownMenu_AddButton(info, level)
                    end
                end)
                RefreshPropDropdown()

                -- Ã¢â€â‚¬Ã¢â€â‚¬ Row 2: Value input (label from propDef.inputLabel or "Set value:") Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
                local valLabel = overrideBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                valLabel:SetPoint("TOPLEFT", overrideBox, "TOPLEFT", BOX_PAD, -(BOX_PAD + ROW_H + ROW_GAP) - 5)
                valLabel:SetText((propDef and propDef.inputLabel) or "Set value:")
                valLabel:SetTextColor(0.65, 0.65, 0.65)

                if propDef and propDef.inputType == "color" then
                    local colorVal = type(override.value) == "table" and override.value or { r=1, g=1, b=1, a=1 }
                    local colorBtn = CreateFrame("Button", nil, overrideBox, "BackdropTemplate")
                    colorBtn:SetSize(46, 16)
                    colorBtn:SetPoint("TOPRIGHT", propDropdown, "BOTTOMRIGHT", -16, -4)
                    colorBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
                    colorBtn:SetBackdropColor(colorVal.r, colorVal.g, colorVal.b, colorVal.a or 1)
                    colorBtn:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
                    colorBtn:SetScript("OnClick", function()
                        local cur = type(override.value) == "table" and override.value or { r=1, g=1, b=1, a=1 }
                        local info = {
                            swatchFunc = function()
                                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                                local na = ColorPickerFrame:GetColorAlpha() or 1
                                colorBtn:SetBackdropColor(nr, ng, nb, na)
                                SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, {{
                                    condIndex = conditionIndex,
                                    overrideIndex = propertyOverrideIndex,
                                    field = "value",
                                    value = { r=nr, g=ng, b=nb, a=na }
                                }})
                            end,
                            opacityFunc = function()
                                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                                local na = ColorPickerFrame:GetColorAlpha() or 1
                                colorBtn:SetBackdropColor(nr, ng, nb, na)
                                SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, {{
                                    condIndex = conditionIndex,
                                    overrideIndex = propertyOverrideIndex,
                                    field = "value",
                                    value = { r=nr, g=ng, b=nb, a=na }
                                }})
                            end,
                            cancelFunc = function(prev)
                                colorBtn:SetBackdropColor(prev.r, prev.g, prev.b, prev.a or 1)
                                SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, {{
                                    condIndex = conditionIndex,
                                    overrideIndex = propertyOverrideIndex,
                                    field = "value",
                                    value = { r=prev.r, g=prev.g, b=prev.b, a=prev.a or 1 }
                                }})
                            end,
                            hasOpacity = 1,
                            opacity    = cur.a or 1,
                            r = cur.r or 1,
                            g = cur.g or 1,
                            b = cur.b or 1,
                        }
                        ColorPickerFrame:SetupColorPickerAndShow(info)
                    end)
                elseif propDef and propDef.inputType == "text" then
                    local textInput = CreateFrame("EditBox", nil, overrideBox, "InputBoxTemplate")
                    textInput:SetSize(130, 18)
                    textInput:SetPoint("TOPRIGHT", propDropdown, "BOTTOMRIGHT", -16, -4)
                    textInput:SetAutoFocus(false)
                    textInput:SetMaxLetters(256)
                    textInput:SetText(tostring(override.value or ""))
                    textInput:SetScript("OnTextChanged", function(self)
                        local number
                        pcall(function() number = tonumber(self:GetText()) end) 
                        if number then
                            SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, {{
                                condIndex = conditionIndex,
                                overrideIndex = propertyOverrideIndex,
                                field = "value",
                                value = tonumber(self:GetText())
                            }})
                        end
                    end)
                elseif propDef and propDef.inputType == "checkbox" then
                    -- Create a container frame for the checkbox + label
                    local checkboxContainer = CreateFrame("Frame", nil, overrideBox)
                    checkboxContainer:SetSize(150, 20)
                    checkboxContainer:SetPoint("TOPRIGHT", propDropdown, "BOTTOMRIGHT", -16, -4)
                    
                    -- Checkbox
                    local checkbox = CreateFrame("CheckButton", nil, checkboxContainer, "UICheckButtonTemplate")
                    checkbox:SetSize(20, 20)
                    checkbox:SetPoint("RIGHT", checkboxContainer, "RIGHT", 0, 0)
                    checkbox:SetChecked(override.value or false)
                    checkbox:SetScript("OnClick", function(self)
                        SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, {{
                            condIndex = conditionIndex,
                            overrideIndex = propertyOverrideIndex,
                            field = "value",
                            value = self:GetChecked()
                        }})
                    end)
                    
                    -- Label (property name from propDef.label)
                    local checkboxLabel = checkboxContainer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    checkboxLabel:SetPoint("RIGHT", checkbox, "LEFT", -4, 0)
                    checkboxLabel:SetText(propDef.label)
                    checkboxLabel:SetTextColor(0.8, 0.8, 0.8)

                end

                -- Ã¢â€â‚¬Ã¢â€â‚¬ Row 3: Duration input Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
                local durationLabel = overrideBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                durationLabel:SetPoint("TOPLEFT", overrideBox, "TOPLEFT", BOX_PAD, -(BOX_PAD + ROW_H + ROW_GAP + ROW_H + ROW_GAP))
                durationLabel:SetWidth(170)
                durationLabel:SetWordWrap(true)
                durationLabel:SetJustifyH("LEFT")
                durationLabel:SetText("Add duration for temporary application. Otherwise leave blank")
                durationLabel:SetTextColor(0.65, 0.65, 0.65)

                local durationInput = CreateFrame("EditBox", nil, overrideBox, "InputBoxTemplate")
                durationInput:SetSize(60, 18)
                durationInput:SetPoint("TOPRIGHT", propDropdown, "BOTTOMRIGHT", -16, -(ROW_H + ROW_GAP + 4))
                durationInput:SetAutoFocus(false)
                durationInput:SetMaxLetters(10)
                durationInput:SetText(tostring(override.duration or ""))
                durationInput:SetScript("OnTextChanged", function(self)
                    local text = self:GetText()
                    local duration = (text and text ~= "") and tonumber(text) or nil
                    SpellStyler.State:SetPropertyOverrideField(uniqueID, trackerType, {{
                            condIndex = conditionIndex,
                            overrideIndex = propertyOverrideIndex,
                            field = "duration",
                            value = duration
                        }})
                end)
                
                -- Check if the conditional requires constant updates (e.g., UnitHealth)
                -- If so, disable duration input since time-limited overrides can't work
                local requiresConstantUpdate = false
                if cond.conditionalName and cond.conditionalName ~= "" and SpellStyler.ConditionalEngine then
                    requiresConstantUpdate = SpellStyler.ConditionalEngine:ConditionalRequiresConstantUpdate(cond.conditionalName)
                end
                
                if requiresConstantUpdate then
                    -- Disable the input
                    durationInput:SetEnabled(false)
                    durationInput:SetTextColor(0.5, 0.5, 0.5)
                    durationInput:SetText("")
                    
                    -- Update label to show it's disabled
                    durationLabel:SetTextColor(0.5, 0.5, 0.5)
                    
                    -- Add tooltip to both label and input explaining why
                    local tooltipText = "The condition used is unable to detect when the state changes, and is thus unable to apply a timer. The property override is either applied or not applied. Please reach out on the discord (found on the addon page) for more information"
                    
                    durationLabel:SetScript("OnEnter", function(self)
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(tooltipText, nil, nil, nil, nil, true)
                        GameTooltip:Show()
                    end)
                    durationLabel:SetScript("OnLeave", function(self)
                        GameTooltip:Hide()
                    end)
                    
                    durationInput:SetScript("OnEnter", function(self)
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(tooltipText, nil, nil, nil, nil, true)
                        GameTooltip:Show()
                    end)
                    durationInput:SetScript("OnLeave", function(self)
                        GameTooltip:Hide()
                    end)
                end

                currentAnchor = overrideBox
            end

            -- Ã¢â€â‚¬Ã¢â€â‚¬ Plus button to add a new property override Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
            local plusRow = CreateFrame("Frame", nil, container)
            plusRow:SetSize(290, 26)
            plusRow:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -4)

            local plusBtn = CreateFrame("Button", nil, plusRow)
            plusBtn:SetSize(18, 18)
            plusBtn:SetPoint("LEFT", plusRow, "LEFT", 0, 0)
            local plusTex = plusBtn:CreateTexture(nil, "ARTWORK")
            plusTex:SetAllPoints()
            plusTex:SetTexture(PLUS_ICON_PATH_SVC)
            local plusHl = plusBtn:CreateTexture(nil, "HIGHLIGHT")
            plusHl:SetAllPoints()
            plusHl:SetTexture(PLUS_ICON_PATH_SVC)
            plusHl:SetAlpha(0.6)
            plusBtn:SetScript("OnClick", function()
                SpellStyler.State:AddPropertyOverride(uniqueID, trackerType, conditionIndex)
                rerender()
            end)

            local plusLabel = plusRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            plusLabel:SetPoint("LEFT", plusBtn, "RIGHT", 4, 0)
            plusLabel:SetText("Add property override")
            plusLabel:SetTextColor(0.5, 0.5, 0.5)

            currentAnchor = plusRow

            -- Ã¢â€â‚¬Ã¢â€â‚¬ "When condition is true:" conditional selector Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬Ã¢â€â‚¬
            local condTriggerRow = CreateFrame("Frame", nil, container)
            condTriggerRow:SetSize(290, 30)
            condTriggerRow:SetPoint("TOPLEFT", currentAnchor, "BOTTOMLEFT", 0, -8)

            local condTriggerLabel = condTriggerRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            condTriggerLabel:SetPoint("LEFT", condTriggerRow, "LEFT", 0, 2)
            condTriggerLabel:SetText("When condition is true:")
            condTriggerLabel:SetTextColor(0.65, 0.65, 0.65)

            local condTriggerDropdown = CreateFrame("Frame", nil, condTriggerRow, "UIDropDownMenuTemplate")
            condTriggerDropdown:SetPoint("RIGHT", condTriggerRow, "RIGHT", 18, 0)
            UIDropDownMenu_SetWidth(condTriggerDropdown, 110)

            local function RefreshCondTrigger()
                local name = cond.conditionalName
                UIDropDownMenu_SetText(condTriggerDropdown, (name and name ~= "") and name or "|cFF888888(none)|r")
            end

            UIDropDownMenu_Initialize(condTriggerDropdown, function(self, level)
                -- "(none)" option
                local noneInfo    = UIDropDownMenu_CreateInfo()
                noneInfo.text     = "|cFF888888(none)|r"
                noneInfo.value    = ""
                noneInfo.checked  = (cond.conditionalName == "" or cond.conditionalName == nil)
                noneInfo.func     = function()
                    SpellStyler.State:SetSpecialVisibilityConditionConditionalName(uniqueID, trackerType, conditionIndex, "")
                    if SpellStyler.ConditionalEngine then
                        SpellStyler.ConditionalEngine:EvaluateAll()
                    end
                    rerender()  -- Rerender to update duration input state
                end
                UIDropDownMenu_AddButton(noneInfo, level)

                -- Saved conditionals from the DB
                local names = {}
                if SpellStyler_DB and SpellStyler_DB.conditionals then
                    for name in pairs(SpellStyler_DB.conditionals) do
                        table.insert(names, name)
                    end
                    table.sort(names)
                end
                for _, name in ipairs(names) do
                    local info   = UIDropDownMenu_CreateInfo()
                    info.text    = name
                    info.value   = name
                    info.checked = (cond.conditionalName == name)
                    info.func    = function(btn)
                        SpellStyler.State:SetSpecialVisibilityConditionConditionalName(uniqueID, trackerType, conditionIndex, btn.value)
                        rerender()  -- Rerender to update duration input state
                    end
                    UIDropDownMenu_AddButton(info, level)
                end
                if #names == 0 then
                    local info    = UIDropDownMenu_CreateInfo()
                    info.text     = "|cFF888888(no conditionals saved)|r"
                    info.disabled = true
                    UIDropDownMenu_AddButton(info, level)
                end
            end)
            RefreshCondTrigger()

            currentAnchor = condTriggerRow
        end
    end

    -- Return the last frame so the outer renderer can anchor the next section to it
    return currentAnchor
end

-- ============================================================================
-- GENERIC CONFIG CONTROL RENDERER
-- ============================================================================
--[[
	options = {
		parentFrame
		uniqueID,
		trackerType
	}
]]
function IconSettingsRenderer:HideSelectedIconHeader()
    if selectedIconHeader then
        selectedIconHeader:Hide()
        selectedIconHeader:SetParent(nil)
        selectedIconHeader = nil
    end
    if self._selectedIconHeaderHost then
        self._selectedIconHeaderHost:Hide()
    end
    if self._selectedIconActionsHost then
        self._selectedIconActionsHost:Hide()
        for _, child in ipairs({ self._selectedIconActionsHost:GetChildren() }) do
            child:Hide()
            child:SetParent(nil)
        end
    end
    if self._selectedDisableConfirmPopup then
        self._selectedDisableConfirmPopup:Hide()
        self._selectedDisableConfirmPopup:SetParent(nil)
        self._selectedDisableConfirmPopup = nil
    end
end

function IconSettingsRenderer:RenderConfigControlsForSpecificIcon(options)
    -- Render directly into scrollChild (YELLOW) instead of nested containers
    local parent = options.parentFrame or settingsScrollChild
	if not parent then return end
    self:HideSelectedIconHeader()
	local trackerKey = options.trackerKey
	local trackerType = options.trackerType or IconSettingsRenderer:getTrackerTypeForID(trackerKey)
    local PANEL_WIDTH = options.panelWidth or 400
    options.sectionStates = options.sectionStates or {}

    -- Reset position shifters for this render pass; set as direct closures below
    _shiftIconPosition = function(axis, delta)
        local x = SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, "position.x") or 0
        local y = SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, "position.y") or 0
        local newValue = (axis == "x" and x or y) + delta
        SpellStyler.State:SetTrackerValueConfigProperty(trackerKey, trackerType, "position." .. axis, newValue)
        -- Update input field if it exists
        if _iconPositionInputs[axis] then
            _iconPositionInputs[axis]:SetText(tostring(newValue))
        end

        if trackerType == 'buffs' and SpellStyler.BuffManager then
            if SpellStyler.BuffManager.buffContainers[trackerKey] then
                local containerData = SpellStyler.BuffManager.buffContainers[trackerKey]
                
                -- Hide and clean up aura container
                local trackedConfig = SpellStyler.State:GetSpecificTrackerValue(trackerKey, 'buffs')
                if containerData and trackedConfig then
                    SpellStyler.BuffManager:UpdateAura(containerData, trackedConfig)
                    -- containerData.auraContainer:UpdateAllAuras()
                end
            end
        else
            RefreshTrackerVisuals(trackerKey, trackerType)
        end
    end
    _shiftBarPosition = function(axis, delta)
        local x = SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, "statusBar.x") or 0
        local y = SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, "statusBar.y") or 0
        local newValue = (axis == "x" and x or y) + delta
        SpellStyler.State:SetTrackerValueConfigProperty(trackerKey, trackerType, "statusBar." .. axis, newValue)
        -- Update input field if it exists
        if _barPositionInputs[axis] then
            _barPositionInputs[axis]:SetText(tostring(newValue))
        end
    end
    if IconSettingsRenderer.keyboardFrame then IconSettingsRenderer.keyboardFrame:EnableKeyboard(false) end
    _iconSizeInputs.width = nil
    _iconSizeInputs.height = nil
    
    -- Clear all old controls from scroll child
    -- Collect all children and regions first to avoid iteration issues during removal
    local childrenToRemove = {}
    for _, child in ipairs({parent:GetChildren()}) do
        table.insert(childrenToRemove, child)
    end
    
    local regionsToRemove = {}
    for _, region in ipairs({parent:GetRegions()}) do
        if region:IsObjectType("FontString") or region:IsObjectType("Texture") then
            table.insert(regionsToRemove, region)
        end
    end
    
    -- Now remove all children
    for _, child in ipairs(childrenToRemove) do
        child:Hide()
        child:SetParent(nil)
    end
    
    -- And clear all regions
    for _, region in ipairs(regionsToRemove) do
        region:Hide()
        if region:IsObjectType("FontString") then
            region:SetText("")
        end
    end
    
    parent.currentControlsContainer = nil
    
    -- Clear any stale button references from the tracker frame
    local trackerFrame = SpellStyler.FrameTrackerManager:GetTrackerFrame(trackerKey, trackerType)
    if trackerFrame then
        trackerFrame._spellStyler_mockCooldownBtn = nil
    end
    
    -- Build config object with proper getValue/setValue for FrameTrackerManager
    -- These functions are called by control definitions with: config.getValue(self.trackerKey, "path")
    local config = {
        trackerType = trackerType,  -- Store to avoid repeated lookups
        getValue = function(trackerKey, path) 
            if trackerType == "spells" and (
                path == "iconColor"
                or path == "iconSettings.iconTexturePath"
            ) then
                local trackerConfig = SpellStyler.State:GetSpecificTrackerValue(trackerKey, trackerType)
                local frame = SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType]
                    and SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType][trackerKey]
                local variationSpellID = frame and frame.meta.baseSpellID or trackerConfig.baseSpellID
                local variation = SpellStyler.State:GetAssociatedSpellID(trackerConfig, variationSpellID, true)
                if path == "iconColor" then return variation.iconColor end
                if path == "iconSettings.iconTexturePath" then return variation.iconTexturePath end
                return variation.iconColor
            end
            return SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, path) 
        end,
        setValue = function(trackerKey, path, value) 
            if trackerType == "spells" and (
                path == "iconColor"
                or path == "iconSettings.iconTexturePath"
            ) then
                local trackerConfig = SpellStyler.State:GetSpecificTrackerValue(trackerKey, trackerType)
                local frame = SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType]
                    and SpellStyler.FrameTrackerManager.SpellStyler_frames[trackerType][trackerKey]
                local variationSpellID = frame and frame.meta.baseSpellID or trackerConfig.baseSpellID
                local variation = SpellStyler.State:GetAssociatedSpellID(trackerConfig, variationSpellID, true)
                if path == "iconColor" then variation.iconColor = value end
                if path == "iconSettings.iconTexturePath" then variation.iconTexturePath = value end
                RefreshTrackerVisuals(trackerKey, trackerType)
                return
            end
            local previousSoundMeta
            if SpellStyler.SoundManager
                and (path == "sound" or string.sub(path, 1, 6) == "sound.") then
                local previousConfig = SpellStyler.State:GetSpecificTrackerValue(trackerKey, trackerType)
                previousSoundMeta = previousConfig and previousConfig.sound
                    and DeepCopy(previousConfig.sound)
            end
            SpellStyler.State:SetTrackerValueConfigProperty(trackerKey, trackerType, path, value)
            if SpellStyler.SoundManager
                and (path == "sound" or string.sub(path, 1, 6) == "sound.") then
                local trackerConfig = SpellStyler.State:GetSpecificTrackerValue(trackerKey, trackerType)
                SpellStyler.SoundManager:RefreshTrackerSounds(trackerConfig, previousSoundMeta)
            end
        end
    }
    
    -- Get input definitions for this icon
    config.configInputs = IconSettingsRenderer:GetIconConfigInputs(config)
    
    if not config.configInputs then
        return
    end
    
    -- Render controls directly into scroll child (no intermediate container)
    -- Track a dummy frame to maintain cleanup compatibility
    local dummyTracker = CreateFrame("Frame", nil, parent)
    dummyTracker:SetSize(1, 1)
    dummyTracker:Hide()
    parent.currentControlsContainer = dummyTracker
    
    -- Build controls directly into parent
    local lastControl = nil
    local headerHost = self._selectedIconHeaderHost
    
    -- Render main header with icon name
    local trackedValue = SpellStyler.State:GetSpecificTrackerValue(trackerKey, trackerType)
    if trackedValue then
        -- Derive the current name: for items use stored name, for spells use spell info
        local displayName
        local displayIcon
        if trackedValue.isItem then
            displayName = trackedValue.name or tostring(trackerKey)
            displayIcon = trackedValue.defaultIconTexturePath
        else
            displayName, displayIcon = GetCurrentSpellDisplay(trackedValue)
            displayName = displayName or tostring(trackerKey)
        end
        selectedIconHeader = CreateFrame("Frame", nil, headerHost or parent)
        selectedIconHeader:SetAllPoints(headerHost or parent)
        local header = selectedIconHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        header:SetPoint("TOPLEFT", selectedIconHeader, "TOPLEFT", 48, 2)
        header:SetSize(164, 44)
        header:SetJustifyH("CENTER")
        header:SetJustifyV("MIDDLE")
        header:SetWordWrap(true)
        header:SetText(displayName)
        header:SetTextColor(1, 1, 1)
        local icon = CreateIconButton(selectedIconHeader, displayIcon, displayName, trackerKey, trackedValue.trackerType, 30, trackedValue.devNotes, trackedValue.itemID)
		icon:SetPoint("LEFT", selectedIconHeader, "LEFT", 10, 0)

        local actionsHost = self._selectedIconActionsHost or selectedIconHeader
        local confirmPopup
        local confirmText
        local pendingAction
		local resetBtn = CreateFrame("Button", nil, actionsHost, "UIPanelButtonTemplate")
		resetBtn:SetSize(70, 22)
		resetBtn:SetPoint("RIGHT", actionsHost, "RIGHT", -2, 0)
		resetBtn:SetText("Reset")
		resetBtn:SetScript("OnClick", function()
            pendingAction = "reset"
            confirmText:SetText("Confirm that you would like to reset this entry")
            confirmPopup:Show()
		end)

        local disableBtn = CreateFrame("Button", nil, actionsHost, "UIPanelButtonTemplate")
        disableBtn:SetSize(70, 22)
        disableBtn:SetPoint("RIGHT", resetBtn, "LEFT", -8, 0)
        disableBtn:SetText("Disable")
        disableBtn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Fully disable this entry", 1, 1, 1)
            GameTooltip:Show()
        end)
        disableBtn:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        confirmPopup = CreateFrame("Frame", nil, SpellStyler.settingsMenu, "BackdropTemplate")
        confirmPopup:SetSize(300, 82)
        confirmPopup:SetPoint("BOTTOMRIGHT", actionsHost, "TOPRIGHT", 0, 6)
        confirmPopup:SetFrameLevel(SpellStyler.settingsMenu:GetFrameLevel() + 10)
        confirmPopup:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        confirmPopup:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
        confirmPopup:SetBackdropBorderColor(0.8, 0.2, 0.2, 1)
        confirmPopup:Hide()
        self._selectedDisableConfirmPopup = confirmPopup

        confirmText = confirmPopup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        confirmText:SetPoint("TOP", confirmPopup, "TOP", 0, -10)
        confirmText:SetSize(280, 24)
        confirmText:SetJustifyH("CENTER")
        confirmText:SetWordWrap(true)
        confirmText:SetText("Confirm that you would like to fully disable this entry")
        confirmText:SetTextColor(1, 0.4, 0.4)

        local confirmButton = CreateFrame("Button", nil, confirmPopup, "UIPanelButtonTemplate")
        confirmButton:SetSize(80, 22)
        confirmButton:SetPoint("BOTTOMLEFT", confirmPopup, "BOTTOMLEFT", 52, 10)
        confirmButton:SetText("Confirm")

        local cancelButton = CreateFrame("Button", nil, confirmPopup, "UIPanelButtonTemplate")
        cancelButton:SetSize(80, 22)
        cancelButton:SetPoint("BOTTOMRIGHT", confirmPopup, "BOTTOMRIGHT", -52, 10)
        cancelButton:SetText("Cancel")
        cancelButton:SetScript("OnClick", function()
            pendingAction = nil
            confirmPopup:Hide()
        end)

        confirmButton:SetScript("OnClick", function()
            confirmPopup:Hide()
            if pendingAction == "reset" then
                pendingAction = nil
                local trackerConfig = State:GetSpecificTrackerValue(trackerKey, trackerType)
                local previousSoundMeta = trackerConfig and trackerConfig.sound
                    and DeepCopy(trackerConfig.sound)
                if SpellStyler.SoundManager then
                    SpellStyler.SoundManager:UnmuteTrackerSounds(previousSoundMeta)
                end
                SpellStyler.State:ResetTrackerValueConfig(trackerKey, trackerType)
                trackerConfig = State:GetSpecificTrackerValue(trackerKey, trackerType)
                if SpellStyler.SoundManager then
                    SpellStyler.SoundManager:MuteTrackerSounds(trackerConfig)
                end
                IconSettingsRenderer:RenderConfigControlsForSpecificIcon(options)
                return
            end

            pendingAction = nil
            local trackerConfig = State:GetSpecificTrackerValue(trackerKey, trackerType)
            if not trackerConfig then return end
            local previousSoundMeta = trackerConfig.sound
                and DeepCopy(trackerConfig.sound)

            if trackerType == "spells" then
                trackerConfig.isEnabled = false
                for _, association in pairs(State:GetAssociatedSpellIDs(trackerConfig)) do
                    association.enabled = false
                end
                if SpellStyler.SoundManager then
                    SpellStyler.SoundManager:UnmuteTrackerSounds(previousSoundMeta)
                end
            else
                State:SetTrackerValueConfigProperty(trackerKey, trackerType, "isEnabled", false)
            end
            if trackerType ~= "spells" and SpellStyler.SoundManager then
                SpellStyler.SoundManager:UnmuteTrackerSounds(previousSoundMeta)
            end

            if SpellStyler.FrameTrackerManager then
                local frame = SpellStyler.FrameTrackerManager:GetTrackerFrame(trackerKey, trackerType)
                if frame then
                    SpellStyler.FrameTrackerManager.frameController.DestroyTrackerFrame(trackerKey, trackerType)
                end
            end
            _lastSelectedIcon = nil
            if SpellStyler.settingsContentFrame then
                IconSettingsRenderer:RenderIconControlView(SpellStyler.settingsContentFrame)
            end
        end)

        disableBtn:SetScript("OnClick", function()
            pendingAction = "disable"
            confirmText:SetText("Confirm that you would like to fully disable this entry")
            confirmPopup:Show()
        end)

    end
        if headerHost then
            headerHost:Show()
        end
        if self._selectedIconActionsHost then
            self._selectedIconActionsHost:Show()
        end
    
    -- Validate config inputs
    if not config.configInputs then
        return
    end
    
    -- Loop through config inputs and render sections
    local sectionIndex = 0
    for i, inputDef in ipairs(config.configInputs) do
        if inputDef.type == "header" then
            sectionIndex = sectionIndex + 1
            
            -- Initialize section state from definition if not already set
            if options.sectionStates[sectionIndex] == nil then
                options.sectionStates[sectionIndex] = inputDef.state or "expanded"
            end
            
            local isExpanded = (options.sectionStates[sectionIndex] == "expanded")
            local sectionContent = inputDef.section or inputDef.sectionContent or {}
            
            -- Create header background frame with texture
            local headerFrameBg = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            if lastControl then
                headerFrameBg:SetPoint("TOPLEFT", lastControl, "BOTTOMLEFT", 0, inputDef.anchorOffsetY or -10)
            else
                headerFrameBg:SetPoint("TOPLEFT", 0, 0)
            end
            headerFrameBg:SetSize(300, 25)
            
            -- Create texture for header background
            local headerTexture = headerFrameBg:CreateTexture(nil, "BACKGROUND")
            headerTexture:SetAllPoints(headerFrameBg)
            headerTexture:SetTexture(isExpanded and "Interface\\AddOns\\SpellStyler\\Media\\Textures\\bar_full_minus_cropped" or "Interface\\AddOns\\SpellStyler\\Media\\Textures\\bar_full_plus_cropped")
            
            -- Create clickable header button (overlay on the texture)
            local headerBtn = CreateFrame("Button", nil, headerFrameBg)
            headerBtn:SetAllPoints(headerFrameBg)
            
            -- Header text (positioned on left side of the frame)
            local headerText = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            headerText:SetPoint("LEFT", headerFrameBg, "LEFT", 15, 0)
            headerText:SetText(inputDef.text or "")
            headerText:SetTextColor(1, 0.82, 0)
            
            -- Capture section index and texture for toggle handler
            local capturedSectionIndex = sectionIndex
            
            -- Click handler to toggle section
            headerBtn:SetScript("OnClick", function()
                options.sectionStates[capturedSectionIndex] = (options.sectionStates[capturedSectionIndex] == "expanded") and "collapsed" or "expanded"
                IconSettingsRenderer:RenderConfigControlsForSpecificIcon(options)
            end)

            -- Hover effects
            headerBtn:SetScript("OnEnter", function()
                headerText:SetTextColor(1, 1, 0.5)
            end)
            headerBtn:SetScript("OnLeave", function()
                headerText:SetTextColor(1, 0.82, 0)
            end)
            
			-- dragging for copying settings of a section to another icon
			local ghostFrame = nil

			headerBtn:SetScript("OnMouseDown", function(self, button)
				if button ~= "LeftButton" then return end
				
				-- Create a ghost that looks like the header
				ghostFrame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
				ghostFrame:SetSize(self:GetWidth(), self:GetHeight())
				ghostFrame:SetFrameStrata("TOOLTIP")  -- Always on top while dragging
				-- Stamp source context so OnMouseUp has explicit, unambiguous access
				ghostFrame.sourceTrackerKey    = trackerKey
				ghostFrame.sourceTrackerType   = trackerType
				ghostFrame.sourceSectionIndex  = capturedSectionIndex
				ghostFrame.category = inputDef.text or ""
				local ghostTexture = ghostFrame:CreateTexture(nil, "BACKGROUND")
            	ghostTexture:SetAllPoints(ghostFrame)
            	ghostTexture:SetTexture(isExpanded and "Interface\\AddOns\\SpellStyler\\Media\\Textures\\bar_full_minus_cropped" or "Interface\\AddOns\\SpellStyler\\Media\\Textures\\bar_full_plus_cropped")
				local ghostText = ghostFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            	ghostText:SetPoint("LEFT", ghostFrame, "LEFT", 15, 0)
            	ghostText:SetText(inputDef.text or "")
            	ghostText:SetTextColor(1, 0.82, 0)

				ghostFrame:SetAlpha(0.7)
				
				-- Follow cursor via OnUpdate
				ghostFrame:SetScript("OnUpdate", function()
					local x, y = GetCursorPosition()
					local scale = UIParent:GetEffectiveScale()
					ghostFrame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
					-- Highlight whichever icon selector button the cursor is over
					for _, iconBtn in ipairs(settingsMenuIconList or {}) do
						if iconBtn.glowBorder then
							if iconBtn:IsMouseOver() then
								iconBtn.glowBorder:Show()
							else
								iconBtn.glowBorder:Hide()
							end
						end
					end
				end)
				
				ghostFrame:Show()
			end)

			headerBtn:SetScript("OnMouseUp", function(self, button)
				if not ghostFrame then return end
				
				local sourceTrackerKey   = ghostFrame.sourceTrackerKey
				local sourceTrackerType  = ghostFrame.sourceTrackerType
				local category			 = ghostFrame.category
				-- Check if cursor is over one of the icon selector buttons on the left
				for _, iconBtn in ipairs(settingsMenuIconList or {}) do
					if iconBtn:IsMouseOver() then
						local targetTrackerKey  = iconBtn.trackerKey
						local targetTrackerType = iconBtn.trackerType
						SpellStyler.State:CopySettings(
							{
								trackerKey = sourceTrackerKey,
								trackerType = sourceTrackerType,
							},
							category,
							{
								{
									trackerKey = targetTrackerKey,
									trackerType = targetTrackerType,
								},
							}
						)
					end
					-- Always clear glow on drop
					if iconBtn.glowBorder then
						iconBtn.glowBorder:Hide()
					end
				end
				
				ghostFrame:Hide()
				ghostFrame:SetScript("OnUpdate", nil)
				ghostFrame = nil
			end)



            lastControl = headerFrameBg
            
            -- Render section content if expanded
            if isExpanded then
                for _, controlDef in ipairs(sectionContent) do
                    -- Set trackerKey on control so getValue/setValue can access it via self.uniqueID
                    controlDef.uniqueID = trackerKey
                    
                    -- Handle dynamic options for dropdowns
                    if controlDef.type == "dropdown" and controlDef.getOptions then
                        controlDef.options = controlDef:getOptions()
                    end
                    if controlDef.rerenderOnChange then
                        controlDef.rerender = function()
                            IconSettingsRenderer:RenderConfigControlsForSpecificIcon(options)
                        end
                    end
                    
                    if not controlDef.shouldRender or controlDef:shouldRender() then
                        -- Render control based on type (directly into parent)
                        local controlFrame = nil
                        if controlDef.type == "dropdown" then
                        local label, dropdown = IconSettingsRenderer:CreateDropdown(parent, controlDef, lastControl)
                        controlFrame = label
                        elseif controlDef.type == "textinput" then
                        local label, input = CreateTextInput(parent, controlDef, lastControl)
                        if controlDef.path == "iconSettings.width" then
                            _iconSizeInputs.width = input
                        elseif controlDef.path == "iconSettings.height" then
                            _iconSizeInputs.height = input
                        end
                        local sizeInputs = _iconSizeInputsByTracker[GetTrackerInputKey(trackerKey, trackerType)]
                            or { width = nil, height = nil }
                        if controlDef.path == "iconSettings.width" then
                            sizeInputs.width = input
                        elseif controlDef.path == "iconSettings.height" then
                            sizeInputs.height = input
                        end
                        _iconSizeInputsByTracker[GetTrackerInputKey(trackerKey, trackerType)] = sizeInputs
                        controlFrame = label
                        elseif controlDef.type == "colorpicker" then
                        local label, btn = CreateColorPicker(parent, controlDef, lastControl)
                        controlFrame = label
                        elseif controlDef.type == "checkbox" then
                        local checkbox, label = CreateCheckbox(parent, controlDef, lastControl)
                        controlFrame = checkbox
                        elseif controlDef.type == "positionbuttons" then
                        -- Set up getX/setX/getY/setY methods based on pathPrefix (if provided) or isBarPosition
                        local pathPrefix = controlDef.pathPrefix or (controlDef.isBarPosition and "statusBar" or "position")
                        local isBarPosition = controlDef.isBarPosition or false
                        controlDef.getX = function(self)
                            return SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, pathPrefix .. ".x") or 0
                        end
                        controlDef.getY = function(self)
                            return SpellStyler.State:GetTrackerValueConfigProperty(trackerKey, trackerType, pathPrefix .. ".y") or 0
                        end
                        controlDef.setX = function(self, value)
                            SpellStyler.State:SetTrackerValueConfigProperty(trackerKey, trackerType, pathPrefix .. ".x", value)
                        end
                        controlDef.setY = function(self, value)
                            SpellStyler.State:SetTrackerValueConfigProperty(trackerKey, trackerType, pathPrefix .. ".y", value)
                        end
                        local row, inputs = CreatePositionInputs(parent, controlDef, lastControl, isBarPosition)
                        controlFrame = row
                        elseif controlDef.type == "button" then
                        local btn = CreateButton(parent, controlDef, lastControl)
                        -- Store context on button for onClick callback
                        btn.uniqueID = trackerKey
                        btn.trackerType = trackerType
                        -- Set initial button text based on state
                        if controlDef.onStateGet then
                            btn:SetText(controlDef:onStateGet())
                        end
                        -- Store button reference on frame so cooldown hook can update it
                        local trackerFrame = SpellStyler.FrameTrackerManager:GetTrackerFrame(trackerKey, trackerType)
                        if trackerFrame then
                            trackerFrame._spellStyler_mockCooldownBtn = btn
                        end
                        controlFrame = btn
                        elseif controlDef.type == "label" then
                        local label, valueLabel = CreateLabel(parent, controlDef, lastControl)
                        controlFrame = label
                        elseif controlDef.type == "customRender" then
                        if controlDef.render then
                            local result = controlDef.render(parent, lastControl, trackerKey, trackerType, function()
                                IconSettingsRenderer:RenderConfigControlsForSpecificIcon(options)
                            end)
                            if result then controlFrame = result end
                        end
                        end
                    
                        if controlFrame then
                            lastControl = controlFrame
                        end
                    end
                end
            end
        end
    end
    
    -- Enable arrow-key position shifting (shifters are always set for any loaded icon)
    EnsureKeyboardFrame()
    IconSettingsRenderer.keyboardFrame:EnableKeyboard(true)

    -- Set scroll child height dynamically based on last control's position
    -- Use C_Timer to defer until layout is complete
    C_Timer.After(0, function()
        if not parent:IsShown() then 
            return 
        end
        
        -- Calculate height based on where lastControl ended up
        local contentHeight = 100  -- default minimum
        if lastControl then
            local parentTop = parent:GetTop() or 0
            local lastControlBottom = lastControl:GetBottom() or 0
            contentHeight = math.abs(parentTop - lastControlBottom)
        end
        
        local finalHeight = math.max(contentHeight + 60, 400)
        
        -- Update scroll child (parent) height directly
        if options.onHeightUpdated then
            options.onHeightUpdated(finalHeight)
        end
    end)
end

-- ============================================================================
-- RENDER SETTINGS INTO CONTAINER
-- Main entry point for rendering icon settings into any container frame
-- ============================================================================
function IconSettingsRenderer:getTrackerTypeForID(uniqueID)
	for _, tType in ipairs({"buffs", "essential", "utility", "spells", "items"}) do
		if SpellStyler.State:CheckIsAlreadyTracker(uniqueID, tType) then
			return tType
		end
	end
	return ""	
end

-- ============================================================================
function IconSettingsRenderer:RenderIconControlView(containerFrame)
	local iconSize, minPadding = 40, 4
    self:HideSelectedIconHeader()
    if self._selectedIconHeaderHost then
        self._selectedIconHeaderHost:Hide()
        self._selectedIconHeaderHost:SetParent(nil)
    end
    if self._selectedIconActionsHost then
        self._selectedIconActionsHost:Hide()
        self._selectedIconActionsHost:SetParent(nil)
    end
    local headerHost = CreateFrame("Frame", nil, containerFrame, "BackdropTemplate")
    headerHost:SetSize(304, 48)
    headerHost:SetPoint("TOPLEFT", SpellStyler.settingsMenu, "TOPLEFT", 90, -33)
    headerHost:SetFrameLevel(SpellStyler.settingsMenu:GetFrameLevel() + 3)
    headerHost:SetBackdrop({
        bgFile = 374154,
        edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 }
    })
    headerHost:SetBackdropColor(0, 0, 0, 1)
    headerHost:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    headerHost:Hide()
    self._selectedIconHeaderHost = headerHost

    local actionsHost = CreateFrame("Frame", nil, SpellStyler.settingsMenu)
    actionsHost:SetSize(148, 22)
    actionsHost:SetPoint("BOTTOMRIGHT", SpellStyler.settingsMenu, "BOTTOMRIGHT", -10, 5)
    actionsHost:SetFrameLevel(SpellStyler.settingsMenu:GetFrameLevel() + 3)
    actionsHost:Hide()
    self._selectedIconActionsHost = actionsHost

	-- Clean up previous render (so this function can be called again after an Update)
	if containerFrame._ssIconScrollFrame then
		containerFrame._ssIconScrollFrame:Hide()
		containerFrame._ssIconScrollFrame:SetParent(nil)
		containerFrame._ssIconScrollFrame = nil
	end
	if containerFrame._ssSettingsPanel then
		containerFrame._ssSettingsPanel:Hide()
		containerFrame._ssSettingsPanel:SetParent(nil)
		containerFrame._ssSettingsPanel = nil
	end
	settingsMenuIconList = {}

	-- Create a scroll frame for the icon column, with hidden scrollbar and left padding for icons
	local iconScrollFrame = CreateFrame("ScrollFrame", nil, containerFrame, "UIPanelScrollFrameTemplate")
	iconScrollFrame:SetPoint("TOPLEFT", containerFrame, "TOPLEFT", 4, -4)
	iconScrollFrame:SetWidth(iconSize + 7) -- 7px left padding for icons
	iconScrollFrame:SetPoint("BOTTOMLEFT", containerFrame, "BOTTOMLEFT", 4, 4)

	local iconScrollChild = CreateFrame("Frame", nil, iconScrollFrame)
	iconScrollChild:SetSize(iconSize + 7, 100) -- height will be set dynamically
	iconScrollFrame:SetScrollChild(iconScrollChild)
	-- Store so SelectIcon can scroll to the right button
	self._iconScrollFrame = iconScrollFrame

	-- Hide the scrollbar if it exists
	local scrollBar = _G[iconScrollFrame:GetName() and (iconScrollFrame:GetName().."ScrollBar") or nil] or iconScrollFrame.ScrollBar
	if scrollBar then
		scrollBar:Hide()
		scrollBar.Show = function() end -- prevent it from being shown by template code
	end

	-- Add smooth scrolling behavior
	if SpellStyler.Cooldowns and type(IconSettingsRenderer.SetConsistentScrollingBehavior) == "function" then
		IconSettingsRenderer:SetConsistentScrollingBehavior(iconScrollFrame)
	end

	-- Create settings panel to the right of the icon scroll
	local settingsPanel = CreateFrame("Frame", nil, containerFrame, "BackdropTemplate")
	settingsPanel:SetPoint("TOPLEFT", iconScrollFrame, "TOPRIGHT", 10, -6)
	settingsPanel:SetPoint("BOTTOMRIGHT", containerFrame, "BOTTOMRIGHT", -10, 10)
	settingsPanel:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8x8",
		edgeFile = "Interface\\Buttons\\WHITE8x8",
		edgeSize = 1,
	})
	settingsPanel:SetBackdropColor(0.08, 0.08, 0.08, 0.8)
	settingsPanel:SetBackdropBorderColor(10, 10, 10, 1)  -- RED border for debugging
	

    local settingsPanelScrollFrame = CreateFrame("ScrollFrame", nil, settingsPanel, "UIPanelScrollFrameTemplate")
    settingsPanelScrollFrame:SetPoint("TOPLEFT", 10, -10)
    settingsPanelScrollFrame:SetPoint("BOTTOMRIGHT", -10, 10)
    if SpellStyler and SpellStyler.Cooldowns and type(IconSettingsRenderer.SetConsistentScrollingBehavior) == "function" then
        IconSettingsRenderer:SetConsistentScrollingBehavior(settingsPanelScrollFrame)
    end

    -- Hide the vertical scrollbar
	local scrollBar = _G[settingsPanelScrollFrame:GetName() and (settingsPanelScrollFrame:GetName().."ScrollBar") or nil] or settingsPanelScrollFrame.ScrollBar
	if scrollBar then
		scrollBar:Hide()
		scrollBar.Show = function() end -- prevent it from being shown by template code
	end
	
	
    -- Render icons directly into the scroll child in a single column
    IconSettingsRenderer.iconSelectorButtons = {}
    if SpellStyler.State and SpellStyler.State.getTrackerValuesListForSettings then
        local trackerList = SpellStyler.State:getTrackerValuesListForSettings()
        local iconPadding = 7
        local headerHeight = 14
        local headerPaddingBottom = 4
        local separatorGap = 6  -- space above and below the separator line

        -- Calculate total scroll child height: toolbar buttons + separator + entries
        local totalHeight = iconPadding + iconSize + minPadding + iconSize + separatorGap + 1 + separatorGap
        for _, entry in ipairs(trackerList) do
            if entry.isHeader then
                totalHeight = totalHeight + headerHeight + headerPaddingBottom
            else
                totalHeight = totalHeight + iconSize + minPadding
            end
        end
        iconScrollChild:SetHeight(math.max(totalHeight, 100))

        -- Plus button at the very top
        if SpellStyler.AddSpells then
            local plusBtn = SpellStyler.AddSpells:CreatePlusButton(iconScrollChild)
            plusBtn:SetPoint("TOPLEFT", iconScrollChild, "TOPLEFT", iconPadding, -iconPadding)
            plusBtn:SetScript("OnClick", function()
                _lastSelectedIcon = nil
                settingsPanelScrollFrame:SetVerticalScroll(0)
                SpellStyler.AddSpells:RenderAddSpellsView(settingsScrollChild)
            end)
        end

        -- Clone settings button (below the plus button)
        if SpellStyler.CloneSettings then
            SpellStyler.CloneSettings:CreateToolbarButton(
                iconScrollChild,
                iconSize,
                iconPadding,
                iconPadding + iconSize + minPadding,
                function()
                    return settingsScrollChild
                end,
                containerFrame
            )
        end

        -- Disabled values button (below the clone settings button)
        local disabledBtn = CreateFrame("Button", nil, iconScrollChild)
        disabledBtn:SetSize(iconSize, iconSize)
        disabledBtn:SetPoint("TOPLEFT", iconScrollChild, "TOPLEFT", iconPadding, -(iconPadding + iconSize + minPadding + iconSize + minPadding))
        local disabledTex = disabledBtn:CreateTexture(nil, "ARTWORK")
        disabledTex:SetAllPoints(disabledBtn)
        disabledTex:SetTexture("Interface\\AddOns\\SpellStyler\\Media\\Textures\\HiddenIcon")
        disabledBtn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Disabled Values", 1, 1, 1)
            GameTooltip:AddLine("Re-enable or permanently delete saved values", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        disabledBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        disabledBtn:SetScript("OnClick", function()
            _lastSelectedIcon = nil
            if SpellStyler.AddSpells then
                SpellStyler.AddSpells:RenderDisabledValuesView(settingsScrollChild)
            end
        end)

        -- Separator line between toolbar buttons and spell list
        local sep = iconScrollChild:CreateTexture(nil, "ARTWORK")
        sep:SetColorTexture(0.4, 0.4, 0.4, 0.5)
        sep:SetHeight(1)
        local sepY = -(iconPadding + iconSize + minPadding + iconSize + minPadding + iconSize + separatorGap)
        sep:SetPoint("TOPLEFT",  iconScrollChild, "TOPLEFT",  2, sepY)
        sep:SetPoint("TOPRIGHT", iconScrollChild, "TOPRIGHT", -2, sepY)

        local yOffset = -(iconPadding + iconSize + minPadding + iconSize + minPadding + iconSize + separatorGap + 1 + separatorGap)
        for _, entry in ipairs(trackerList) do
            if entry.isHeader then
                local lbl = iconScrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                lbl:SetPoint("TOPLEFT", iconScrollChild, "TOPLEFT", 0, yOffset)
                lbl:SetWidth(iconSize + iconPadding * 2)
                lbl:SetText("|cFFFFD700" .. entry.label .. "|r")
                lbl:SetJustifyH("CENTER")
                yOffset = yOffset - headerHeight - headerPaddingBottom
            else
                local btn = CreateIconButton(iconScrollChild, entry.defaultIconTexturePath, entry.name, entry.trackerKey, entry.trackerType, nil, entry.devNotes, entry.itemID)
                table.insert(settingsMenuIconList, btn)
                btn:ClearAllPoints()
                btn:SetParent(iconScrollChild)
                btn:SetPoint("TOPLEFT", iconScrollChild, "TOPLEFT", iconPadding, yOffset)
                btn:SetScript("OnClick", function(self)
                    if SpellStyler.SoundPreviewRenderer then
                        SpellStyler.SoundPreviewRenderer:Hide()
                    end
                    _lastSelectedIcon = {
                        trackerType = entry.trackerType,
                        trackerKey = entry.trackerKey
                    }
                    IconSettingsRenderer:RenderConfigControlsForSpecificIcon({
                        trackerKey = entry.trackerKey,
                        trackerType = entry.trackerType,
                        onHeightUpdated = function(newHeight)
                            -- Update scroll child height to match content
                            if settingsScrollChild then
                                settingsScrollChild:SetHeight(newHeight)
                            end
                        end
                    })
                    -- When clicking an icon in the settings list, briefly show the
                    -- glow on the actual tracker frame for 2 seconds so the user
                    -- can visually locate it in the UI.
                    if entry.trackerType == "buffs" then
                        -- For buffs, call BuffManager's highlight method
                        if SpellStyler.BuffManager and SpellStyler.BuffManager.BrieflyHighlightBuff then
                            SpellStyler.BuffManager:BrieflyHighlightBuff(entry.trackerKey)
                        end
                    else
                        -- For spells/items, call IconSettingsRenderer's highlight method
                        SpellStyler.IconSettingsRenderer:BrieflyHighlightFrame(entry.trackerKey, entry.trackerType)
                    end
                end)
                btn:EnableMouse(true)
                btn:RegisterForClicks("LeftButtonUp")
                yOffset = yOffset - iconSize - minPadding
            end
        end
    end
	

    

    local scrollChild = CreateFrame("Frame", nil, settingsPanelScrollFrame, "BackdropTemplate")
    scrollChild:SetSize(settingsPanelScrollFrame:GetWidth(), settingsPanelScrollFrame:GetHeight())
    settingsPanelScrollFrame:SetScrollChild(scrollChild)
    settingsPanelScrollFrame:SetScript("OnSizeChanged", function(self)
        local viewportWidth = self:GetWidth()
        local viewportHeight = self:GetHeight()
        if viewportWidth > 0 then
            scrollChild:SetWidth(viewportWidth)
        end
        if viewportHeight > 0 and scrollChild:GetHeight() < viewportHeight then
            scrollChild:SetHeight(viewportHeight)
        end
    end)
    C_Timer.After(0, function()
        local viewportWidth = settingsPanelScrollFrame:GetWidth()
        local viewportHeight = settingsPanelScrollFrame:GetHeight()
        if viewportWidth > 0 then
            scrollChild:SetWidth(viewportWidth)
        end
        if viewportHeight > 0 and scrollChild:GetHeight() < viewportHeight then
            scrollChild:SetHeight(viewportHeight)
        end
    end)
    -- YELLOW border for debugging
    scrollChild:SetBackdrop({edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2})
    scrollChild:SetBackdropBorderColor(1, 1, 1, 1)
    
    -- Store reference for height updates and content rendering
    settingsScrollChild = scrollChild
    
    -- "No Selection" label rendered directly into scroll child
    local noSelectionLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    noSelectionLabel:SetPoint("CENTER", scrollChild, "CENTER", 0, 0)
    noSelectionLabel:SetText("Select an icon to configure")
    noSelectionLabel:SetTextColor(0.5, 0.5, 0.5)

	-- Track the no selection label so it can be removed when an icon is clicked
	scrollChild.currentControlsContainer = noSelectionLabel

	-- Store references for cleanup on re-render
	containerFrame._ssIconScrollFrame = iconScrollFrame
	containerFrame._ssSettingsPanel = settingsPanel

	-- Re-select the previously chosen icon so arrow-key shifting works immediately
	if _lastSelectedIcon then
		IconSettingsRenderer:RenderConfigControlsForSpecificIcon({
			trackerKey  = _lastSelectedIcon.trackerKey,
			trackerType = _lastSelectedIcon.trackerType,
			onHeightUpdated = function(newHeight)
				-- Update scroll child height to match content
				if settingsScrollChild then
					settingsScrollChild:SetHeight(newHeight)
				end
			end
		})
	end
end

-- ============================================================================
-- LAYOUT MODE FUNCTIONS
-- Moved from FrameTrackerManager.lua as they are UI/settings-specific
-- ============================================================================

function IconSettingsRenderer:SetFrameClickCallback(callback)
    onFrameClickCallback = callback
end

function IconSettingsRenderer:EnableDraggingForAllFrames()
    local FrameTrackerManager = SpellStyler.FrameTrackerManager
    if not FrameTrackerManager then return end
    
    for trackerType, frames in pairs(FrameTrackerManager.SpellStyler_frames) do
        for baseSpellID, frame in pairs(frames) do
            IconSettingsRenderer:EnableDraggingForSpecificFrame(frame)
        end
    end
end

function IconSettingsRenderer:EnableDraggingForSpecificFrame(frame, onDragStartCallback, onDragStopCallback)
    if frame and not frame._inContainer then
        local trackerKey = frame.meta.trackerKey
        local trackerType = frame.meta.trackerType
        local isDraggingDisabled = State:GetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.disableDragging")
        if isDraggingDisabled then return end
        -- Enable dragging for base frame
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        local GetDraggedPosition
        local UpdatePositionInputs
        
        local dragStart = function(self)
            -- Save original anchor configuration before StartMoving() clears it
            local savedPos = State:GetTrackerValueConfigProperty(trackerKey, trackerType, "position")
            self._savedAnchorBeforeDrag = {
                anchorPoint = savedPos.anchorPoint,
                relativeToFrame = savedPos.relativeToFrame,
                relativeAnchorPoint = savedPos.relativeAnchorPoint,
                x = savedPos.x,
                y = savedPos.y
            }
            self:StartMoving()
            self:SetScript("OnUpdate", function(currentFrame)
                local offsetX, offsetY = GetDraggedPosition(currentFrame)
                UpdatePositionInputs(offsetX, offsetY)
            end)
            if onDragStartCallback then
                onDragStartCallback(self)
            end
            -- Notify settings panel that this icon was selected
            if onFrameClickCallback then
                onFrameClickCallback(trackerKey, trackerType)
            end
        end

        GetDraggedPosition = function(currentFrame)
            local frameScale = currentFrame:GetScale() or 1
            local frameCenterX, frameCenterY = currentFrame:GetCenter()
            local uiX, uiY = UIParent:GetCenter()
            local offsetX = (frameCenterX * frameScale) - uiX
            local adjustedOffsetY = (frameCenterY * frameScale) - uiY
            local anchorModeData = currentFrame.meta and currentFrame.meta.anchorModeData

            if anchorModeData and (anchorModeData.type == "both" or anchorModeData.type == "barA") then
                if anchorModeData.type == "both" and currentFrame.chargeAnchorBarA and currentFrame.chargeAnchorBarB then
                    local _, barATextureHeight = currentFrame.chargeAnchorBarA:GetStatusBarTexture():GetSize()
                    local _, barBTextureHeight = currentFrame.chargeAnchorBarB:GetStatusBarTexture():GetSize()
                    local _, barAHeight = currentFrame.chargeAnchorBarA:GetSize()
                    local _, barBHeight = currentFrame.chargeAnchorBarB:GetSize()

                    if (anchorModeData.pointA or "BOTTOM") == "TOP" then
                        adjustedOffsetY = adjustedOffsetY + barAHeight - barATextureHeight
                    else
                        adjustedOffsetY = adjustedOffsetY - barATextureHeight
                    end

                    if anchorModeData.point == "TOP" then
                        adjustedOffsetY = adjustedOffsetY + barBHeight - barBTextureHeight
                    else
                        adjustedOffsetY = adjustedOffsetY - barBTextureHeight
                    end
                elseif anchorModeData.type == "barA" and currentFrame.chargeAnchorBarA then
                    local _, barATextureHeight = currentFrame.chargeAnchorBarA:GetStatusBarTexture():GetSize()
                    local _, barAHeight = currentFrame.chargeAnchorBarA:GetSize()

                    if anchorModeData.point == "TOP" then
                        adjustedOffsetY = adjustedOffsetY + barAHeight - barATextureHeight
                    else
                        adjustedOffsetY = adjustedOffsetY - barATextureHeight
                    end
                end
            end

            return offsetX, adjustedOffsetY
        end

        UpdatePositionInputs = function(offsetX, offsetY)
            if _iconPositionInputs.x then
                _iconPositionInputs.x:SetText(tostring(offsetX))
            end
            if _iconPositionInputs.y then
                _iconPositionInputs.y:SetText(tostring(offsetY))
            end
        end

        local dragEnd = function(self)
            self:StopMovingOrSizing()
            local offsetX, adjustedOffsetY = GetDraggedPosition(self)
            self:SetScript("OnUpdate", nil)
            
            -- Save position using CENTER anchor point (frame's CENTER to UIParent's CENTER)
            State:SetTrackerValueConfigProperty(trackerKey, trackerType, "position.x", offsetX)
            State:SetTrackerValueConfigProperty(trackerKey, trackerType, "position.y", adjustedOffsetY)
            State:SetTrackerValueConfigProperty(trackerKey, trackerType, "position.anchorPoint", "CENTER")
            State:SetTrackerValueConfigProperty(trackerKey, trackerType, "position.relativeAnchorPoint", "CENTER")

            UpdatePositionInputs(offsetX, adjustedOffsetY)
            
            RefreshTrackerVisuals(trackerKey, trackerType)
            if onDragStopCallback then
                onDragStopCallback(self)
            end
        end
        
        local function GetTrackerHoverName(frame)
            local trackerConfig = State:GetSpecificTrackerValue(trackerKey, trackerType)
            if trackerConfig and trackerConfig.isItem then
                return trackerConfig.name
                    or (trackerConfig.itemID and C_Item.GetItemNameByID(trackerConfig.itemID))
                    or frame.meta.spellName
                    or "Icon"
            end
            return frame.meta.spellName or (trackerConfig and trackerConfig.name) or "Icon"
        end

        local mouseHoverTooltip = function(self)
            self:EnableMouseWheel(true)
            -- Show tooltip with size info
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:SetText(GetTrackerHoverName(self), 1, 1, 1)
            GameTooltip:AddLine("Scroll to resize", 0.5, 0.8, 1)
            local width = State:GetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.width") or 48
            local height = State:GetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.height") or 48
            GameTooltip:AddLine(string.format("Size: %dx%d", width, height), 1, 1, 0)
            GameTooltip:AddLine("Drag to reposition", 0.5, 0.8, 1)
            GameTooltip:Show()
        end

        local selectInMenu = function(self, button)
            if button == "LeftButton" then
                -- Trigger glow effect on the frame
                if trackerType == "buffs" then
                    if SpellStyler.BuffManager and SpellStyler.BuffManager.BrieflyHighlightBuff then
                        SpellStyler.BuffManager:BrieflyHighlightBuff(trackerKey)
                    end
                else
                    IconSettingsRenderer:BrieflyHighlightFrame(trackerKey, trackerType)
                end
                
                -- Call selection callback to update settings menu
                if onFrameClickCallback then
                    onFrameClickCallback(trackerKey, trackerType)
                end
            end
        end

        local scrollSize = function(self, delta)
            -- Get current size
            local currentWidth = State:GetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.width") or 48
            local currentHeight = State:GetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.height") or 48
            
            -- Calculate new size (scroll up = increase, scroll down = decrease)
            local sizeChange = delta * 2
            local newWidth = math.max(0, math.min(10000, currentWidth + sizeChange))
            local newHeight = math.max(0, math.min(10000, currentHeight + sizeChange))
            
            -- Apply new size
            State:SetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.width", newWidth)
            State:SetTrackerValueConfigProperty(trackerKey, trackerType, "iconSettings.height", newHeight)

            local sizeInputs = _iconSizeInputsByTracker[GetTrackerInputKey(trackerKey, trackerType)]
                or _iconSizeInputs
            if sizeInputs.width then
                sizeInputs.width:SetText(tostring(newWidth))
            end
            if sizeInputs.height then
                sizeInputs.height:SetText(tostring(newHeight))
            end
            
            -- Update tooltip with new size
            if GameTooltip:IsOwned(self) then
                GameTooltip:ClearLines()
                GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
                GameTooltip:SetText(GetTrackerHoverName(self), 1, 1, 1)
                GameTooltip:AddLine("Scroll to resize", 0.5, 0.8, 1)
                GameTooltip:AddLine(string.format("Size: %dx%d", newWidth, newHeight), 1, 1, 0)
                GameTooltip:Show()
            end
        end

        frame:SetScript("OnDragStart", dragStart)
        frame:SetScript("OnDragStop", dragEnd)
        
        -- Add click handler to select icon in settings
        frame:SetScript("OnMouseDown", selectInMenu)
        -- Add hover handlers for mouse wheel enable/disable
        frame:SetScript("OnEnter", mouseHoverTooltip)
        
        frame:SetScript("OnLeave", function(self)
            self:EnableMouseWheel(false)
            GameTooltip:Hide()
        end)
        
        -- Handle mouse wheel for resizing
        frame:SetScript("OnMouseWheel", scrollSize)
        
        -- Enable dragging for variant frame if it exists (shares same position as base)
        if frame.variantFrame and not frame.variantFrame._inContainer then
            frame.variantFrame:EnableMouse(true)
            frame.variantFrame:RegisterForDrag("LeftButton")
            
            frame.variantFrame:SetScript("OnDragStart", dragStart)
            frame.variantFrame:SetScript("OnDragStop", dragEnd)
            
            -- Add click handler to select icon in settings
            frame.variantFrame:SetScript("OnMouseDown", selectInMenu)
            -- Add hover handlers for mouse wheel enable/disable
            frame.variantFrame:SetScript("OnEnter", mouseHoverTooltip)
            
            frame.variantFrame:SetScript("OnLeave", function(self)
                self:EnableMouseWheel(false)
                GameTooltip:Hide()
            end)
            frame.variantFrame:SetScript("OnMouseWheel", scrollSize)
        end
    end
end

function IconSettingsRenderer:DisableDraggingForSpecificFrame(frame)
    if not frame then return end
    -- frame:EnableMouse(false)
    frame:EnableMouseWheel(false)
    frame:RegisterForDrag()
    frame:SetScript("OnDragStart", nil)
    frame:SetScript("OnDragStop",  nil)
    frame:SetScript("OnMouseDown", nil)
    frame:SetScript("OnEnter", nil)
    frame:SetScript("OnLeave", nil)
    frame:SetScript("OnMouseWheel", nil)

    -- Hide the drag border indicator
    if frame._SpellStyler_dragBorder then
        frame._SpellStyler_dragBorder:Hide()
    end

    -- Disable dragging for variant frame if it exists
    if frame.variantFrame then
        frame.variantFrame:EnableMouse(false)
        frame.variantFrame:EnableMouseWheel(false)
        frame.variantFrame:RegisterForDrag()
        frame.variantFrame:SetScript("OnDragStart", nil)
        frame.variantFrame:SetScript("OnDragStop",  nil)
        frame.variantFrame:SetScript("OnMouseDown", nil)
        frame.variantFrame:SetScript("OnEnter", nil)
        frame.variantFrame:SetScript("OnLeave", nil)
        frame.variantFrame:SetScript("OnMouseWheel", nil)
        
        if frame.variantFrame._SpellStyler_dragBorder then
            frame.variantFrame._SpellStyler_dragBorder:Hide()
        end
    end
end


function IconSettingsRenderer:DisableDraggingForAllFrames()
    local FrameTrackerManager = SpellStyler.FrameTrackerManager
    if not FrameTrackerManager then return end
    
    onFrameClickCallback = nil
    
    for trackerType, frames in pairs(FrameTrackerManager.SpellStyler_frames) do
        for baseSpellID, frame in pairs(frames) do
            IconSettingsRenderer:DisableDraggingForSpecificFrame(frame)
        end
    end
end

function IconSettingsRenderer:ToggleMockCooldown(trackerKey, trackerType)
    local FrameTrackerManager = SpellStyler.FrameTrackerManager
    if not FrameTrackerManager then return end
    
    local frame = FrameTrackerManager.SpellStyler_frames[trackerType] and FrameTrackerManager.SpellStyler_frames[trackerType][trackerKey]
    if not frame then
        return
    end
    
    -- Check if mock cooldown is currently active
    local isMockActive = frame.meta.mockCooldownActive or false
    if isMockActive then
        -- Disable mock cooldown
        frame.meta.mockCooldownActive = false
        if frame.cooldown then
            frame.cooldown:Clear()
        end
        if frame.statusBar then
            local mockDurationObj = C_DurationUtil.CreateDuration()
            mockDurationObj:SetTimeFromEnd(GetTime(), 0.001)
            frame.statusBar:SetTimerDuration(
                mockDurationObj,
                Enum.StatusBarInterpolation.Immediate,
                Enum.StatusBarTimerDirection.RemainingTime
            )
        end
        frame.meta.buffStatus = 'absent'

        FrameTrackerManager.lifecycleController.DriveFrameUpdate(
            frame,
            {
                resolveDuration = false,
                syncChargeText = true
            },
            nil,
            "mockCooldown_remove"
        )
    else
        -- Enable mock cooldown (15 second duration)
        frame.meta.mockCooldownActive = true
        frame.meta.buffStatus = 'active'
        local mockDuration = 15
        local now = GetTime()
        
        -- Create a proper DurationObject for Apply Cooldown Duration()
        local mockDurationObj = C_DurationUtil.CreateDuration()
        mockDurationObj:SetTimeFromStart(now, mockDuration)
        local config = State:GetSpecificTrackerValue(trackerKey, trackerType)

        FrameTrackerManager.lifecycleController.DriveFrameUpdate(
            frame,
            {
                resolveDuration = true,
                syncChargeText = true
            }, {
                durationObject = mockDurationObj
            },
            "mockCooldown_set"
        )
    end
end

function IconSettingsRenderer:BrieflyHighlightFrame(baseSpellID, trackerType)
    local FrameTrackerManager = SpellStyler.FrameTrackerManager
    if not FrameTrackerManager then return end
    
    local f = FrameTrackerManager.SpellStyler_frames and FrameTrackerManager.SpellStyler_frames[trackerType] and FrameTrackerManager.SpellStyler_frames[trackerType][baseSpellID]
    if f then
        local duration = 2
        local fadeIn = 0.5
        local fadeOut = 0.5
        
        -- Ensure glowFrame covers the frame
        if f.glowFrame and f.glowFrame.SetAllPoints then
            f.glowFrame:SetAllPoints(f)
        end

        -- Size the glow elements to be proportional to the icon size (use icon width when available)
        local width = 48
        if f.icon and f.icon.GetWidth then
            width = f.icon:GetWidth() or width
        elseif f.GetWidth then
            width = f:GetWidth() or width
        end
        local offset = 0
        pcall(function() offset = math.max(8, math.floor(width * 0.22)) end)

        -- Anchor glow textures to the glowFrame so they can extend outward
        if f.glowTexture then
            f.glowTexture:ClearAllPoints()
            f.glowTexture:SetPoint("TOPLEFT", f.glowFrame, "TOPLEFT", -offset, offset)
            f.glowTexture:SetPoint("BOTTOMRIGHT", f.glowFrame, "BOTTOMRIGHT", offset, -offset)
        end
        if f.glowAnts then
            local antsOffset = math.max(4, math.floor(offset * 0.5))
            f.glowAnts:ClearAllPoints()
            f.glowAnts:SetPoint("TOPLEFT", f.glowFrame, "TOPLEFT", -antsOffset, antsOffset)
            f.glowAnts:SetPoint("BOTTOMRIGHT", f.glowFrame, "BOTTOMRIGHT", antsOffset, -antsOffset)
        end

        if f.glowFrame then
            f.glowFrame:SetAlpha(0)
            f.glowFrame:Show()
            if UIFrameFadeIn then
                UIFrameFadeIn(f.glowFrame, fadeIn, 0, 1)
            else
                f.glowFrame:SetAlpha(1)
            end
        end

        if f.glowAnim and f.glowAnim.Play then
            f.glowAnim:Play()
        end

        C_Timer.After(duration - fadeOut, function()
            
            if f.glowAnim and f.glowAnim.Stop then f.glowAnim:Stop() end
            if f.glowFrame then
                if UIFrameFadeOut then
                    UIFrameFadeOut(f.glowFrame, fadeOut, f.glowFrame:GetAlpha() or 1, 0)
                    C_Timer.After(fadeOut, function()
                        if f.glowFrame then f.glowFrame:Hide() end
                    end)
                else
                    f.glowFrame:Hide()
                end
            end
        end)
    end
end
