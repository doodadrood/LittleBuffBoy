local addonName, LBB = ...
LBB = LBB or _G.LittleBuffBoy or {}
_G.LittleBuffBoy = LBB

local ReminderPill = {}
LBB.ReminderPill = ReminderPill

local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local table_insert = table.insert
local table_sort = table.sort
local table_concat = table.concat

ReminderPill.trackPill = nil
ReminderPill.reagentPill = nil
ReminderPill.protPill = nil
ReminderPill.nudgeFrame = nil
ReminderPill.nudgeLines = {}
ReminderPill.lastReport = nil

-- =========================================================================
-- 1. Minimap Tracking One-Click Restore Pill
-- =========================================================================

local function saveFramePos(frame, key)
	if not frame or not LBB.CharDB then return end
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if point then
		LBB.CharDB[key] = { point = point, relPoint = relPoint or point, x = x or 0, y = y or 0 }
	end
end

local function restoreFramePos(frame, key, defPoint, defX, defY)
	if not frame then return end
	frame:ClearAllPoints()
	local pos = LBB.CharDB and LBB.CharDB[key]
	if pos and pos.point then
		frame:SetPoint(pos.point, _G.UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
	else
		frame:SetPoint(defPoint, _G.UIParent, defPoint, defX or 0, defY or 0)
	end
end

function ReminderPill:InitTrackPill()
	if self.trackPill then
		return self.trackPill
	end
	local Theme = LBB.Theme
	local pill = _G.CreateFrame("Button", "LittleBuffBoyTrackingPill", _G.UIParent)
	pill:SetSize(230, 30)
	restoreFramePos(pill, "trackPillPos", "TOP", 0, -90)
	pill:SetMovable(true)
	pill:SetClampedToScreen(true)
	pill:EnableMouse(true)
	pill:RegisterForDrag("LeftButton")
	pill:RegisterForClicks("LeftButtonUp")
	Theme.ApplyPanel(pill, Theme.Colors.panel, Theme.Colors.warn)

	pill:SetScript("OnDragStart", function(self)
		if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
			self:StartMoving()
		end
	end)
	pill:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveFramePos(self, "trackPillPos")
	end)

	local icon = pill:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 20)
	icon:SetPoint("LEFT", pill, "LEFT", 6, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	pill._icon = icon

	local label = Theme.CreateFontString(pill, 11, "LEFT", Theme.Colors.text)
	label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	label:SetPoint("RIGHT", pill, "RIGHT", -24, 0)
	label:SetText("Restore Tracking")
	pill._label = label

	local closeBtn = Theme.CreateButton(pill, "x", 18, 18, function()
		LBB.Tracking:Dismiss()
		pill:Hide()
	end)
	closeBtn:SetPoint("RIGHT", pill, "RIGHT", -5, 0)
	closeBtn._tooltipText = "Dismiss until next login, revive, or Ready Check"

	pill:SetScript("OnClick", function()
		LBB.Tracking:RestorePreferred()
	end)
	pill:SetScript("OnEnter", function(self)
		Theme.SetBorderColor(self, Theme.Colors.accent)
		if _G.GameTooltip then
			_G.GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Click to restore minimap tracking immediately.", 0.22, 0.74, 0.97)
			_G.GameTooltip:AddLine("Shift+Drag to move this reminder pill.", 0.7, 0.75, 0.82)
			_G.GameTooltip:Show()
		end
	end)
	pill:SetScript("OnLeave", function(self)
		Theme.SetBorderColor(self, Theme.Colors.warn)
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)

	pill:Hide()
	self.trackPill = pill
	return pill
end

function ReminderPill:UpdateTrackingPill(status)
	if not self.trackPill then
		self:InitTrackPill()
	end
	status = status or LBB.Tracking:GetStatus()
	if status and status.needsRestore then
		if status.texture then
			self.trackPill._icon:SetTexture(status.texture)
		end
		self.trackPill._label:SetText("Restore Tracking: " .. tostring(status.name or ""))
		self.trackPill:Show()
	else
		self.trackPill:Hide()
	end
end

-- =========================================================================
-- 1a. Low-Reagent Toast Pill (re-uses Tracking Pill dark-slate style)
-- =========================================================================

function ReminderPill:InitReagentPill()
	if self.reagentPill then
		return self.reagentPill
	end
	local Theme = LBB.Theme
	local pill = _G.CreateFrame("Button", "LittleBuffBoyReagentPill", _G.UIParent)
	pill:SetSize(260, 30)
	restoreFramePos(pill, "reagentPillPos", "TOP", 0, -126)
	pill:SetMovable(true)
	pill:SetClampedToScreen(true)
	pill:EnableMouse(true)
	pill:RegisterForDrag("LeftButton")
	pill:RegisterForClicks("LeftButtonUp")
	Theme.ApplyPanel(pill, Theme.Colors.panel, Theme.Colors.warn)

	pill:SetScript("OnDragStart", function(self)
		if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
			self:StartMoving()
		end
	end)
	pill:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveFramePos(self, "reagentPillPos")
	end)

	local icon = pill:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 20)
	icon:SetPoint("LEFT", pill, "LEFT", 6, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	pill._icon = icon

	local label = Theme.CreateFontString(pill, 11, "LEFT", Theme.Colors.text)
	label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	label:SetPoint("RIGHT", pill, "RIGHT", -24, 0)
	label:SetText("Low Reagents")
	pill._label = label

	local closeBtn = Theme.CreateButton(pill, "x", 18, 18, function()
		if LBB.Reagents then
			LBB.Reagents:Dismiss()
		end
		pill:Hide()
	end)
	closeBtn:SetPoint("RIGHT", pill, "RIGHT", -5, 0)
	closeBtn._tooltipText = "Dismiss until count drops further, revive, or Ready Check"

	pill:SetScript("OnClick", function()
		if LBB.MatrixFrame then
			LBB.MatrixFrame:OpenTab("REAGENTS")
		end
	end)
	pill:SetScript("OnEnter", function(selfBtn)
		Theme.SetBorderColor(selfBtn, Theme.Colors.accent)
		if _G.GameTooltip then
			_G.GameTooltip:SetOwner(selfBtn, "ANCHOR_BOTTOM")
			_G.GameTooltip:ClearLines()
			_G.GameTooltip:AddLine("Low Reagents", 0.98, 0.72, 0.18)
			local st = LBB.Reagents and LBB.Reagents:GetStatus()
			if st and st.lowItems then
				for _, entry in ipairs(st.lowItems) do
					_G.GameTooltip:AddDoubleLine(entry.name, string.format("%d / %d", entry.count, entry.warnBelow), 0.93, 0.95, 0.98, 0.98, 0.72, 0.18)
				end
			end
			_G.GameTooltip:AddLine("Click to open Reagents tab. Shift+Drag to move.", 0.7, 0.75, 0.82)
			_G.GameTooltip:Show()
		end
	end)
	pill:SetScript("OnLeave", function(selfBtn)
		Theme.SetBorderColor(selfBtn, Theme.Colors.warn)
		if _G.GameTooltip then _G.GameTooltip:Hide() end
	end)

	pill:Hide()
	self.reagentPill = pill
	return pill
end

function ReminderPill:UpdateReagentPill(status)
	if not self.reagentPill then
		self:InitReagentPill()
	end
	status = status or (LBB.Reagents and LBB.Reagents:GetStatus())
	if status and status.needsWarning and status.lowItems and #status.lowItems > 0 then
		local first = status.lowItems[1]
		if first.icon then
			self.reagentPill._icon:SetTexture(first.icon)
		end
		local txt
		if #status.lowItems == 1 then
			txt = string.format("Low: %s (%d/%d)", first.name, first.count, first.warnBelow)
		else
			txt = string.format("Low: %s (%d) +%d more", first.name, first.count, #status.lowItems - 1)
		end
		self.reagentPill._label:SetText(txt)
		self.reagentPill:Show()
	else
		self.reagentPill:Hide()
	end
end

-- =========================================================================
-- 1b. Prot Paladin Opt-In Prompt Pill (auto-prompt when Tank role detected)
-- =========================================================================

function ReminderPill:InitProtPill()
	if self.protPill then
		return self.protPill
	end
	local Theme = LBB.Theme
	local pill = _G.CreateFrame("Frame", "LittleBuffBoyProtPromptPill", _G.UIParent)
	pill:SetSize(320, 32)
	pill:SetPoint("TOP", _G.UIParent, "TOP", 0, -126)
	pill:SetFrameStrata("DIALOG")
	Theme.ApplyPanel(pill, Theme.Colors.panel, Theme.Colors.accent)

	local lbl = Theme.CreateFontString(pill, 11, "LEFT", Theme.Colors.text)
	lbl:SetPoint("LEFT", pill, "LEFT", 10, 0)
	lbl:SetText("Tank Paladin: Enable Righteous Fury & Seal?")

	local btnYes = Theme.CreateButton(pill, "Enable", 52, 20, function()
		LBB.Assignments:EnableProtSelfDefaults()
		pill:Hide()
		LBB:RefreshUI()
	end)
	btnYes:SetPoint("RIGHT", pill, "RIGHT", -38, 0)

	local btnNo = Theme.CreateButton(pill, "No", 28, 20, function()
		LBB.Assignments:DismissProtRFPrompt()
		pill:Hide()
	end)
	btnNo:SetPoint("RIGHT", pill, "RIGHT", -6, 0)

	pill:Hide()
	self.protPill = pill
	return pill
end

function ReminderPill:UpdateProtPrompt()
	if not self.protPill then
		self:InitProtPill()
	end
	if LBB.Assignments and LBB.Assignments:ShouldPromptProtRF() then
		self.protPill:Show()
	else
		self.protPill:Hide()
	end
end

-- =========================================================================
-- 2. Ready Check & Manual "Nudge" Bar (with Smart Whisper)
-- =========================================================================

function ReminderPill:BuildSmartWhispers(report)
	report = report or self.lastReport
	local whispers = {}
	if not report or not report.missingByCaster then
		return whispers
	end
	local playerName = LBB.Capabilities.playerVector and LBB.Capabilities.playerVector.name or LBB.Compat.GetFullUnitName("player")
	local casters = {}
	for casterName in pairs(report.missingByCaster) do
		if casterName ~= playerName then
			table_insert(casters, casterName)
		end
	end
	table_sort(casters)

	for _, casterName in ipairs(casters) do
		local duties = report.missingByCaster[casterName]
		if duties and #duties > 0 then
			local parts = {}
			for _, d in ipairs(duties) do
				table_insert(parts, string.format("%s (%d missing)", d.fullName or d.familyName, d.missingCount))
			end
			local msg = "[LittleBuffBoy] Friendly buff reminder: " .. table_concat(parts, ", ") .. "."
			table_insert(whispers, {
				target = casterName,
				message = msg,
			})
		end
	end
	return whispers
end

function ReminderPill:SendSmartWhispers(report)
	local whispers = self:BuildSmartWhispers(report)
	local sent = 0
	for _, w in ipairs(whispers) do
		-- Sends concise individual whispers ONLY (never spams /raid or /party!)
		if LBB.Compat.SendChatMessage(w.message, "WHISPER", nil, w.target) then
			sent = sent + 1
		end
	end
	return sent, whispers
end

local function formatSubgroupRanges(subgroups)
	if not subgroups or #subgroups == 0 then
		return ""
	end
	if #subgroups == 8 then
		return "All"
	end
	local sorted = {}
	for _, sg in ipairs(subgroups) do
		table_insert(sorted, sg)
	end
	table_sort(sorted)
	local ranges = {}
	local startSg = sorted[1]
	local prevSg = sorted[1]
	for i = 2, #sorted do
		local sg = sorted[i]
		if sg == prevSg + 1 then
			prevSg = sg
		else
			if startSg == prevSg then
				table_insert(ranges, "G" .. tostring(startSg))
			else
				table_insert(ranges, string.format("G%d-%d", startSg, prevSg))
			end
			startSg = sg
			prevSg = sg
		end
	end
	if startSg == prevSg then
		table_insert(ranges, "G" .. tostring(startSg))
	else
		table_insert(ranges, string.format("G%d-%d", startSg, prevSg))
	end
	return table_concat(ranges, ", ")
end

local function appendWrappedLine(lines, prefix, chunks, sep, maxLen)
	if not chunks or #chunks == 0 then
		return
	end
	sep = sep or ", "
	maxLen = maxLen or 240
	local cur = prefix
	local countInLine = 0
	for _, chunk in ipairs(chunks) do
		local piece = (countInLine == 0) and chunk or (sep .. chunk)
		if #cur + #piece > maxLen and countInLine > 0 then
			table_insert(lines, cur)
			cur = prefix .. chunk
			countInLine = 1
		else
			cur = cur .. piece
			countInLine = countInLine + 1
		end
	end
	if countInLine > 0 then
		table_insert(lines, cur)
	end
end

local function shortSenderName(name)
	if not name or name == "" then
		return "?"
	end
	return name:match("^(%S+)") or name
end

function ReminderPill:BuildRaidAnnouncement(mode, report)
	mode = mode or "ALL"
	local Assignments = LBB.Assignments
	local Catalog = LBB.Catalog
	local lines = {}

	if mode == "MISSING" then
		report = report or LBB.Scanner:BuildReadinessReport(Assignments.roster, Assignments)
		local missingByCaster = report and report.missingByCaster or {}
		local casters = {}
		for cName in pairs(missingByCaster) do
			table_insert(casters, cName)
		end
		table_sort(casters)
		if #casters == 0 then
			table_insert(lines, "[LittleBuffBoy] All assigned raid buffs are covered!")
			return lines
		end
		table_insert(lines, "[LittleBuffBoy] === Missing Assigned Buffs ===")
		for _, cName in ipairs(casters) do
			local parts = {}
			for _, d in ipairs(missingByCaster[cName]) do
				table_insert(parts, string.format("%s (%d)", d.fullName or d.familyName, d.missingCount))
			end
			appendWrappedLine(lines, shortSenderName(cName) .. ": ", parts, ", ")
		end
		return lines
	end

	local includeGroups = (mode == "ALL" or mode == "GROUPS")
	local includePaladins = (mode == "ALL" or mode == "PALADINS")
	local bodyLines = {}

	if includeGroups then
		local groupOrder = { "FORTITUDE", "SPIRIT", "SHADOW_PROT", "MOTW", "INTELLECT", "BATTLE_SHOUT", "BLOOD_PACT" }
		for _, famID in ipairs(groupOrder) do
			local fam = Catalog.GetFamily(famID)
			local subs = Assignments.groupBuffs[famID]
			if fam and subs then
				local byCaster = {}
				local casterOrder = {}
				for sg = 1, 8 do
					local entry = subs[sg]
					if entry and entry.caster then
						if not byCaster[entry.caster] then
							byCaster[entry.caster] = {}
							table_insert(casterOrder, entry.caster)
						end
						table_insert(byCaster[entry.caster], sg)
					end
				end
				if #casterOrder > 0 then
					local parts = {}
					for _, cName in ipairs(casterOrder) do
						table_insert(parts, string.format("%s (%s)", shortSenderName(cName), formatSubgroupRanges(byCaster[cName])))
					end
					appendWrappedLine(bodyLines, (fam.shortName or famID) .. ": ", parts, ", ")
				end
			end
		end
	end

	if includePaladins then
		local presentClasses = {}
		local presentMap = {}
		for _, m in ipairs(Assignments.roster or {}) do
			if m.class and not presentMap[m.class] then
				presentMap[m.class] = true
			end
		end
		for _, cls in ipairs(Catalog.CLASS_ORDER) do
			if presentMap[cls] or #(Assignments.roster or {}) == 0 then
				table_insert(presentClasses, cls)
			end
		end

		local pallyNames = {}
		local pallySeen = {}
		for _, m in ipairs(Assignments.roster or {}) do
			if m.class == "PALADIN" and m.name and not pallySeen[m.name] then
				pallySeen[m.name] = true
				table_insert(pallyNames, m.name)
			end
		end
		for pName in pairs(Assignments.classBuffs or {}) do
			if not pallySeen[pName] then
				pallySeen[pName] = true
				table_insert(pallyNames, pName)
			end
		end
		for pName in pairs(Assignments.paladinAuras or {}) do
			if not pallySeen[pName] then
				pallySeen[pName] = true
				table_insert(pallyNames, pName)
			end
		end
		table_sort(pallyNames)

		for _, pName in ipairs(pallyNames) do
			local byClass = Assignments.classBuffs[pName] or {}
			local byBlessing = {}
			local blessingOrder = {}
			for _, cls in ipairs(presentClasses) do
				local e = byClass[cls]
				if e and e.familyID then
					if not byBlessing[e.familyID] then
						byBlessing[e.familyID] = {}
						table_insert(blessingOrder, e.familyID)
					end
					local cInfo = Catalog.CLASS_INFO[cls]
					table_insert(byBlessing[e.familyID], cInfo and cInfo.short or cls)
				end
			end

			local segs = {}
			if #blessingOrder == 1 and #byBlessing[blessingOrder[1]] == #presentClasses and #presentClasses > 1 then
				local fam = Catalog.GetFamily(blessingOrder[1])
				table_insert(segs, "All->" .. (fam and fam.shortName or blessingOrder[1]))
			else
				for _, famID in ipairs(blessingOrder) do
					local fam = Catalog.GetFamily(famID)
					table_insert(segs, (fam and fam.shortName or famID) .. " (" .. table_concat(byBlessing[famID], "/") .. ")")
				end
			end

			local ovMap = Assignments.paladinNormalOverrides[pName]
			if ovMap then
				local ovParts = {}
				local tNames = {}
				for tName in pairs(ovMap) do
					table_insert(tNames, tName)
				end
				table_sort(tNames)
				for _, tName in ipairs(tNames) do
					local ov = ovMap[tName]
					local ovFam = ov and ov.familyID and Catalog.GetFamily(ov.familyID)
					if ovFam then
						table_insert(ovParts, shortSenderName(tName) .. "=" .. ovFam.shortName)
					end
				end
				if #ovParts > 0 then
					table_insert(segs, "Overrides: " .. table_concat(ovParts, ", "))
				end
			end

			local auraEntry = Assignments:GetPaladinAura(pName)
			if auraEntry and auraEntry.auraID and auraEntry.auraID > 0 then
				local aDef = Catalog.PALADIN_AURAS[auraEntry.auraID]
				if aDef then
					table_insert(segs, "Aura: " .. (aDef.shortName or aDef.name))
				end
			end

			if #segs > 0 then
				appendWrappedLine(bodyLines, "Pally " .. shortSenderName(pName) .. ": ", segs, " | ")
			end
		end
	end

	if includeGroups then
		local targetParts = {}
		for _, famID in ipairs(Catalog.TARGET_FAMILY_ORDER or {}) do
			local fam = Catalog.GetFamily(famID)
			if fam then
				local rMap = Assignments.roleBuffs[famID]
				if rMap then
					for _, rKey in ipairs(Catalog.ROLE_ORDER or {}) do
						local re = rMap[rKey]
						if re and re.caster then
							local rInfo = Catalog.ROLE_INFO[rKey]
							table_insert(targetParts, string.format("%s -> %s (%s)", fam.shortName or famID, rInfo and rInfo.name or rKey, shortSenderName(re.caster)))
						end
					end
				end
				local tMap = Assignments.targetBuffs[famID]
				if tMap then
					local tNames = {}
					for tName, e in pairs(tMap) do
						if e and e.caster then
							table_insert(tNames, tName)
						end
					end
					table_sort(tNames)
					for _, tName in ipairs(tNames) do
						local e = tMap[tName]
						table_insert(targetParts, string.format("%s -> %s (%s)", fam.shortName or famID, shortSenderName(tName), shortSenderName(e.caster)))
					end
				end
			end
		end
		if #targetParts > 0 then
			appendWrappedLine(bodyLines, "Targets: ", targetParts, ", ")
		end

		local totemParts = {}
		local sgs = {}
		for sg in pairs(Assignments.shamanTotems or {}) do
			table_insert(sgs, sg)
		end
		table_sort(sgs)
		for _, sg in ipairs(sgs) do
			local byCaster = Assignments.shamanTotems[sg]
			local sNames = {}
			for sName in pairs(byCaster or {}) do
				table_insert(sNames, sName)
			end
			table_sort(sNames)
			for _, sName in ipairs(sNames) do
				local entry = byCaster[sName]
				local elParts = {}
				for _, el in ipairs(Catalog.TOTEM_ELEMENTS or {}) do
					local tid = entry and entry[el]
					local tDef = tid and Catalog.TOTEM_BY_ID and Catalog.TOTEM_BY_ID[tid]
					if tDef then
						table_insert(elParts, tDef.shortName or tid)
					end
				end
				if #elParts > 0 then
					table_insert(totemParts, string.format("G%d %s (%s)", sg, shortSenderName(sName), table_concat(elParts, "/")))
				end
			end
		end
		if #totemParts > 0 then
			appendWrappedLine(bodyLines, "Totems: ", totemParts, ", ")
		end
	end

	if #bodyLines == 0 then
		table_insert(lines, "[LittleBuffBoy] No buff assignments configured yet.")
		return lines
	end

	local headerTitle = "[LittleBuffBoy] === Raid Buff Assignments ==="
	if mode == "PALADINS" then
		headerTitle = "[LittleBuffBoy] === Paladin Blessings & Auras ==="
	elseif mode == "GROUPS" then
		headerTitle = "[LittleBuffBoy] === Group & Target Buffs ==="
	end
	table_insert(lines, headerTitle)
	for _, l in ipairs(bodyLines) do
		table_insert(lines, l)
	end
	return lines
end

function ReminderPill:AnnounceToRaid(mode, report)
	local lines = self:BuildRaidAnnouncement(mode, report)
	local channel = LBB.Compat.GetGroupChannel()
	local sent = 0
	if channel then
		for _, line in ipairs(lines) do
			if LBB.Compat.SendChatMessage(line, channel) then
				sent = sent + 1
			end
		end
		if LBB.Print then
			LBB:Print(string.format("Announced buff summary (%d line%s) to %s.", sent, sent == 1 and "" or "s", channel))
		end
	else
		if LBB.Print then
			LBB:Print("Not in a group/raid — previewing announcement locally:")
			for _, line in ipairs(lines) do
				LBB:Print(line)
			end
		end
	end
	return sent, lines, channel
end

function ReminderPill:BuildAnnounceMenu()
	local Theme = LBB.Theme
	return {
		{ isTitle = true, text = "Announce to Group / Raid" },
		{
			text = "All Buff Assignments",
			color = Theme.Colors.accent,
			onClick = function()
				self:AnnounceToRaid("ALL", self.lastReport)
			end,
		},
		{
			text = "Paladin Blessings & Auras",
			onClick = function()
				self:AnnounceToRaid("PALADINS", self.lastReport)
			end,
		},
		{
			text = "Group & Target Buffs",
			onClick = function()
				self:AnnounceToRaid("GROUPS", self.lastReport)
			end,
		},
		{ isSeparator = true },
		{
			text = "Missing Buffs Summary",
			color = Theme.Colors.warn,
			onClick = function()
				self:AnnounceToRaid("MISSING", self.lastReport)
			end,
		},
	}
end

function ReminderPill:InitNudgeBar()
	if self.nudgeFrame then
		return self.nudgeFrame
	end
	local Theme = LBB.Theme
	local f = _G.CreateFrame("Frame", "LittleBuffBoyNudgeFrame", _G.UIParent)
	f:SetSize(420, 220)
	restoreFramePos(f, "nudgePos", "TOP", 0, -135)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	if f.SetFrameLevel then f:SetFrameLevel(20) end
	if f.SetToplevel then f:SetToplevel(true) end
	Theme.ApplyDropShadow(f)
	Theme.ApplyPanel(f, Theme.Colors.windowBg, Theme.Colors.accent)

	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		saveFramePos(self, "nudgePos")
	end)

	local header = _G.CreateFrame("Frame", nil, f)
	header:SetHeight(26)
	header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
	header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
	Theme.ApplyPanel(header, Theme.Colors.header, Theme.Colors.border)

	local title = Theme.CreateFontString(header, 12, "LEFT", Theme.Colors.accent)
	title:SetPoint("LEFT", header, "LEFT", 8, 0)
	title:SetText("LittleBuffBoy  |cff94a3b8Readiness & Nudge|r")

	local closeBtn = Theme.CreateButton(header, "X", 22, 18, function() f:Hide() end)
	closeBtn:SetPoint("RIGHT", header, "RIGHT", -5, 0)

	local body = _G.CreateFrame("Frame", nil, f)
	body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 8, -6)
	body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 36)
	f._body = body

	-- Footer buttons
	local btnWhisper = Theme.CreateButton(f, "Smart Whisper", 104, 24, function()
		local sent = self:SendSmartWhispers(self.lastReport)
		if LBB.Print then
			if sent > 0 then
				LBB:Print("Sent concise buff reminders to " .. tostring(sent) .. " caster(s).")
			else
				LBB:Print("No other casters currently have missing assigned buffs.")
			end
		end
	end)
	btnWhisper:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 6)
	btnWhisper._tooltipText = "Sends one polite whisper ONLY to casters with uncast assigned buffs (never spams /raid)."
	f._btnWhisper = btnWhisper

	local btnAnnounce = Theme.CreateButton(f, "Announce v", 90, 24, function(selfBtn)
		Theme.ShowDropdownMenu(selfBtn, self:BuildAnnounceMenu())
	end)
	btnAnnounce:SetPoint("LEFT", btnWhisper, "RIGHT", 6, 0)
	btnAnnounce._tooltipText = "Post a clean summary of assigned (or missing) buffs to /raid or /party."
	f._btnAnnounce = btnAnnounce

	local btnRestoreTrack = Theme.CreateButton(f, "Restore Track", 96, 24, function()
		LBB.Tracking:RestorePreferred()
		self:RefreshNudgeBar()
	end)
	btnRestoreTrack:SetPoint("LEFT", btnAnnounce, "RIGHT", 6, 0)
	f._btnRestoreTrack = btnRestoreTrack

	local btnRefresh = Theme.CreateButton(f, "Refresh", 64, 24, function()
		self:RefreshNudgeBar()
	end)
	btnRefresh:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 6)

	f:Hide()
	self.nudgeFrame = f
	return f
