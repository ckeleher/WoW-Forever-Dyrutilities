-- Modules/EnchantFinder/EnchantFinder.lua
--
-- List the player's equipped gear that could carry an enchant but has none.
-- See README.md beside this file, and SPEC §11 (F-2) for the decisions.
--
-- Shape of it: nothing shows on its own. `/dyru enchantfinder` (a module
-- command, SPEC §5.5) toggles a small window of our own listing each counted
-- slot whose item has no permanent enchant. Every read of the game goes
-- through Compat (GetEquippedItem, GetPlayerLevel), which reports secrets
-- instead of using them.

local ADDON, ns = ...

local Compat = ns.Compat
local Widgets = ns.Widgets

local WINDOW_WIDTH = 380
local ROW_HEIGHT = 24
local PAD = 10
local MIN_LEVEL, MAX_LEVEL = 1, 100

-- Item classes and subclasses (Enum.ItemClass / Enum.ItemWeaponSubclass, as
-- retail numbers them; unmeasured on Forever, see /dyruprobe enchants).
local CLASS_WEAPON = 2
local SUBCLASS_WAND = 19
local SUBCLASS_FISHING_POLE = 20

-- Held-in-off-hand items count: Forever has Off-Hand enchants (SPEC F-2.4, amended).
local OFFHAND_ENCHANTABLE = {
	INVTYPE_SHIELD = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_HOLDABLE = true,
}
local RANGED_ENCHANTABLE = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }

--- Does this slot's item take an enchant at all? (SPEC F-2.4, F-2.9, F-2.10)
-- Unreadable item data counts it, like an unreadable quality (F-2.12).
local function acceptsAny() return true end

local function acceptsMainHand(item)
	return not (item.classID == CLASS_WEAPON and item.subclassID == SUBCLASS_FISHING_POLE)
end

local function acceptsOffHand(item)
	if item.equipLoc == nil then return true end
	return OFFHAND_ENCHANTABLE[item.equipLoc] and true or false
end

local function acceptsRanged(item)
	if item.equipLoc == nil then return true end
	if not RANGED_ENCHANTABLE[item.equipLoc] then return false end   -- thrown, relics
	return not (item.classID == CLASS_WEAPON and item.subclassID == SUBCLASS_WAND)
end

--- Every slot the finder can check, in paper-doll order. `on` is the default
-- (SPEC F-2.3): Enchanting's own slots on, the rest available but off.
local SLOTS = {
	{ key = "head",     label = "Head",      slotName = "HeadSlot",          on = false, accepts = acceptsAny },
	{ key = "neck",     label = "Neck",      slotName = "NeckSlot",          on = true,  accepts = acceptsAny },  -- F-2.3a
	{ key = "shoulder", label = "Shoulder",  slotName = "ShoulderSlot",      on = false, accepts = acceptsAny },
	{ key = "back",     label = "Back",      slotName = "BackSlot",          on = true,  accepts = acceptsAny },
	{ key = "chest",    label = "Chest",     slotName = "ChestSlot",         on = true,  accepts = acceptsAny },
	{ key = "wrist",    label = "Wrist",     slotName = "WristSlot",         on = true,  accepts = acceptsAny },
	{ key = "hands",    label = "Hands",     slotName = "HandsSlot",         on = true,  accepts = acceptsAny },
	{ key = "legs",     label = "Legs",      slotName = "LegsSlot",          on = false, accepts = acceptsAny },
	{ key = "feet",     label = "Feet",      slotName = "FeetSlot",          on = true,  accepts = acceptsAny },
	{ key = "mainhand", label = "Main hand", slotName = "MainHandSlot",      on = true,  accepts = acceptsMainHand },
	{ key = "offhand",  label = "Off hand",  slotName = "SecondaryHandSlot", on = true,  accepts = acceptsOffHand },
	{ key = "ranged",   label = "Ranged",    slotName = "RangedSlot",        on = false, accepts = acceptsRanged },
}

local QUALITY_NAMES = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local MAX_QUALITY = 5

local defaults = {
	minLevel = 50,     -- SPEC F-2.5
	minQuality = 3,    -- Rare (blue)
	window = {},       -- the popup's saved position
	showRaid = false,  -- SPEC F-2.20: raid enchants hidden until asked for
}
for _, slot in ipairs(SLOTS) do defaults["slot_" .. slot.key] = slot.on end

