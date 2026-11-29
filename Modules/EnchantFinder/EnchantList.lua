-- Modules/EnchantFinder/EnchantList.lua
--
-- The "Enchants for <item>" window (SPEC F-2.16 to F-2.21). One shared window,
-- opened from a finder row's Enchants button, listing every enchant in
-- EnchantData.lua that fits that item.
--
-- The list is built in two stages so smarter, character-aware choices can be
-- added later without touching the data or the window:
--   1. M.enchantFilters: an ordered list of { key, fn(self, entry, context) }.
--      An entry is shown only if every filter returns true. `context` holds
--      what is known about the item and the character (slot, slotId, item,
--      level); a future filter can add to it in BuildEnchantContext.
--   2. M.SortEnchants(list, context): Enchanting by skill, then the rest by
--      level, highest first (F-2.19). Replace it to rank by relevance instead.

local ADDON, ns = ...

local Compat = ns.Compat
local Widgets = ns.Widgets
local M = ns.modules.enchantfinder
local DATA = ns.EnchantData

local WIDTH, HEIGHT = 380, 400
local ROW_HEIGHT = 32
local HEADER_HEIGHT = 20
local PAD = 10

local CLASS_WEAPON = 2
local SUBCLASS_STAFF = 10
local SUBCLASS_WAND = 19
local SUBCLASS_FISHING_POLE = 20

local WEAPON_LOCS = {
	INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_2HWEAPON = true,
}
local RANGED_LOCS = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }
local WEAPON_SLOTS = { mainhand = true, offhand = true, ranged = true }

--------------------------------------------------------------------------------
-- What fits
--------------------------------------------------------------------------------

local function isWeaponSubclass(item, subclass)
	return item.classID == CLASS_WEAPON and item.subclassID == subclass
end

--- Rules for `fits` (see EnchantData.lua). An unreadable equip location fits,
-- as everywhere else in this module (F-2.12): better an extra line than a
-- missing one.
local FITS = {
	weapon = function(item)
		return WEAPON_LOCS[item.equipLoc] and not isWeaponSubclass(item, SUBCLASS_FISHING_POLE) or false
	end,
	["2h"] = function(item)
		return item.equipLoc == "INVTYPE_2HWEAPON" and not isWeaponSubclass(item, SUBCLASS_FISHING_POLE)
	end,
	["2hmelee"] = function(item)
		return item.equipLoc == "INVTYPE_2HWEAPON" and not isWeaponSubclass(item, SUBCLASS_STAFF)
			and not isWeaponSubclass(item, SUBCLASS_FISHING_POLE)
	end,
	shield = function(item) return item.equipLoc == "INVTYPE_SHIELD" end,
	held = function(item) return item.equipLoc == "INVTYPE_HOLDABLE" end,
	ranged = function(item)
		return RANGED_LOCS[item.equipLoc] and not isWeaponSubclass(item, SUBCLASS_WAND) or false
	end,
}
M.FITS = FITS

--- Can `entry` go on `item`, worn in `slot`?
function M:EnchantFits(entry, slot, item)
	if entry.slot then return entry.slot == slot.key end
	if entry.slots then
		for _, key in ipairs(entry.slots) do
			if key == slot.key then return true end
		end
		return false
	end
	if entry.fits then
		if not WEAPON_SLOTS[slot.key] then return false end
		if item.equipLoc == nil then return true end
		local rule = FITS[entry.fits]
		return rule ~= nil and rule(item) and true or false
	end
	return false
end

M.enchantFilters = {
	{ key = "fits", fn = function(self, entry, context)
		return self:EnchantFits(entry, context.slot, context.item)
	end },
	{ key = "raid", fn = function(self, entry)   -- F-2.20
		return entry.raid == nil or self.db.showRaid == true
	end },
}

--- Enchanting by skill, then the rest by level, highest first; name breaks
--- ties (F-2.19).
function M.SortEnchants(list)
	table.sort(list, function(a, b)
		local aSpell, bSpell = a.spell ~= nil, b.spell ~= nil
		if aSpell ~= bSpell then return aSpell end
		local aRank = aSpell and a.skill or (a.level or 0)
		local bRank = bSpell and b.skill or (b.level or 0)
		if aRank ~= bRank then return aRank > bRank end
		return a.name < b.name
	end)
	return list
end

local function slotById(slotId)
	for _, slot in ipairs(M.SLOTS) do
		if Compat.GetInventorySlotId(slot.slotName) == slotId then return slot end
	end
	return nil