end

function ReminderPill:RefreshNudgeBar()
	if not self.nudgeFrame then
		self:InitNudgeBar()
	end
	local Theme = LBB.Theme
	for _, line in ipairs(self.nudgeLines) do
		line:Hide()
	end
	self.nudgeLines = {}

	local report = LBB.Scanner:BuildReadinessReport(LBB.Assignments.roster, LBB.Assignments)
	self.lastReport = report
	local trackStatus = LBB.Tracking:GetStatus()

	local lines = {}

	-- 1. Self Tracking
	if trackStatus.hasPreferred and not trackStatus.isActive then
		table_insert(lines, "|cfffbbf24Tracking Missing:|r " .. tostring(trackStatus.name))
		self.nudgeFrame._btnRestoreTrack:Show()
	else
		self.nudgeFrame._btnRestoreTrack:Hide()
	end

	-- 2. Self Consumables
	local pc = report.playerConsumables or {}
	local missingCons = {}
	if not pc.WELL_FED then table_insert(missingCons, "Well Fed") end
	if not pc.FLASK_ELIXIR then table_insert(missingCons, "Flask/Elixir") end
	if not pc.WEAPON_OIL then table_insert(missingCons, "Weapon Oil/Stone") end
	if #missingCons > 0 then
		table_insert(lines, "|cfffbbf24Your Consumables:|r " .. table_concat(missingCons, ", "))
	else
		table_insert(lines, "|cff34d399Your Consumables:|r All active")
	end

	-- 2b. Low Reagents
	local reagentStatus = LBB.Reagents and LBB.Reagents:GetStatus()
	if reagentStatus and reagentStatus.lowItems and #reagentStatus.lowItems > 0 then
		local rParts = {}
		for _, entry in ipairs(reagentStatus.lowItems) do
			table_insert(rParts, string.format("%s (%d/%d)", entry.name, entry.count, entry.warnBelow))
		end
		table_insert(lines, "|cfffbbf24Low Reagents:|r " .. table_concat(rParts, ", "))
	end

	-- 3. Missing Raid Buffs grouped by caster
	local casterNames = {}
	for cName in pairs(report.missingByCaster) do
		table_insert(casterNames, cName)
	end
	table_sort(casterNames)

	if #casterNames == 0 then
		table_insert(lines, "|cff34d399Raid Buffs:|r All assigned buffs covered!")
	else
		table_insert(lines, "|cff38bdf8Missing Duties By Caster:|r")
		for _, cName in ipairs(casterNames) do
			local parts = {}
			for _, d in ipairs(report.missingByCaster[cName]) do
				table_insert(parts, string.format("%s (%d)", d.familyName, d.missingCount))
			end
			local m = LBB.Assignments.rosterByName[cName]
			local colored = Theme.ColorizeName(cName, m and m.class or nil)
			table_insert(lines, "  " .. colored .. ": " .. table_concat(parts, ", "))
		end
	end

	local y = 2
	for _, txt in ipairs(lines) do
		local fs = Theme.CreateFontString(self.nudgeFrame._body, 11, "LEFT", Theme.Colors.text)
		fs:SetPoint("TOPLEFT", self.nudgeFrame._body, "TOPLEFT", 2, -y)
		fs:SetPoint("RIGHT", self.nudgeFrame._body, "RIGHT", -2, 0)
		fs:SetText(txt)
		table_insert(self.nudgeLines, fs)
		y = y + 18
	end

	local targetH = math.max(130, y + 76)
	self.nudgeFrame:SetHeight(targetH)
	return report
