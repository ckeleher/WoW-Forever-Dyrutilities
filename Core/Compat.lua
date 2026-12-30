-- Core/Compat.lua
--
-- The only file in this addon permitted to:
--   * call an API whose existence or shape on WoW Forever is not certain,
--   * touch a Blizzard-owned frame or global.
--
-- Everything else goes through the accessors below. FEATURE-PROBE, NEVER
-- VERSION-CHECK: every call here is guarded, so a missing API degrades to "not
-- available" instead of a load error. What each guard assumes is listed in
-- Documents/COMPAT_FINDINGS.md, and Probe/Dyrutilities_Probe measures it.
--
-- Forever is Mainline-family code (12.1.x) with Midnight's secret values
-- active. Do not carry over Classic-client knowledge from the sibling addons.

local ADDON, ns = ...

local Compat = {}
ns.Compat = Compat

local _G = _G
local pcall, type, tonumber = pcall, type, tonumber

--------------------------------------------------------------------------------
-- Build identification (informational; never used to gate a feature)
--------------------------------------------------------------------------------

local version, build, buildDate, tocVersion = GetBuildInfo()

Compat.gameVersion = version
Compat.gameBuild = build
Compat.buildDate = buildDate
Compat.tocVersion = tonumber(tocVersion) or 0

--------------------------------------------------------------------------------
-- Events
--
-- Modern clients throw on RegisterEvent for an unknown event. Never register
-- one without knowing it exists.
--------------------------------------------------------------------------------

local probeFrame = CreateFrame("Frame")
local eventValidCache = {}

function Compat.HasEvent(event)
	local cached = eventValidCache[event]
	if cached ~= nil then return cached end

	local valid
	if _G.C_EventUtils and _G.C_EventUtils.IsEventValid then
		local ok, result = pcall(_G.C_EventUtils.IsEventValid, event)
		if ok then valid = result and true or false end
	end
	if valid == nil then
		local ok = pcall(probeFrame.RegisterEvent, probeFrame, event)
		if ok then pcall(probeFrame.UnregisterEvent, probeFrame, event) end
		valid = ok and true or false
	end

	eventValidCache[event] = valid
	return valid
end

--- Register an event, skipping ones this client does not have.
-- @return boolean whether the registration happened
function Compat.RegisterEvent(frame, event)
	if not Compat.HasEvent(event) then return false end
	local ok = pcall(frame.RegisterEvent, frame, event)
	return ok and true or false
end

--------------------------------------------------------------------------------
-- Addon metadata
--------------------------------------------------------------------------------

function Compat.GetAddOnMetadata(name, field)
	if _G.C_AddOns and _G.C_AddOns.GetAddOnMetadata then
		local ok, value = pcall(_G.C_AddOns.GetAddOnMetadata, name, field)
		if ok then return value end
	end
	if _G.GetAddOnMetadata then
		local ok, value = pcall(_G.GetAddOnMetadata, name, field)
		if ok then return value end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Combat and secrets
--------------------------------------------------------------------------------

function Compat.InCombatLockdown()
	if _G.InCombatLockdown then
		local ok, locked = pcall(_G.InCombatLockdown)
		if ok then return locked and true or false end
	end
	return false
end

Compat.hasSecretValues = type(_G.issecretvalue) == "function"

--- Is `value` a Midnight-style secret? Always false where the API is absent.
-- No caller yet: this exists so the first feature that reads unit or combat
-- data has one place to ask.
function Compat.IsSecret(value)
	if not Compat.hasSecretValues then return false end
	local ok, secret = pcall(_G.issecretvalue, value)
	return ok and secret and true or false
end

--------------------------------------------------------------------------------
-- Reload
--------------------------------------------------------------------------------

function Compat.ReloadUI()
	local reload = _G.ReloadUI or (_G.C_UI and _G.C_UI.Reload)
	if not reload then return false end
	return (pcall(reload))
end

--------------------------------------------------------------------------------
-- Escape-to-close
--------------------------------------------------------------------------------

