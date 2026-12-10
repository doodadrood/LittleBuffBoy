local addonName, LBB = ...
LBB = LBB or _G.LittleBuffBoy or {}
_G.LittleBuffBoy = LBB

local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local string_lower = string.lower
local string_trim = function(s)
	return tostring(s or ""):match("^%s*(.-)%s*$")
end

local DEFAULTS = {
	locked = false,
	stripOrientation = "HORIZONTAL",
	stripScale = 1.0,
	stripHealthyMode = "SHOW", -- "SHOW" | "FADE" | "HIDE"
	showAutoBuffTile = true,
	refreshThreshold = 180, -- 3 minutes
	groupThreshold = 2,
	showRaidIndicators = true,
	autoNegotiate = false,
	autoRememberTracking = true,
	freeAssign = false,
	minimap = {
		hide = false,
		minimapPos = 220,
	},
}

function LBB:Print(msg)
	local text = "|cff38bdf8[LittleBuffBoy]|r " .. tostring(msg or "")
	if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
		_G.DEFAULT_CHAT_FRAME:AddMessage(text)
	elseif _G.print then
		_G.print(text)
	end
end

function LBB:InitDB()
	_G.LittleBuffBoyDB = _G.LittleBuffBoyDB or {}
	for k, v in pairs(DEFAULTS) do
		if _G.LittleBuffBoyDB[k] == nil then
			if type(v) == "table" then
				local copy = {}
				for tk, tv in pairs(v) do
					copy[tk] = tv
				end
				_G.LittleBuffBoyDB[k] = copy
			else
				_G.LittleBuffBoyDB[k] = v
			end
		end
	end
	_G.LittleBuffBoyCharDB = _G.LittleBuffBoyCharDB or {}
	self.DB = _G.LittleBuffBoyDB
	self.CharDB = _G.LittleBuffBoyCharDB
end

LBB.AURA_REFRESH_THROTTLE_OOC = 0.15
LBB.AURA_REFRESH_THROTTLE_COMBAT = 0.5
LBB._lastAuraRefreshAt = nil
LBB._pendingAuraRefresh = false

function LBB:RefreshUI(opts)
	self._pendingAuraRefresh = false
	if self.Scanner then
		self.Scanner:BeginScanBatch()
	end
	if self.BuffStrip then
		self.BuffStrip:Refresh()
	end
	if self.MatrixFrame and self.MatrixFrame.frame and self.MatrixFrame.frame:IsShown() then
		self.MatrixFrame:Refresh()
	end
	if self.RaidIndicators and not (opts and opts.skipRaidIndicators) then
		self.RaidIndicators:RefreshAll()
	end
	if self.Options and self.Options.frame and self.Options.frame:IsShown() then
		self.Options:Refresh()
	end
	if self.Scanner then
		self.Scanner:EndScanBatch()
	end
end

function LBB:ScheduleAuraRefresh()
	if not self.Assignments or #self.Assignments.roster <= 1 then
		self:RefreshUI({ skipRaidIndicators = true })
		return
	end
	local now = self.Compat.GetTime()
	local throttle = self.Compat.InCombat() and self.AURA_REFRESH_THROTTLE_COMBAT or self.AURA_REFRESH_THROTTLE_OOC
	if not self._lastAuraRefreshAt or (now - self._lastAuraRefreshAt) >= throttle then
		self._lastAuraRefreshAt = now
		self._pendingAuraRefresh = false
		self:RefreshUI({ skipRaidIndicators = true })
	else
		self._pendingAuraRefresh = true
	end
end

function LBB:IsAutoAssignEnabled()
	return self.CharDB ~= nil and self.CharDB.autoAssign == true
end

function LBB:SetAutoAssignEnabled(enabled, runNow)
	if not self.CharDB then
		_G.LittleBuffBoyCharDB = _G.LittleBuffBoyCharDB or {}
		self.CharDB = _G.LittleBuffBoyCharDB
	end
	local state = enabled and true or false
	self.CharDB.autoAssign = state
	if self.DB then
		self.DB.autoNegotiate = state
	end
	if state and runNow then
		self:RunNegotiator(true, { forceFresh = true })
	else
		self:RefreshUI()
	end
	return state
end

