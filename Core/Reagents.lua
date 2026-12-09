local addonName, LBB = ...
LBB = LBB or _G.LittleBuffBoy or {}
_G.LittleBuffBoy = LBB

local Reagents = {}
LBB.Reagents = Reagents

local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_min = math.min
local math_max = math.max
local math_floor = math.floor
local math_ceil = math.ceil
local table_insert = table.insert
local table_concat = table.concat

Reagents.merchantOpen = false
Reagents.dismissed = false
Reagents.dismissedCounts = {}
Reagents.listeners = {}

function Reagents:Reset()
	self.merchantOpen = false
	self.dismissed = false
	self.dismissedCounts = {}
	self.listeners = {}
end

function Reagents:OnStatusChanged(callback)
	if type(callback) == "function" then
		table_insert(self.listeners, callback)
	end
end

function Reagents:Notify(status)
	for _, fn in ipairs(self.listeners) do
		pcall(fn, status)
	end
end

function Reagents:GetConfig()
	if not LBB.CharDB then
		LBB.CharDB = {}
	end
	if type(LBB.CharDB.reagents) ~= "table" then
		LBB.CharDB.reagents = {
			autoBuy = false,
			items = {},
		}
	end
	if type(LBB.CharDB.reagents.items) ~= "table" then
		LBB.CharDB.reagents.items = {}
	end
	return LBB.CharDB.reagents
end

function Reagents:IsAutoBuyEnabled()
	local cfg = self:GetConfig()
	return cfg.autoBuy == true
end

function Reagents:SetAutoBuyEnabled(enabled)
	local cfg = self:GetConfig()
	cfg.autoBuy = enabled and true or false
	self:Refresh()
	return cfg.autoBuy
end

function Reagents:GetItemConfig(itemID, def)
	def = def or (LBB.Catalog and LBB.Catalog.REAGENT_BY_ID and LBB.Catalog.REAGENT_BY_ID[itemID])
	local cfg = self:GetConfig()
	local saved = cfg.items[itemID]
	local defaultTarget = (def and def.vendorBuyable) and (def.defaultTarget or 0) or 0
	local defaultWarn = (def and def.defaultWarnBelow) or 0
	local target = (saved and type(saved.target) == "number") and saved.target or defaultTarget
	if def and not def.vendorBuyable then
		target = 0
	end
	local warnBelow = (saved and type(saved.warnBelow) == "number") and saved.warnBelow or defaultWarn
	return {
		target = math_max(0, math_min(400, math_floor(target))),
		warnBelow = math_max(0, math_min(200, math_floor(warnBelow))),
	}
end

function Reagents:SetItemTarget(itemID, value)
	if not itemID then
		return 0
	end
	local cfg = self:GetConfig()
	local def = LBB.Catalog and LBB.Catalog.REAGENT_BY_ID and LBB.Catalog.REAGENT_BY_ID[itemID]
	local cur = self:GetItemConfig(itemID, def)
	local clamped = (def and not def.vendorBuyable) and 0 or math_max(0, math_min(400, math_floor(value or 0)))
	cfg.items[itemID] = {
		target = clamped,
		warnBelow = cur.warnBelow,
	}
	self:Refresh()
	return clamped
end

function Reagents:SetItemWarnBelow(itemID, value)
	if not itemID then
		return 0
	end
	local cfg = self:GetConfig()
	local def = LBB.Catalog and LBB.Catalog.REAGENT_BY_ID and LBB.Catalog.REAGENT_BY_ID[itemID]
	local cur = self:GetItemConfig(itemID, def)
	local clamped = math_max(0, math_min(200, math_floor(value or 0)))
	cfg.items[itemID] = {
		target = cur.target,
		warnBelow = clamped,
	}
	self:Refresh({ clearDismiss = true })
	return clamped
end

function Reagents:GetWarnThreshold(itemID)
	if not itemID then
		return nil
	end
	local def = LBB.Catalog and LBB.Catalog.REAGENT_BY_ID and LBB.Catalog.REAGENT_BY_ID[itemID]
	if not def then
		return nil
	end
	return self:GetItemConfig(itemID, def).warnBelow
