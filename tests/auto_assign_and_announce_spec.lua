local Mock = require("tests.wow_mock")

describe("Auto-Assign Toggle, Forever Role Priorities, PLPWR Push & Raid Announce", function()
	local env, LBB

	local function setupRaidPaladin(isLeader)
		env = Mock.New()
		env:Install()
		env:SetTime(1000)

		env:SetUnit("player", { name = "Uther", class = "PALADIN", subgroup = 1, role = "HEALER", isLeader = isLeader and true or false })
		env:SetUnit("raid1", env.state.units["player"])
		env:SetUnit("raid2", { name = "TankWar", class = "WARRIOR", subgroup = 1, role = "TANK", raidRole = "MAINTANK" })
		env:SetUnit("raid3", { name = "DpsWar1", class = "WARRIOR", subgroup = 1, role = "DAMAGER" })
		env:SetUnit("raid4", { name = "DpsWar2", class = "WARRIOR", subgroup = 2, role = "DAMAGER" })
		env:SetUnit("raid5", { name = "HolyPri", class = "PRIEST", subgroup = 2, role = "HEALER" })
		env:SetUnit("raid6", { name = "MageOne", class = "MAGE", subgroup = 2, role = "DAMAGER" })
		env:SetUnit("raid7", { name = "LockOne", class = "WARLOCK", subgroup = 2, role = "DAMAGER" })
		env:SetUnit("raid8", { name = "HuntOne", class = "HUNTER", subgroup = 2, role = "DAMAGER" })
		env:SetGroup("RAID", { "raid1", "raid2", "raid3", "raid4", "raid5", "raid6", "raid7", "raid8" })

		env:SetKnownSpell(25290, "Blessing of Wisdom", 135970)
		env:SetKnownSpell(25291, "Blessing of Might", 135906)
		env:SetKnownSpell(20217, "Blessing of Kings", 135995)
		env:SetKnownSpell(465, "Devotion Aura", 135893)
		env:SetKnownSpell(19746, "Concentration Aura", 135933)

		LBB = env:LoadFullAddon()
		LBB:OnEvent("ADDON_LOADED", "LittleBuffBoy")
		LBB:OnEvent("PLAYER_LOGIN")
		LBB:OnEvent("PLAYER_ENTERING_WORLD")
		env:AdvanceTime(2.0)
		LBB.Comms:ProcessQueue(env.state.time)
	end

	it("defaults Auto-Assign to OFF per character and assigns nothing automatically until enabled", function()
		setupRaidPaladin(false)

		assert.is_false(LBB:IsAutoAssignEnabled())
		assert.is_nil(LBB.Assignments:GetClassBuff("Uther", "WARRIOR"))
		assert.is_nil(LBB.Assignments:GetClassBuff("Uther", "PRIEST"))
		assert.is_nil(LBB.Assignments:GetPaladinAura("Uther"))

		-- Roster change, spell change, and incoming peer messages do NOT auto-assign while OFF
		LBB:OnEvent("GROUP_ROSTER_UPDATE")
		LBB:OnEvent("SPELLS_CHANGED")
		LBB.Comms:OnAddonMessage("PLPWR", "SELF 607511nnnnnn@nnnnnnnnn", "RAID", "Tirion-ForeverRealm")
		assert.is_nil(LBB.Assignments:GetClassBuff("Uther", "WARRIOR"))
		assert.is_nil(LBB.Assignments:GetClassBuff("Uther", "MAGE"))
	end)

	it("toggles Auto-Assign via Right-Click with purple locked highlight, while Left-Click runs once", function()
		setupRaidPaladin(false)
		LBB.MatrixFrame:OpenTab("BUFFS")
		local btn = LBB.MatrixFrame.frame._btnAuto
		assert.is_not_nil(btn)
		assert.is_false(btn._dot:IsShown())

		-- Lock one cell manually before enabling
		LBB.Assignments:SetClassBuff("Uther", "PRIEST", "BOK", true)

		-- Right-Click toggles ON -> purple dot & locked border, and negotiates unlocked cells while preserving locked PRIEST=BOK
		btn:GetScript("OnClick")(btn, "RightButton")
		assert.is_true(LBB:IsAutoAssignEnabled())
		assert.is_true(LBB.CharDB.autoAssign)
		assert.is_true(btn._dot:IsShown())
		assert.are.same(LBB.Theme.Colors.locked, btn._lbbBorders.top._color)
		assert.are.equal("BOK", LBB.Assignments:GetClassBuff("Uther", "PRIEST").familyID)
		assert.is_true(LBB.Assignments:GetClassBuff("Uther", "PRIEST").locked)
		assert.are.equal("BOW", LBB.Assignments:GetClassBuff("Uther", "MAGE").familyID)

		-- Right-Click again toggles OFF -> hides dot & restores normal border
		btn:GetScript("OnClick")(btn, "RightButton")
		assert.is_false(LBB:IsAutoAssignEnabled())
		assert.is_false(LBB.CharDB.autoAssign)
		assert.is_false(btn._dot:IsShown())
		assert.are.same(LBB.Theme.Colors.border, btn._lbbBorders.top._color)

		-- Left-Click while OFF still runs deterministic assignment once (respecting locked PRIEST=BOK)
		LBB.Assignments:SetClassBuff("Uther", "MAGE", nil, false)
		btn:GetScript("OnClick")(btn, "LeftButton")
		assert.are.equal("BOW", LBB.Assignments:GetClassBuff("Uther", "MAGE").familyID)
		assert.are.equal("BOK", LBB.Assignments:GetClassBuff("Uther", "PRIEST").familyID)
	end)

	it("assigns Forever-valid role-aware blessings, auto-creates minority Tank overrides, and omits Salvation", function()
		setupRaidPaladin(false)
		LBB:SetAutoAssignEnabled(true, true)

		-- Class-wide assignments: Majority DPS Warriors -> BOM, Mages -> BOW, Hunters -> BOM, Warlocks -> BOK
		assert.are.equal("BOM", LBB.Assignments:GetClassBuff("Uther", "WARRIOR").familyID)
		assert.are.equal("BOW", LBB.Assignments:GetClassBuff("Uther", "MAGE").familyID)
		assert.are.equal("BOW", LBB.Assignments:GetClassBuff("Uther", "PRIEST").familyID)
		assert.are.equal("BOM", LBB.Assignments:GetClassBuff("Uther", "HUNTER").familyID)
		assert.are.equal("BOK", LBB.Assignments:GetClassBuff("Uther", "WARLOCK").familyID)

		-- Minority Tank Warrior automatically receives unlocked BOK override!
		local tankOv = LBB.Assignments:GetPaladinNormalOverride("Uther", "TankWar")
		assert.is_not_nil(tankOv)
		assert.are.equal("BOK", tankOv.familyID)
		assert.is_false(tankOv.locked)

		-- No class ever gets removed BOSALV, and dropdown omits BOSALV
		for _, cls in ipairs(LBB.Catalog.CLASS_ORDER) do
			local e = LBB.Assignments:GetClassBuff("Uther", cls)
			if e then
				assert.are_not.equal("BOSALV", e.familyID)
			end
		end
		local menu = LBB.MatrixFrame:BuildPaladinClassMenu("Uther", "WARRIOR", function() end)
		for _, item in ipairs(menu) do
			assert.are_not.equal("Blessing of Salvation", item.text)
		end

		-- When a 2nd Paladin joins and covers BOK class-wide on WARRIOR, the unlocked TankWar override clears automatically
		env:SetUnit("raid9", { name = "Tirion", class = "PALADIN", subgroup = 2, role = "DAMAGER" })
		env:SetGroup("RAID", { "raid1", "raid2", "raid3", "raid4", "raid5", "raid6", "raid7", "raid8", "raid9" })
		LBB.Capabilities:SetPeerVector("Tirion", {
			name = "Tirion",
			class = "PALADIN",
			buffs = {
				BOM = { known = true, bestSingleRank = 7, talentRank = 5, hasGroup = true, priorityScore = 135 },
				BOK = { known = true, bestSingleRank = 1, talentRank = 1, hasGroup = true, priorityScore = 55 },
				BOW = { known = true, bestSingleRank = 6, talentRank = 0, hasGroup = true, priorityScore = 75 },
			},
			auras = { [1] = { auraID = 1 }, [2] = { auraID = 2 } },
		})
		LBB:RunNegotiator(false, { forceFresh = true })
		assert.are.equal("BOM", LBB.Assignments:GetClassBuff("Tirion", "WARRIOR").familyID)
		assert.are.equal("BOK", LBB.Assignments:GetClassBuff("Uther", "WARRIOR").familyID)
		assert.is_nil(LBB.Assignments:GetPaladinNormalOverride("Uther", "TankWar"))
	end)

	it("pushes PASSIGN and AASSIGN to PallyPower peers when Raid Leader runs Auto-Assign", function()
		setupRaidPaladin(true)
		env:SetUnit("raid9", { name = "PallyPeer", class = "PALADIN", subgroup = 2, role = "DAMAGER" })
		env:SetGroup("RAID", { "raid1", "raid2", "raid3", "raid4", "raid5", "raid6", "raid7", "raid8", "raid9" })
		LBB.Assignments:RefreshRosterFromGame()

		-- Simulate PallyPeer reporting via PLPWR SELF + ASELF
		LBB.Comms:OnAddonMessage("PLPWR", "SELF 607511nnnnnn@nnnnnnnnn", "RAID", "PallyPeer-ForeverRealm")
		LBB.Comms:OnAddonMessage("PLPWR", "ASELF 1010nn10nnnnnn@0", "RAID", "PallyPeer-ForeverRealm")

		env.state.sentAddonMessages = {}
		LBB:RunNegotiator(true, { forceFresh = true })
		env:AdvanceTime(5.0)
		LBB.Comms:ProcessQueue(env.state.time)

		local sawPassign, sawAassign = false, false
		for _, m in ipairs(env.state.sentAddonMessages) do
			if m.prefix == "PLPWR" and m.msg:find("^PASSIGN PallyPeer@") then
				sawPassign = true
			elseif m.prefix == "PLPWR" and m.msg:find("^AASSIGN PallyPeer ") then
				sawAassign = true
			end
		end
		assert.is_true(sawPassign)
		assert.is_true(sawAassign)
	end)

	it("builds clean Raid Announcements <= 255 bytes in Nudge Bar while keeping Smart Whisper whisper-only", function()
		setupRaidPaladin(true)
		LBB.Assignments:SetGroupBuff("FORTITUDE", 1, "HolyPri", true)
		LBB.Assignments:SetGroupBuff("FORTITUDE", 2, "HolyPri", true)
		LBB.Assignments:SetGroupBuff("INTELLECT", 1, "MageOne", true)
		LBB.Assignments:SetGroupBuff("INTELLECT", 2, "MageOne", true)
		LBB:RunNegotiator(false, { forceFresh = true })

		LBB.ReminderPill:ShowNudgeBar(false)
		assert.is_not_nil(LBB.ReminderPill.nudgeFrame._btnAnnounce)

		local _, allLines, chan = LBB.ReminderPill:AnnounceToRaid("ALL")
		assert.are.equal("RAID", chan)
		assert.is_true(#allLines >= 3)
		local joined = table.concat(allLines, "\n")
		assert.is_truthy(joined:find("Fort: HolyPri (G1-2)", 1, true))
		assert.is_truthy(joined:find("Pally Uther:", 1, true))
		assert.is_truthy(joined:find("Overrides: TankWar=BoK", 1, true))
		for _, line in ipairs(allLines) do
			assert.is_true(#line <= 255)
		end

		-- Missing mode + Smart Whisper isolation check
		env.state.sentChatMessages = {}
		local sent = LBB.ReminderPill:SendSmartWhispers()
		assert.is_true(sent > 0)
		for _, m in ipairs(env.state.sentChatMessages) do
			assert.are.equal("WHISPER", m.chatType)
		end

		env.state.sentChatMessages = {}
		local mSent, mLines = LBB.ReminderPill:AnnounceToRaid("MISSING")
		assert.is_true(mSent >= 2)
		assert.are.equal("RAID", env.state.sentChatMessages[1].chatType)
		assert.is_truthy(table.concat(mLines, "\n"):find("Missing Assigned Buffs", 1, true))
	end)

	it("assigns blessings, MotW, Shout, and Imp to non-addon raid peers and requests sync on solo->raid transition", function()
		env = Mock.New()
		env:Install()
		env:SetTime(1000)
		env:SetUnit("player", { name = "Pulleda", class = "PALADIN", subgroup = 2, role = "DAMAGER" })
		env:SetGroup("SOLO", {})
		env:SetKnownSpell(25290, "Blessing of Wisdom", 135970)
		env:SetKnownSpell(25291, "Blessing of Might", 135906)
		env:SetKnownSpell(20217, "Blessing of Kings", 135995)
		env:SetKnownSpell(465, "Devotion Aura", 135893)
		env:SetKnownSpell(7294, "Retribution Aura", 135873)

		LBB = env:LoadFullAddon()
		LBB:OnEvent("ADDON_LOADED", "LittleBuffBoy")
		LBB:OnEvent("PLAYER_LOGIN")
		LBB:OnEvent("PLAYER_ENTERING_WORLD")

		-- Transition from solo into a 15-player raid where only Pulleda has LBB
		local raidUnits = {}
		local rosterDefs = {
			{ name = "Laffion",  class = "WARLOCK", sg = 1, role = "DAMAGER" },
			{ name = "Ravin",    class = "PALADIN", sg = 1, role = "DAMAGER" },
			{ name = "Grump",    class = "WARRIOR", sg = 1, role = "TANK" },
			{ name = "Fujoku",   class = "HUNTER",  sg = 1, role = "DAMAGER" },
			{ name = "Khaladin", class = "PALADIN", sg = 1, role = "HEALER" },
			{ name = "Rooster",  class = "HUNTER",  sg = 2, role = "DAMAGER" },
			{ name = "Widow",    class = "ROGUE",   sg = 2, role = "DAMAGER" },
			{ name = "Pulleda",  class = "PALADIN", sg = 2, role = "DAMAGER" },
			{ name = "Gabagho",  class = "PALADIN", sg = 2, role = "HEALER" },
			{ name = "Mayas",    class = "DRUID",   sg = 2, role = "DAMAGER" },
			{ name = "Druids",   class = "DRUID",   sg = 3, role = "HEALER" },
			{ name = "Brakoo",   class = "SHAMAN",  sg = 3, role = "DAMAGER" },
			{ name = "Warthu",   class = "WARRIOR", sg = 3, role = "DAMAGER" },
		}
		for idx, def in ipairs(rosterDefs) do
			local u = "raid" .. idx
			env:SetUnit(u, { name = def.name, class = def.class, subgroup = def.sg, role = def.role })
			if def.name == "Pulleda" then
				env:SetUnit("player", env.state.units[u])
			end
			table.insert(raidUnits, u)
		end
		env:SetGroup("RAID", raidUnits)

		env.state.sentAddonMessages = {}
		LBB:OnEvent("GROUP_ROSTER_UPDATE")
		env:AdvanceTime(2.0)
		LBB.Comms:ProcessQueue(env.state.time)

		local sawLbbReq, sawPlpwrReq = false, false
		for _, m in ipairs(env.state.sentAddonMessages) do
			if m.prefix == "LBB1" and m.msg:find("REQ", 1, true) then sawLbbReq = true end
			if m.prefix == "PLPWR" and m.msg == "REQ" then sawPlpwrReq = true end
		end
		assert.is_true(sawLbbReq)
		assert.is_true(sawPlpwrReq)

		-- Enable Auto-Assign -> assigns all 4 Paladins non-overlapping blessings, Druids MotW, Warriors Shout, Warlock Imp
		LBB:SetAutoAssignEnabled(true, true)

		local warBlessings, palBlessings = {}, {}
		for _, pName in ipairs({ "Gabagho", "Khaladin", "Pulleda", "Ravin" }) do
			local cbWar = LBB.Assignments:GetClassBuff(pName, "WARRIOR")
			if cbWar and cbWar.familyID then
				warBlessings[cbWar.familyID] = true
			end
			local cbPal = LBB.Assignments:GetClassBuff(pName, "PALADIN")
			if cbPal and cbPal.familyID then
				palBlessings[cbPal.familyID] = true
			end
			assert.is_not_nil(LBB.Assignments:GetPaladinAura(pName))
		end
		assert.is_true(warBlessings.BOM and warBlessings.BOK)
		assert.is_true(palBlessings.BOW and palBlessings.BOM and palBlessings.BOK)

		-- Druids (Druids & Mayas) get MotW across subgroups 1-3, plus Thorns on Tank Grump
		for sg = 1, 3 do
			local motw = LBB.Assignments:GetGroupBuff("MOTW", sg)
			assert.is_not_nil(motw)
			assert.is_true(motw.caster == "Druids" or motw.caster == "Mayas")
		end
		assert.is_not_nil(LBB.Assignments:GetTargetBuff("THORNS", "Grump"))
		assert.is_not_nil(LBB.Assignments:GetGroupBuff("BATTLE_SHOUT", 1))
		assert.is_not_nil(LBB.Assignments:GetGroupBuff("BATTLE_SHOUT", 3))
		assert.are.equal("Laffion", LBB.Assignments:GetGroupBuff("BLOOD_PACT", 1).caster)
	end)
end)