function LBB:RunNegotiator(broadcastReneg, opts)
	opts = opts or {}
	self.Assignments:RefreshRosterFromGame()
	local playerVec = self.Capabilities:ScanPlayer()

	-- Prune departed peers cleanly
	local activeNames = {}
	for _, m in ipairs(self.Assignments.roster) do
		if m.name then
			activeNames[m.name] = true
		end
	end
	self.Capabilities:RemoveMissingPeers(activeNames)

	local ppYield = self.Comms:IsPallyPowerLoaded()
	local caps = self.Capabilities:GetAllVectors()
	local newRaidSig = self.Assignments:ComputeMultiCasterRaidSignature(
		self.Assignments.roster,
		caps,
		playerVec and playerVec.class,
		opts.forceInRaid
	)

	local preserveExisting = false
	if opts.forceFresh then
		-- Explicit user action (Auto-Assign / Reset Locks): re-solve unlocked slots fresh
		preserveExisting = false
		if newRaidSig then
			self.Assignments.lastMultiCasterRaidSig = newRaidSig
		end
	elseif newRaidSig and newRaidSig ~= self.Assignments.lastMultiCasterRaidSig then
		-- Joined a NEW multi-caster raid: unlock stale solo/old-raid locks for our class & negotiate fresh
		self.Assignments:UnlockForFreshRaid(playerVec and playerVec.name, playerVec and playerVec.class, ppYield)
		self.Assignments.lastMultiCasterRaidSig = newRaidSig
		preserveExisting = false
	elseif self.Assignments.restoredFromDB then
		-- Solo, 5-man party, sole caster of class, or relog/reload in the SAME raid: preserve saved setup!
		preserveExisting = true
	end

	self.Negotiator.Solve(
		self.Assignments.roster,
		caps,
		self.Assignments,
		{
			pallyPowerYield = ppYield,
			preserveExisting = preserveExisting,
		}
	)
	self.Assignments:SaveToCharDB()

	if broadcastReneg then
		local now = self.Compat.GetTime()
		if not self._lastPeerRequestAt or (now - self._lastPeerRequestAt) >= 3 then
			self.Comms:SendRequest()
			self._lastPeerRequestAt = now
		end
		self.Comms:BroadcastRenegotiate()
		if not ppYield then
			if self.Comms.BroadcastPLPWRNegotiatedAssignments then
				self.Comms:BroadcastPLPWRNegotiatedAssignments(self.Assignments, self.Capabilities)
			else
				self.Comms:SendPLPWRSelf()
			end
		end
	end
	self:RefreshUI()
end

function LBB:LoadPreset(name)
	local ppYield = self.Comms:IsPallyPowerLoaded()
	if not self.Assignments:LoadPreset(name, ppYield) then
		self:Print("Preset not found: " .. tostring(name))
		return false
	end
	if not ppYield then
		self.Comms:SendPLPWRSelf()
	end
	self:RefreshUI()
	self:Print("Loaded preset '" .. tostring(name) .. "'.")
	return true
end

function LBB:ResetAssignments()
	local ppYield = self.Comms:IsPallyPowerLoaded()
	self.Assignments:ClearAll(false, ppYield)
	self.Assignments.restoredFromDB = false
	self:RunNegotiator(true, { forceFresh = true })
	self:Print("Manual assignment locks cleared and re-negotiated.")
end

function LBB:SyncGroup()
	self.Capabilities:ScanPlayer()
	self.Comms:BroadcastCapabilities()
	self.Comms:SendRequest()
	if not self.Comms:IsPallyPowerLoaded() then
		self.Comms:SendPLPWRSelf()
	end
	self:Print("Requested buff sync from group/raid peers.")
end

function LBB:ToggleLock()
	if not self.DB then
		self:InitDB()
	end
	self.DB.locked = not self.DB.locked
	if self.BuffStrip then
		self.BuffStrip:UpdateLockVisual()
	end
	self:Print(self.DB.locked and "Buff Strip locked." or "Buff Strip unlocked (drag to move).")
end