end

local function isAnySpellKnown(spellIDs)
	local Compat = LBB.Compat
	for _, sid in ipairs(spellIDs or {}) do
		if Compat.IsSpellKnown(sid) then
			return true
		end
	end
	return false
end

function Reagents:GetKnownReagents(classToken)
	local Catalog = LBB.Catalog
	local Compat = LBB.Compat
	if not classToken then
		local pVec = LBB.Capabilities and LBB.Capabilities.playerVector
		classToken = pVec and pVec.class
		if not classToken then
			local _, cls = Compat.UnitClass("player")
			classToken = cls
		end
	end
	local defs = classToken and Catalog and Catalog.CLASS_REAGENTS and Catalog.CLASS_REAGENTS[classToken]
	if not defs then
		return {}
	end

	-- Pick highest learned rank per rankGroup
	local bestByGroup = {}
	local knownDefs = {}
	for _, def in ipairs(defs) do
		if isAnySpellKnown(def.spellIDs) then
			if def.rankGroup then
				local prev = bestByGroup[def.rankGroup]
				if not prev or (def.rankPriority or 0) > (prev.rankPriority or 0) then
					bestByGroup[def.rankGroup] = def
				end
			end
			table_insert(knownDefs, def)
		end
	end

	local out = {}
	local seenID = {}
	for _, def in ipairs(knownDefs) do
		local keep = (not def.rankGroup) or (bestByGroup[def.rankGroup] == def)
		if keep and not seenID[def.itemID] then
			seenID[def.itemID] = true
			local itemCfg = self:GetItemConfig(def.itemID, def)
			local count = Compat.GetItemCount(def.itemID)
			local icon = Compat.GetItemIconByID(def.itemID) or def.icon
			local isLow = itemCfg.warnBelow > 0 and count < itemCfg.warnBelow
			table_insert(out, {
				def = def,
				itemID = def.itemID,
				name = def.name,
				spellLabel = def.spellLabel,
				icon = icon,
				vendorBuyable = def.vendorBuyable and true or false,
				count = count,
				target = itemCfg.target,
				warnBelow = itemCfg.warnBelow,
				isLow = isLow,
			})
		end
	end
	return out
end

function Reagents:IsMerchantOpen()
	return self.merchantOpen == true
end

function Reagents:FindMerchantSlot(itemID)
	local Compat = LBB.Compat
	local n = Compat.GetNumMerchantItems()
	for i = 1, n do
		if Compat.GetMerchantItemID(i) == itemID then
			return i
		end
	end
	return nil
end

local function formatMoney(copper)
	copper = math_max(0, math_floor(copper or 0))
	local g = math_floor(copper / 10000)
	local s = math_floor((copper % 10000) / 100)
	local c = copper % 100
	local parts = {}
	if g > 0 then table_insert(parts, tostring(g) .. "g") end
	if s > 0 or g > 0 then table_insert(parts, tostring(s) .. "s") end
	table_insert(parts, tostring(c) .. "c")
	return table_concat(parts, " ")
end