--- Let Escape close a named frame, the way Blizzard's own panels close.
function Compat.AddSpecialFrame(frameName)
	local list = _G.UISpecialFrames
	if type(list) ~= "table" or type(frameName) ~= "string" then return false end
	for _, existing in ipairs(list) do
		if existing == frameName then return true end
	end
	list[#list + 1] = frameName
	return true
end

--------------------------------------------------------------------------------
-- Blizzard Options panel (SPEC D-5: a stub entry that opens our window)
--------------------------------------------------------------------------------

Compat.hasSettingsCanvas = (_G.Settings
	and type(_G.Settings.RegisterCanvasLayoutCategory) == "function"
	and type(_G.Settings.RegisterAddOnCategory) == "function") and true or false

Compat.hasLegacyInterfaceOptions = type(_G.InterfaceOptions_AddCategory) == "function"

--- Register `frame` as a page under Options › AddOns.
-- @return string|nil which route worked: "settings", "legacy" or nil
function Compat.RegisterOptionsPage(frame, title)
	if Compat.hasSettingsCanvas then
		local ok, category = pcall(_G.Settings.RegisterCanvasLayoutCategory, frame, title)
		if ok and category then
			local added = pcall(_G.Settings.RegisterAddOnCategory, category)
			if added then
				Compat.optionsCategory = category
				return "settings"
			end
		end
	end
	if Compat.hasLegacyInterfaceOptions then
		frame.name = title
		if pcall(_G.InterfaceOptions_AddCategory, frame) then
			return "legacy"
		end
	end
	return nil
end

--- Close Blizzard's Options window if it is open.
function Compat.HideOptionsPanel()
	local panel = _G.SettingsPanel or _G.InterfaceOptionsFrame
	if not panel or not panel.IsShown then return false end
	local okShown, shown = pcall(panel.IsShown, panel)
	if not okShown or not shown then return false end
	if _G.HideUIPanel and pcall(_G.HideUIPanel, panel) then return true end
	return (pcall(panel.Hide, panel))
end

--------------------------------------------------------------------------------
-- Edit Mode (COMPAT_FINDINGS "Edit Mode")
--
-- There is no addon-facing way to register with Edit Mode. What IS verified:
-- the EventRegistry callbacks EditMode.Enter / EditMode.Exit fire, and our own
-- frames at FULLSCREEN_DIALOG strata show over it. Features show their own
-- handles while it is open.
--------------------------------------------------------------------------------

Compat.hasEditModeCallbacks = (type(_G.EventRegistry) == "table"
	and type(_G.EventRegistry.RegisterCallback) == "function") and true or false

local editModeListeners = {}
local editModeRegistered = false

local function fireEditMode(entering)
	for key, listener in pairs(editModeListeners) do
		local fn = entering and listener.enter or listener.exit
		if fn then ns.Errors:Safe("editmode:" .. key, fn) end
	end
end

--- Call `onEnter` / `onExit` when Edit Mode opens and closes. One registration
-- with the client serves every listener; `key` replaces an earlier listener.
-- @return boolean whether Edit Mode notifications are available at all
function Compat.OnEditMode(key, onEnter, onExit)
	if not Compat.hasEditModeCallbacks then return false end
	editModeListeners[key] = { enter = onEnter, exit = onExit }
	if not editModeRegistered then
		local okEnter = pcall(_G.EventRegistry.RegisterCallback, _G.EventRegistry, "EditMode.Enter",
			function() fireEditMode(true) end, "Dyrutilities")
		local okExit = pcall(_G.EventRegistry.RegisterCallback, _G.EventRegistry, "EditMode.Exit",
			function() fireEditMode(false) end, "Dyrutilities")
		editModeRegistered = okEnter and okExit
	end
	return editModeRegistered
end

function Compat.IsEditModeActive()
	local manager = _G.EditModeManagerFrame
	if type(manager) ~= "table" or type(manager.IsShown) ~= "function" then return false end
	local ok, shown = pcall(manager.IsShown, manager)
	return ok and shown and true or false
end

--- Anchor one of OUR frames below Edit Mode's window. Reads Blizzard's frame
-- only as an anchor target, which changes nothing on it.
-- @return boolean whether the manager window was there to anchor to
function Compat.AnchorBelowEditMode(frame, yOffset)
	local manager = _G.EditModeManagerFrame
	frame:ClearAllPoints()
	if type(manager) == "table" then
		local ok = pcall(frame.SetPoint, frame, "TOPLEFT", manager, "BOTTOMLEFT", 0, yOffset or -6)
		if ok then return true end
	end
	frame:SetPoint("TOP", _G.UIParent, "TOP", 0, -120)
	return false
end

--------------------------------------------------------------------------------
-- Alerts (toasts) (COMPAT_FINDINGS "Loot roll and alert frames")
--
-- Verified 26 Nov 2026: AlertFrame:SetBaseAnchorFrame(ourFrame) makes every
-- toast anchor to our frame, and ResetBaseAnchorFrame() undoes it exactly.
-- Blizzard's AlertFrame itself is never moved.
--------------------------------------------------------------------------------

Compat.hasAlertBaseAnchor = (type(_G.AlertFrame) == "table"
	and type(_G.AlertFrame.SetBaseAnchorFrame) == "function"
	and type(_G.AlertFrame.ResetBaseAnchorFrame) == "function") and true or false

function Compat.SetAlertBaseAnchor(frame)
	if not Compat.hasAlertBaseAnchor then return false end
	return (pcall(_G.AlertFrame.SetBaseAnchorFrame, _G.AlertFrame, frame))
end

function Compat.ResetAlertBaseAnchor()
	if not Compat.hasAlertBaseAnchor then return false end
	return (pcall(_G.AlertFrame.ResetBaseAnchorFrame, _G.AlertFrame))
end

--- Put one of OUR frames exactly where Blizzard's AlertFrame is, so a toast
-- anchored to it lands where it would by default.
function Compat.AnchorAtAlertFrame(frame)
	frame:ClearAllPoints()
	local alert = _G.AlertFrame
	if type(alert) == "table" and pcall(frame.SetPoint, frame, "BOTTOM", alert, "BOTTOM", 0, 0) then
		return true
	end
	-- Blizzard's measured default (COMPAT_FINDINGS): BOTTOM of UIParent, (0, 128).
	frame:SetPoint("BOTTOM", _G.UIParent, "BOTTOM", 0, 128)
	return false
end

--- Show a sample "you won" toast, so the player can see where toasts land.
function Compat.PreviewLootToast()
	local system = _G.LootAlertSystem
	if type(system) ~= "table" or type(system.AddAlert) ~= "function" then return false end
	local getter = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
	if not getter then return false end
	local okInfo, _, link = pcall(getter, 6948) -- Hearthstone: almost always cached
	if not okInfo or not link then return false end
	return (pcall(system.AddAlert, system, link, 1))
end

--------------------------------------------------------------------------------
-- Loot roll prompts (COMPAT_FINDINGS "Loot roll and alert frames")
--
-- GroupLootContainer is a managed frame: the bottom stack re-anchors it on
-- every relayout (measured 26 Nov 2026), so moving it does not stick, and we
-- never touch it or the stack. Instead (SPEC F-1.8) the roll prompts inside
-- it, GroupLootFrame1-4, are re-anchored to OUR frame each time Blizzard lays
-- them out (a post-hook on GroupLootContainer_Update), and whenever one shows.
-- Nothing anchors to the container, so this disturbs no other frame. The
-- container keeps its slot in the stack while a roll is up.
--
-- hooksecurefunc cannot be undone, so the hooks stay and check `rollAnchor`:
-- with none set they do nothing, and Blizzard's next layout wins.
--
-- Blizzard's loot roll code is present when this file loads (measured
-- 26 Nov 2026, `/dyruprobe lootframes timing`). As a guard against that
-- changing in a patch, presence is still checked
-- when asked, never cached as false, and an anchor set before the code
-- exists is kept and hooked up as soon as it appears (ADDON_LOADED or
-- PLAYER_ENTERING_WORLD).
--------------------------------------------------------------------------------