end

--- What the filters may consult. Extend here for smarter filtering (class,
-- stats the character values, professions known, and so on).
function M:BuildEnchantContext(slotId)
	local slot = slotById(slotId)
	local item = Compat.GetEquippedItem(slotId)
	if not slot or not item or item.secret then return nil end
	return { slot = slot, slotId = slotId, item = item, level = Compat.GetPlayerLevel() }
end

--- The enchants for what is worn in `slotId`, filtered and sorted.
-- @return list, context  (nil when the slot is empty or unreadable)
function M:EnchantsFor(slotId)
	local context = self:BuildEnchantContext(slotId)
	if not context then return nil end
	local list = {}
	for _, entry in ipairs(DATA) do
		local keep = true
		for _, filter in ipairs(self.enchantFilters) do
			if not filter.fn(self, entry, context) then keep = false; break end
		end
		if keep then list[#list + 1] = entry end
	end
	return self.SortEnchants(list, context), context
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

local function entryName(entry)
	local name = entry.spell and Compat.GetSpellName(entry.spell) or (entry.item and Compat.GetItemName(entry.item))
	-- Wowhead's name where the client has none (uncached item), and always for
	-- the Voracity arcanums, whose client names are identical.
	if not name or entry.item and entry.name:find("%(") then return entry.name end
	return name
end

local function entryIcon(entry)
	local icon = entry.spell and Compat.GetSpellIcon(entry.spell) or (entry.item and Compat.GetItemIcon(entry.item))
	return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function entryRequirement(entry)
	if entry.spell then return string.format("Enchanting %d", entry.skill) end
	if (entry.level or 0) > 0 then return string.format("Level %d", entry.level) end
	return ""
end

local function entryDetail(entry)
	local parts = {}
	if entry.prof then parts[#parts + 1] = entry.prof end
	parts[#parts + 1] = entry.source or "|cff808080no source listed|r"
	if entry.raid then parts[#parts + 1] = "|cffff9900" .. entry.raid .. "|r" end
	return table.concat(parts, " · ")
end

local function buildRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_HEIGHT)
	row:EnableMouse(true)

	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ROW_HEIGHT - 6, ROW_HEIGHT - 6)
	icon:SetPoint("LEFT", 0, 0)
	row.icon = icon

	local requirement = Widgets:Label(row, "", "GameFontNormalSmall")
	requirement:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -3)
	requirement:SetJustifyH("RIGHT")
	row.requirement = requirement

	local name = Widgets:Label(row, "", "GameFontHighlightSmall")
	name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, 0)
	name:SetPoint("RIGHT", requirement, "LEFT", -6, 0)
	name:SetJustifyH("LEFT")
	name:SetWordWrap(false)
	row.name = name

	local detail = Widgets:Label(row, "", "GameFontDisableSmall")
	detail:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 0)
	detail:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	detail:SetJustifyH("LEFT")
	detail:SetWordWrap(false)
	row.detail = detail

	row:SetScript("OnEnter", function(frame)
		local entry = frame.entry
		if entry then Compat.ShowIdTooltip(frame, entry.spell and "spell" or "item", entry.spell or entry.item) end
	end)
	row:SetScript("OnLeave", function()
		if _G.GameTooltip then GameTooltip:Hide() end
	end)
	return row
end

local function buildHeader(parent)
	local header = CreateFrame("Frame", nil, parent)
	header:SetHeight(HEADER_HEIGHT)
	header.text = Widgets:Label(header, "", "GameFontNormal")
	header.text:SetPoint("BOTTOMLEFT", 0, 2)
	return header
end