function LBB:PrintStatus()
	local vec = self.Capabilities:GetPlayerVector()
	local ppYield = self.Comms:IsPallyPowerLoaded()
	local track = self.Tracking:GetStatus()
	local duties = vec and self.Assignments:GetPlayerDuties(vec.name) or {}

	local knownList = {}
	if vec then
		for famID, b in pairs(vec.buffs or {}) do
			if b.known then
				table.insert(knownList, string.format("%s(R%d/T%d/S%d)", famID, b.bestSingleRank or 1, b.talentRank or 0, b.priorityScore or 0))
			end
		end
	end
	table.sort(knownList)

	local peerCount = 0
	for _ in pairs(self.Capabilities:GetAllVectors()) do
		peerCount = peerCount + 1
	end

	local ver = self.Compat.GetAddOnMetadata("LittleBuffBoy", "Version") or "dev"
	self:Print(string.format("v%s | %s (%s) | Roster: %d | Synced Peers: %d",
		ver, vec and vec.name or "?", vec and vec.class or "?", #self.Assignments.roster, peerCount))
	self:Print("Known Buffs: " .. (#knownList > 0 and table.concat(knownList, ", ") or "none"))
	self:Print("Active Duties: " .. tostring(#duties) .. " | Pending Combat Queue: " .. tostring(self.Compat.GetPendingCombatQueueCount()))
	self:Print("PLPWR Bridge: " .. (ppYield and "Yielded to PallyPower" or "Active"))
	self:Print("Tracking: " .. (track.hasPreferred
		and (tostring(track.name) .. (track.isActive and " (active)" or " (MISSING)"))
		or (track.active and (tostring(track.active.name) .. " (active)") or "none")))
end

function LBB:HandleSlashCommand(rawMsg)
	local trimmed = string_trim(rawMsg)
	local cmd, rest = trimmed:match("^(%S+)%s*(.-)$")
	cmd = string_lower(cmd or "")
	rest = string_trim(rest or "")

	if cmd == "" or cmd == "ui" or cmd == "matrix" then
		if self.MatrixFrame then
			self.MatrixFrame:Toggle()
		end
	elseif cmd == "self" or cmd == "personal" then
		if self.MatrixFrame then
			self.MatrixFrame:OpenTab("SELF")
		end
	elseif cmd == "roles" or cmd == "role" or cmd == "targets" then
		if self.MatrixFrame then
			self.MatrixFrame:OpenTab("ROLES")
		end
	elseif cmd == "lock" then
		self:ToggleLock()
	elseif cmd == "auto" then
		local argLower = string_lower(rest)
		if argLower == "on" or argLower == "enable" then
			self:SetAutoAssignEnabled(true, true)
			self:Print("Auto-Assign enabled (will auto-negotiate raid & class buffs).")
		elseif argLower == "off" or argLower == "disable" then
			self:SetAutoAssignEnabled(false, false)
			self:Print("Auto-Assign disabled (manual mode).")
		elseif argLower == "toggle" then
			local nextOn = not self:IsAutoAssignEnabled()
			self:SetAutoAssignEnabled(nextOn, nextOn)
			self:Print(nextOn and "Auto-Assign enabled." or "Auto-Assign disabled.")
		else
			self:RunNegotiator(true, { forceFresh = true })
			self:Print("Ran deterministic buff assignment (preserving locked cells).")
		end
	elseif cmd == "announce" then
		if self.ReminderPill and self.ReminderPill.AnnounceToRaid then
			local argLower = string_lower(rest)
			local mode = "ALL"
			if argLower == "paladins" or argLower == "paladin" or argLower == "pally" then
				mode = "PALADINS"
			elseif argLower == "groups" or argLower == "group" or argLower == "raid" then
				mode = "GROUPS"
			elseif argLower == "missing" then
				mode = "MISSING"
			end
			self.ReminderPill:AnnounceToRaid(mode)
		end
	elseif cmd == "reset" then
		self:ResetAssignments()
	elseif cmd == "status" then
		self:PrintStatus()
	elseif cmd == "nudge" then
		if self.ReminderPill then
			self.ReminderPill:ToggleNudgeBar()
		end
	elseif cmd == "options" or cmd == "opt" or cmd == "config" then
		if self.Options then
			self.Options:Toggle()
		end
	elseif cmd == "sync" then
		self:SyncGroup()
	elseif cmd == "scale" then
		local val = tonumber(rest)
		if val and val >= 0.7 and val <= 1.4 then
			self.DB.stripScale = math.floor((val * 10) + 0.5) / 10
			self:RefreshUI()
			self:Print(string.format("Buff Strip scale set to %.1fx.", self.DB.stripScale))
		else
			self:Print("Usage: /lbb scale <0.7 - 1.4>  (current: " .. string.format("%.1fx", self.DB.stripScale or 1.0) .. ")")
		end
	elseif cmd == "minimap" then
		if self.MinimapButton then
			local nextShow = not self.MinimapButton:IsShown()
			self.MinimapButton:SetShown(nextShow)
			self:Print("Minimap icon: " .. (nextShow and "ON" or "OFF"))
		end
	elseif cmd == "preset" then
		local sub, pName = rest:match("^(%S+)%s*(.-)$")
		sub = string_lower(sub or "")
		pName = string_trim(pName or "")
		if sub == "save" and pName ~= "" then
			self.Assignments:SavePreset(pName)
			self:Print("Saved preset '" .. pName .. "'.")
		elseif sub == "load" and pName ~= "" then
			self:LoadPreset(pName)
		elseif (sub == "delete" or sub == "del" or sub == "rm") and pName ~= "" then
			if self.Assignments:DeletePreset(pName) then
				self:Print("Deleted preset '" .. pName .. "'.")
			else
				self:Print("Preset not found: " .. pName)
			end
		else
			local list = self.Assignments:ListPresets()
			self:Print("Presets: " .. (#list > 0 and table.concat(list, ", ") or "none") .. "  |  Usage: /lbb preset <save|load|delete> <name>")
		end
	elseif cmd == "reagents" or cmd == "reagent" then
		if self.MatrixFrame then
			self.MatrixFrame:OpenTab("REAGENTS")
		end
	elseif cmd == "rf" then
		local cfg = self.Assignments:GetPaladinSelfConfig()
		self.Assignments:SetRighteousFuryEnabled(not cfg.trackRF)
		self:RefreshUI()
		self:Print("Righteous Fury tracking: " .. (cfg.trackRF and "ON" or "OFF"))
	elseif cmd == "seal" then
		local vec = self.Capabilities:GetPlayerVector()
		local seals = (vec and vec.sealsList) or {}
		if #seals == 0 then
			self:Print("No Paladin Seals discovered on this character.")
		else
			local cfg = self.Assignments:GetPaladinSelfConfig()
			local nextIdx = 1
			for i, s in ipairs(seals) do
				if cfg.trackSeal and cfg.sealID == s.id then
					nextIdx = i + 1
					break
				end
			end
			if nextIdx > #seals then
				self.Assignments:SetSelectedSeal(nil)
				self:Print("Paladin Seal tracking: OFF")
			else
				self.Assignments:SetSelectedSeal(seals[nextIdx])
				self:Print("Paladin Seal set to: " .. seals[nextIdx].name)
			end
			self:RefreshUI()
		end
	else
		self:Print("Commands: /lbb [ui | self | roles | reagents | lock | auto [on|off] | announce | reset | preset | scale | minimap | status | nudge | sync | rf | seal | options]")
	end
end

function LBB:OnEvent(event, ...)
	if event == "ADDON_LOADED" then
		local loadedName = ...
		if loadedName == "LittleBuffBoy" then
			self:InitDB()
			self.Comms:Init()
			-- Restore character's saved buffs/auras/overrides/totems BEFORE negotiation runs
			self.Assignments:LoadFromCharDB(self.Comms:IsPallyPowerLoaded())
			self.Comms:OnChange(function(reason)
				if reason == "CAP" or reason == "RENEG" or reason == "PLPWR_SELF" then
					if self:IsAutoAssignEnabled() then
						self:RunNegotiator(false)
					else
						self:RefreshUI()
					end
				else
					self:RefreshUI()
				end
			end)
			if self.BuffStrip then self.BuffStrip:Init() end
			if self.MatrixFrame then self.MatrixFrame:Init() end
			if self.RaidIndicators then self.RaidIndicators:Init() end
			if self.ReminderPill then self.ReminderPill:Init() end
		end
		return
	end

	if event == "PLAYER_LOGIN" then
		-- Register minimap button at PLAYER_LOGIN so LibDBIcon-1.0 / OneForAll have already loaded
		if self.MinimapButton then
			self.MinimapButton:Init()
		end
		return
	end

	if event == "PLAYER_ENTERING_WORLD" then
		self._lastAuraRefreshAt = nil
		self._pendingAuraRefresh = false
		if self.MinimapButton then
			self.MinimapButton:Init()
		end
		self.Assignments:RefreshRosterFromGame()
		self._lastGroupRosterCount = #self.Assignments.roster
		self.Capabilities:ScanPlayer()
		self.Tracking:Refresh({ clearDismiss = true })
		if self.Reagents then
			self.Reagents:Refresh({ clearDismiss = true })
		end
		if self:IsAutoAssignEnabled() then
			self:RunNegotiator(false)
		end
		if self.ReminderPill then
			self.ReminderPill:UpdateProtPrompt()
		end
		self.Comms:BroadcastCapabilities()
		self.Comms:SendRequest()
		self._lastPeerRequestAt = self.Compat.GetTime()
		if not self.Comms:IsPallyPowerLoaded() then
			self.Comms:SendPLPWRSelf()
		end
		self:RefreshUI()
		return
	end

	if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" then
		self.Assignments:RefreshRosterFromGame()
		if self:IsAutoAssignEnabled() then
			self:RunNegotiator(false)
		end
		if self.ReminderPill then
			self.ReminderPill:UpdateProtPrompt()
		end
		self.Comms:BroadcastCapabilities()
		local curCount = #self.Assignments.roster
		local prevCount = self._lastGroupRosterCount or 0
		self._lastGroupRosterCount = curCount
		local channel = self.Compat.GetGroupChannel()
		local now = self.Compat.GetTime()
		if channel and (curCount > prevCount or not self._lastPeerRequestAt or (now - self._lastPeerRequestAt) >= 5) then
			self.Comms:SendRequest()
			self._lastPeerRequestAt = now
			if not self.Comms:IsPallyPowerLoaded() then
				self.Comms:SendPLPWRSelf()
			end
		end
		self:RefreshUI()
		return
	end

	if event == "SPELLS_CHANGED" then
		self.Capabilities:ScanPlayer()
		if self:IsAutoAssignEnabled() then
			self:RunNegotiator(false)
		end
		if self.Reagents then
			self.Reagents:Refresh()
		end
		self.Comms:BroadcastCapabilities()
		if not self.Comms:IsPallyPowerLoaded() then
			self.Comms:SendPLPWRSelf()
		end
		self:RefreshUI()
		return
	end

	if event == "SPELL_DATA_LOAD_RESULT" then
		local spellID, success = ...
		if self.Capabilities:OnSpellDataLoaded(spellID, success) then
			self:RefreshUI()
		end
		return
	end

	if event == "UNIT_AURA" then
		local unit = self.Compat.SafeRead((...), nil)
		if unit and (unit == "player" or self.Assignments.rosterByUnit[unit]) then
			self:ScheduleAuraRefresh()
		end
		return
	end

	if event == "UNIT_INVENTORY_CHANGED" or event == "UNIT_PET" then
		local unit = self.Compat.SafeRead((...), nil)
		if unit == "player" then
			self:RefreshUI()
		end
		return
	end

	if event == "UNIT_SPELLCAST_SENT" then
		local rawUnit, targetName, castGUID, spellID = ...
		local unit = self.Compat.SafeRead(rawUnit, nil)
		if unit == "player" and self.Scanner then
			self.Scanner:OnPlayerSpellcastSent(unit, targetName, castGUID, spellID)
		end
		return
	end

	if event == "UNIT_SPELLCAST_SUCCEEDED" then
		local rawUnit, castGUID, spellID = ...
		local unit = self.Compat.SafeRead(rawUnit, nil)
		if unit == "player" and self.Scanner and self.Scanner:OnPlayerSpellcastSucceeded(unit, castGUID, spellID) then
			self:RefreshUI()
		end
		return
	end

	if event == "UNIT_SPELLCAST_FAILED" then
		local rawUnit = ...
		local unit = self.Compat.SafeRead(rawUnit, nil)
		if unit == "player" and self.Scanner and self.Scanner:OnPlayerCastFailed() then
			self:RefreshUI()
		end
		return
	end

	if event == "UI_ERROR_MESSAGE" then
		if self.Scanner and self.Scanner:OnPlayerCastFailed() then
			self:RefreshUI()
		end
		return
	end

	if event == "BAG_UPDATE_DELAYED" then
		self.Capabilities:RefreshReagents()
		if self.Reagents then
			self.Reagents:Refresh()
		end
		self:RefreshUI()
		return
	end

	if event == "MERCHANT_SHOW" then
		if self.Reagents then
			self.Reagents:OnMerchantShow()
		end
		return
	end

	if event == "MERCHANT_CLOSED" then
		if self.Reagents then
			self.Reagents:OnMerchantClosed()
		end
		return
	end

	if event == "MINIMAP_UPDATE_TRACKING" then
		self.Tracking:Refresh()
		self:RefreshUI()
		return
	end

	if event == "PLAYER_DEAD" then
		self.Assignments:RefreshRosterFromGame()
		self:RefreshUI()
		return
	end

	if event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
		self.Assignments:RefreshRosterFromGame()
		self.Tracking:Refresh({ clearDismiss = true })
		if self.Reagents then
			self.Reagents:Refresh({ clearDismiss = true })
		end
		self:RefreshUI()
		return
	end

	if event == "READY_CHECK" then
		self.Tracking:Refresh({ clearDismiss = true })
		if self.Reagents then
			self.Reagents:Refresh({ clearDismiss = true })
		end
		if self.ReminderPill then
			self.ReminderPill:ShowNudgeBar(true)
		end
		return
	end

	if event == "PLAYER_REGEN_DISABLED" then
		-- Enter calm combat mode
		if self.Reagents then
			self.Reagents:Refresh()
		end
		self:RefreshUI()
		return
	end

	if event == "PLAYER_REGEN_ENABLED" then
		-- Immediately flush any queued SecureActionButton attribute or layout updates
		self.Compat.FlushCombatQueue()
		if self.Reagents then
			self.Reagents:Refresh()
		end
		self:RefreshUI()
		return
	end

	if event == "CHAT_MSG_ADDON" then
		local prefix, message, distribution, sender = ...
		self.Comms:OnAddonMessage(prefix, message, distribution, sender)
		return
	end
end

function LBB:Bootstrap()
	if self.eventFrame then
		return self.eventFrame
	end
	local f = _G.CreateFrame("Frame", "LittleBuffBoyEventFrame", _G.UIParent)
	-- Register ONLY WoW: Forever safe events (NEVER COMBAT_LOG_EVENT_UNFILTERED!)
	local events = {
		"ADDON_LOADED",
		"PLAYER_LOGIN",
		"PLAYER_ENTERING_WORLD",
		"UNIT_AURA",
		"UNIT_INVENTORY_CHANGED",
		"UNIT_PET",
		"UNIT_SPELLCAST_SENT",
		"UNIT_SPELLCAST_SUCCEEDED",
		"UNIT_SPELLCAST_FAILED",
		"UI_ERROR_MESSAGE",
		"GROUP_ROSTER_UPDATE",
		"PLAYER_ROLES_ASSIGNED",
		"READY_CHECK",
		"PLAYER_REGEN_ENABLED",
		"PLAYER_REGEN_DISABLED",
		"SPELLS_CHANGED",
		"SPELL_DATA_LOAD_RESULT",
		"MINIMAP_UPDATE_TRACKING",
		"PLAYER_DEAD",
		"PLAYER_ALIVE",
		"PLAYER_UNGHOST",
		"BAG_UPDATE_DELAYED",
		"MERCHANT_SHOW",
		"MERCHANT_CLOSED",
		"CHAT_MSG_ADDON",
	}
	for _, ev in ipairs(events) do
		f:RegisterEvent(ev)
	end
	f:SetScript("OnEvent", function(_, event, ...)
		self:OnEvent(event, ...)
	end)

	-- Lightweight periodic ticker for outbound comms queue, coalesced aura refreshes & Buff Strip countdown timers
	local commAccum = 0
	local uiAccum = 0
	f:SetScript("OnUpdate", function(_, elapsed)
		elapsed = elapsed or 0
		commAccum = commAccum + elapsed
		uiAccum = uiAccum + elapsed
		if commAccum >= 0.25 then
			commAccum = 0
			if self.Comms and #self.Comms.sendQueue > 0 then
				self.Comms:ProcessQueue(self.Compat.GetTime())
			end
		end
		if self._pendingAuraRefresh then
			local now = self.Compat.GetTime()
			local throttle = self.Compat.InCombat() and self.AURA_REFRESH_THROTTLE_COMBAT or self.AURA_REFRESH_THROTTLE_OOC
			if not self._lastAuraRefreshAt or (now - self._lastAuraRefreshAt) >= throttle then
				self._lastAuraRefreshAt = now
				self._pendingAuraRefresh = false
				self:RefreshUI({ skipRaidIndicators = true })
			end
		end
		if uiAccum >= 1.0 then
			uiAccum = 0
			if self.BuffStrip and self.BuffStrip.frame and self.BuffStrip.frame:IsShown() then
				self.BuffStrip:Refresh()
			end
		end
	end)

	_G.SLASH_LITTLEBUFFBOY1 = "/lbb"
	_G.SLASH_LITTLEBUFFBOY2 = "/littlebuffboy"
	_G.SlashCmdList["LITTLEBUFFBOY"] = function(msg)
		self:HandleSlashCommand(msg)
	end

	self.eventFrame = f
	return f
end

-- Auto-bootstrap when loaded inside WoW (and harmless inside tests)
if _G.CreateFrame then
	LBB:Bootstrap()
end