local ROLL_FRAME_COUNT = 4
local ROLL_SPACING = 4      -- Claude default between stacked prompts; Blizzard's is unmeasured
local ROLL_HEIGHT = 67      -- measured prompt height, used if GetHeight fails

local function rollApiPresent()
	return (type(_G.GroupLootContainer_Update) == "function"
		and type(_G.GroupLootContainer) == "table"
		and type(_G.GroupLootFrame1) == "table") and true or false
end

--- Whether an anchor can be accepted at all, now or once the loot code loads.
Compat.hasLootRollHook = type(_G.hooksecurefunc) == "function"

--- Whether Blizzard's roll prompts are there to follow an anchor right now.
-- Only ever turns true; a false answer is re-checked on the next call.
Compat.hasLootRollAnchor = Compat.hasLootRollHook and rollApiPresent()

function Compat.LootRollAnchorAvailable()
	if not Compat.hasLootRollAnchor and Compat.hasLootRollHook and rollApiPresent() then
		Compat.hasLootRollAnchor = true
	end
	return Compat.hasLootRollAnchor
end

local rollAnchor = nil
local rollHooked = false
local rollWaiter = nil

--- The shown roll prompts, in Blizzard's order where it exposes one.
local function shownRollFrames()
	local list, seen = {}, {}
	local ordered = _G.GroupLootContainer and _G.GroupLootContainer.rollFrames
	if type(ordered) == "table" then
		for i = 1, ROLL_FRAME_COUNT * 2 do
			local frame = ordered[i]
			if type(frame) == "table" and not seen[frame] then
				seen[frame] = true
				local ok, shown = pcall(frame.IsShown, frame)
				if ok and shown then list[#list + 1] = frame end
			end
		end
	end
	for i = 1, ROLL_FRAME_COUNT do
		local frame = _G["GroupLootFrame" .. i]
		if type(frame) == "table" and not seen[frame] then
			seen[frame] = true
			local ok, shown = pcall(frame.IsShown, frame)
			if ok and shown then list[#list + 1] = frame end
		end
	end
	return list
end

--- Stack the shown prompts upward from the bottom of our anchor.
local function placeRollFrames()
	local anchor = rollAnchor
	if not anchor then return end
	local offset = 0
	for _, frame in ipairs(shownRollFrames()) do
		pcall(frame.ClearAllPoints, frame)
		pcall(frame.SetPoint, frame, "BOTTOM", anchor, "BOTTOM", 0, offset)
		local ok, height = pcall(frame.GetHeight, frame)
		if not ok or type(height) ~= "number" or height <= 0 then height = ROLL_HEIGHT end
		offset = offset + height + ROLL_SPACING
	end
end

local function hookRolls()
	if rollHooked then return true end
	local ok = pcall(_G.hooksecurefunc, "GroupLootContainer_Update", function()
		if rollAnchor then ns.Errors:Safe("lootroll:update", placeRollFrames) end
	end)
	if not ok then return false end
	for i = 1, ROLL_FRAME_COUNT do
		local frame = _G["GroupLootFrame" .. i]
		if type(frame) == "table" and type(frame.HookScript) == "function" then
			pcall(frame.HookScript, frame, "OnShow", function()
				if rollAnchor then ns.Errors:Safe("lootroll:show", placeRollFrames) end
			end)
		end
	end
	rollHooked = true
	return true
end

--- Hook up as soon as Blizzard's loot roll code exists.
local function tryHookRolls()
	if rollHooked then return true end
	if not Compat.LootRollAnchorAvailable() or not hookRolls() then return false end
	if rollWaiter then rollWaiter:UnregisterAllEvents() end
	return true
end

local function waitForRolls()
	if rollWaiter then return end
	rollWaiter = CreateFrame("Frame")
	Compat.RegisterEvent(rollWaiter, "ADDON_LOADED")
	Compat.RegisterEvent(rollWaiter, "PLAYER_ENTERING_WORLD")
	rollWaiter:SetScript("OnEvent", function()
		if rollAnchor and not rollHooked and tryHookRolls() then
			ns.Errors:Safe("lootroll:wait", placeRollFrames)
		end
	end)
end

--- Make the roll prompts follow one of OUR frames. Applies at once to any
-- prompt already showing. If Blizzard's loot roll code hasn't loaded yet, the
-- anchor is kept and applied when it does.
-- @return boolean whether the anchor was accepted
function Compat.SetLootRollAnchor(frame)
	if not Compat.hasLootRollHook then return false end
	rollAnchor = frame
	if tryHookRolls() then placeRollFrames() else waitForRolls() end
	return true
end

--- Whether a set anchor is actually hooked up yet (for status display).
function Compat.IsLootRollAnchorActive()
	return rollAnchor ~= nil and rollHooked
end

--- Stop following. Prompts already showing stay put until Blizzard next lays
-- them out (the next roll added or removed); with none showing, which is the
-- usual case, the next roll appears in Blizzard's place.
function Compat.ResetLootRollAnchor()
	rollAnchor = nil
	return Compat.hasLootRollHook
end

--- Put one of OUR frames where the roll prompts appear by default: the roll
-- container's slot at the top of the bottom stack (measured: TOP of
-- BottomManagedFrameContainer). The stack's own position moves with what it
-- holds, so this is approximate.
function Compat.AnchorAtLootRollDefault(frame)
	frame:ClearAllPoints()
	local stack = _G.GroupLootContainer and _G.GroupLootContainer.layoutParent
		or _G.BottomManagedFrameContainer
	if type(stack) == "table" and pcall(frame.SetPoint, frame, "TOP", stack, "TOP", 0, 0) then
		return true
	end
	frame:SetPoint("BOTTOM", _G.UIParent, "BOTTOM", 0, 200)
	return false
end

--------------------------------------------------------------------------------
-- Target cast bar (SPEC F-3, Target Cast Bar)
--
-- Partly measured on Forever (COMPAT_FINDINGS, "Target cast bar"): the bar is
-- TargetFrameSpellBar, it inherits TargetFrame's scale, and something shifts
-- its offsets WITHOUT calling SetPoint. The rest is assumed from retail 12.x;
-- `/dyruprobe castbar` (survey, `watch`, `move`, `compare`) measures it.
--
-- We never wrap Blizzard's placement code. Post-hooks on the bar's OWN setters
-- (CAST_BAR_HOOKS) see each change, whoever makes it, and put ours back on
-- top. As a backstop for a setter we don't know of, the position is checked
-- again each time the bar shows. Blizzard's latest values are remembered, so
-- stopping can hand them back. Hooks can't be removed: with no layout set they
-- only remember.
--------------------------------------------------------------------------------

local castBarLayout = nil     -- { anchor = frame|nil, scale = number|nil, width = number|nil }
local castBarHooked = false
local castBarPlacing = false  -- true while WE call the bar's setters
local castBarPending = false  -- a change waiting for combat to end (only if the bar is protected)
local castBarWaiter = nil
local blizzard = { points = nil, scale = nil, width = nil }

local function findCastBar()
	local bar = _G.TargetFrameSpellBar
	if type(bar) ~= "table" and type(_G.TargetFrame) == "table" then bar = _G.TargetFrame.spellbar end
	if type(bar) == "table" and type(bar.SetPoint) == "function" and type(bar.SetScale) == "function" then
		return bar
	end
	return nil
end

function Compat.TargetCastBarAvailable()
	return type(_G.hooksecurefunc) == "function" and findCastBar() ~= nil
end
Compat.hasTargetCastBar = Compat.TargetCastBarAvailable()

local function plainNumber(value)
	return type(value) == "number" and not Compat.IsSecret(value) and value or nil
end

local function readBarPoints(bar)
	local points = {}
	local okN, n = pcall(bar.GetNumPoints, bar)
	if not okN or not plainNumber(n) then return points end
	for i = 1, n do
		local ok, point, relativeTo, relativePoint, x, y = pcall(bar.GetPoint, bar, i)
		if ok and point then points[#points + 1] = { point, relativeTo, relativePoint, x, y } end
	end
	return points
end

-- Remember the bar's points as Blizzard's, leaving out ours: a SetPoint without
-- a ClearAllPoints first leaves our CENTER in place beside Blizzard's point.
local function rememberPoints(bar)
	local ours = castBarLayout and castBarLayout.anchor
	local points = {}
	for _, p in ipairs(readBarPoints(bar)) do
		if not ours or p[2] ~= ours then points[#points + 1] = p end
	end
	if #points > 0 then blizzard.points = points end
	return #points > 0
end

-- Blizzard shifted the offsets of whatever points the bar has. If those are
-- ours, make the same shift to the remembered ones instead.
local function rememberOffset(bar, x, y, relative)
	if rememberPoints(bar) or not blizzard.points then return end
	x, y = plainNumber(x), plainNumber(y)
	if not (x and y) then return end
	for _, p in ipairs(blizzard.points) do
		local px, py = plainNumber(p[4]) or 0, plainNumber(p[5]) or 0
		p[4], p[5] = relative and px + x or x, relative and py + y or y
	end
end

local function rememberBlizzard(bar)
	rememberPoints(bar)
	if not blizzard.scale then
		local ok, scale = pcall(bar.GetScale, bar)
		blizzard.scale = ok and plainNumber(scale) or nil
	end
	if not blizzard.width then
		local ok, width = pcall(bar.GetWidth, bar)
		blizzard.width = ok and plainNumber(width) or nil
	end
end

local function blockedByCombat(bar)
	if not Compat.InCombatLockdown() then return false end
	local ok, protected = pcall(bar.IsProtected, bar)
	return ok and protected and true or false
end

local function applyCastBar()
	local bar = findCastBar()
	local layout = castBarLayout
	if not bar or not layout then return end
	if blockedByCombat(bar) then castBarPending = true return end
	castBarPlacing = true
	if layout.anchor then
		pcall(bar.ClearAllPoints, bar)
		pcall(bar.SetPoint, bar, "CENTER", layout.anchor, "CENTER", 0, 0)
	end
	if layout.scale then pcall(bar.SetScale, bar, layout.scale) end
	if layout.width then pcall(bar.SetWidth, bar, layout.width) end
	castBarPlacing = false
end

local function onBarChanged(what, bar, a, b)
	if castBarPlacing then return end
	if what == "point" then
		rememberPoints(bar)
		if castBarLayout and castBarLayout.anchor then applyCastBar() end
	elseif what == "offset" or what == "adjust" or what == "clearoffset" then
		if what == "clearoffset" then a, b = 0, 0 end
		rememberOffset(bar, a, b, what == "adjust")
		if castBarLayout and castBarLayout.anchor then applyCastBar() end
	elseif what == "scale" then
		blizzard.scale = plainNumber(a) or blizzard.scale
		if castBarLayout and castBarLayout.scale then applyCastBar() end
	elseif what == "width" then
		blizzard.width = plainNumber(a) or blizzard.width
		if castBarLayout and castBarLayout.width then applyCastBar() end
	elseif what == "size" then
		blizzard.width = plainNumber(a) or blizzard.width
		if castBarLayout and castBarLayout.width then applyCastBar() end
	end
end

local CAST_BAR_HOOKS = {
	SetPoint = "point", SetAllPoints = "point", SetParent = "point",
	SetPointsOffset = "offset", AdjustPointsOffset = "adjust", ClearPointsOffset = "clearoffset",
	SetScale = "scale", SetWidth = "width", SetSize = "size",
}

-- Whether the bar has exactly our point: CENTER on our anchor, no offset.
local function onOurAnchor(bar, anchor)
	local points = readBarPoints(bar)
	local p = points[1]
	return #points == 1 and p[1] == "CENTER" and p[2] == anchor and p[3] == "CENTER"
		and math.abs(plainNumber(p[4]) or 0) < 0.01 and math.abs(plainNumber(p[5]) or 0) < 0.01
end

local function onBarShown(bar)
	local anchor = castBarLayout and castBarLayout.anchor
	if anchor and not onOurAnchor(bar, anchor) then applyCastBar() end
end

local function hookCastBar()
	if castBarHooked then return true end
	local bar = findCastBar()
	if not bar or type(_G.hooksecurefunc) ~= "function" then return false end
	rememberBlizzard(bar)
	for method, what in pairs(CAST_BAR_HOOKS) do
		if type(bar[method]) == "function" then
			pcall(_G.hooksecurefunc, bar, method, function(self, a, b)
				ns.Errors:Safe("castbar:" .. method, onBarChanged, what, self, a, b)
			end)
		end
	end
	pcall(bar.HookScript, bar, "OnShow", function(self) ns.Errors:Safe("castbar:show", onBarShown, self) end)
	castBarWaiter = CreateFrame("Frame")
	Compat.RegisterEvent(castBarWaiter, "PLAYER_REGEN_ENABLED")
	castBarWaiter:SetScript("OnEvent", function()
		if castBarPending then
			castBarPending = false
			ns.Errors:Safe("castbar:regen", applyCastBar)
		end
	end)
	castBarHooked = true
	return true
end

--- Hold the target's cast bar to a layout: CENTER on one of OUR frames
-- (anchor), and/or a scale, and/or a width. A nil field leaves that part to
-- Blizzard. Applies at once, and again after every change Blizzard makes.
-- @return boolean whether the bar was there to hold
function Compat.SetTargetCastBarLayout(layout)
	if not hookCastBar() then return false end
	local previous = castBarLayout
	castBarLayout = layout
	-- Anything this layout no longer holds goes back to Blizzard's value.
	if previous then
		local bar = findCastBar()
		castBarPlacing = true
		if previous.anchor and not layout.anchor and blizzard.points then
			pcall(bar.ClearAllPoints, bar)
			for _, p in ipairs(blizzard.points) do pcall(bar.SetPoint, bar, p[1], p[2], p[3], p[4], p[5]) end
		end
		if previous.scale and not layout.scale and blizzard.scale then pcall(bar.SetScale, bar, blizzard.scale) end
		if previous.width and not layout.width and blizzard.width then pcall(bar.SetWidth, bar, blizzard.width) end
		castBarPlacing = false
	end
	applyCastBar()
	return true
end

--- Give the bar back to Blizzard: its last position, scale and width. Its
-- next placement (a new target, an aura change) then stands.
function Compat.ResetTargetCastBar()
	if not castBarLayout then return true end
	local ok = Compat.SetTargetCastBarLayout({})
	castBarLayout = nil
	return ok
end

--- Whether a layout is being held (for status display and tests).
function Compat.IsTargetCastBarHeld()
	return castBarLayout ~= nil and castBarHooked
end

--- Blizzard's own size and scale for the bar, as last seen (nil if unread).
function Compat.GetTargetCastBarDefaults()
	local bar = findCastBar()
	if bar and not castBarHooked then rememberBlizzard(bar) end
	local height
	if bar then
		local ok, h = pcall(bar.GetHeight, bar)
		height = ok and plainNumber(h) or nil
	end
	return blizzard.width, height, blizzard.scale
end

--- The scale the bar inherits from its parent, relative to UIParent: Edit
-- Mode's Frame Size for the target frame. 1 if it can't be read.
function Compat.GetTargetCastBarParentScale()
	local bar = findCastBar()
	if not bar then return 1 end
	local ok, scale = pcall(function() return bar:GetParent():GetEffectiveScale() end)
	scale = ok and plainNumber(scale)
	local uiScale = plainNumber(_G.UIParent:GetEffectiveScale())
	if not scale or not uiScale or scale <= 0 or uiScale <= 0 then return 1 end
	return scale / uiScale
end

--- Put one of OUR frames where Blizzard last put the bar's centre, or under
-- the target frame if that can't be read.
function Compat.AnchorAtTargetCastBar(frame)
	frame:ClearAllPoints()
	local bar = findCastBar()
	if bar and not (castBarLayout and castBarLayout.anchor) then
		local ok, cx, cy = pcall(bar.GetCenter, bar)
		local ux, uy = _G.UIParent:GetCenter()
		cx, cy = ok and plainNumber(cx), ok and plainNumber(cy)
		local okS, scale = pcall(bar.GetEffectiveScale, bar)
		local uiScale = _G.UIParent:GetEffectiveScale()
		scale = okS and plainNumber(scale) or uiScale
		if cx and cy and ux and uy and (cx ~= 0 or cy ~= 0) then
			-- GetCenter is in the bar's own scaled units; convert to UIParent's.
			local factor = scale / uiScale
			frame:SetPoint("CENTER", _G.UIParent, "CENTER", cx * factor - ux, cy * factor - uy)
			return true
		end
	end
	local target = _G.TargetFrame
	if type(target) == "table" and pcall(frame.SetPoint, frame, "TOP", target, "BOTTOM", 0, -10) then
		return true
	end
	frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, -150)
	return false
end

--------------------------------------------------------------------------------
-- Equipped gear (SPEC F-2, Enchant Finder)
--
-- UNVERIFIED on Forever: `/dyruprobe enchants` measures every call here. Each
-- read is checked for secrecy, and a secret is reported as such rather than
-- used: the player's own health is secret even out of combat (COMPAT_FINDINGS),
-- so nothing about unit or item data is assumed readable.
--------------------------------------------------------------------------------

-- Retail's slot numbers, used only if GetInventorySlotInfo is missing.
local FALLBACK_SLOT_IDS = {
	HeadSlot = 1, ShoulderSlot = 3, BackSlot = 15, ChestSlot = 5, WristSlot = 9,
	HandsSlot = 10, LegsSlot = 7, FeetSlot = 8, MainHandSlot = 16, SecondaryHandSlot = 17,
	RangedSlot = 18,
}

--- The inventory slot number for a slot name such as "WristSlot", or nil if
-- this client has no such slot.
function Compat.GetInventorySlotId(slotName)
	if type(_G.GetInventorySlotInfo) == "function" then
		-- Trusted when present: an error or a non-number means no such slot
		-- (retail removed the ranged slot; whether Forever has it is unmeasured).
		local ok, id = pcall(_G.GetInventorySlotInfo, slotName)
		if ok and type(id) == "number" and not Compat.IsSecret(id) then return id end
		return nil
	end
	return FALLBACK_SLOT_IDS[slotName]
end

--- The player's level, or nil if it cannot be read (absent or secret).
function Compat.GetPlayerLevel()
	if type(_G.UnitLevel) ~= "function" then return nil end
	local ok, level = pcall(_G.UnitLevel, "player")
	if not ok or Compat.IsSecret(level) or type(level) ~= "number" then return nil end
	return level
end

--- The enchant ID in an item link's enchant field: 0 when there is none, nil
-- when the link is not an item link.
function Compat.ParseEnchantId(link)
	if type(link) ~= "string" then return nil end
	local fields = link:match("item:([%-%d:]*)")
	if not fields then return nil end
	local _, enchant = fields:match("^(%-?%d*):(%-?%d*)")
	return tonumber(enchant) or 0
end

local function instantInfo(link)
	local getter = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
	if type(getter) ~= "function" then return nil end
	local ok, _, _, _, equipLoc, icon, classID, subclassID = pcall(getter, link)
	if not ok then return nil end
	if Compat.IsSecret(equipLoc) or Compat.IsSecret(classID) or Compat.IsSecret(subclassID) then
		return nil
	end
	return equipLoc, icon, classID, subclassID
end

--- What is equipped in `slotId`.
-- @return nil when the slot is empty; otherwise a table:
--   secret = true          the link could not be read (nothing else is set)
--   link, enchantId        enchantId 0 = no permanent enchant
--   quality                Enum.ItemQuality number, or nil if unreadable
--   equipLoc, classID, subclassID, icon   nil where unreadable
function Compat.GetEquippedItem(slotId)
	if type(_G.GetInventoryItemLink) ~= "function" then return nil end
	local ok, link = pcall(_G.GetInventoryItemLink, "player", slotId)
	if not ok then return nil end
	if Compat.IsSecret(link) then return { secret = true } end
	if type(link) ~= "string" then return nil end

	local item = { link = link, enchantId = Compat.ParseEnchantId(link) or 0 }

	if type(_G.GetInventoryItemQuality) == "function" then
		local okQ, quality = pcall(_G.GetInventoryItemQuality, "player", slotId)
		if okQ and type(quality) == "number" and not Compat.IsSecret(quality) then
			item.quality = quality
		end
	end

	item.equipLoc, item.icon, item.classID, item.subclassID = instantInfo(link)

	if not item.icon and type(_G.GetInventoryItemTexture) == "function" then
		local okT, icon = pcall(_G.GetInventoryItemTexture, "player", slotId)
		if okT and not Compat.IsSecret(icon) then item.icon = icon end
	end
	return item
end

--- Show Blizzard's tooltip for an equipped item over one of OUR frames.
function Compat.ShowInventoryTooltip(owner, slotId)
	local tip = _G.GameTooltip
	if type(tip) ~= "table" or type(tip.SetInventoryItem) ~= "function" then return false end
	pcall(tip.SetOwner, tip, owner, "ANCHOR_RIGHT")
	local ok = pcall(tip.SetInventoryItem, tip, "player", slotId)
	if ok then pcall(tip.Show, tip) end
	return ok
end

--------------------------------------------------------------------------------
-- Spells and items by ID (SPEC F-2.17: enchant names and text come from the
-- client). UNVERIFIED on Forever: `/dyruprobe enchants` resolves a sample of
-- the IDs. Every getter returns nil rather than a secret or an error; items
-- the client hasn't cached yet return nil too, and callers fall back.
--------------------------------------------------------------------------------

local function firstReadable(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, value = pcall(fn, ...)
	if not ok or value == nil or Compat.IsSecret(value) then return nil end
	return value
end

function Compat.GetSpellName(spellId)
	local spellApi = _G.C_Spell
	if spellApi and spellApi.GetSpellName then return firstReadable(spellApi.GetSpellName, spellId) end
	return firstReadable(_G.GetSpellInfo, spellId)
end

function Compat.GetSpellIcon(spellId)
	local spellApi = _G.C_Spell
	if spellApi and spellApi.GetSpellTexture then return firstReadable(spellApi.GetSpellTexture, spellId) end
	return firstReadable(_G.GetSpellTexture, spellId)
end

function Compat.GetItemName(itemId)
	local itemApi = _G.C_Item
	if itemApi and itemApi.GetItemNameByID then
		local name = firstReadable(itemApi.GetItemNameByID, itemId)
		if name then return name end
	end
	local getter = (itemApi and itemApi.GetItemInfo) or _G.GetItemInfo
	return firstReadable(getter, itemId)
end

function Compat.GetItemIcon(itemId)
	local itemApi = _G.C_Item
	if itemApi and itemApi.GetItemIconByID then
		local icon = firstReadable(itemApi.GetItemIconByID, itemId)
		if icon then return icon end
	end
	local getter = (itemApi and itemApi.GetItemInfoInstant) or _G.GetItemInfoInstant
	if type(getter) ~= "function" then return nil end
	local ok, _, _, _, _, icon = pcall(getter, itemId)
	if ok and icon and not Compat.IsSecret(icon) then return icon end
	return nil
end

--- Show Blizzard's tooltip for a spell or an item ID over one of OUR frames.
-- @param kind "spell" or "item"
function Compat.ShowIdTooltip(owner, kind, id)
	local tip = _G.GameTooltip
	local method = kind == "spell" and "SetSpellByID" or "SetItemByID"
	if type(tip) ~= "table" or type(tip[method]) ~= "function" then return false end
	pcall(tip.SetOwner, tip, owner, "ANCHOR_RIGHT")
	local ok = pcall(tip[method], tip, id)
	if ok then pcall(tip.Show, tip) end
	return ok
end

--- Blizzard's colour code for an item quality ("ffa335ee"), or a built-in one.
local QUALITY_HEX = { [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000", "ffe6cc80" }
function Compat.ItemQualityHex(quality)
	local colors = _G.ITEM_QUALITY_COLORS
	local entry = type(colors) == "table" and colors[quality]
	if type(entry) == "table" and type(entry.hex) == "string" then
		local hex = entry.hex:match("^|c(%x%x%x%x%x%x%x%x)$")
		if hex then return hex end
	end
	return QUALITY_HEX[quality] or "ffffffff"
end

--------------------------------------------------------------------------------
-- The player's class and buffs (SPEC F-4, Tank Role)
--
-- Restricted auras are secret (COMPAT_FINDINGS, "Righteous Fury"), and the
-- by-ID lookup then returns nothing, exactly as if the buff were missing. So
-- "is it hidden?" is always asked first.
--------------------------------------------------------------------------------

--- The player's class token ("PALADIN"), or nil if it can't be read.
function Compat.GetPlayerClass()
	if type(_G.UnitClass) ~= "function" then return nil end
	local ok, _, class = pcall(_G.UnitClass, "player")
	if not ok or Compat.IsSecret(class) then return nil end
	return class
end

Compat.hasPlayerAuraLookup = (type(_G.C_UnitAuras) == "table"
	and type(_G.C_UnitAuras.GetPlayerAuraBySpellID) == "function") and true or false

--- Whether this spell's aura would be hidden from us right now.
local function auraIsHidden(spellID)
	local secrets = _G.C_Secrets
	if type(secrets) == "table" then
		for _, name in ipairs({ "ShouldSpellAuraBeSecret", "ShouldAurasBeSecret" }) do
			if type(secrets[name]) == "function" then
				local ok, hidden = pcall(secrets[name], spellID)
				if ok and not Compat.IsSecret(hidden) then return hidden and true or false end
			end
		end
	end
	return Compat.InCombatLockdown()
end

--- Is this buff on the player?
-- @return boolean|nil nil when the client won't say (never "false" for hidden)
function Compat.PlayerHasAura(spellID)
	if not Compat.hasPlayerAuraLookup or auraIsHidden(spellID) then return nil end
	local ok, aura = pcall(_G.C_UnitAuras.GetPlayerAuraBySpellID, spellID)
	if not ok or Compat.IsSecret(aura) then return nil end
	return aura ~= nil
end

--------------------------------------------------------------------------------
-- Group Finder roles (SPEC F-4, Tank Role)
--
-- Forever's finder is Blizzard_GroupFinder_VanillaStyle. Its Tank / Healer /
-- Damage boxes are C_LFGListRoles, NOT retail's GetLFGRoles / SetLFGRoles:
-- Blizzard_GroupFinder, which uses those, is excluded from this client. Read
-- from Blizzard's source for 1.60.1 (71619).
--
-- Measured 29 Dec 2026: SetRoles from an addon changes and saves the roles, but
-- the window's boxes stay as they were. That matters beyond looks: List Self
-- saves whatever the boxes show, undoing the change. So the boxes are reloaded
-- after setting (RefreshGroupFinderBoxes).
--------------------------------------------------------------------------------

function Compat.HasGroupFinderRoles()
	local api = _G.C_LFGListRoles
	return type(api) == "table" and type(api.GetRoles) == "function" and type(api.SetRoles) == "function"
end

--- The player's own ticked roles, { tank, healer, dps }, or nil if unreadable.
function Compat.GetGroupFinderRoles()
	if not Compat.HasGroupFinderRoles() then return nil end
	local ok, roles = pcall(_G.C_LFGListRoles.GetRoles)
	if not ok or Compat.IsSecret(roles) or type(roles) ~= "table" then return nil end
	local result = {}
	for _, key in ipairs({ "tank", "healer", "dps" }) do
		if Compat.IsSecret(roles[key]) then return nil end
		result[key] = roles[key] and true or false
	end
	return result
end

--- Tick exactly these roles, as clicking the finder's own boxes does.
-- @return boolean whether the client accepted them
function Compat.SetGroupFinderRoles(tank, healer, dps)
	if not Compat.HasGroupFinderRoles() then return false end
	local ok, success = pcall(_G.C_LFGListRoles.SetRoles, { tank = tank, healer = healer, dps = dps })
	return ok and not Compat.IsSecret(success) and success and true or false
end

--- Make the finder window's role boxes show the real roles, by running the
-- window's own LoadSoloRoles. It only ticks and unticks the boxes: it stores
-- nothing in Blizzard's tables, so it leaves no taint behind for List Self.
-- @return boolean false if the window isn't loaded (it reads the saved roles
-- itself when it loads)
function Compat.RefreshGroupFinderBoxes()
	local frame = _G.LFGListingFrame
	if type(frame) ~= "table" or type(frame.LoadSoloRoles) ~= "function" then return false end
	return (pcall(frame.LoadSoloRoles, frame))
end

--------------------------------------------------------------------------------
-- Report
--------------------------------------------------------------------------------

--- What this client supports, for /dyru compat.
function Compat.Describe()
	return {
		gameVersion = Compat.gameVersion,
		gameBuild = Compat.gameBuild,
		tocVersion = Compat.tocVersion,
		projectId = _G.WOW_PROJECT_ID,
		locale = GetLocale(),
		settingsCanvas = Compat.hasSettingsCanvas,
		legacyInterfaceOptions = Compat.hasLegacyInterfaceOptions,
		optionsRoute = Compat.optionsRoute or "none",
		secretValues = Compat.hasSecretValues,
		addonCompartment = _G.AddonCompartmentFrame ~= nil,
		specialFrames = type(_G.UISpecialFrames) == "table",
		editModeCallbacks = Compat.hasEditModeCallbacks,
		alertBaseAnchor = Compat.hasAlertBaseAnchor,
		lootRollAnchor = Compat.LootRollAnchorAvailable(),
		equippedItemLinks = type(_G.GetInventoryItemLink) == "function",
		rangedSlot = Compat.GetInventorySlotId("RangedSlot") ~= nil,
		playerAuraLookup = Compat.hasPlayerAuraLookup,
		groupFinderRoles = Compat.HasGroupFinderRoles(),
	}
end