function M:BuildEnchantList()
	if self.listWindow then return self.listWindow end
	local window = Widgets:Window({
		name = "DyrutilitiesEnchantList",
		title = "Enchants",
		width = WIDTH,
		height = HEIGHT,
	})
	Compat.AddSpecialFrame("DyrutilitiesEnchantList")

	local status = Widgets:Label(window.body, "", "GameFontHighlightSmall")
	status:SetPoint("TOPLEFT", PAD, -PAD)
	status:SetPoint("TOPRIGHT", -PAD, -PAD)
	status:SetJustifyH("LEFT")
	status:SetWordWrap(true)
	window.status = status

	local raid = Widgets:Checkbox(window.body, 20, function(checked)
		self:Set("showRaid", checked)
		self:RefreshEnchantList()
	end)
	raid:SetPoint("TOPLEFT", status, "BOTTOMLEFT", -2, -4)
	local raidLabel = Widgets:Label(raid, "Show raid enchants (not yet released)", "GameFontHighlightSmall")
	raidLabel:SetPoint("LEFT", raid, "RIGHT", 2, 0)
	window.raidBox = raid

	-- Wheel scrolling, hand-rolled as in the menu: no scroll template is
	-- verified on Forever.
	local scroll = CreateFrame("ScrollFrame", nil, window.body)
	scroll:SetPoint("TOPLEFT", raid, "BOTTOMLEFT", 2, -4)
	scroll:SetPoint("BOTTOMRIGHT", window.body, "BOTTOMRIGHT", -PAD, PAD)
	local content = CreateFrame("Frame", nil, scroll)
	-- The scroll area's width: the body is inset 1 px each side of the
	-- window, then PAD each side. A wider child is clipped at the right edge,
	-- which cut off the requirement column. Kept in step with the real width.
	content:SetSize(WIDTH - 2 - 2 * PAD, 1)
	scroll:SetScrollChild(content)
	scroll:SetScript("OnSizeChanged", function(frame, width)
		if type(width) == "number" and width > 0 then content:SetWidth(width) end
	end)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(frame, delta)
		local maxScroll = math.max(0, content:GetHeight() - frame:GetHeight())
		local target = (frame:GetVerticalScroll() or 0) - delta * ROW_HEIGHT * 2
		frame:SetVerticalScroll(math.max(0, math.min(maxScroll, target)))
	end)
	window.scroll, window.content = scroll, content
	window.rows, window.headers = {}, {}

	self.listWindow = window
	return window
end

--- Lay out the list for the window's slot. Safe to call when it is hidden.
function M:RefreshEnchantList()
	local window = self.listWindow
	if not window or not window:IsShown() or not window.slotId then return end

	local list, context = self:EnchantsFor(window.slotId)
	if not list then
		window:Hide()   -- the item was taken off
		return
	end
	self.lastEnchantList = list
	window.raidBox:SetChecked(self.db.showRaid and true or false)

	window.title:SetText("Enchants: " .. context.slot.label)
	window.status:SetText(#list > 0
		and string.format("%s: |cffffcc00%d|r enchant%s. Hover one for its effect.",
			context.item.link, #list, #list == 1 and "" or "s")
		or context.item.link .. ": no known enchant fits this item.")

	local content = window.content
	local y, rowIndex, headerIndex, section = 0, 0, 0, nil
	for _, entry in ipairs(list) do
		local entrySection = entry.spell and "Enchanting" or "Other sources"
		if entrySection ~= section then
			section = entrySection
			headerIndex = headerIndex + 1
			local header = window.headers[headerIndex] or buildHeader(content)
			window.headers[headerIndex] = header
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
			header:SetPoint("RIGHT", content, "RIGHT", 0, 0)
			header.text:SetText(section)
			header:Show()
			y = y + HEADER_HEIGHT
		end
		rowIndex = rowIndex + 1
		local row = window.rows[rowIndex] or buildRow(content)
		window.rows[rowIndex] = row
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
		row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
		row.entry = entry
		row.icon:SetTexture(entryIcon(entry))
		row.name:SetText(entryName(entry))
		row.requirement:SetText(entryRequirement(entry))
		row.detail:SetText(entryDetail(entry))
		row:Show()
		y = y + ROW_HEIGHT
	end
	for index = rowIndex + 1, #window.rows do
		window.rows[index].entry = nil
		window.rows[index]:Hide()
	end
	for index = headerIndex + 1, #window.headers do window.headers[index]:Hide() end
	content:SetHeight(math.max(1, y))
	window.scroll:SetVerticalScroll(0)
end

--- Open the list for the item in `slotId`, beside the finder (F-2.21).
function M:ShowEnchantList(slotId)
	local window = self:BuildEnchantList()
	window.slotId = slotId
	window:ClearAllPoints()
	if self.window then
		window:SetPoint("TOPLEFT", self.window, "TOPRIGHT", 4, 0)
	else
		window:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	end
	window:Present()
	self:RefreshEnchantList()
end

--- The same row's button again closes it; another row's switches it.
function M:ToggleEnchantList(slotId)
	local window = self.listWindow
	if window and window:IsShown() and window.slotId == slotId then
		window:Hide()
	else
		self:ShowEnchantList(slotId)
	end
end

function M:HideEnchantList()
	if self.listWindow then self.listWindow:Hide() end
end