function Reagents:RestockFromMerchant(force)
	local Compat = LBB.Compat
	if not self.merchantOpen then
		return 0, 0, {}
	end
	if not force and not self:IsAutoBuyEnabled() then
		return 0, 0, {}
	end

	local items = self:GetKnownReagents()
	local money = Compat.GetMoney()
	local totalBought = 0
	local totalSpent = 0
	local receipt = {}

	for _, entry in ipairs(items) do
		if entry.vendorBuyable and entry.target > 0 and entry.count < entry.target then
			local slot = self:FindMerchantSlot(entry.itemID)
			if slot then
				local mInfo = Compat.GetMerchantItemInfo(slot)
				if mInfo then
					local stackCount = math_max(1, mInfo.stackCount or 1)
					local unitPrice = math_max(0, mInfo.price or 0) / stackCount
					local numAvail = mInfo.numAvailable
					local itemsToBuy = entry.target - entry.count

					if type(numAvail) == "number" and numAvail >= 0 then
						local maxAvailItems = numAvail * stackCount
						if itemsToBuy > maxAvailItems then
							itemsToBuy = maxAvailItems
						end
					end
					if unitPrice > 0 then
						local affordable = math_floor(money / unitPrice)
						if itemsToBuy > affordable then
							itemsToBuy = affordable
						end
					end

					if itemsToBuy > 0 then
						local maxStack = math_max(1, Compat.GetMerchantItemMaxStack(slot))
						local remaining = itemsToBuy
						local boughtCount = 0
						while remaining > 0 do
							local chunk = math_min(remaining, maxStack)
							if Compat.BuyMerchantItem(slot, chunk) then
								boughtCount = boughtCount + chunk
								remaining = remaining - chunk
							else
								break
							end
						end
						if boughtCount > 0 then
							local spent = math_floor((boughtCount * unitPrice) + 0.5)
							money = math_max(0, money - spent)
							totalBought = totalBought + boughtCount
							totalSpent = totalSpent + spent
							table_insert(receipt, string.format("%dx %s", boughtCount, entry.name))
						end
					end
				end
			end
		end
	end

	if totalBought > 0 and LBB.Print then
		LBB:Print(string.format("Restocked %s (%s).", table_concat(receipt, ", "), formatMoney(totalSpent)))
	end

	if LBB.Capabilities and LBB.Capabilities.RefreshReagents then
		LBB.Capabilities:RefreshReagents()
	end
	self:Refresh()
	return totalBought, totalSpent, receipt
end

function Reagents:GetStatus()
	local items = self:GetKnownReagents()
	local lowItems = {}
	for _, entry in ipairs(items) do
		if entry.isLow then
			table_insert(lowItems, entry)
		end
	end

	local inCombat = LBB.Compat and LBB.Compat.InCombat() or false
	local needsWarning = (#lowItems > 0) and (not self.dismissed) and (not inCombat)
	return {
		items = items,
		lowItems = lowItems,
		lowCount = #lowItems,
		needsWarning = needsWarning,
		autoBuy = self:IsAutoBuyEnabled(),
		merchantOpen = self.merchantOpen,
	}
end

function Reagents:Refresh(opts)
	opts = opts or {}
	local status = self:GetStatus()
	if opts.clearDismiss then
		self.dismissed = false
		self.dismissedCounts = {}
	elseif self.dismissed then
		-- Re-enable toast if any low item dropped further since dismissal
		for _, entry in ipairs(status.lowItems) do
			local prev = self.dismissedCounts[entry.itemID]
			if prev == nil or entry.count < prev then
				self.dismissed = false
				self.dismissedCounts = {}
				break
			end
		end
	end
	if #status.lowItems == 0 then
		self.dismissed = false
		self.dismissedCounts = {}
	end

	local inCombat = LBB.Compat and LBB.Compat.InCombat() or false
	status.needsWarning = (#status.lowItems > 0) and (not self.dismissed) and (not inCombat)
	self:Notify(status)
	return status
end

function Reagents:Dismiss()
	local status = self:GetStatus()
	self.dismissed = true
	self.dismissedCounts = {}
	for _, entry in ipairs(status.lowItems) do
		self.dismissedCounts[entry.itemID] = entry.count
	end
	status.needsWarning = false
	self:Notify(status)
end

function Reagents:OnMerchantShow()
	self.merchantOpen = true
	local shiftHeld = _G.IsShiftKeyDown and _G.IsShiftKeyDown() or false
	if self:IsAutoBuyEnabled() and not shiftHeld then
		self:RestockFromMerchant(false)
	else
		self:Refresh()
	end
	if LBB.RefreshUI then
		LBB:RefreshUI()
	end
end

function Reagents:OnMerchantClosed()
	self.merchantOpen = false
	self:Refresh()
	if LBB.RefreshUI then
		LBB:RefreshUI()
	end
end
