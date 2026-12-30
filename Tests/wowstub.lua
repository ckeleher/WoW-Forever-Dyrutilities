-- Tests/wowstub.lua
--
-- A fake WoW Forever client, big enough to load Dyrutilities and drive it.
--
-- Shallow on purpose: frames record what was done to them and render nothing.
-- What a green run proves is that the LOGIC holds, not that anything appears on
-- screen or that any API exists on the real client. The probe answers that.

local stub = {}
_G.stub = stub

stub.calls = {}     -- a log of the calls the tests care about
stub.chat = {}      -- everything printed to the chat frame
stub.timers = {}    -- pending C_Timer.After callbacks
stub.inCombat = false

local function log(name, ...)
	stub.calls[#stub.calls + 1] = { name = name, n = select("#", ...), ... }
end
stub.log = log

function stub.reset()
	-- Flush pending timers BEFORE clearing them. Module:Schedule latches a key
	-- until its callback runs, so a dropped callback would latch it forever.
	stub.runTimers()
	stub.calls = {}
	stub.chat = {}
	stub.timers = {}
end

function stub.runTimers(rounds)
	for _ = 1, rounds or 40 do
		local pending = stub.timers
		if #pending == 0 then return end
		stub.timers = {}
		for _, entry in ipairs(pending) do entry.fn() end
	end
end

function stub.countCalls(name)
	local n = 0
	for _, call in ipairs(stub.calls) do
		if call.name == name then n = n + 1 end
	end
	return n
end

function stub.lastCall(name)
	for i = #stub.calls, 1, -1 do
		if stub.calls[i].name == name then return stub.calls[i] end
	end
	return nil
end

function stub.chatMatches(pattern)
	for _, line in ipairs(stub.chat) do
		if line:find(pattern) then return line end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Templates
--
-- CreateFrame with a template the stub does not know throws, as the client
-- does. Tests remove entries to exercise the hand-built fallbacks.
--------------------------------------------------------------------------------

stub.templates = {
	UIPanelButtonTemplate = true,
	UIPanelCloseButton = true,
	UICheckButtonTemplate = true,
}

--------------------------------------------------------------------------------
-- Regions and frames
--------------------------------------------------------------------------------

local frames = {}
stub.frames = frames

local function newRegion(kind)
	local region = { kind = kind, points = {}, shown = true }

	function region:SetTexture(path) self.texture = path end
	function region:GetTexture() return self.texture end
	function region:SetVertexColor(r, g, b, a) self.color = { r, g, b, a } end
	function region:SetTexCoord() end
	function region:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
	function region:GetNumPoints() return #self.points end
	function region:SetText(text) self.text = text end
	function region:GetText() return self.text end
	function region:SetTextColor(r, g, b) self.textColor = { r, g, b } end
	function region:SetJustifyH() end
	function region:SetJustifyV() end
	function region:SetWordWrap() end
	function region:SetFont() return true end
	function region:GetStringWidth() return #tostring(self.text or "") * 6 end
	function region:SetAllPoints() end
	function region:SetPoint(...) self.points[#self.points + 1] = { ... } end
	function region:GetPoint(i) return unpack(self.points[i or 1] or {}) end
	function region:ClearAllPoints() self.points = {} end
	-- These move a region without any SetPoint call.
	function region:SetPointsOffset(x, y)
		for _, p in ipairs(self.points) do p[4], p[5] = x, y end
	end
	function region:AdjustPointsOffset(x, y)
		for _, p in ipairs(self.points) do p[4], p[5] = (p[4] or 0) + x, (p[5] or 0) + y end
	end
	function region:SetSize(w, h) self.width, self.height = w, h end
	function region:SetWidth(w) self.width = w end
	function region:SetHeight(h) self.height = h end
	function region:GetWidth() return self.width or 0 end
	function region:GetHeight() return self.height or 0 end
	function region:Show() self.shown = true end
	function region:Hide() self.shown = false end
	function region:SetShown(v) self.shown = v and true or false end
	function region:IsShown() return self.shown end
	return region
end
stub.newRegion = newRegion

local function newFrame(frameType, name, parent, template)
	if template and template ~= "" then
		for part in template:gmatch("[^,%s]+") do
			if not stub.templates[part] then
				error("CreateFrame: unknown template " .. part, 3)
			end
		end
	end

	local frame = newRegion(frameType or "Frame")
	frame.name = name
	frame.parent = parent
	frame.template = template or ""
	frame.scripts = {}
	frame.events = {}
	frame.regions = {}
	frame.enabled = true
	frame.checked = false
	frame.scroll = 0

	function frame:SetScript(which, fn) self.scripts[which] = fn end
	function frame:GetScript(which) return self.scripts[which] end
	function frame:HookScript(which, fn) self.scripts[which] = fn end

	function frame:RegisterEvent(event)
		if not stub.validEvents[event] then
			error("RegisterEvent: unknown event " .. tostring(event), 2)
		end
		self.events[event] = true
	end
	function frame:UnregisterEvent(event) self.events[event] = nil end
	function frame:UnregisterAllEvents() self.events = {} end
	function frame:IsEventRegistered(event) return self.events[event] and true or false end

	function frame:CreateTexture(_, layer)
		local texture = newRegion("Texture")
		texture.layer = layer
		self.regions[#self.regions + 1] = texture
		return texture
	end
	function frame:CreateFontString(_, layer, fontTemplate)
		local fontString = newRegion("FontString")
		fontString.layer = layer
		fontString.template = fontTemplate
		self.regions[#self.regions + 1] = fontString
		return fontString
	end

	-- The template gives a button its own label, as UIPanelButtonTemplate does.
	if (frameType == "Button" or frameType == "CheckButton") and frame.template ~= "" then
		frame.fontString = newRegion("FontString")
	end
	function frame:SetFontString(fs) self.fontString = fs end
	function frame:GetFontString() return self.fontString end
	function frame:SetText(text)
		self.text = text
		if self.fontString then self.fontString:SetText(text) end
	end

	function frame:Enable() self.enabled = true end
	function frame:Disable() self.enabled = false end
	function frame:IsEnabled() return self.enabled end
	function frame:SetChecked(v) self.checked = v and true or false end
	function frame:GetChecked() return self.checked end
	function frame:SetNormalTexture(t) self.normalTexture = t end
	function frame:SetPushedTexture() end
	function frame:SetHighlightTexture() end
	function frame:SetCheckedTexture() end
	function frame:SetDisabledCheckedTexture() end

	--- A user click. A disabled button ignores it; a CheckButton flips its
	-- state before OnClick runs, exactly as the client does.
	function frame:Click(button)
		if not self.enabled then return end
		if self.kind == "CheckButton" then self.checked = not self.checked end
		return self:Fire("OnClick", button or "LeftButton")
	end

	function frame:SetScrollChild(child) self.scrollChild = child end
	function frame:SetVerticalScroll(v) self.scroll = v end
	function frame:GetVerticalScroll() return self.scroll end
	function frame:EnableMouseWheel() end

	function frame:RegisterForClicks() end
	function frame:RegisterForDrag() end
	function frame:SetMovable() end
	function frame:SetClampedToScreen() end
	function frame:SetFrameStrata(s) self.strata = s end
	function frame:SetFrameLevel() end
	function frame:SetToplevel(v) self.toplevel = v end
	function frame:Raise() log("Raise", self.name) end
	function frame:EnableMouse() end
	function frame:StartMoving() log("StartMoving", self.name) end
	function frame:StopMovingOrSizing() end
	function frame:SetUserPlaced(v) self.userPlaced = v end
	function frame:SetParent(p) self.parent = p end
	function frame:GetParent() return self.parent end
	function frame:SetScale(s) self.scale = s end
	function frame:GetEffectiveScale() return 1 end
	function frame:GetCenter() return self.cx or 0, self.cy or 0 end
	function frame:GetObjectType() return frameType end
	function frame:GetName() return self.name end
	function frame:GetChildren()
		local children = {}
		for _, f in ipairs(frames) do
			if f.parent == self then children[#children + 1] = f end
		end
		return unpack(children)
	end
	function frame:IsProtected() return self.protected or false, false end
	function frame:IsForbidden() return false end
	function frame:GetSize() return self.width or 0, self.height or 0 end
	function frame:GetScale() return self.scale or 1 end
	function frame:GetFrameStrata() return self.strata or "MEDIUM" end
	function frame:IsMovable() return self.movable or false end

	--- Run a script the way the game would.
	function frame:Fire(which, ...)
		local script = self.scripts[which]
		if script then return script(self, ...) end
	end

	-- OnShow, as the client fires it on a hidden-to-shown transition.
	function frame:Show()
		local was = self.shown
		self.shown = true
		if not was then self:Fire("OnShow") end
	end
	-- OnHide likewise, on a shown-to-hidden transition.
	function frame:Hide()
		local was = self.shown
		self.shown = false
		if was then self:Fire("OnHide") end
	end
	function frame:SetShown(v) if v then self:Show() else self:Hide() end end

	frames[#frames + 1] = frame
	return frame
end

function _G.CreateFrame(frameType, name, parent, template)
	local frame = newFrame(frameType, name, parent, template)
	if name then _G[name] = frame end
	return frame
end

function stub.fire(event, ...)
	for _, frame in ipairs(frames) do
		if frame.events[event] and frame.scripts.OnEvent then
			frame.scripts.OnEvent(frame, event, ...)
		end
	end
end

--- Every region of `frame` and its descendants whose text matches `pattern`.
function stub.findText(pattern)
	for _, frame in ipairs(frames) do
		for _, region in ipairs(frame.regions) do
			if region.text and tostring(region.text):find(pattern) then return region, frame end
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Globals
--------------------------------------------------------------------------------

stub.validEvents = {}
for _, event in ipairs({
	"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD",
	"PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
	"BAG_UPDATE", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
}) do stub.validEvents[event] = true end

_G.C_EventUtils = {
	IsEventValid = function(event) return stub.validEvents[event] and true or false end,
}

_G.UIParent = newFrame("Frame", "UIParent", nil, "")
UIParent.cx, UIParent.cy = 500, 400

_G.DEFAULT_CHAT_FRAME = {
	AddMessage = function(_, text) stub.chat[#stub.chat + 1] = text end,
}

_G.GameTooltip = newFrame("GameTooltip", "GameTooltip", nil, "")
function GameTooltip:SetOwner(owner) self.owner = owner end
function GameTooltip:SetText(text) self.lines = { text } end
function GameTooltip:AddLine(text) self.lines = self.lines or {}; self.lines[#self.lines + 1] = text end
GameTooltip.shown = false

_G.C_Timer = {
	After = function(delay, fn) stub.timers[#stub.timers + 1] = { delay = delay, fn = fn } end,
}

_G.SlashCmdList = {}
_G.UISpecialFrames = {}

-- Shapes as measured on build 71139 (COMPAT_FINDINGS): the TOC version is a
-- NUMBER, and the project is Camelot, Forever's internal name.
function _G.GetBuildInfo() return "1.60.1", "71139", "Nov 24 2026", 16001 end
function _G.GetLocale() return "enUS" end
function _G.date() return "2026-11-25 12:00:00" end
function _G.InCombatLockdown() return stub.inCombat end
function _G.ReloadUI() log("ReloadUI") end
function _G.UnitHealth() return 100 end
--- Values listed here are secret, as Forever's issecretvalue would say.
stub.secretValues = {}
function _G.issecretvalue(value) return stub.secretValues[value] == true end
_G.WOW_PROJECT_MAINLINE = 1
_G.WOW_PROJECT_CLASSIC = 2
_G.WOW_PROJECT_CAMELOT = 18
_G.WOW_PROJECT_ID = 18

_G.C_AddOns = {
	GetAddOnMetadata = function(_, field)
		if field == "Version" then return "0.1.0" end
		if field == "AddonCompartmentFunc" then return "Dyrutilities_OnAddonCompartmentClick" end
		return nil
	end,
}

-- The modern Options API, recording what it was asked to do.
_G.Settings = {
	RegisterCanvasLayoutCategory = function(frame, name)
		log("RegisterCanvasLayoutCategory", frame, name)
		return { name = name, frame = frame, GetID = function() return 42 end }
	end,
	RegisterAddOnCategory = function(category) log("RegisterAddOnCategory", category) end,
	OpenToCategory = function(id) log("OpenToCategory", id) end,
}

--------------------------------------------------------------------------------
-- Loot and alert frames, and Edit Mode, shaped as retail has them. NOT yet
-- verified on Forever: these exist so the probe can be exercised headlessly.
--------------------------------------------------------------------------------

-- The bottom managed stack, as measured on Forever (COMPAT_FINDINGS): the roll
-- container is slot 3 of it.
_G.BottomManagedFrameContainer = newFrame("Frame", "BottomManagedFrameContainer", UIParent, "")
BottomManagedFrameContainer:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 120)
BottomManagedFrameContainer.showingFrames = {}

_G.GroupLootContainer = newFrame("Button", "GroupLootContainer", UIParent, "")
GroupLootContainer:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 152)
GroupLootContainer.isManagedFrame = true
GroupLootContainer.layoutIndex = 3
GroupLootContainer.layoutParent = BottomManagedFrameContainer
BottomManagedFrameContainer.showingFrames[GroupLootContainer] = true

--- Set true to make the stack's Layout put GroupLootContainer back, as
-- Blizzard's layout code would.
stub.layoutReanchors = false
function BottomManagedFrameContainer:Layout()
	log("BottomManagedFrameContainer:Layout")
	if stub.layoutReanchors and GroupLootContainer:IsShown() then
		GroupLootContainer:ClearAllPoints()
		GroupLootContainer:SetPoint("BOTTOM", BottomManagedFrameContainer, "TOP", 0, 0)
	end
end

for i = 1, 4 do
	local f = newFrame("Frame", "GroupLootFrame" .. i, UIParent, "")
	_G["GroupLootFrame" .. i] = f
	f.shown = false
	f:SetSize(277, 67)
end
stub.validEvents.START_LOOT_ROLL = true

--- Blizzard's layout of the shown roll prompts inside the container, shaped as
-- retail's: stacked upward from its bottom. (Forever's spacing is unmeasured.)
function _G.GroupLootContainer_Update(self)
	log("GroupLootContainer_Update")
	local offset = 0
	for i = 1, 4 do
		local f = _G["GroupLootFrame" .. i]
		if f:IsShown() then
			f:ClearAllPoints()
			f:SetPoint("BOTTOM", self, "BOTTOM", 0, offset)
			offset = offset + 100
		end
	end
end

_G.AlertFrame = newFrame("Frame", "AlertFrame", UIParent, "")
AlertFrame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 200)
function AlertFrame:UpdateAnchors() log("AlertFrame:UpdateAnchors") end
function AlertFrame:SetBaseAnchorFrame(f) log("AlertFrame:SetBaseAnchorFrame", f); self.baseAnchor = f end
function AlertFrame:ResetBaseAnchorFrame() log("AlertFrame:ResetBaseAnchorFrame"); self.baseAnchor = nil end

-- Absent on Forever (COMPAT_FINDINGS); kept in the stub so the probe's call
-- to it is still exercised.
function _G.UIParent_ManageFramePositions()
	log("UIParent_ManageFramePositions")
	if stub.layoutReanchors then
		GroupLootContainer:ClearAllPoints()
		GroupLootContainer:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 152)
	end
end

_G.LootAlertSystem = {
	AddAlert = function(_, link, quantity) log("LootAlertSystem:AddAlert", link, quantity) end,
}
_G.C_Item = {
	GetItemInfo = function(id)
		if id == 6948 then return "Hearthstone", "|Hitem:6948|h[Hearthstone]|h" end
		return nil
	end,
}

_G.Enum = { EditModeSystem = { ActionBar = 0, CastBar = 1, Minimap = 2 } }
_G.C_EditMode = { GetLayouts = function() return {} end }
_G.EditModeManagerFrame = newFrame("Frame", "EditModeManagerFrame", UIParent, "")
EditModeManagerFrame.shown = false
EditModeManagerFrame.registeredSystemFrames = { newFrame("Frame", "MinimapCluster", UIParent, "") }
EditModeManagerFrame.AccountSettings = {}
function EditModeManagerFrame:EnterEditMode() self:Show() end
function EditModeManagerFrame:ExitEditMode() self:Hide() end
function EditModeManagerFrame:RegisterSystemFrame() end

--- hooksecurefunc(table, method, hook) or hooksecurefunc(globalName, hook).
function _G.hooksecurefunc(target, method, hook)
	if type(target) == "string" then target, method, hook = _G, target, method end
	local original = target[method]
	target[method] = function(...)
		local results = { original(...) }
		hook(...)
		return unpack(results)
	end
end

-- HookScript chains rather than replaces, as the client does.
local baseHookScript = function(self, which, fn)
	local previous = self.scripts[which]
	self.scripts[which] = function(...)
		if previous then previous(...) end
		return fn(...)
	end
end
EditModeManagerFrame.HookScript = baseHookScript

stub.callbacks = {}
_G.EventRegistry = {
	RegisterCallback = function(_, event, fn, owner)
		stub.callbacks[event] = stub.callbacks[event] or {}
		table.insert(stub.callbacks[event], fn)
	end,
	TriggerEvent = function(_, event, ...)
		for _, fn in ipairs(stub.callbacks[event] or {}) do fn(...) end
	end,
}

_G.SettingsPanel = newFrame("Frame", "SettingsPanel", nil, "")
SettingsPanel.shown = false
function _G.HideUIPanel(frame) log("HideUIPanel", frame); frame:Hide() end

--------------------------------------------------------------------------------
-- Equipped gear (Enchant Finder). Retail's shapes; NOT yet verified on Forever
-- (/dyruprobe enchants).
--------------------------------------------------------------------------------

stub.slotIds = {
	HeadSlot = 1, NeckSlot = 2, ShoulderSlot = 3, BackSlot = 15, ChestSlot = 5, WristSlot = 9,
	HandsSlot = 10, LegsSlot = 7, FeetSlot = 8, MainHandSlot = 16, SecondaryHandSlot = 17,
	RangedSlot = 18, Finger0Slot = 11, Finger1Slot = 12,
}
stub.equipped = {}      -- slot id -> { link, quality, equipLoc, classID, subclassID, icon }
stub.playerLevel = 60
stub.validEvents.PLAYER_EQUIPMENT_CHANGED = true
stub.validEvents.PLAYER_LEVEL_UP = true

--- An item link shaped as retail's, with `enchant` in the enchant field.
function stub.itemLink(id, name, enchant)
	return string.format("|cff0070dd|Hitem:%d:%s::::::::60:::::|h[%s]|h|r", id, enchant and tostring(enchant) or "", name)
end

function _G.GetInventorySlotInfo(name)
	local id = stub.slotIds[name]
	if not id then error("Invalid inventory slot in GetInventorySlotInfo", 2) end
	return id, "Interface\\PaperDoll\\" .. name
end
function _G.GetInventoryItemLink(_, id) local item = stub.equipped[id]; return item and item.link end
function _G.GetInventoryItemQuality(_, id) local item = stub.equipped[id]; return item and item.quality end
function _G.GetInventoryItemTexture(_, id) local item = stub.equipped[id]; return item and item.icon end
function _G.UnitLevel() return stub.playerLevel end

function C_Item.GetItemInfoInstant(link)
	for _, item in pairs(stub.equipped) do
		if item.link == link then
			return 0, "Armor", "Misc", item.equipLoc, item.icon or 134400, item.classID or 4, item.subclassID or 0
		end
	end
	return nil
end

function GameTooltip:SetInventoryItem(unit, id) log("GameTooltip:SetInventoryItem", unit, id) end
function GameTooltip:SetSpellByID(id) log("GameTooltip:SetSpellByID", id) end
function GameTooltip:SetItemByID(id) log("GameTooltip:SetItemByID", id) end

-- Spell and item lookups by ID. Names are "Spell <id>" / "Item <id>" unless
-- listed; items in stub.uncachedItems answer nil, as an uncached item does.
stub.spellNames = {}
stub.uncachedItems = {}
_G.C_Spell = {
	GetSpellName = function(id) return stub.spellNames[id] or ("Spell " .. id) end,
	GetSpellTexture = function(id) return 1000 + id end,
}
function C_Item.GetItemNameByID(id)
	if stub.uncachedItems[id] then return nil end
	return "Item " .. id
end
function C_Item.GetItemIconByID(id) return 2000 + id end

--------------------------------------------------------------------------------
-- The target frame and its cast bar, shaped as retail 12.x has them. NOT yet
-- verified on Forever (/dyruprobe castbar). Blizzard re-places the bar for
-- each kind of target; stub.placeTargetCastBar imitates that through the
-- bar's own ClearAllPoints / SetPoint, as Blizzard's code would.
--------------------------------------------------------------------------------

_G.TargetFrame = newFrame("Button", "TargetFrame", UIParent, "")
TargetFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 250, -4)
TargetFrame:SetSize(232, 100)
_G.TargetFrameSpellBar = newFrame("StatusBar", "TargetFrameSpellBar", TargetFrame, "")
TargetFrame.spellbar = TargetFrameSpellBar
TargetFrameSpellBar:SetSize(150, 10)
TargetFrameSpellBar:SetPoint("TOPLEFT", TargetFrame, "BOTTOMLEFT", 25, 7)
TargetFrameSpellBar.shown = false

stub.castBarOffsets = { enemy = 7, friendly = -20, player = -42 }
function stub.placeTargetCastBar(kind)
	local bar = TargetFrameSpellBar
	bar:ClearAllPoints()
	bar:SetPoint("TOPLEFT", TargetFrame, "BOTTOMLEFT", 25, stub.castBarOffsets[kind] or 7)
	bar:Show()
end
_G.UnitExists = function() return true end
_G.UnitIsPlayer = function() return false end
_G.UnitCanAttack = function() return true end
_G.UnitIsFriend = function() return false end
-- The player's helpful auras. While stub.aurasSecret is set the stub behaves as
-- the documentation describes restriction: the by-ID and by-name lookups return
-- nothing, and the list holds secret values. Instance IDs stay readable. None
-- of that is measured on Forever; /dyruprobe buffs is what measures it.
stub.auras = {}
stub.aurasSecret = false
stub.secretValues["secret-aura"] = true
local function findAura(test)
	if stub.aurasSecret then return nil end
	for _, aura in ipairs(stub.auras) do if test(aura) then return aura end end
	return nil
end
_G.C_UnitAuras = {
	GetAuraDataByIndex = function(_, i)
		local aura = stub.auras[i]
		if aura and stub.aurasSecret then return "secret-aura" end
		return aura
	end,
	GetPlayerAuraBySpellID = function(id) return findAura(function(a) return a.spellId == id end) end,
	GetAuraDataBySpellName = function(_, name) return findAura(function(a) return a.name == name end) end,
	GetAuraDataByAuraInstanceID = function(_, id)
		return findAura(function(a) return a.auraInstanceID == id end)
	end,
	GetUnitAuraInstanceIDs = function()
		local ids = {}
		for i, aura in ipairs(stub.auras) do ids[i] = aura.auraInstanceID end
		return ids
	end,
}
_G.C_Secrets = { ShouldAurasBeSecret = function() return stub.aurasSecret end }

--------------------------------------------------------------------------------
-- Class and Group Finder roles (SPEC F-4). Shapes from Blizzard's own source
-- for 1.60.1: GetRoles returns a table, SetRoles takes one and returns success.
--------------------------------------------------------------------------------
stub.class = "PALADIN"
function _G.UnitClass() return "Class", stub.class, 2 end
stub.validEvents.UNIT_AURA = true
stub.validEvents.PLAYER_LEAVING_WORLD = true
stub.lfgRoles = { tank = false, healer = false, dps = true }
stub.lfgRolesRefused = false
_G.C_LFGListRoles = {
	GetRoles = function()
		local r = stub.lfgRoles
		return { tank = r.tank, healer = r.healer, dps = r.dps }
	end,
	GetSavedRoles = function() return _G.C_LFGListRoles.GetRoles() end,
	SetRoles = function(roles)
		log("SetRoles", roles)
		if stub.lfgRolesRefused then return false end
		stub.lfgRoles = { tank = roles.tank, healer = roles.healer, dps = roles.dps }
		return true
	end,
}
-- The finder window. As measured in game (29 Dec 2026), its boxes do NOT follow
-- an addon's SetRoles; LoadSoloRoles copies the real roles into them.
local function roleBox()
	local checked = false
	return { CheckButton = {
		GetChecked = function() return checked end,
		SetChecked = function(_, value) checked = value and true or false end,
	} }
end
_G.LFGListingFrame = {
	SoloRoleButtons = { Tank = roleBox(), Healer = roleBox(), DPS = roleBox() },
	LoadSoloRoles = function(self)
		local roles, boxes = _G.C_LFGListRoles.GetRoles(), self.SoloRoleButtons
		boxes.Tank.CheckButton:SetChecked(roles.tank)
		boxes.Healer.CheckButton:SetChecked(roles.healer)
		boxes.DPS.CheckButton:SetChecked(roles.dps)
	end,
}
function stub.roleBoxes()
	local b = _G.LFGListingFrame.SoloRoleButtons
	return (b.Tank.CheckButton:GetChecked() and "T" or "-") .. (b.Healer.CheckButton:GetChecked() and "H" or "-")
		.. (b.DPS.CheckButton:GetChecked() and "D" or "-")
end

return stub