local M = ns:RegisterModule("enchantfinder", {
	title = "Enchant Finder",
	summary = "Lists the gear you are wearing that could be enchanted but isn't. "
		.. "Type |cffffcc00/dyru enchantfinder|r to open the list. Nothing shows on its own.",
	defaults = defaults,
	commands = {
		enchantfinder = {
			help = "list your gear that is missing an enchant",
			run = function(self) self:ToggleWindow() end,
		},
	},
})
M.SLOTS = SLOTS
M.QUALITY_NAMES = QUALITY_NAMES

function M:Available()
	if not Compat.GetInventorySlotId("WristSlot") then
		return false, "this client does not report equipped items"
	end
	return true
end

--------------------------------------------------------------------------------
-- The check
--------------------------------------------------------------------------------

--- The slots the player can choose from on this client (no ranged slot on
-- clients without one, SPEC F-2.9).
function M:AvailableSlots()
	local list = {}
	for _, slot in ipairs(SLOTS) do
		if Compat.GetInventorySlotId(slot.slotName) then list[#list + 1] = slot end
	end
	return list
end

--- Look at what is equipped.
-- @return table:
--   level, levelKnown   the player's level as read (nil if unreadable)
--   belowLevel          true: nothing was checked (SPEC F-2.5)
--   missing             { { slot, slotId, item }, ... } in slot order
--   unreadable          { slot, ... } whose item link was secret
--   counted             how many ticked slots held an item that was checked
function M:Scan()
	local result = { missing = {}, unreadable = {}, counted = 0 }
	result.level = Compat.GetPlayerLevel()
	result.levelKnown = result.level ~= nil
	if result.level and result.level < (self.db.minLevel or 0) then
		result.belowLevel = true
		return result
	end

	for _, slot in ipairs(SLOTS) do
		local slotId = self.db["slot_" .. slot.key] and Compat.GetInventorySlotId(slot.slotName)
		local item = slotId and Compat.GetEquippedItem(slotId)
		if item and item.secret then
			result.unreadable[#result.unreadable + 1] = slot
		elseif item then
			-- An unreadable quality counts (SPEC F-2.12).
			local goodEnough = item.quality == nil or item.quality >= (self.db.minQuality or 0)
			if goodEnough and slot.accepts(item) then
				result.counted = result.counted + 1
				if (item.enchantId or 0) == 0 then
					result.missing[#result.missing + 1] = { slot = slot, slotId = slotId, item = item }
				end
			end
		end
	end
	return result
end

--------------------------------------------------------------------------------
-- The popup window
--------------------------------------------------------------------------------

local function qualityText(quality)
	return string.format("|c%s%s|r", Compat.ItemQualityHex(quality), QUALITY_NAMES[quality] or "?")
end

local function buildRow(self, parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_HEIGHT)
	row:EnableMouse(true)

	local icon = row:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ROW_HEIGHT - 4, ROW_HEIGHT - 4)
	icon:SetPoint("LEFT", 0, 0)
	row.icon = icon

	local slotLabel = Widgets:Label(row, "", "GameFontNormalSmall")
	slotLabel:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	slotLabel:SetWidth(70)
	slotLabel:SetJustifyH("LEFT")
	row.slotLabel = slotLabel

	local itemLabel = Widgets:Label(row, "", "GameFontHighlightSmall")
	itemLabel:SetPoint("LEFT", slotLabel, "RIGHT", 4, 0)
	-- SPEC F-2.16: each row opens the list of enchants for its item.
	local enchants = Widgets:Button(row, "Enchants", 70, 18, function()
		if row.slotId then self:ToggleEnchantList(row.slotId) end
	end)
	enchants:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.enchantsButton = enchants
	itemLabel:SetPoint("RIGHT", enchants, "LEFT", -4, 0)
	itemLabel:SetJustifyH("LEFT")
	itemLabel:SetWordWrap(false)
	row.itemLabel = itemLabel

	row:SetScript("OnEnter", function(frame)
		if frame.slotId then Compat.ShowInventoryTooltip(frame, frame.slotId) end
	end)
	row:SetScript("OnLeave", function()
		if _G.GameTooltip then GameTooltip:Hide() end
	end)
	return row
end

function M:BuildWindow()
	if self.window then return self.window end
	local window = Widgets:Window({
		name = "DyrutilitiesEnchantFinder",
		title = "Enchant Finder",
		width = WINDOW_WIDTH,
		height = 120,
		store = self.db.window,
	})
	Compat.AddSpecialFrame("DyrutilitiesEnchantFinder")
	-- The enchant list belongs to the finder and closes with it (F-2.21).
	window:SetScript("OnHide", function() self:HideEnchantList() end)

	local status = Widgets:Label(window.body, "", "GameFontHighlightSmall")
	status:SetPoint("TOPLEFT", PAD, -PAD)
	status:SetPoint("TOPRIGHT", -PAD, -PAD)
	status:SetJustifyH("LEFT")
	status:SetWordWrap(true)
	window.status = status

	local footer = Widgets:Label(window.body, "", "GameFontDisableSmall")
	footer:SetPoint("BOTTOMLEFT", PAD, PAD)
	footer:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	footer:SetJustifyH("LEFT")
	footer:SetWordWrap(true)
	window.footer = footer

	window.rows = {}
	self.window = window
	return window
end

--- Fill the window from a fresh scan. Safe to call when it is hidden.
function M:RefreshWindow()
	local window = self.window
	if not window then return end
	local result = self:Scan()
	self.lastScan = result

	local lines = {}
	if result.belowLevel then
		lines[1] = string.format("Not checked: you are level %d, and checking starts at level %d.",
			result.level, self.db.minLevel)
	elseif #result.missing == 0 then
		lines[1] = result.counted > 0 and "|cff40ff40Everything counted is enchanted.|r"
			or "Nothing equipped is counted. See this feature's settings in |cffffcc00/dyru|r."
	else
		lines[1] = string.format("|cffffcc00%d|r item%s missing an enchant:",
			#result.missing, #result.missing == 1 and " is" or "s are")
	end
	if not result.levelKnown then
		lines[#lines + 1] = "|cffff9900Your level could not be read, so gear was checked anyway.|r"
	end
	if #result.unreadable > 0 then
		local names = {}
		for _, slot in ipairs(result.unreadable) do names[#names + 1] = slot.label end
		lines[#lines + 1] = "|cffff9900Could not read: " .. table.concat(names, ", ") .. ".|r"
	end
	window.status:SetText(table.concat(lines, "\n"))

	window.footer:SetText(string.format("Counting %s or better, at level %d and up.",
		qualityText(self.db.minQuality), self.db.minLevel))

	local statusHeight = 14 * #lines
	for index, entry in ipairs(result.missing) do
		local row = window.rows[index]
		if not row then
			row = buildRow(self, window.body)
			window.rows[index] = row
		end
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", window.body, "TOPLEFT", PAD, -PAD - statusHeight - 4 - (index - 1) * ROW_HEIGHT)
		row:SetPoint("RIGHT", window.body, "RIGHT", -PAD, 0)
		row.slotId = entry.slotId
		row.icon:SetTexture(entry.item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		row.slotLabel:SetText(entry.slot.label)
		row.itemLabel:SetText(entry.item.link)
		row:Show()
	end
	for index = #result.missing + 1, #window.rows do
		window.rows[index].slotId = nil
		window.rows[index]:Hide()
	end

	-- Title bar 22, status, rows, footer (two lines at most), padding.
	window:SetHeight(22 + PAD + statusHeight + 4 + #result.missing * ROW_HEIGHT + 8 + 28 + PAD)
	self:RefreshEnchantList()
end

function M:ShowWindow()
	self:BuildWindow()
	self:RefreshWindow()
	self.window:Present()   -- above the /dyru menu, which it is often opened from
end

function M:ToggleWindow()
	if self.window and self.window:IsShown() then
		self.window:Hide()   -- SPEC F-2.7
	else
		self:ShowWindow()
	end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

--- Equipment changed while the window is open: refresh it (SPEC F-2.13).
-- Coalesced, because swapping a set fires once per slot.
function M:OnEquipmentChanged()
	if self.window and self.window:IsShown() then
		self:Schedule("refresh", 0.2, self.RefreshWindow)
	end
end

function M:OnEnable()
	self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", self.OnEquipmentChanged)
	self:RegisterEvent("PLAYER_LEVEL_UP", self.OnEquipmentChanged)
end

function M:OnDisable()
	if self.window then self.window:Hide() end
	self:HideEnchantList()
end

function M:OnSettingChanged()
	if self.window and self.window:IsShown() then self:RefreshWindow() end
	self:RefreshSettings()
end

--------------------------------------------------------------------------------
-- Settings pane in /dyru (SPEC F-2.14)
--------------------------------------------------------------------------------

local function clampLevel(value)
	if value < MIN_LEVEL then return MIN_LEVEL end
	if value > MAX_LEVEL then return MAX_LEVEL end
	return value
end

function M:BuildSettings(panel)
	local how = Widgets:Label(panel,
		"Type |cffffcc00/dyru enchantfinder|r while this is on to list the gear you are wearing "
		.. "that has no enchant. Only ticked slots are checked.", "GameFontHighlightSmall")
	how:SetPoint("TOPLEFT")
	how:SetPoint("TOPRIGHT")
	how:SetJustifyH("LEFT")
	how:SetWordWrap(true)

	local open = Widgets:Button(panel, "Open Enchant Finder", 150, 22, function()
		if not self:IsRunning() then
			self:Print("is off. Tick it in the list to turn it on.")
			return
		end
		self:ShowWindow()
	end)
	open:SetPoint("TOPLEFT", how, "BOTTOMLEFT", 0, -8)
	self.openButton = open

	-- Minimum level: - [50] +
	local levelLabel = Widgets:Label(panel, "Minimum level", "GameFontHighlight")
	levelLabel:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -12)
	local minus = Widgets:Button(panel, "-", 22, 20, function()
		self:Set("minLevel", clampLevel((self.db.minLevel or 50) - 1))
		self:RefreshSettings()
	end)
	minus:SetPoint("LEFT", levelLabel, "LEFT", 110, 0)
	local levelValue = Widgets:Label(panel, "", "GameFontHighlight")
	levelValue:SetPoint("LEFT", minus, "RIGHT", 6, 0)
	levelValue:SetWidth(28)
	self.levelValue = levelValue
	local plus = Widgets:Button(panel, "+", 22, 20, function()
		self:Set("minLevel", clampLevel((self.db.minLevel or 50) + 1))
		self:RefreshSettings()
	end)
	plus:SetPoint("LEFT", levelValue, "RIGHT", 6, 0)
	self.levelMinus, self.levelPlus = minus, plus

	-- Minimum quality: a button that cycles.
	local qualityLabel = Widgets:Label(panel, "Minimum quality", "GameFontHighlight")
	qualityLabel:SetPoint("TOPLEFT", levelLabel, "BOTTOMLEFT", 0, -14)
	local quality = Widgets:Button(panel, "", 100, 20, function()
		local nextQuality = ((self.db.minQuality or 3) + 1) % (MAX_QUALITY + 1)
		self:Set("minQuality", nextQuality)
		self:RefreshSettings()
	end)
	quality:SetPoint("LEFT", qualityLabel, "LEFT", 110, 0)
	self.qualityButton = quality

	-- Slots, three columns.
	local slotsLabel = Widgets:Label(panel, "Slots to check", "GameFontHighlight")
	slotsLabel:SetPoint("TOPLEFT", qualityLabel, "BOTTOMLEFT", 0, -14)
	self.slotBoxes = {}
	for index, slot in ipairs(self:AvailableSlots()) do
		local column = (index - 1) % 3
		local line = math.floor((index - 1) / 3)
		local box = Widgets:Checkbox(panel, 20, function(checked)
			self:Set("slot_" .. slot.key, checked)
		end)
		box:SetPoint("TOPLEFT", slotsLabel, "BOTTOMLEFT", column * 105, -4 - line * 22)
		local label = Widgets:Label(box, slot.label, "GameFontHighlightSmall")
		label:SetPoint("LEFT", box, "RIGHT", 2, 0)
		self.slotBoxes[slot.key] = box
	end

	self:RefreshSettings()
end

function M:RefreshSettings()
	if not self.levelValue then return end
	self.levelValue:SetText(tostring(self.db.minLevel))
	self.qualityButton:SetText(qualityText(self.db.minQuality))
	for key, box in pairs(self.slotBoxes) do
		box:SetChecked(self.db["slot_" .. key] and true or false)
	end
end