end

function ReminderPill:ShowNudgeBar(onlyIfMissing)
	local report = self:RefreshNudgeBar()
	local trackStatus = LBB.Tracking:GetStatus()
	local pc = report.playerConsumables or {}
	local reagentStatus = LBB.Reagents and LBB.Reagents:GetStatus()
	local hasIssue = (report.totalMissingBuffs > 0)
		or (trackStatus.hasPreferred and not trackStatus.isActive)
		or (reagentStatus and reagentStatus.lowCount and reagentStatus.lowCount > 0)
		or (not pc.WELL_FED or not pc.FLASK_ELIXIR or not pc.WEAPON_OIL)

	if onlyIfMissing and not hasIssue then
		return false
	end
	self.nudgeFrame:Show()
	if self.nudgeFrame.Raise then
		self.nudgeFrame:Raise()
	end
	return true
end

function ReminderPill:ToggleNudgeBar()
	if not self.nudgeFrame then
		self:InitNudgeBar()
	end
	if self.nudgeFrame:IsShown() then
		self.nudgeFrame:Hide()
	else
		self:ShowNudgeBar(false)
	end
end

function ReminderPill:Init()
	self:InitTrackPill()
	self:InitReagentPill()
	self:InitProtPill()
	self:InitNudgeBar()
	LBB.Tracking:OnStatusChanged(function(status)
		self:UpdateTrackingPill(status)
	end)
	if LBB.Reagents then
		LBB.Reagents:OnStatusChanged(function(status)
			self:UpdateReagentPill(status)
		end)
	end
end
