local Mock = require("tests.wow_mock")

describe("40-Man Raid Performance (UNIT_AURA Coalescing, Batch Scan Cache & O(1) Lookups)", function()
	local env, LBB

	local function build40ManPriestRaid(setupEnv)
		setupEnv:SetUnit("player", {
			name = "Aeloria Light",
			class = "PRIEST",
			subgroup = 1,
			role = "HEALER",
			auras = {},
		})
		setupEnv:SetUnit("raid1", setupEnv.state.units["player"])

		local classes = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
		local tokens = { "raid1" }
		for i = 2, 40 do
			local tok = "raid" .. i
			local cls = classes[((i - 1) % #classes) + 1]
			local sg = math.floor((i - 1) / 5) + 1
			setupEnv:SetUnit(tok, {
				name = "Raider " .. i,
				class = cls,
				subgroup = sg,
				role = (i <= 4) and "TANK" or ((i <= 10) and "HEALER" or "DAMAGER"),
				auras = {
					{ name = "Power Word: Fortitude", spellId = 10938, duration = 1800, expirationTime = 2800 },
					{ name = "Well Fed", spellId = 19705, duration = 900, expirationTime = 1900 },
				},
			})
			table.insert(tokens, tok)
		end
		setupEnv:SetGroup("RAID", tokens)

		-- Priest knows Fortitude, Divine Spirit, and Shadow Protection (plus Prayer variants)
		setupEnv:SetKnownSpell(10938, "Power Word: Fortitude", 135987)
		setupEnv:SetKnownSpell(21564, "Prayer of Fortitude", 135941)
		setupEnv:SetKnownSpell(27841, "Divine Spirit", 135898)
		setupEnv:SetKnownSpell(27681, "Prayer of Spirit", 135946)
		setupEnv:SetKnownSpell(10958, "Shadow Protection", 136121)
		setupEnv:SetKnownSpell(27683, "Prayer of Shadow Protection", 135945)
		setupEnv:SetItemCount(17029, 100)
	end

	before_each(function()
		env = Mock.New()
		env:Install()
		env:SetTime(1000)
		build40ManPriestRaid(env)

		LBB = env:LoadFullAddon()
		LBB:OnEvent("ADDON_LOADED", "LittleBuffBoy")
		LBB:OnEvent("PLAYER_ENTERING_WORLD")

		-- Assign all 8 subgroups to Aeloria Light for all 3 Priest raid buffs
		for sg = 1, 8 do
			LBB.Assignments:SetGroupBuff("FORTITUDE", sg, "Aeloria Light", true)
			LBB.Assignments:SetGroupBuff("SPIRIT", sg, "Aeloria Light", true)
			LBB.Assignments:SetGroupBuff("SHADOW_PROT", sg, "Aeloria Light", true)
		end
	end)

	it("coalesces 40-man UNIT_AURA bursts OOC (0.15s) and in combat (0.5s) while skipping RaidIndicators:RefreshAll()", function()
		local refreshCalls = 0
		local origRefreshUI = LBB.RefreshUI
		LBB.RefreshUI = function(self, opts)
			refreshCalls = refreshCalls + 1
			return origRefreshUI(self, opts)
		end

		local raidIndRefreshCalls = 0
		local origRaidRefreshAll = LBB.RaidIndicators.RefreshAll
		LBB.RaidIndicators.RefreshAll = function(self)
			raidIndRefreshCalls = raidIndRefreshCalls + 1
			return origRaidRefreshAll(self)
		end

		local onUpdate = LBB.eventFrame:GetScript("OnUpdate")
		assert.is_not_nil(onUpdate)

		-- Burst of 40 UNIT_AURA events at t=1000 (out of combat)
		for i = 1, 40 do
			LBB:OnEvent("UNIT_AURA", "raid" .. i)
		end
		-- Only 1 leading refresh executed, and RaidIndicators:RefreshAll was skipped
		assert.are.equal(1, refreshCalls)
		assert.are.equal(0, raidIndRefreshCalls)
		assert.is_true(LBB._pendingAuraRefresh)

		-- Before 0.15s OOC throttle elapses: OnUpdate does not flush yet
		env:AdvanceTime(0.10)
		onUpdate(LBB.eventFrame, 0.10)
		assert.are.equal(1, refreshCalls)
		assert.is_true(LBB._pendingAuraRefresh)

		-- After 0.15s OOC throttle elapses: OnUpdate flushes exactly 1 trailing refresh
		env:AdvanceTime(0.06)
		onUpdate(LBB.eventFrame, 0.06)
		assert.are.equal(2, refreshCalls)
		assert.are.equal(0, raidIndRefreshCalls)
		assert.is_false(LBB._pendingAuraRefresh)

		-- Now enter combat: throttle increases to 0.5s
		env:SetCombat(true)
		env:SetTime(1100)
		refreshCalls = 0
		for i = 1, 40 do
			LBB:OnEvent("UNIT_AURA", "raid" .. i)
		end
		assert.are.equal(1, refreshCalls)
		assert.is_true(LBB._pendingAuraRefresh)

		-- At +0.20s in combat: still throttled
		env:AdvanceTime(0.20)
		onUpdate(LBB.eventFrame, 0.20)
		assert.are.equal(1, refreshCalls)
		assert.is_true(LBB._pendingAuraRefresh)

		-- At +0.50s in combat: trailing refresh fires once
		env:AdvanceTime(0.30)
		onUpdate(LBB.eventFrame, 0.30)
		assert.are.equal(2, refreshCalls)
		assert.are.equal(0, raidIndRefreshCalls)
		assert.is_false(LBB._pendingAuraRefresh)
	end)

	it("scans each unit at most once per BuffStrip:Refresh() across 3 raid-wide duties in a 40-man raid", function()
		local evalCount = 0
		local origEvalDuty = LBB.Scanner.EvaluateDuty
		LBB.Scanner.EvaluateDuty = function(self, duty, roster, options)
			evalCount = evalCount + 1
			return origEvalDuty(self, duty, roster, options)
		end

		local index1CallsByUnit = {}
		local origGetAura = _G.C_UnitAuras.GetAuraDataByIndex
		_G.C_UnitAuras.GetAuraDataByIndex = function(unit, index, filter)
			if index == 1 then
				index1CallsByUnit[unit] = (index1CallsByUnit[unit] or 0) + 1
			end
			return origGetAura(unit, index, filter)
		end

		LBB.BuffStrip:Refresh()

		-- 3 raid-wide duties evaluated once each (not duplicated by GetBestAutoBuffAction)
		assert.are.equal(3, evalCount)

		-- Each of the 40 raid members has its live auras scanned from C_UnitAuras only once
		local unitsScanned = 0
		for unit, count in pairs(index1CallsByUnit) do
			unitsScanned = unitsScanned + 1
			assert.are.equal(1, count, "Expected single aura scan pass for " .. tostring(unit))
		end
		assert.are.equal(40, unitsScanned)
		assert.are.equal(0, LBB.Scanner._batchDepth)
		assert.is_nil(LBB.Scanner._batchCache)
	end)

	it("scans each unit only once in Scanner:BuildReadinessReport() across a 40-man raid with multiple casters", function()
		-- Add a second caster in the raid with assignments so BuildReadinessReport evaluates multiple casters/duties
		LBB.Assignments:SetGroupBuff("INTELLECT", 1, "Raider 7", true)
		LBB.Assignments:SetGroupBuff("MOTW", 1, "Raider 4", true)

		local index1CallsByUnit = {}
		local origGetAura = _G.C_UnitAuras.GetAuraDataByIndex
		_G.C_UnitAuras.GetAuraDataByIndex = function(unit, index, filter)
			if index == 1 then
				index1CallsByUnit[unit] = (index1CallsByUnit[unit] or 0) + 1
			end
			return origGetAura(unit, index, filter)
		end

		local report = LBB.Scanner:BuildReadinessReport(LBB.Assignments.roster, LBB.Assignments)
		assert.is_not_nil(report)

		local unitsScanned = 0
		for unit, count in pairs(index1CallsByUnit) do
			unitsScanned = unitsScanned + 1
			assert.are.equal(1, count, "Expected single aura scan pass for " .. tostring(unit))
		end
		assert.are.equal(40, unitsScanned)
		assert.are.equal(0, LBB.Scanner._batchDepth)
	end)

	it("fast-paths non-roster frames (nameplates, boss, target) in RaidIndicators:UpdateFrame() without scanning", function()
		env:SetUnit("nameplate1", { name = "Raid Boss Add", class = "WARRIOR", auras = {} })
		env:SetUnit("boss1", { name = "Ragnaros", class = "WARRIOR", auras = {} })
		env:SetUnit("target", { name = "Target Mob", class = "ROGUE", auras = {} })

		local scanCalls = 0
		local origScanUnit = LBB.Scanner.ScanUnit
		LBB.Scanner.ScanUnit = function(self, unit, unitInfo)
			scanCalls = scanCalls + 1
			return origScanUnit(self, unit, unitInfo)
		end

		local nameCalls = 0
		local origGetFullUnitName = LBB.Compat.GetFullUnitName
		LBB.Compat.GetFullUnitName = function(unit)
			nameCalls = nameCalls + 1
			return origGetFullUnitName(unit)
		end

		for _, u in ipairs({ "nameplate1", "boss1", "target" }) do
			local f = env:CreateMockFrame("Button", "MockFrame_" .. u, _G.UIParent)
			f.unit = u
			f.displayedUnit = u
			LBB.RaidIndicators:UpdateFrame(f)
		end

		assert.are.equal(0, scanCalls)
		assert.are.equal(0, nameCalls)
	end)

	it("matches Paladin Auras, Shaman Totems, and Consumables accurately via O(1) Catalog lookup tables", function()
		local Catalog = LBB.Catalog
		assert.is_table(Catalog.PALADIN_AURA_BY_NAME)
		assert.is_table(Catalog.PALADIN_AURA_BY_SPELL_ID)
		assert.is_table(Catalog.TOTEM_BY_AURA_NAME)
		assert.is_table(Catalog.TOTEM_BY_SPELL_ID)
		assert.is_table(Catalog.CONSUMABLE_SPELL_ID_TO_ID)

		-- Verify Paladin Aura lookup via Scanner
		env.state.units["raid2"].auras = {
			{ name = "Concentration Aura", spellId = 19746, duration = 0, expirationTime = 0 },
			{ name = "Mana Spring", spellId = 10497, duration = 60, expirationTime = 1060 },
			{ name = "Flask of Supreme Power", spellId = 17628, duration = 7200, expirationTime = 8200 },
			{ name = "Unknown Pattern Food", spellId = 999999, duration = 900, expirationTime = 1900 },
			{ name = "Well Fed", spellId = 999998, duration = 900, expirationTime = 1900 },
		}
		local scan = LBB.Scanner:ScanUnit("raid2", LBB.Assignments.rosterByUnit["raid2"])
		assert.is_true(scan.paladinAuras[3])
		assert.is_true(scan.totems["MANA_SPRING"])
		assert.is_not_nil(scan.consumables.FLASK_ELIXIR)
		assert.is_not_nil(scan.consumables.WELL_FED)
	end)
end)
