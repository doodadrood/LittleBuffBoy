local Mock = require("tests.wow_mock")

describe("Class Reagents Tab, Vendor Auto-Restock & Low-Reagent Toast", function()
	local env, LBB

	local function bootPaladin()
		env = Mock.New()
		env:Install()
		env:SetTime(1000)
		env:SetUnit("player", { name = "Uther", class = "PALADIN", subgroup = 1, role = "HEALER" })
		env:SetGroup("SOLO", {})
		env:SetKnownSpell(25898, "Greater Blessing of Kings", 135993)
		env:SetKnownSpell(19752, "Divine Intervention", 135259)
		env:SetItemCount(21177, 15) -- Symbol of Kings (below default 20)
		env:SetItemCount(17033, 2)  -- Symbol of Divinity (below default 5)
		env:SetMoney(50000)         -- 5g

		LBB = env:LoadFullAddon()
		LBB:OnEvent("ADDON_LOADED", "LittleBuffBoy")
		LBB:OnEvent("PLAYER_LOGIN")
		LBB:OnEvent("PLAYER_ENTERING_WORLD")
		return LBB
	end

	it("discovers only reagents for known spells and deduplicates rank-scaled reagents to highest learned rank", function()
		bootPaladin()
		local items = LBB.Reagents:GetKnownReagents()
		assert.are.equal(2, #items)
		assert.are.equal(21177, items[1].itemID)
		assert.are.equal(17033, items[2].itemID)

		-- Druid with Gift R2 + Rebirth R5 shows ONLY Wild Thornroot + Ironwood Seed (not Berries / Maple Seed)
		local envD = Mock.New()
		envD:Install()
		envD:SetUnit("player", { name = "Malfurion", class = "DRUID", subgroup = 1, role = "HEALER" })
		envD:SetGroup("SOLO", {})
		envD:SetKnownSpell(21849, "Gift of the Wild", 134057)
		envD:SetKnownSpell(21850, "Gift of the Wild", 134221)
		envD:SetKnownSpell(20484, "Rebirth", 134224)
		envD:SetKnownSpell(20748, "Rebirth", 134224)
		local lbbD = envD:LoadFullAddon()
		lbbD:OnEvent("ADDON_LOADED", "LittleBuffBoy")
		local dItems = lbbD.Reagents:GetKnownReagents()
		assert.are.equal(2, #dItems)
		assert.are.equal(17026, dItems[1].itemID) -- Wild Thornroot
		assert.are.equal(17038, dItems[2].itemID) -- Ironwood Seed

		-- Warlock with Summon + Inferno shows Soul Shard (warn-only) + Infernal Stone (vendor)
		local envW = Mock.New()
		envW:Install()
		envW:SetUnit("player", { name = "Guldan", class = "WARLOCK", subgroup = 1, role = "DAMAGER" })
		envW:SetGroup("SOLO", {})
		envW:SetKnownSpell(698, "Ritual of Summoning", 134075)
		envW:SetKnownSpell(1122, "Inferno", 135238)
		local lbbW = envW:LoadFullAddon()
		lbbW:OnEvent("ADDON_LOADED", "LittleBuffBoy")
		local wItems = lbbW.Reagents:GetKnownReagents()
		assert.are.equal(2, #wItems)
		assert.are.equal(6265, wItems[1].itemID)
		assert.is_false(wItems[1].vendorBuyable)
		assert.are.equal(5565, wItems[2].itemID)
		assert.is_true(wItems[2].vendorBuyable)
	end)

	it("defaults Auto-Buy to OFF and restocks up to targets in stack chunks when enabled at a vendor", function()
		bootPaladin()
		assert.is_false(LBB.Reagents:IsAutoBuyEnabled())

		env:SetMerchantItems({
			{ itemID = 21177, name = "Symbol of Kings",    price = 2000, stackCount = 20, maxStack = 100 },
			{ itemID = 17033, name = "Symbol of Divinity", price = 200,  stackCount = 1,  maxStack = 20 },
		})

		-- Merchant opens while Auto-Buy is OFF -> buys nothing
		LBB:OnEvent("MERCHANT_SHOW")
		assert.are.equal(0, #env.state.boughtItems)
		assert.are.equal(15, env.state.itemCounts[21177])
		LBB:OnEvent("MERCHANT_CLOSED")

		-- Enable Auto-Buy and open merchant -> buys 85 Symbol of Kings (to 100) + 18 Symbol of Divinity (to 20)
		LBB.Reagents:SetAutoBuyEnabled(true)
		LBB:OnEvent("MERCHANT_SHOW")
		assert.are.equal(100, env.state.itemCounts[21177])
		assert.are.equal(20, env.state.itemCounts[17033])
		-- 85 Kings in 1 call (maxStack=100) + 18 Divinity in 1 call = 2 calls, exact 85*100 + 18*200 = 12100c spent
		assert.are.equal(2, #env.state.boughtItems)
		assert.are.equal(85, env.state.boughtItems[1].quantity)
		assert.are.equal(50000 - 12100, env.state.money)
		LBB:OnEvent("MERCHANT_CLOSED")

		-- Hold Shift while opening merchant -> skips Auto-Buy
		env:SetItemCount(21177, 10)
		env.state.boughtItems = {}
		local prevShift = _G.IsShiftKeyDown
		_G.IsShiftKeyDown = function() return true end
		LBB:OnEvent("MERCHANT_SHOW")
		_G.IsShiftKeyDown = prevShift
		assert.are.equal(0, #env.state.boughtItems)
		assert.are.equal(10, env.state.itemCounts[21177])
		LBB:OnEvent("MERCHANT_CLOSED")

		-- Respects available money (only enough copper for 3 Symbol of Kings at 100c each)
		env:SetItemCount(21177, 10)
		env:SetItemCount(17033, 20)
		env:SetMoney(350)
		env.state.boughtItems = {}
		LBB:OnEvent("MERCHANT_SHOW")
		assert.are.equal(13, env.state.itemCounts[21177])
		assert.are.equal(50, env.state.money)
	end)

	it("shows Low-Reagent Toast Pill below Warn Below, stays calm in combat, dismisses, and syncs with Nudge & Scanner", function()
		bootPaladin()

		-- Initially 15 Symbol of Kings (< 20) and 2 Symbol of Divinity (< 5) -> toast shown
		assert.is_true(LBB.ReminderPill.reagentPill:IsShown())
		assert.is_truthy(LBB.ReminderPill.reagentPill._label:GetText():find("Symbol of Kings", 1, true))

		-- Clicking pill opens Reagents tab
		LBB.ReminderPill.reagentPill:GetScript("OnClick")(LBB.ReminderPill.reagentPill)
		assert.is_true(LBB.MatrixFrame.frame:IsShown())
		assert.are.equal("REAGENTS", LBB.MatrixFrame.activeTab)

		-- Readiness & Nudge bar lists Low Reagents
		LBB.ReminderPill:ShowNudgeBar(true)
		assert.is_true(LBB.ReminderPill.nudgeFrame:IsShown())

		-- Dismissing hides pill until count drops further or Ready Check
		LBB.Reagents:Dismiss()
		assert.is_false(LBB.ReminderPill.reagentPill:IsShown())

		env:SetItemCount(21177, 14)
		LBB:OnEvent("BAG_UPDATE_DELAYED")
		assert.is_true(LBB.ReminderPill.reagentPill:IsShown())

		-- Combat hides toast pill calmly; leaving combat restores it
		env:SetCombat(true)
		LBB:OnEvent("PLAYER_REGEN_DISABLED")
		assert.is_false(LBB.ReminderPill.reagentPill:IsShown())
		env:SetCombat(false)
		LBB:OnEvent("PLAYER_REGEN_ENABLED")
		assert.is_true(LBB.ReminderPill.reagentPill:IsShown())

		-- Custom Warn Below syncs with Scanner lowReagent flag
		LBB.Assignments:SetClassBuff("Uther", "PALADIN", "BOK", true)
		LBB.Reagents:SetItemWarnBelow(21177, 10)
		LBB.BuffStrip:Refresh()
		assert.is_false(LBB.BuffStrip.lastEvals["CLASS:BOK"].lowReagent)

		-- Restocking above all thresholds hides toast pill
		env:SetItemCount(21177, 100)
		env:SetItemCount(17033, 20)
		LBB:OnEvent("BAG_UPDATE_DELAYED")
		assert.is_false(LBB.ReminderPill.reagentPill:IsShown())
	end)
end)
