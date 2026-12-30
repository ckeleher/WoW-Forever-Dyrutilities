-- Dyrutilities_Probe
--
-- Every assumption Dyrutilities rests on, checked against the running WoW
-- Forever client. Results go into Documents/COMPAT_FINDINGS.md. On a patch day,
-- re-run it and diff the output against that file before trusting the addon.
--
-- It has no dependency on the addon, not even its Compat layer, because one
-- of the failures it diagnoses is "the addon no longer loads".
--
-- Usage:
--   /dyruprobe                 static survey: build, project IDs, API paths,
--                              events, templates, secret values. Saved to
--                              DyrutilitiesProbeDB.survey
--   /dyruprobe settings        register a throwaway Options canvas page and
--                              report each call, then try to open it
--   /dyruprobe compartment     is the addon compartment there, and is
--                              Dyrutilities registered in it?
--   /dyruprobe globals <pat>   every global whose name matches a Lua pattern,
--                              e.g. /dyruprobe globals ^C_Secret
--   /dyruprobe ns <Name>       every member of a namespace, e.g. C_AddOns
--   /dyruprobe lootframes      the loot roll and alert frames: names, anchors,
--                              parents, protection, layout-manager flags
--   /dyruprobe lootframes move moves them for 10 seconds, shows a test toast,
--                              reports whether Blizzard re-anchors them, then
--                              restores them. Out of combat only
--   /dyruprobe lootframes managed     the bottom managed stack: its children,
--                              their order and anchors, what anchors to the rolls
--   /dyruprobe lootframes simulate    show the empty roll container as a roll
--                              would; see where the stack puts it and whether a
--                              moved container survives a relayout. /reload after
--   /dyruprobe lootframes alertanchor point toasts at a frame of ours via
--                              AlertFrame:SetBaseAnchorFrame, preview, then reset
--   /dyruprobe lootframes watch       record where real roll frames appear on
--                              START_LOOT_ROLL, until /reload
--   /dyruprobe lootframes timing      when Blizzard's loot roll code appeared
--                              during this load (recorded on every load)
--   /dyruprobe editmode        what Edit Mode exposes: systems, C_EditMode,
--                              the manager frame's API, registered frames
--   /dyruprobe editmode watch  report Edit Mode enter/exit and show a draggable
--                              test box while it is open (hooks last until /reload)
--   /dyruprobe enchants        equipped gear, for Enchant Finder (SPEC F-2):
--                              each slot's ID, raw link, enchant field, quality,
--                              equip location and class, all secrecy-checked;
--                              the player's level. Saved to DyrutilitiesProbeDB.enchants
--   /dyruprobe castbar         the target's cast bar, for Target Cast Bar (SPEC
--                              F-3): its frame, anchors, what Blizzard calls to
--                              place it, its pieces. Saved to DyrutilitiesProbeDB.castbar
--   /dyruprobe castbar watch   report every call that moves or sizes the bar,
--                              with its caller and the target's kind. Again to stop
--   /dyruprobe castbar move    hold the bar in a test box for 2 minutes, scaled
--                              and widened; reports whether each cast stayed put
--   /dyruprobe castbar compare where the bar and Target Cast Bar's handle are
--                              on screen, and how far apart
--   /dyruprobe castbar clear   empty the recorded log
--   /dyruprobe tankrole        Righteous Fury and Group Finder roles, for the
--                              tank role feature (SPEC F-4): the spell, the
--                              player's buffs and their secrecy, the roles, the
--                              listing. Saved to DyrutilitiesProbeDB.tankrole
--   /dyruprobe tankrole watch  report UNIT_AURA's payload, Righteous Fury casts
--                              and role/listing events. Again to stop
--   /dyruprobe tankrole set    set the roles to Tank only, read back twice, then
--                              put the old roles back
--   /dyruprobe tankrole clear  empty the recorded log
--   /dyruprobe tankrole buffs  your buffs and every way of asking about one of
--                              them (default Righteous Fury): can a missing
--                              buff be told from a hidden one? Saved to
--                              DyrutilitiesProbeDB.buffs
--   /dyruprobe tankrole buffs target <name or ID>   watch a different buff
--   /dyruprobe tankrole buffs watch   record those readings as you change zone,
--                              group and combat; survives reloads. Again to stop
--   /dyruprobe tankrole buffs mark <note>   put a note in the recording
--   /dyruprobe tankrole buffs button   a click-to-cast button for the watched buff
--   /dyruprobe tankrole buffs clear    empty the recording
--   /dyruprobe dump            re-print the last survey's verdicts
--
-- Adding a probe: a local function, a line in the dispatcher at the bottom, a
-- line in this header and in SPEC §8, and a row in COMPAT_FINDINGS.

DyrutilitiesProbeDB = DyrutilitiesProbeDB or {}

--------------------------------------------------------------------------------
-- Output
--------------------------------------------------------------------------------

local function out(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring((select(i, ...)))
	end
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffDyru probe|r " .. table.concat(parts, " "))
end

local function header(text)
	out("|cffffcc00== " .. text .. " ==|r")
end

local function yn(value)
	if value == nil then return "|cff808080nil|r" end
	if value then return "|cff40ff40yes|r" end
	return "|cffff5555no|r"
end

local function resolve(path)
	local current = _G
	for part in path:gmatch("[^%.]+") do
		if type(current) ~= "table" then return nil end
		current = current[part]
		if current == nil then return nil end
	end
	return current
end

local function exists(path)
	return resolve(path) ~= nil
end

--------------------------------------------------------------------------------
-- What the framework relies on
--------------------------------------------------------------------------------

local API_PATHS = {
	-- Core plumbing
	"C_Timer.After",
	"C_EventUtils.IsEventValid",
	"C_AddOns.GetAddOnMetadata",
	"C_AddOns.IsAddOnLoaded",
	"GetAddOnMetadata",
	"InCombatLockdown",
	"hooksecurefunc",
	"ReloadUI",
	"C_UI.Reload",
	"UISpecialFrames",
	"StaticPopup_Show",
	"StaticPopupDialogs",
	"GameTooltip",
	-- Options panel (UI/SettingsStub.lua)
	"Settings",
	"Settings.RegisterCanvasLayoutCategory",
	"Settings.RegisterVerticalLayoutCategory",
	"Settings.RegisterAddOnCategory",
	"Settings.OpenToCategory",
	"SettingsPanel",
	"HideUIPanel",
	"InterfaceOptions_AddCategory",
	"InterfaceOptionsFrame",
	-- Addon compartment
	"AddonCompartmentFrame",
	"AddonCompartmentFrame.RegisterAddon",
	-- Modern menus, for future settings widgets
	"MenuUtil",
	"MenuUtil.CreateContextMenu",
	-- Secret values (Midnight addon disarmament)
	"issecretvalue",
	"canaccessvalue",
	"issecrettable",
	"C_Secrets",
}

-- Templates are XML, not Lua globals, so the only honest test is to build a
-- frame with one. Each is built as the frame type it is meant for.
local TEMPLATES = {
	{ "Button", "UIPanelButtonTemplate" },
	{ "Button", "UIPanelCloseButton" },
	{ "CheckButton", "UICheckButtonTemplate" },
	{ "CheckButton", "InterfaceOptionsCheckButtonTemplate" },
	{ "Frame", "BackdropTemplate" },
	{ "Frame", "BasicFrameTemplateWithInset" },
	{ "Frame", "PortraitFrameTemplate" },
	{ "Frame", "ButtonFrameTemplate" },
	{ "ScrollFrame", "UIPanelScrollFrameTemplate" },
	{ "ScrollFrame", "ScrollFrameTemplate" },
	{ "Slider", "OptionsSliderTemplate" },
	{ "Slider", "MinimalSliderTemplate" },
	{ "EditBox", "InputBoxTemplate" },
	{ "Button", "SecureActionButtonTemplate" },
}

local EVENTS = {
	"ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD",
	"PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
	"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
}

local eventProbeFrame = CreateFrame("Frame")

local function eventExists(event)
	if C_EventUtils and C_EventUtils.IsEventValid then
		local ok, valid = pcall(C_EventUtils.IsEventValid, event)
		if ok then return valid and true or false end
	end
	local ok = pcall(eventProbeFrame.RegisterEvent, eventProbeFrame, event)
	if ok then pcall(eventProbeFrame.UnregisterEvent, eventProbeFrame, event) end
	return ok and true or false
end

local function templateWorks(frameType, template)
	local ok, frame = pcall(CreateFrame, frameType, nil, UIParent, template)
	if ok and frame then
		pcall(frame.Hide, frame)
		return true
	end
	return false, (not ok) and tostring(frame) or nil
end

--------------------------------------------------------------------------------
-- Survey
--------------------------------------------------------------------------------

local function projectIds()
	local found = {}
	for key, value in pairs(_G) do
		if type(key) == "string" and key:find("^WOW_PROJECT_") then
			found[#found + 1] = { key = key, value = value }
		end
	end
	table.sort(found, function(a, b) return a.key < b.key end)
	return found
end

local function survey()
	local version, build, buildDate, tocVersion = GetBuildInfo()
	local record = {
		timestamp = date("%Y-%m-%d %H:%M:%S"),
		version = version, build = build, buildDate = buildDate, tocVersion = tocVersion,
		locale = GetLocale(),
		projects = {}, api = {}, events = {}, templates = {},
	}

	header("Build")
	out("version", version, "build", build, "date", buildDate, "toc", tocVersion, "locale", GetLocale())
	if tostring(tocVersion) ~= "16001" then
		out("|cffffcc00TOC is not 16001.|r Update ## Interface in both TOC files and SPEC §3.")
	end

	header("Project IDs")
	for _, entry in ipairs(projectIds()) do
		record.projects[entry.key] = entry.value
		local marker = (entry.value == WOW_PROJECT_ID and entry.key ~= "WOW_PROJECT_ID") and "  <- this client" or ""
		out(" ", entry.key, "=", tostring(entry.value), marker)
	end

	header("API")
	for _, path in ipairs(API_PATHS) do
		local value = resolve(path)
		record.api[path] = value ~= nil and type(value) or false
		out(" ", path, value ~= nil and ("|cff40ff40" .. type(value) .. "|r") or yn(false))
	end

	header("Events")
	for _, event in ipairs(EVENTS) do
		local present = eventExists(event)
		record.events[event] = present
		out(" ", event, yn(present))
	end

	header("Templates")
	for _, entry in ipairs(TEMPLATES) do
		local works, err = templateWorks(entry[1], entry[2])
		record.templates[entry[2]] = works
		out(" ", entry[2], "(" .. entry[1] .. ")", yn(works), err and ("|cff808080" .. err .. "|r") or "")
	end

	header("Secret values")
	if type(issecretvalue) == "function" then
		-- Not `ok and value or "error"`: that turns a legitimate false into "error".
		local okPlain, plain = pcall(issecretvalue, 1)
		if okPlain then record.secretPlainNumber = plain and true or false
		else record.secretPlainNumber = "error: " .. tostring(plain) end
		out("  issecretvalue(1) =", tostring(record.secretPlainNumber), "(expect false)")
		local okHealth, health = pcall(UnitHealth, "player")
		if okHealth then
			local okSecret, secret = pcall(issecretvalue, health)
			if okSecret then record.secretPlayerHealth = secret and true or false
			else record.secretPlayerHealth = "error: " .. tostring(secret) end
			out("  UnitHealth('player') secret, out of combat:", tostring(record.secretPlayerHealth))
		end
		out("  Re-run in combat to see what changes; secrecy is often combat-gated.")
	else
		record.secretPlainNumber = "absent"
		out("  issecretvalue absent. The secret-value system is not exposed under that name.")
		out("  Try |cffffcc00/dyruprobe globals [Ss]ecret|r.")
	end

	header("Verdicts")
	local canvas = exists("Settings.RegisterCanvasLayoutCategory") and exists("Settings.RegisterAddOnCategory")
	record.optionsRoute = canvas and "settings" or (exists("InterfaceOptions_AddCategory") and "legacy" or "none")
	out("Options page route:", record.optionsRoute, record.optionsRoute == "none"
		and "|cffff5555- no Options entry possible; window still works|r" or "")
	out("Addon compartment:", yn(exists("AddonCompartmentFrame")))
	out("Escape-to-close (UISpecialFrames):", yn(type(UISpecialFrames) == "table"))
	out("Native checkbox:", yn(record.templates.UICheckButtonTemplate),
		record.templates.UICheckButtonTemplate and "" or "- the hand-built fallback is in use")

	DyrutilitiesProbeDB.survey = record
	out("Saved to DyrutilitiesProbeDB.survey (written to disk on logout or /reload).")
	return record
end

--------------------------------------------------------------------------------
-- Options panel
--------------------------------------------------------------------------------

local probeCategory

local function settingsProbe()
	header("Options panel")
	local record = {}
	DyrutilitiesProbeDB.settings = record

	if not (Settings and Settings.RegisterCanvasLayoutCategory) then
		record.canvas = false
		out("Settings.RegisterCanvasLayoutCategory absent.")
		out("InterfaceOptions_AddCategory:", yn(type(InterfaceOptions_AddCategory) == "function"))
		return
	end

	if not probeCategory then
		local page = CreateFrame("Frame")
		page.OnCommit, page.OnDefault, page.OnRefresh = function() end, function() end, function() end
		local label = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		label:SetPoint("TOPLEFT", 16, -16)
		label:SetText("Dyrutilities probe page. If you can read this, canvas pages render.")

		local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, page, "Dyrutilities Probe")
		record.register = ok and "ok" or tostring(category)
		out("RegisterCanvasLayoutCategory:", ok and "|cff40ff40ok|r" or ("|cffff5555" .. tostring(category) .. "|r"))
		if not ok or not category then return end

		local added, err = pcall(Settings.RegisterAddOnCategory, category)
		record.addOnCategory = added and "ok" or tostring(err)
		out("RegisterAddOnCategory:", added and "|cff40ff40ok|r" or ("|cffff5555" .. tostring(err) .. "|r"))
		probeCategory = category
	else
		out("Probe page already registered this session.")
	end

	local id = probeCategory.GetID and probeCategory:GetID() or probeCategory.ID
	record.categoryId = tostring(id)
	out("category id:", tostring(id), "type", type(id))

	if Settings.OpenToCategory then
		local ok, err = pcall(Settings.OpenToCategory, id)
		record.open = ok and "ok" or tostring(err)
		out("OpenToCategory:", ok and "|cff40ff40called|r - did the panel open on the probe page?"
			or ("|cffff5555" .. tostring(err) .. "|r"))
	else
		out("Settings.OpenToCategory absent. Open Esc > Options > AddOns by hand.")
	end
	out("Also check: does |cffffcc00Dyrutilities|r appear in that list with an Open button?")
end

--------------------------------------------------------------------------------
-- Addon compartment
--------------------------------------------------------------------------------

local function compartmentProbe()
	header("Addon compartment")
	local record = {}
	DyrutilitiesProbeDB.compartment = record

	local frame = AddonCompartmentFrame
	record.frame = frame ~= nil
	out("AddonCompartmentFrame:", yn(frame ~= nil), frame and type(frame) or "")

	local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	if getMeta then
		local ok, func = pcall(getMeta, "Dyrutilities", "AddonCompartmentFunc")
		record.tocFunc = ok and tostring(func) or "error"
		out("TOC AddonCompartmentFunc read back:", tostring(record.tocFunc))
		out("Global of that name exists:", yn(ok and func and type(_G[func]) == "function"))
	end

	if type(frame) ~= "table" then return end

	-- Field names inside the compartment are not documented, so look for any
	-- list whose entries mention us, rather than assume one.
	local hits = {}
	for key, value in pairs(frame) do
		if type(value) == "table" then
			for _, entry in pairs(value) do
				if type(entry) == "table" then
					local text = entry.text or entry.addonName or entry.name
					if type(text) == "string" and text:find("Dyrutilities") then
						hits[#hits + 1] = tostring(key)
					end
				end
			end
		end
	end
	record.registeredIn = hits
	if #hits > 0 then
		out("Dyrutilities found in field(s):", table.concat(hits, ", "), "|cff40ff40- registered|r")
	else
		out("|cffffcc00Not found in any field.|r Is Dyrutilities enabled? Check the minimap addon list by eye.")
	end
end

--------------------------------------------------------------------------------
-- Discovery
--------------------------------------------------------------------------------

local MAX_LINES = 150

local function globalsProbe(pattern)
	if pattern == "" then
		out("Usage: /dyruprobe globals <lua pattern>, e.g. ^C_Secret or [Ss]ecret")
		return
	end
	local okPattern = pcall(string.find, "", pattern)
	if not okPattern then
		out("|cffff5555Not a valid Lua pattern:|r", pattern)
		return
	end

	local found = {}
	for key, value in pairs(_G) do
		if type(key) == "string" and key:find(pattern) then
			found[#found + 1] = key .. " (" .. type(value) .. ")"
		end
	end
	table.sort(found)
	header("Globals matching " .. pattern .. ": " .. #found)
	for i = 1, math.min(#found, MAX_LINES) do out(" ", found[i]) end
	if #found > MAX_LINES then out("...", #found - MAX_LINES, "more; all saved to DyrutilitiesProbeDB.globals") end
	DyrutilitiesProbeDB.globals = { pattern = pattern, found = found }
end

local function namespaceProbe(path)
	if path == "" then
		out("Usage: /dyruprobe ns <Namespace>, e.g. C_AddOns or Settings")
		return
	end
	local target = resolve(path)
	if type(target) ~= "table" then
		out(path, "is", target == nil and "|cffff5555absent|r" or ("a " .. type(target) .. ", not a table"))
		return
	end
	local found = {}
	for key, value in pairs(target) do
		found[#found + 1] = tostring(key) .. " (" .. type(value) .. ")"
	end
	table.sort(found)
	header(path .. ": " .. #found .. " member(s)")
	for i = 1, math.min(#found, MAX_LINES) do out(" ", found[i]) end
	if #found > MAX_LINES then out("...", #found - MAX_LINES, "more; all saved to DyrutilitiesProbeDB.namespaces") end
	DyrutilitiesProbeDB.namespaces = DyrutilitiesProbeDB.namespaces or {}
	DyrutilitiesProbeDB.namespaces[path] = found
end

--------------------------------------------------------------------------------
-- Frame inspection helpers
--
-- Forever has a FrameStrata secret aspect (1.60.1 notes), and other frame
-- reads may be secret too, so every value is checked before it is printed.
--------------------------------------------------------------------------------

local function isSecret(value)
	if type(issecretvalue) ~= "function" then return false end
	local ok, secret = pcall(issecretvalue, value)
	return ok and secret and true or false
end

local function frameName(frame)
	if frame == nil then return "nil" end
	if type(frame) ~= "table" then return tostring(frame) end
	if type(frame.GetName) == "function" then
		local ok, name = pcall(frame.GetName, frame)
		if ok and name and not isSecret(name) then return name end
	end
	return "<anonymous " .. tostring(frame) .. ">"
end

local function show(value)
	if isSecret(value) then return "|cffff5555<secret>|r" end
	if type(value) == "table" then return frameName(value) end
	if type(value) == "number" then return string.format("%.1f", value) end
	return tostring(value)
end

--- Call a method on a frame, returning its first two results as display
-- strings, or the reason it could not be called.
local function ask(frame, method, ...)
	local fn = frame[method]
	if type(fn) ~= "function" then return "|cff808080(no " .. method .. ")|r" end
	local ok, a, b = pcall(fn, frame, ...)
	if not ok then return "|cffff5555error: " .. tostring(a) .. "|r" end
	if b ~= nil then return show(a) .. ", " .. show(b) end
	return show(a)
end

local function readPoints(frame)
	local points = {}
	if type(frame.GetNumPoints) ~= "function" then return points end
	local okN, n = pcall(frame.GetNumPoints, frame)
	if not okN or type(n) ~= "number" or isSecret(n) then return points end
	for i = 1, n do
		local ok, point, relativeTo, relativePoint, x, y = pcall(frame.GetPoint, frame, i)
		if ok then
			points[#points + 1] = { point, relativeTo, relativePoint, x, y }
		end
	end
	return points
end

local function pointsText(points)
	if #points == 0 then return "(no points)" end
	local parts = {}
	for _, p in ipairs(points) do
		parts[#parts + 1] = string.format("%s -> %s:%s (%s, %s)",
			show(p[1]), show(p[2]), show(p[3]), show(p[4]), show(p[5]))
	end
	return table.concat(parts, " | ")
end

local function restorePoints(frame, points)
	pcall(frame.ClearAllPoints, frame)
	for _, p in ipairs(points) do
		pcall(frame.SetPoint, frame, p[1], p[2], p[3], p[4], p[5])
	end
end

local function describeFrame(name)
	local frame = _G[name]
	if frame == nil then
		out(" ", name, "|cffff5555absent|r")
		return { exists = false }
	end
	if type(frame) ~= "table" or type(frame.GetObjectType) ~= "function" then
		out(" ", name, "is a", type(frame), "but not a frame")
		return { exists = true, frame = false }
	end

	local points = readPoints(frame)
	local record = {
		exists = true,
		objectType = ask(frame, "GetObjectType"),
		protected = ask(frame, "IsProtected"),
		forbidden = ask(frame, "IsForbidden"),
		parent = ask(frame, "GetParent"),
		shown = ask(frame, "IsShown"),
		size = ask(frame, "GetSize"),
		scale = ask(frame, "GetScale"),
		strata = ask(frame, "GetFrameStrata"),
		movable = ask(frame, "IsMovable"),
		points = pointsText(points),
		-- Plain fields Blizzard's layout code uses to decide who positions a frame.
		ignoreFramePositionManager = show(frame.ignoreFramePositionManager),
		isManagedFrame = show(frame.isManagedFrame),
		layoutParent = show(frame.layoutParent),
		layoutIndex = show(frame.layoutIndex),
		systemId = show(frame.system),
	}
	out("|cffffcc00" .. name .. "|r", record.objectType, "protected:", record.protected,
		"parent:", record.parent, "shown:", record.shown)
	out("    points:", record.points)
	out("    size:", record.size, "scale:", record.scale, "strata:", record.strata, "movable:", record.movable)
	out("    managed:", record.isManagedFrame, "ignoreFPM:", record.ignoreFramePositionManager,
		"layoutParent:", record.layoutParent, "edit-mode system:", record.systemId)
	return record
end

local function functionMembers(target, pattern)
	local found = {}
	if type(target) ~= "table" then return found end
	for key, value in pairs(target) do
		if type(key) == "string" and type(value) == "function" and (not pattern or key:find(pattern)) then
			found[#found + 1] = key
		end
	end
	table.sort(found)
	return found
end

local function globalNames(pattern)
	local found = {}
	for key in pairs(_G) do
		if type(key) == "string" and key:find(pattern) then found[#found + 1] = key end
	end
	table.sort(found)
	return found
end

--------------------------------------------------------------------------------
-- Blocked actions: if moving a Blizzard frame taints something, the client
-- reports it here. Recorded only for this addon and the probe.
--------------------------------------------------------------------------------

local blocked = {}
local blockedFrame = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
	if eventExists(event) then blockedFrame:RegisterEvent(event) end
end
blockedFrame:SetScript("OnEvent", function(_, event, addon, func)
	if type(addon) == "string" and addon:find("^Dyrutilities") then
		local entry = date("%H:%M:%S") .. " " .. event .. " " .. addon .. " " .. tostring(func)
		blocked[#blocked + 1] = entry
		DyrutilitiesProbeDB.blocked = blocked
		out("|cffff5555BLOCKED|r", entry)
	end
end)

--------------------------------------------------------------------------------
-- Load timing: when does Blizzard's loot roll code exist? Recorded on every
-- load, silently. The probe loads right after Dyrutilities (alphabetical), so
-- "at probe load" is what Dyrutilities' own files see.
--------------------------------------------------------------------------------

local function lootRollApiState()
	return string.format("Update:%s Container:%s Frame1:%s",
		type(_G.GroupLootContainer_Update) == "function" and "yes" or "no",
		type(_G.GroupLootContainer) == "table" and "yes" or "no",
		type(_G.GroupLootFrame1) == "table" and "yes" or "no")
end

local loadTiming = { atProbeLoad = lootRollApiState(), events = {} }
local timingFrame = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do
	if eventExists(event) then timingFrame:RegisterEvent(event) end
end
timingFrame:SetScript("OnEvent", function(_, event, addon)
	if #loadTiming.events < 60 then
		loadTiming.events[#loadTiming.events + 1] = event
			.. (type(addon) == "string" and (" " .. addon) or "") .. ": " .. lootRollApiState()
	end
	-- Our saved table replaces the file-load one at our own ADDON_LOADED.
	if type(DyrutilitiesProbeDB) == "table" then DyrutilitiesProbeDB.loadTiming = loadTiming end
	if event == "PLAYER_ENTERING_WORLD" then timingFrame:UnregisterAllEvents() end
end)

local function timingProbe()
	header("Loot roll code load timing (this session)")
	out("  at Dyrutilities' load:", loadTiming.atProbeLoad)
	for _, line in ipairs(loadTiming.events) do out("   ", line) end
	out("  now:", lootRollApiState())
	DyrutilitiesProbeDB.loadTiming = loadTiming
end

--------------------------------------------------------------------------------
-- Loot frames (SPEC §11, F-1)
--------------------------------------------------------------------------------

local LOOT_FRAMES = {
	"GroupLootContainer",
	"GroupLootFrame1", "GroupLootFrame2", "GroupLootFrame3", "GroupLootFrame4",
	"AlertFrame",
	"BonusRollFrame",
	"LootFrame",
}

-- What a move is tested against: the two anchors F-1 would move.
local MOVE_TARGETS = {
	{ name = "GroupLootContainer", x = 0, y = 150 },
	{ name = "AlertFrame", x = 0, y = -150 },
}

local function itemLink(itemID)
	local getter = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not getter then return nil end
	local ok, _, link = pcall(getter, itemID)
	return ok and link or nil
end

--- Show a "you won" toast, so the player can see where alerts appear.
local function previewLootAlert()
	local system = LootAlertSystem
	if type(system) ~= "table" or type(system.AddAlert) ~= "function" then
		out("  preview: LootAlertSystem:AddAlert absent; no preview")
		return "absent"
	end
	local link = itemLink(6948) -- Hearthstone: almost always in the item cache
	if not link then
		out("  preview: Hearthstone link not cached yet; run it again in a moment")
		return "uncached"
	end
	local ok, err = pcall(system.AddAlert, system, link, 1)
	out("  preview: LootAlertSystem:AddAlert", ok and "|cff40ff40called|r - do you see a Hearthstone toast?"
		or ("|cffff5555" .. tostring(err) .. "|r"))
	return ok and "ok" or tostring(err)
end

local moveInProgress = false

local function lootMoveTest(record)
	if moveInProgress then
		out("A move test is already running.")
		return
	end
	if InCombatLockdown and InCombatLockdown() then
		out("|cffffcc00In combat.|r Run the move test out of combat.")
		return
	end
	moveInProgress = true
	record.move = {}

	header("Move test (restores in 10s)")
	local originals = {}
	for _, target in ipairs(MOVE_TARGETS) do
		local frame = _G[target.name]
		local result = {}
		record.move[target.name] = result
		if type(frame) == "table" and type(frame.SetPoint) == "function" then
			originals[target.name] = readPoints(frame)
			pcall(frame.ClearAllPoints, frame)
			local ok, err = pcall(frame.SetPoint, frame, "CENTER", UIParent, "CENTER", target.x, target.y)
			result.set = ok and "ok" or tostring(err)
			result.immediately = pointsText(readPoints(frame))
			out(" ", target.name, "SetPoint:", ok and "|cff40ff40ok|r" or ("|cffff5555" .. tostring(err) .. "|r"),
				"now:", result.immediately)
		else
			result.set = "absent"
			out(" ", target.name, "absent; skipped")
		end
	end

	record.move.preview = previewLootAlert()

	local function check(label, key)
		for _, target in ipairs(MOVE_TARGETS) do
			local frame = _G[target.name]
			if originals[target.name] then
				local now = readPoints(frame)
				local p = now[1]
				-- pcall: comparing a secret value throws.
				local okCmp, held = pcall(function()
					return p and p[1] == "CENTER" and p[2] == UIParent and p[4] == target.x and p[5] == target.y
				end)
				held = okCmp and held and true or false
				record.move[target.name][key] = held and "held" or pointsText(now)
				out(" ", label, target.name, held and "|cff40ff40held|r"
					or ("|cffffcc00RE-ANCHORED|r to " .. pointsText(now)))
			end
		end
	end

	C_Timer.After(1, function() check("after 1s:", "after1s") end)
	C_Timer.After(3, function()
		-- Ask Blizzard's own layout code to run, as it would on many UI events.
		if type(UIParent_ManageFramePositions) == "function" then
			local ok = pcall(UIParent_ManageFramePositions)
			out("  called UIParent_ManageFramePositions:", ok and "ok" or "error")
		end
		if type(AlertFrame) == "table" and type(AlertFrame.UpdateAnchors) == "function" then
			local ok = pcall(AlertFrame.UpdateAnchors, AlertFrame)
			out("  called AlertFrame:UpdateAnchors:", ok and "ok" or "error")
		end
		check("after relayout:", "afterRelayout")
	end)
	C_Timer.After(10, function()
		for name, points in pairs(originals) do restorePoints(_G[name], points) end
		moveInProgress = false
		out("Move test over; frames restored to", "their original anchors.",
			#blocked > 0 and "|cffff5555Blocked actions were recorded: see above.|r" or "No blocked actions.")
	end)
end

--- Frames among UIParent's children (and `extra`) with a point relative to `target`.
local function framesAnchoredTo(target, extra)
	local found = {}
	local candidates = {}
	local ok, children = pcall(function() return { UIParent:GetChildren() } end)
	if ok then for _, child in ipairs(children) do candidates[#candidates + 1] = child end end
	for _, frame in ipairs(extra or {}) do candidates[#candidates + 1] = frame end
	for _, frame in ipairs(candidates) do
		if frame ~= target then
			for _, p in ipairs(readPoints(frame)) do
				if p[2] == target then
					found[#found + 1] = frameName(frame) .. " (" .. show(p[1]) .. " to its " .. show(p[3]) .. ")"
					break
				end
			end
		end
	end
	return found
end

local function managedContainer()
	local fromLoot = type(GroupLootContainer) == "table" and GroupLootContainer.layoutParent
	return fromLoot or _G.BottomManagedFrameContainer or _G.UIParentBottomManagedFrameContainer
end

--- Frames the managed container keeps in its own tables (field names unknown).
local function managedChildren(container)
	local frames, fields = {}, {}
	for key, value in pairs(container) do
		if type(value) == "table" and type(value.GetObjectType) ~= "function" then
			local count = 0
			for k, v in pairs(value) do
				local frame = (type(k) == "table" and type(k.GetObjectType) == "function" and k)
					or (type(v) == "table" and type(v.GetObjectType) == "function" and v) or nil
				if frame and not frames[frame] then
					frames[frame] = true
					count = count + 1
				end
			end
			if count > 0 then fields[#fields + 1] = tostring(key) .. "(" .. count .. ")" end
		end
	end
	local list = {}
	for frame in pairs(frames) do list[#list + 1] = frame end
	table.sort(list, function(a, b)
		local ia, ib = tonumber(a.layoutIndex) or 999, tonumber(b.layoutIndex) or 999
		if ia ~= ib then return ia < ib end
		return frameName(a) < frameName(b)
	end)
	return list, fields
end

local function managedProbe(record)
	header("Bottom managed stack")
	local container = managedContainer()
	record.managed = {}
	if type(container) ~= "table" then
		out("|cffff5555No managed container found.|r")
		return
	end
	record.managed.name = frameName(container)
	record.managed.points = pointsText(readPoints(container))
	record.managed.methods = functionMembers(container)
	out("container:", record.managed.name, "at", record.managed.points)
	out("  methods:", table.concat(record.managed.methods, ", "))

	local children, fields = managedChildren(container)
	record.managed.fields = fields
	out("  frame tables:", #fields > 0 and table.concat(fields, ", ") or "none found")
	record.managed.children = {}
	for _, frame in ipairs(children) do
		local line = string.format("#%s %s shown:%s at %s", show(frame.layoutIndex), frameName(frame),
			ask(frame, "IsShown"), pointsText(readPoints(frame)))
		record.managed.children[#record.managed.children + 1] = line
		out("   ", line)
	end
	record.managed.anchoredToLoot = framesAnchoredTo(GroupLootContainer, children)
	out("  anchored to GroupLootContainer now:", #record.managed.anchoredToLoot > 0
		and table.concat(record.managed.anchoredToLoot, ", ") or "nothing")
end

--- Show the roll container empty, as a roll would, and watch the stack lay it out.
local function simulateProbe(record)
	if moveInProgress then out("A test is already running.") return end
	if InCombatLockdown and InCombatLockdown() then out("|cffffcc00In combat.|r Run it out of combat.") return end
	local frame = GroupLootContainer
	local container = managedContainer()
	if type(frame) ~= "table" then out("GroupLootContainer absent.") return end
	moveInProgress = true
	record.simulate = {}
	local sim = record.simulate
	local _, children = pcall(managedChildren, container or {})

	header("Simulated roll (about 3s)")
	local okH, originalHeight = pcall(frame.GetHeight, frame)
	pcall(frame.SetHeight, frame, 67)
	local okShow, errShow = pcall(frame.Show, frame)
	sim.show = okShow and "ok" or tostring(errShow)
	out("  container shown at height 67:", sim.show)

	C_Timer.After(0.3, function()
		sim.laidOutAt = pointsText(readPoints(frame))
		sim.anchoredToIt = framesAnchoredTo(frame, type(children) == "table" and children or nil)
		out("  the stack put it at:", sim.laidOutAt)
		out("  anchored to it while shown:", #sim.anchoredToIt > 0
			and ("|cffffcc00" .. table.concat(sim.anchoredToIt, ", ") .. "|r") or "|cff40ff40nothing|r")

		-- Now move it while shown, and ask the stack to lay out again.
		pcall(frame.ClearAllPoints, frame)
		pcall(frame.SetPoint, frame, "CENTER", UIParent, "CENTER", 0, 150)
		if type(container) == "table" and type(container.Layout) == "function" then
			sim.layoutCall = (pcall(container.Layout, container)) and "ok" or "error"
		else
			sim.layoutCall = "no Layout method"
		end
		out("  moved it, then called the stack's Layout:", sim.layoutCall)

		C_Timer.After(0.3, function()
			local p = readPoints(frame)[1]
			local okCmp, held = pcall(function() return p and p[1] == "CENTER" and p[5] == 150 end)
			sim.afterLayout = (okCmp and held) and "held" or pointsText(readPoints(frame))
			out("  after Layout:", sim.afterLayout == "held" and "|cff40ff40held|r"
				or ("|cffffcc00RE-ANCHORED|r to " .. sim.afterLayout))

			C_Timer.After(1, function()
				pcall(frame.Hide, frame)
				if okH then pcall(frame.SetHeight, frame, originalHeight) end
				pcall(frame.ClearAllPoints, frame)
				if type(container) == "table" and type(container.Layout) == "function" then
					pcall(container.Layout, container)
				end
				moveInProgress = false
				out("Simulation over; container hidden again.",
					"|cffffcc00/reload|r before your next real roll, to clear any taint from this test.")
			end)
		end)
	end)
end

--- Point AlertFrame's base anchor at a frame of ours, preview, then reset.
local function alertAnchorProbe(record)
	if moveInProgress then out("A test is already running.") return end
	record.alertAnchor = {}
	local result = record.alertAnchor
	if type(AlertFrame) ~= "table" or type(AlertFrame.SetBaseAnchorFrame) ~= "function" then
		result.available = false
		out("AlertFrame:SetBaseAnchorFrame |cffff5555absent|r.")
		return
	end
	moveInProgress = true
	header("Alert base anchor (about 12s)")
	local anchor = _G.DyrutilitiesProbeAlertAnchor or CreateFrame("Frame", "DyrutilitiesProbeAlertAnchor", UIParent)
	anchor:SetSize(40, 40)
	anchor:ClearAllPoints()
	anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 250)
	if not anchor.marker then
		anchor.marker = anchor:CreateTexture(nil, "OVERLAY")
		anchor.marker:SetAllPoints(anchor)
		anchor.marker:SetColorTexture(1, 0.2, 0.2, 0.6)
	end
	anchor:Show()

	local ok, err = pcall(AlertFrame.SetBaseAnchorFrame, AlertFrame, anchor)
	result.set = ok and "ok" or tostring(err)
	out("  SetBaseAnchorFrame(red square, high on screen):", ok and "|cff40ff40ok|r" or ("|cffff5555" .. tostring(err) .. "|r"))
	result.preview = previewLootAlert()
	out("  |cffffcc00Look:|r the toast should appear next to the red square.")

	C_Timer.After(6, function()
		local okReset, errReset = pcall(AlertFrame.ResetBaseAnchorFrame, AlertFrame)
		result.reset = okReset and "ok" or tostring(errReset)
		anchor:Hide()
		out("  ResetBaseAnchorFrame:", okReset and "|cff40ff40ok|r" or ("|cffff5555" .. tostring(errReset) .. "|r"))
		C_Timer.After(1, function()
			result.previewAfterReset = previewLootAlert()
			out("  |cffffcc00Look:|r this second toast should be back in the usual place.")
			moveInProgress = false
		end)
	end)
end

local watchingRolls = false

--- Record where the roll frames really end up when a group loot roll starts.
local function rollWatchProbe(record)
	if watchingRolls then out("Already watching for loot rolls.") return end
	if not eventExists("START_LOOT_ROLL") then
		out("START_LOOT_ROLL |cffff5555is not an event|r on this client.")
		return
	end
	watchingRolls = true
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("START_LOOT_ROLL")
	watcher:SetScript("OnEvent", function()
		C_Timer.After(0.3, function()
			local entry = { time = date("%H:%M:%S") }
			entry.container = pointsText(readPoints(GroupLootContainer))
			entry.containerShown = ask(GroupLootContainer, "IsShown")
			entry.frames = {}
			for i = 1, 4 do
				local f = _G["GroupLootFrame" .. i]
				if f and f:IsShown() then
					entry.frames[#entry.frames + 1] = "GroupLootFrame" .. i .. " at " .. pointsText(readPoints(f))
				end
			end
			entry.anchoredToContainer = framesAnchoredTo(GroupLootContainer)
			record.rolls = record.rolls or {}
			record.rolls[#record.rolls + 1] = entry
			out("|cffffcc00Loot roll seen.|r container:", entry.container)
			for _, line in ipairs(entry.frames) do out("   ", line) end
			out("   anchored to container:", #entry.anchoredToContainer > 0
				and table.concat(entry.anchoredToContainer, ", ") or "nothing")
		end)
	end)
	out("Watching for group loot rolls until /reload. Results are saved; /reload afterwards to write them.")
end

local LOOT_USAGE = "Usage: /dyruprobe lootframes [move | managed | simulate | alertanchor | watch | timing]"

local function lootFramesProbe(arg)
	local sub = ((arg or ""):match("^(%S*)") or ""):lower()
	-- One record across subcommands, so a later survey never erases watched rolls.
	DyrutilitiesProbeDB.lootframes = DyrutilitiesProbeDB.lootframes or {}
	local record = DyrutilitiesProbeDB.lootframes

	if sub == "managed" then managedProbe(record) return end
	if sub == "simulate" then simulateProbe(record) return end
	if sub == "alertanchor" then alertAnchorProbe(record) return end
	if sub == "watch" then rollWatchProbe(record) return end
	if sub == "timing" then timingProbe() return end
	if sub ~= "" and sub ~= "move" then
		out("|cffff5555Unknown lootframes probe '" .. sub .. "'.|r")
		out(LOOT_USAGE)
		return
	end

	header("Loot frames")
	record.frames = {}
	for _, name in ipairs(LOOT_FRAMES) do
		record.frames[name] = describeFrame(name)
	end

	header("Related globals")
	record.globals = {}
	for _, pattern in ipairs({ "^GroupLoot", "LootWon", "AlertSystem$", "^AlertFrame" }) do
		local names = globalNames(pattern)
		record.globals[pattern] = names
		out(" ", pattern, "->", #names > 0 and table.concat(names, ", ") or "|cff808080none|r")
	end

	record.alertFrameMethods = functionMembers(AlertFrame, "[Aa]nchor")
	out("  AlertFrame anchor methods:", #record.alertFrameMethods > 0
		and table.concat(record.alertFrameMethods, ", ") or "none")
	record.manageFramePositions = type(UIParent_ManageFramePositions) == "function"
	out("  UIParent_ManageFramePositions:", yn(record.manageFramePositions))

	if sub == "move" then
		lootMoveTest(record)
	else
		out(LOOT_USAGE)
	end
end

--------------------------------------------------------------------------------
-- Edit Mode (SPEC §11, F-1.3)
--------------------------------------------------------------------------------

local editModeWatching = false
local editModeOverlay

local function buildOverlay()
	if editModeOverlay then return editModeOverlay end
	-- A stand-in for a draggable handle, to see whether our own frame can sit
	-- on top of Edit Mode and be dragged while it is open.
	local f = CreateFrame("Frame", "DyrutilitiesProbeEditModeOverlay", UIParent)
	f:SetSize(220, 60)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		out("overlay dragged to", pointsText(readPoints(self)))
	end)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	bg:SetColorTexture(0.1, 0.5, 1, 0.45)
	local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("CENTER")
	label:SetText("Dyrutilities probe\ndrag me")
	f:Hide()
	editModeOverlay = f
	return f
end

local function onEditMode(source, entering)
	local record = DyrutilitiesProbeDB.editmode or {}
	DyrutilitiesProbeDB.editmode = record
	record.seen = record.seen or {}
	record.seen[source .. (entering and ":enter" or ":exit")] = true
	out("Edit Mode", entering and "|cff40ff40ENTER|r" or "|cffffcc00EXIT|r", "via", source)
	local overlay = buildOverlay()
	if entering then overlay:Show() else overlay:Hide() end
end

local function editModeWatch()
	if editModeWatching then
		out("Already watching. Open and close Edit Mode (Esc > Edit Mode).")
		return
	end
	editModeWatching = true
	local hooked = {}

	if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
		local okEnter = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Enter",
			function() onEditMode("EventRegistry", true) end, "DyrutilitiesProbe")
		local okExit = pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit",
			function() onEditMode("EventRegistry", false) end, "DyrutilitiesProbe")
		hooked[#hooked + 1] = "EventRegistry EditMode.Enter/Exit: " .. tostring(okEnter and okExit)
	else
		hooked[#hooked + 1] = "EventRegistry: absent"
	end

	local manager = EditModeManagerFrame
	if type(manager) == "table" then
		for _, method in ipairs({ "EnterEditMode", "ExitEditMode" }) do
			if type(manager[method]) == "function" then
				hooksecurefunc(manager, method, function() onEditMode(method, method == "EnterEditMode") end)
				hooked[#hooked + 1] = "hooked EditModeManagerFrame:" .. method
			end
		end
		if type(manager.HookScript) == "function" then
			manager:HookScript("OnShow", function() onEditMode("OnShow", true) end)
			manager:HookScript("OnHide", function() onEditMode("OnHide", false) end)
			hooked[#hooked + 1] = "hooked EditModeManagerFrame OnShow/OnHide"
		end
	end

	for _, line in ipairs(hooked) do out(" ", line) end
	out("Now open Edit Mode (Esc > Edit Mode) and close it again. Each route that")
	out("fires is reported. While it is open a blue test box should appear: try dragging it.")
	out("|cffffcc00/reload|r afterwards: the hooks cannot be removed.")
end

local function editModeProbe(arg)
	local sub = ((arg or ""):match("^(%S*)") or ""):lower()
	if sub ~= "" and sub ~= "watch" then
		out("|cffff5555Unknown editmode probe '" .. sub .. "'.|r Usage: /dyruprobe editmode [watch]")
		return
	end
	header("Edit Mode")
	local record = DyrutilitiesProbeDB.editmode or {}
	DyrutilitiesProbeDB.editmode = record

	local manager = EditModeManagerFrame
	record.manager = manager ~= nil
	out("EditModeManagerFrame:", yn(manager ~= nil), manager and ("protected: " .. ask(manager, "IsProtected")) or "")
	record.eventRegistry = type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function"
	out("EventRegistry:RegisterCallback:", yn(record.eventRegistry))

	record.systems = {}
	local systems = Enum and Enum.EditModeSystem
	if type(systems) == "table" then
		local names = {}
		for key, value in pairs(systems) do names[#names + 1] = tostring(key) .. "=" .. tostring(value) end
		table.sort(names)
		record.systems = names
		out("Enum.EditModeSystem (" .. #names .. "):", table.concat(names, ", "))
		local hits = {}
		for _, entry in ipairs(names) do
			if entry:find("[Ll]oot") or entry:find("[Aa]lert") then hits[#hits + 1] = entry end
		end
		record.lootSystems = hits
		out("  loot/alert systems:", #hits > 0 and ("|cff40ff40" .. table.concat(hits, ", ") .. "|r")
			or "|cffffcc00none|r - Edit Mode has no native loot or alert system")
	else
		out("Enum.EditModeSystem: |cffff5555absent|r")
	end

	record.cEditMode = functionMembers(C_EditMode)
	out("C_EditMode:", #record.cEditMode > 0 and table.concat(record.cEditMode, ", ") or "absent or empty")

	if type(manager) == "table" then
		record.managerMethods = functionMembers(manager, "[Rr]egister")
		for _, m in ipairs(functionMembers(manager, "[Ss]ystem")) do record.managerMethods[#record.managerMethods + 1] = m end
		out("Manager register/system methods:", #record.managerMethods > 0
			and table.concat(record.managerMethods, ", ") or "none")

		local registered = {}
		if type(manager.registeredSystemFrames) == "table" then
			for _, frame in pairs(manager.registeredSystemFrames) do
				registered[#registered + 1] = frameName(frame)
			end
			table.sort(registered)
		end
		record.registered = registered
		out("Registered system frames (" .. #registered .. "):", table.concat(registered, ", "))
		record.accountSettings = type(manager.AccountSettings) == "table"
		out("AccountSettings panel (the 'show' checkboxes):", yn(record.accountSettings))
	end

	if sub == "watch" then
		editModeWatch()
	else
		out("Next: |cffffcc00/dyruprobe editmode watch|r, then open and close Edit Mode.")
	end
end

--------------------------------------------------------------------------------
-- Equipped gear (SPEC F-2, Enchant Finder)
--
-- Wear at least one enchanted and one unenchanted item, a shield or off-hand
-- item if you have one, then run it. Out of combat, and once in combat if
-- you can, since secrecy may differ.
--------------------------------------------------------------------------------

local ENCHANT_SLOTS = {
	"HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot", "WristSlot", "HandsSlot",
	"LegsSlot", "FeetSlot", "MainHandSlot", "SecondaryHandSlot", "RangedSlot",
	"Finger0Slot", "Finger1Slot",
}

--- A link with its pipes doubled, so chat prints it raw instead of as a link.
local function rawLink(link)
	if type(link) ~= "string" then return show(link) end
	return (link:gsub("|", "||"))
end

local function enchantField(link)
	if type(link) ~= "string" then return nil end
	local fields = link:match("item:([%-%d:]*)")
	if not fields then return nil end
	local _, enchant = fields:match("^(%-?%d*):(%-?%d*)")
	return enchant
end

local function call(fn, ...)
	if type(fn) ~= "function" then return false, "(absent)" end
	return pcall(fn, ...)
end

local function enchantsProbe()
	header("Equipped gear (Enchant Finder)")
	local record = { timestamp = date("%Y-%m-%d %H:%M:%S"), slots = {} }
	record.inCombat = type(InCombatLockdown) == "function" and InCombatLockdown() and true or false

	record.api = {}
	for _, path in ipairs({ "GetInventorySlotInfo", "GetInventoryItemLink", "GetInventoryItemQuality",
		"GetInventoryItemTexture", "GetInventoryItemID", "C_Item.GetItemInfoInstant", "GetItemInfoInstant",
		"C_Item.GetItemInfo", "UnitLevel", "GetMaxPlayerLevel", "GetMaxLevelForPlayerExpansion",
		"GameTooltip.SetInventoryItem", "ITEM_QUALITY_COLORS", "INVSLOT_RANGED",
		"Enum.ItemClass", "Enum.ItemWeaponSubclass", "C_TooltipInfo.GetInventoryItem",
		"C_Spell.GetSpellName", "C_Spell.GetSpellTexture", "C_Item.GetItemNameByID", "C_Item.GetItemIconByID",
		"GameTooltip.SetSpellByID", "GameTooltip.SetItemByID" }) do
		record.api[path] = exists(path)
		out(path, yn(record.api[path]))
	end

	record.events = {}
	for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "UNIT_INVENTORY_CHANGED" }) do
		record.events[event] = eventExists(event)
		out("event", event, yn(record.events[event]))
	end

	local okLevel, level = call(UnitLevel, "player")
	record.level = { ok = okLevel, secret = isSecret(level), value = (not isSecret(level)) and level or nil }
	out("UnitLevel(\"player\"):", okLevel and show(level) or tostring(level), "secret:", yn(isSecret(level)))
	local okMax, maxLevel = call(GetMaxPlayerLevel)
	record.maxLevel = okMax and not isSecret(maxLevel) and maxLevel or nil
	out("GetMaxPlayerLevel():", okMax and show(maxLevel) or tostring(maxLevel))

	local weapon = Enum and Enum.ItemWeaponSubclass
	if type(weapon) == "table" then
		record.weaponSubclass = { Wand = weapon.Wand, Fishingpole = weapon.Fishingpole, Bows = weapon.Bows }
		out("Enum.ItemWeaponSubclass Wand / Fishingpole:", show(weapon.Wand), show(weapon.Fishingpole))
	end
	if type(Enum) == "table" and type(Enum.ItemClass) == "table" then
		record.weaponClass = Enum.ItemClass.Weapon
		out("Enum.ItemClass.Weapon:", show(Enum.ItemClass.Weapon))
	end

	local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	for _, slotName in ipairs(ENCHANT_SLOTS) do
		local entry = { slotName = slotName }
		record.slots[#record.slots + 1] = entry
		local okId, id = call(GetInventorySlotInfo, slotName)
		entry.idOk, entry.id, entry.idSecret = okId, (okId and not isSecret(id)) and id or nil, isSecret(id)
		if not okId or type(id) ~= "number" then
			entry.error = tostring(id)
			out(slotName, "|cffff5555no slot|r", tostring(id))
		else
			local okLink, link = call(GetInventoryItemLink, "player", id)
			entry.linkSecret = isSecret(link)
			if entry.linkSecret then
				out(slotName, "#" .. id, "link |cffff5555<secret>|r")
			elseif not okLink or link == nil then
				entry.empty = true
				out(slotName, "#" .. id, "|cff808080empty|r")
			else
				entry.link = rawLink(link)
				entry.enchantField = enchantField(link)
				local okQ, quality = call(GetInventoryItemQuality, "player", id)
				entry.qualitySecret = isSecret(quality)
				entry.quality = okQ and not entry.qualitySecret and quality or nil
				local okI, _, _, _, equipLoc, _, classID, subclassID = call(getInstant, link)
				entry.instantOk = okI
				entry.equipLocSecret = isSecret(equipLoc)
				entry.equipLoc = okI and not isSecret(equipLoc) and equipLoc or nil
				entry.classID = okI and not isSecret(classID) and classID or nil
				entry.subclassID = okI and not isSecret(subclassID) and subclassID or nil
				out(slotName, "#" .. id, "enchant field:", "|cffffcc00" .. tostring(entry.enchantField) .. "|r",
					"quality:", entry.qualitySecret and "<secret>" or show(entry.quality),
					"equipLoc:", entry.equipLocSecret and "<secret>" or show(entry.equipLoc),
					"class:", show(entry.classID) .. "/" .. show(entry.subclassID))
				out("   ", link, "raw:", entry.link)
			end
		end
	end

	-- A sample of Enchant Finder's data (EnchantData.lua): do the IDs from
	-- Wowhead's Forever database resolve on this client? Items may be uncached
	-- on first ask: run it twice if they come back nil.
	record.ids = {}
	local samples = {
		{ "spell", 1248805, "Enchant Weapon - Revelation (Forever-new)" },
		{ "spell", 13931, "Enchant Bracer - Deflection" },
		{ "spell", 20034, "Enchant Weapon - Crusader" },
		{ "spell", 1249059, "Enchant Necklace - Agility (Forever-new)" },
		{ "spell", 1219579, "Enchant Off-Hand - Wisdom" },
		{ "item", 18329, "Arcanum of Rapidity" },
		{ "item", 252436, "Mystic Medium Armor Kit (Forever-new)" },
		{ "item", 279272, "SAF-T Ultra Precision Scope (Forever-new)" },
		{ "item", 18169, "Flame Mantle of the Dawn" },
	}
	for _, sample in ipairs(samples) do
		local kind, id, expected = sample[1], sample[2], sample[3]
		local ok, name
		if kind == "spell" then
			ok, name = call(C_Spell and C_Spell.GetSpellName or GetSpellInfo, id)
		else
			ok, name = call(C_Item and C_Item.GetItemNameByID, id)
		end
		local secret = isSecret(name)
		record.ids[#record.ids + 1] = { kind = kind, id = id, ok = ok, secret = secret,
			name = (ok and not secret) and name or nil, expected = expected }
		out(kind, id, "->", secret and "<secret>" or show(name), "|cff808080(Wowhead: " .. expected .. ")|r")
	end

	DyrutilitiesProbeDB.enchants = record
	out("Saved to DyrutilitiesProbeDB.enchants; /reload to write it to disk.")
	out("Check by eye: is the enchant field non-zero exactly on the items you know are enchanted?")
end

--------------------------------------------------------------------------------
-- Target cast bar (SPEC §11, F-3)
--
-- The target's cast bar lands in a different place for a friendly NPC, an
-- enemy and a player. Questions: which frame it is, what Blizzard calls to
-- place it (and when), whether a frame of ours can hold it in one place against
-- that, and whether its scale and width can be changed and stay changed.
--
-- Survey reads only. `watch` and `move` install post-hooks on the bar's own
-- methods; hooks cannot be removed, so they go inert behind flags and a
-- /reload clears them.
--------------------------------------------------------------------------------

local CASTBAR_LOG_MAX = 300
local CASTBAR_MOVE_SECONDS = 120
local CASTBAR_HOOKED_METHODS = { "SetPoint", "SetAllPoints", "SetWidth", "SetSize", "SetScale", "SetParent",
	"SetPointsOffset", "AdjustPointsOffset", "ClearPointsOffset" }
local CASTBAR_MOVERS = { SetPoint = true, SetAllPoints = true, SetParent = true,
	SetPointsOffset = true, AdjustPointsOffset = true, ClearPointsOffset = true }
local CASTBAR_FIELDS = {
	"unit", "showCastbar", "castBarOnSide", "isInEditMode", "look", "showTradeSkills",
	"showShield", "iconWhenNoninterruptible", "attachedToSystem", "auraRows",
}

local function castBar()
	local bar = _G.TargetFrameSpellBar
	if type(bar) ~= "table" and type(_G.TargetFrame) == "table" then bar = _G.TargetFrame.spellbar end
	if type(bar) == "table" and type(bar.GetObjectType) == "function" then return bar end
	return nil
end

--- What kind of unit the target is, every read checked for secrecy.
local function targetKind()
	if type(UnitExists) ~= "function" then return "UnitExists absent" end
	local ok, exists = pcall(UnitExists, "target")
	if not ok then return "UnitExists errored" end
	if isSecret(exists) then return "UnitExists secret" end
	if not exists then return "no target" end
	local parts = {}
	local function flag(label, fn, ...)
		if type(fn) ~= "function" then parts[#parts + 1] = label .. ":absent" return end
		local okF, value = pcall(fn, ...)
		if not okF then
			parts[#parts + 1] = label .. ":error"
		elseif isSecret(value) then
			parts[#parts + 1] = label .. ":secret"
		else
			parts[#parts + 1] = label .. ":" .. (value and "yes" or "no")
		end
	end
	flag("player", UnitIsPlayer, "target")
	flag("enemy", UnitCanAttack, "player", "target")
	flag("friend", UnitIsFriend, "player", "target")
	return table.concat(parts, " ")
end

--- The nearest caller outside this file, from a hook.
local function caller()
	if type(debugstack) ~= "function" then return "(no debugstack)" end
	local ok, stack = pcall(debugstack, 2, 8, 0)
	if not ok or type(stack) ~= "string" then return "(debugstack failed)" end
	for line in stack:gmatch("[^\n]+") do
		if not line:find("Dyrutilities_Probe") and not line:find("%[C%]") then
			return (line:gsub("^%s+", ""):gsub("Interface[/\\]AddOns[/\\]", ""):sub(1, 140))
		end
	end
	return "(only C or probe frames on the stack)"
end

local function barState(bar)
	return string.format("points %s | size %s | scale %s | shown %s",
		pointsText(readPoints(bar)), ask(bar, "GetSize"), ask(bar, "GetScale"), ask(bar, "IsShown"))
end

local function castBarRecord()
	DyrutilitiesProbeDB.castbar = DyrutilitiesProbeDB.castbar or {}
	local record = DyrutilitiesProbeDB.castbar
	record.log = record.log or {}
	return record
end

local function castBarLog(line, quiet)
	local record = castBarRecord()
	if #record.log >= CASTBAR_LOG_MAX then table.remove(record.log, 1) end
	record.log[#record.log + 1] = date("%H:%M:%S") .. " " .. line
	if not quiet then out(line) end
end

-- One set of hooks serves both `watch` and `move`.
local castBarHooks = { installed = false, watching = false, printed = 0 }
local castBarMove = nil   -- { anchor, scale, width, holding, reanchors, held, lost, ... } while `move` runs

local function holdCastBar(bar)
	local move = castBarMove
	if not move or not move.holding or move.placing then return end
	move.placing = true
	pcall(bar.ClearAllPoints, bar)
	pcall(bar.SetPoint, bar, "CENTER", move.anchor, "CENTER", 0, 0)
	move.placing = false
	move.reanchors = move.reanchors + 1
end

local function installCastBarHooks(bar)
	if castBarHooks.installed then return true end
	if type(hooksecurefunc) ~= "function" then return false end
	for _, method in ipairs(CASTBAR_HOOKED_METHODS) do
		if type(bar[method]) == "function" then
			hooksecurefunc(bar, method, function(_, ...)
				local ours = castBarMove and castBarMove.placing
				if castBarHooks.watching and not ours then
					local args = {}
					for i = 1, math.min(select("#", ...), 5) do args[i] = show((select(i, ...))) end
					local line = string.format("%s(%s) from %s [target %s]", method,
						table.concat(args, ", "), caller(), targetKind())
					castBarHooks.printed = castBarHooks.printed + 1
					castBarLog(line, castBarHooks.printed > 40)
				end
				if not ours and CASTBAR_MOVERS[method] then
					holdCastBar(bar)
				end
				if castBarMove and castBarMove.holding and not ours then
					if method == "SetScale" then castBarMove.scaleResets = castBarMove.scaleResets + 1 end
					if method == "SetWidth" or method == "SetSize" then
						castBarMove.widthResets = castBarMove.widthResets + 1
					end
				end
			end)
		end
	end
	-- Snapshots when a cast actually shows, and when the target changes.
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START",
		"UNIT_SPELLCAST_EMPOWER_START" }) do
		if eventExists(event) then events:RegisterEvent(event) end
	end
	events:SetScript("OnEvent", function(_, event, unit)
		if event ~= "PLAYER_TARGET_CHANGED" and unit ~= "target" then return end
		if not castBarHooks.watching and not (castBarMove and castBarMove.holding) then return end
		C_Timer.After(0.05, function()
			local line = event .. " [target " .. targetKind() .. "] " .. barState(bar)
			local move = castBarMove
			if move and move.holding and event ~= "PLAYER_TARGET_CHANGED" then
				local first = readPoints(bar)[1]
				local held = first and first[2] == move.anchor
				if held then move.held = move.held + 1 else move.lost = move.lost + 1 end
				line = line .. (held and " |cff40ff40HELD|r" or " |cffff5555NOT HELD|r")
					.. " scale now " .. ask(bar, "GetScale") .. ", width now " .. ask(bar, "GetWidth")
			end
			castBarLog(line)
		end)
	end)
	castBarHooks.installed = true
	return true
end

local function castBarSurvey(bar, record)
	header("Target cast bar")
	record.survey = {}
	local survey = record.survey
	survey.targetFrameSpellBarGlobal = type(_G.TargetFrameSpellBar) == "table"
	survey.targetFrameSpellbarField = type(_G.TargetFrame) == "table" and type(_G.TargetFrame.spellbar) == "table"
	survey.sameFrame = survey.targetFrameSpellBarGlobal and survey.targetFrameSpellbarField
		and _G.TargetFrameSpellBar == _G.TargetFrame.spellbar
	out("  TargetFrameSpellBar global:", yn(survey.targetFrameSpellBarGlobal),
		" TargetFrame.spellbar:", yn(survey.targetFrameSpellbarField), " same frame:", yn(survey.sameFrame))
	if not bar then
		out("  |cffff5555No target cast bar found.|r Try /dyruprobe globals [Ss]pell[Bb]ar")
		return
	end

	survey.bar = survey.targetFrameSpellBarGlobal and describeFrame("TargetFrameSpellBar")
		or { points = pointsText(readPoints(bar)), parent = ask(bar, "GetParent"), protected = ask(bar, "IsProtected") }
	survey.targetFrame = describeFrame("TargetFrame")
	survey.target = targetKind()
	out("  target now:", survey.target)

	survey.fields = {}
	for _, key in ipairs(CASTBAR_FIELDS) do survey.fields[key] = show(bar[key]) end
	local fieldText = {}
	for _, key in ipairs(CASTBAR_FIELDS) do fieldText[#fieldText + 1] = key .. "=" .. survey.fields[key] end
	out("  fields:", table.concat(fieldText, " "))

	survey.barMethods = functionMembers(bar, "[Pp]osition")
	for _, pattern in ipairs({ "[Aa]nchor", "[Ll]ook", "[Aa]djust", "[Ww]idth", "[Ss]cale", "[Ss]ide", "[Ll]ayout" }) do
		for _, name in ipairs(functionMembers(bar, pattern)) do survey.barMethods[#survey.barMethods + 1] = name end
	end
	out("  bar methods (position/anchor/look/adjust/width/scale/side/layout):",
		#survey.barMethods > 0 and table.concat(survey.barMethods, ", ") or "none")
	survey.targetFrameMethods = {}
	if type(_G.TargetFrame) == "table" then
		for _, pattern in ipairs({ "[Ss]pell[Bb]ar", "[Cc]ast", "[Aa]ura[Pp]osition", "UpdateAuras", "[Ll]ayout" }) do
			for _, name in ipairs(functionMembers(_G.TargetFrame, pattern)) do
				survey.targetFrameMethods[#survey.targetFrameMethods + 1] = name
			end
		end
	end
	out("  TargetFrame methods (spellbar/cast/aura position/layout):",
		#survey.targetFrameMethods > 0 and table.concat(survey.targetFrameMethods, ", ") or "none")

	survey.globals = {}
	for _, pattern in ipairs({ "[Ss]pell[Bb]ar", "^Target_", "CastingBar", "CastBar" }) do
		local names = globalNames(pattern)
		survey.globals[pattern] = names
		local shown = {}
		for i = 1, math.min(#names, 25) do shown[i] = names[i] end
		out(" ", pattern, "->", #names > 0 and (table.concat(shown, ", ") .. (#names > 25 and " ..." or ""))
			or "|cff808080none|r")
	end

	-- Its pieces: if they have fixed widths, a wider bar may look wrong.
	survey.children = {}
	local okC, children = pcall(function() return { bar:GetChildren() } end)
	if okC then
		for _, child in ipairs(children) do
			survey.children[#survey.children + 1] = frameName(child) .. " " .. ask(child, "GetSize")
		end
	end
	survey.regions = {}
	local okR, regions = pcall(function() return { bar:GetRegions() } end)
	if okR then
		for _, region in ipairs(regions) do
			local key
			for k, v in pairs(bar) do if v == region and type(k) == "string" then key = k break end end
			survey.regions[#survey.regions + 1] = (key or frameName(region)) .. " " .. ask(region, "GetSize")
				.. " pts:" .. ask(region, "GetNumPoints")
		end
	end
	out("  children:", #survey.children > 0 and table.concat(survey.children, "; ") or "none")
	out("  regions:", #survey.regions > 0 and table.concat(survey.regions, "; ") or "none")

	local parent = bar.GetParent and bar:GetParent()
	local siblings = {}
	if parent and type(parent.GetChildren) == "function" then
		local okS, list = pcall(function() return { parent:GetChildren() } end)
		if okS then siblings = list end
	end
	survey.anchoredToBar = framesAnchoredTo(bar, siblings)
	out("  frames anchored to the bar:", #survey.anchoredToBar > 0 and table.concat(survey.anchoredToBar, ", ")
		or "none")

	survey.editModeSettings = {}
	local setting = _G.Enum and _G.Enum.EditModeUnitFrameSetting
	if type(setting) == "table" then
		for key, value in pairs(setting) do
			if type(key) == "string" and key:find("[Cc]ast") then
				survey.editModeSettings[#survey.editModeSettings + 1] = key .. "=" .. show(value)
			end
		end
		table.sort(survey.editModeSettings)
	end
	out("  Edit Mode unit frame cast settings:", #survey.editModeSettings > 0
		and table.concat(survey.editModeSettings, ", ") or "none")
	out("Next: |cffffcc00/dyruprobe castbar watch|r, then target casters of each kind.")
end

local function castBarWatch(bar)
	if not installCastBarHooks(bar) then out("|cffff5555hooksecurefunc is absent.|r") return end
	castBarHooks.watching = not castBarHooks.watching
	if not castBarHooks.watching then
		out("Stopped watching. The log is in DyrutilitiesProbeDB.castbar.log; /reload to write it.")
		return
	end
	castBarHooks.printed = 0
	castBarLog("watch started [target " .. targetKind() .. "] " .. barState(bar))
	out("Watching the target cast bar. Target a casting |cffffcc00enemy|r, a casting |cffffcc00friendly NPC|r")
	out("and a casting |cffffcc00player|r. Each call that moves or sizes the bar is reported with its")
	out("caller (the first 40 in chat, all in the log). Again to stop; /reload to save.")
end

local function castBarMoveTest(bar, record)
	if castBarMove then out("A move test is already running.") return end
	if InCombatLockdown() then out("Out of combat, please: the test starts by moving the bar.") return end
	if not installCastBarHooks(bar) then out("|cffff5555hooksecurefunc is absent.|r") return end

	local original = {
		points = readPoints(bar),
		scale = select(2, pcall(bar.GetScale, bar)),
		width = select(2, pcall(bar.GetWidth, bar)),
	}
	local anchor = CreateFrame("Frame", "DyrutilitiesProbeCastBarAnchor", UIParent)
	anchor:SetSize(260, 40)
	anchor:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
	anchor:SetFrameStrata("BACKGROUND")
	local bg = anchor:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(anchor)
	bg:SetColorTexture(0.1, 0.5, 1, 0.35)

	castBarMove = { anchor = anchor, holding = true, reanchors = 0, held = 0, lost = 0,
		scaleResets = 0, widthResets = 0 }
	holdCastBar(bar)
	castBarMove.reanchors = 0
	-- Scale and width: set once, then count whether Blizzard sets them back.
	local testWidth = (type(original.width) == "number" and not isSecret(original.width))
		and original.width + 60 or nil
	castBarMove.placing = true
	local okScale, scaleErr = pcall(bar.SetScale, bar, 1.3)
	local okWidth, widthErr = true, nil
	if testWidth then okWidth, widthErr = pcall(bar.SetWidth, bar, testWidth) end
	castBarMove.placing = false
	castBarLog("move started: anchored to the blue box, scale 1.3 " .. (okScale and "set" or ("failed " .. tostring(scaleErr)))
		.. ", width " .. tostring(testWidth) .. " " .. (okWidth and "set" or ("failed " .. tostring(widthErr))))
	out("For " .. CASTBAR_MOVE_SECONDS .. " seconds the target's cast bar should appear in the |cff66aaffblue box|r")
	out("below the centre of the screen, a little bigger and wider than usual. Target a casting")
	out("enemy, friendly NPC and player; try one in combat too. Each cast reports HELD or NOT HELD.")

	C_Timer.After(CASTBAR_MOVE_SECONDS, function()
		local move = castBarMove
		move.holding = false
		move.placing = true
		restorePoints(bar, original.points)
		if type(original.scale) == "number" then pcall(bar.SetScale, bar, original.scale) end
		if type(original.width) == "number" then pcall(bar.SetWidth, bar, original.width) end
		move.placing = false
		local adjusted = "no AdjustPosition"
		if type(bar.AdjustPosition) == "function" then
			local ok, err = pcall(bar.AdjustPosition, bar)
			adjusted = ok and "AdjustPosition ran" or ("AdjustPosition errored: " .. tostring(err))
		end
		anchor:Hide()
		record.move = {
			reanchors = move.reanchors, held = move.held, lost = move.lost,
			scaleResets = move.scaleResets, widthResets = move.widthResets,
			restored = barState(bar), adjusted = adjusted, blocked = #blocked,
		}
		castBarLog(string.format("move ended: Blizzard re-placed it %d times (each undone), casts held %d, "
			.. "not held %d; Blizzard set scale %d times, width %d times; %s. Restored: %s",
			move.reanchors, move.held, move.lost, move.scaleResets, move.widthResets, adjusted, barState(bar)))
		out("Blocked actions so far (all probes):", #blocked, "  /reload to save the results.")
		castBarMove = nil
	end)
end

-- Where a frame is on the screen, in screen pixels (rect times effective
-- scale), so frames of different scales compare directly.
local function screenRect(frame)
	if type(frame) ~= "table" or type(frame.GetRect) ~= "function" then return nil end
	local ok, left, bottom, width, height = pcall(frame.GetRect, frame)
	local okS, scale = pcall(frame.GetEffectiveScale, frame)
	if not (ok and okS and type(left) == "number" and type(scale) == "number") then return nil end
	if issecretvalue and (issecretvalue(left) or issecretvalue(scale)) then return nil end
	local rect = { left = left * scale, bottom = bottom * scale, width = width * scale, height = height * scale }
	rect.cx, rect.cy = rect.left + rect.width / 2, rect.bottom + rect.height / 2
	return rect
end

local function rectText(rect)
	if not rect then return "unreadable" end
	return string.format("centre %.1f, %.1f  size %.1f x %.1f  left %.1f bottom %.1f",
		rect.cx, rect.cy, rect.width, rect.height, rect.left, rect.bottom)
end

-- Compares the bar with Target Cast Bar's Edit Mode handle on screen: run with
-- the feature on and the handle moved at least once.
local function castBarCompare(bar, record)
	header("Target cast bar vs its handle")
	local result = { time = date and date("%H:%M:%S") or "?", target = targetKind() }
	local anchor = _G.DyrutilitiesTargetCastBarAnchor
	local uiScale = UIParent:GetEffectiveScale()
	result.uiScale = show(uiScale)
	result.bar = rectText(screenRect(bar))
	result.handle = rectText(screenRect(anchor))
	result.barPoints = pointsText(readPoints(bar))
	result.handlePoints = anchor and pointsText(readPoints(anchor)) or "no handle frame"
	result.barScale = ask(bar, "GetScale")
	result.barEffectiveScale = ask(bar, "GetEffectiveScale")
	result.barSize = ask(bar, "GetSize")
	result.barShown = ask(bar, "IsShown")
	result.targetFrameScale = ask(_G.TargetFrame, "GetScale")
	result.targetFrameEffectiveScale = ask(_G.TargetFrame, "GetEffectiveScale")
	local b, h = screenRect(bar), screenRect(anchor)
	if b and h then
		result.offset = string.format("%.1f, %.1f screen px (%.1f, %.1f UI units)",
			b.cx - h.cx, b.cy - h.cy, (b.cx - h.cx) / uiScale, (b.cy - h.cy) / uiScale)
		result.sizeRatio = string.format("%.3f x %.3f", b.width / h.width, b.height / h.height)
	end
	for _, key in ipairs({ "Icon", "Text", "Border", "BorderShield", "Spark" }) do
		if type(bar[key]) == "table" then result["piece " .. key] = rectText(screenRect(bar[key])) end
	end
	local keys = {}
	for key in pairs(result) do keys[#keys + 1] = key end
	table.sort(keys)
	for _, key in ipairs(keys) do out("  " .. key .. ":", tostring(result[key])) end
	record.compare = result
	out("Saved to DyrutilitiesProbeDB.castbar.compare; /reload to write it to disk.")
end

local CASTBAR_USAGE = "Usage: /dyruprobe castbar [watch | move | compare | clear]"

local function castBarProbe(arg)
	local sub = ((arg or ""):match("^(%S*)") or ""):lower()
	local record = castBarRecord()
	local bar = castBar()
	if sub == "" then castBarSurvey(bar, record) out(CASTBAR_USAGE) return end
	if sub == "clear" then record.log = {} out("Cast bar log emptied.") return end
	if sub == "compare" then castBarCompare(bar, record) return end
	if sub ~= "watch" and sub ~= "move" then
		out("|cffff5555Unknown castbar probe '" .. sub .. "'.|r")
		out(CASTBAR_USAGE)
		return
	end
	if not bar then out("|cffff5555No target cast bar found.|r Run /dyruprobe castbar first.") return end
	if sub == "watch" then castBarWatch(bar) else castBarMoveTest(bar, record) end
end

--------------------------------------------------------------------------------
-- Tank role (feature F-4): can the addon see Righteous Fury on the player,
-- and can it set the Group Finder roles? Every read is secrecy-checked: the
-- player's own health is secret even out of combat, so auras may be too.
--------------------------------------------------------------------------------

local RIGHTEOUS_FURY_IDS = { 25780 }   -- vanilla's ID; Forever's is unconfirmed
local RIGHTEOUS_FURY_NAME = "Righteous Fury"
local TANKROLE_LOG_MAX = 300
local TANKROLE_SET_SECONDS = 5

local TANKROLE_APIS = {
	"C_UnitAuras.GetPlayerAuraBySpellID", "C_UnitAuras.GetAuraDataByIndex",
	"C_UnitAuras.GetAuraDataBySpellName", "C_UnitAuras.GetAuraDataByAuraInstanceID",
	"AuraUtil.ForEachAura", "UnitBuff", "UnitAura",
	"C_Spell.GetSpellInfo", "C_Spell.GetSpellName", "IsPlayerSpell",
	"C_LFGListRoles.GetRoles", "C_LFGListRoles.GetSavedRoles", "C_LFGListRoles.SetRoles",
	"C_LFGList.HasActiveEntryInfo", "LFGListingFrame", "UnitGetAvailableRoles",
	"GetLFGRoles", "SetLFGRoles",   -- retail's finder; not what Forever's uses
	"UnitSetRole", "UnitGroupRolesAssigned",
}
local TANKROLE_EVENTS = {
	"UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED", "LFG_LIST_ROLE_UPDATE", "LFG_LIST_ACTIVE_ENTRY_UPDATE",
	"PLAYER_ROLES_ASSIGNED", "ROLE_CHANGED_INFORM",
}

local function tankRoleRecord()
	DyrutilitiesProbeDB.tankrole = DyrutilitiesProbeDB.tankrole or {}
	local record = DyrutilitiesProbeDB.tankrole
	record.log = record.log or {}
	return record
end

local function tankRoleLog(line)
	local record = tankRoleRecord()
	if #record.log >= TANKROLE_LOG_MAX then table.remove(record.log, 1) end
	record.log[#record.log + 1] = date("%H:%M:%S") .. " " .. line
	out(line)
end

local function inCombat()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local function auraText(aura)
	if isSecret(aura) then return "|cffff5555<secret aura table>|r" end
	if type(aura) ~= "table" then return show(aura) end
	return string.format("%s (spell %s, instance %s)", show(aura.name), show(aura.spellId), show(aura.auraInstanceID))
end

--- Whether an aura is Righteous Fury, by ID or by name. nil when neither can
-- be read. Secret values are never compared: that can error.
local function isRighteousFury(aura)
	if type(aura) ~= "table" or isSecret(aura) then return nil end
	local id, name = aura.spellId, aura.name
	if not isSecret(id) and type(id) == "number" then
		for _, rf in ipairs(RIGHTEOUS_FURY_IDS) do
			if id == rf then return true end
		end
	end
	if not isSecret(name) and name == RIGHTEOUS_FURY_NAME then return true end
	if isSecret(id) and isSecret(name) then return nil end
	return false
end

local function rfMark(aura)
	local verdict = isRighteousFury(aura)
	if verdict then return " |cff40ff40<- Righteous Fury|r" end
	if verdict == nil then return " |cffff5555(can't tell)|r" end
	return ""
end

--- Righteous Fury by the direct lookup the module would use: true, false, or
-- a reason string.
local function rfLookup()
	local lookup = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
	if type(lookup) ~= "function" then return "(no GetPlayerAuraBySpellID)" end
	for _, id in ipairs(RIGHTEOUS_FURY_IDS) do
		local ok, aura = pcall(lookup, id)
		if not ok then return "error: " .. tostring(aura) end
		if isSecret(aura) then return "secret" end
		if aura ~= nil then return true end
	end
	return false
end

local function lfgApi(name)
	return type(C_LFGListRoles) == "table" and C_LFGListRoles[name] or nil
end

--- The Group Finder roles, from C_LFGListRoles: what Forever's finder uses
-- (Blizzard_GroupFinder_VanillaStyle). `getter` defaults to GetRoles.
local function lfgRoles(getter)
	getter = getter or "GetRoles"
	local ok, roles = call(lfgApi(getter))
	if not ok then return "(" .. getter .. " " .. tostring(roles) .. ")" end
	if isSecret(roles) then return "|cffff5555<secret>|r" end
	if type(roles) ~= "table" then return "(" .. getter .. " returned " .. show(roles) .. ")" end
	return string.format("tank %s, healer %s, damage %s", show(roles.tank), show(roles.healer), show(roles.dps))
end

--- Whether the player is listed in the Group Finder.
local function lfgListing()
	local ok, active = call(C_LFGList and C_LFGList.HasActiveEntryInfo)
	if not ok then return "(HasActiveEntryInfo " .. tostring(active) .. ")" end
	if isSecret(active) then return "|cffff5555<secret>|r" end
	return active and "listed" or "not listed"
end

--- The finder window's own role checkboxes, to see whether the UI follows.
local function roleBoxes()
	local buttons = type(LFGListingFrame) == "table" and LFGListingFrame.SoloRoleButtons
	if type(buttons) ~= "table" then return "(no LFGListingFrame.SoloRoleButtons)" end
	local parts = {}
	for _, role in ipairs({ "Tank", "Healer", "DPS" }) do
		local button = buttons[role]
		local check = type(button) == "table" and button.CheckButton
		if type(check) == "table" and type(check.GetChecked) == "function" then
			local ok, value = pcall(check.GetChecked, check)
			parts[#parts + 1] = role .. " " .. (ok and show(value) or "error")
		else
			parts[#parts + 1] = role .. " (no box)"
		end
	end
	return table.concat(parts, ", ")
end

local function tankRoleSurvey(record)
	header("Tank role (F-4)")
	local survey = { timestamp = date("%Y-%m-%d %H:%M:%S"), inCombat = inCombat(), apis = {}, events = {},
		spells = {}, auras = {} }
	record.survey = survey

	local okClass, _, classFile = call(UnitClass, "player")
	survey.class = okClass and show(classFile) or "unreadable"
	out("Class:", survey.class, " in combat:", yn(survey.inCombat))

	for _, path in ipairs(TANKROLE_APIS) do survey.apis[path] = exists(path) end
	for _, event in ipairs(TANKROLE_EVENTS) do survey.events[event] = eventExists(event) end
	local missing = {}
	for _, path in ipairs(TANKROLE_APIS) do if not survey.apis[path] then missing[#missing + 1] = path end end
	out("APIs absent:", #missing > 0 and table.concat(missing, ", ") or "none")
	missing = {}
	for _, event in ipairs(TANKROLE_EVENTS) do if not survey.events[event] then missing[#missing + 1] = event end end
	out("Events absent:", #missing > 0 and table.concat(missing, ", ") or "none")

	-- The spell: does vanilla's ID name Righteous Fury here, and does the
	-- player know it? A name lookup finds Forever's ID if it differs.
	for _, id in ipairs(RIGHTEOUS_FURY_IDS) do
		local okName, name = call(C_Spell and C_Spell.GetSpellName, id)
		local okKnown, known = call(IsPlayerSpell, id)
		survey.spells[id] = { name = okName and show(name) or "error", known = okKnown and show(known) or "error" }
		out("Spell " .. id .. ":", survey.spells[id].name, " known:", survey.spells[id].known)
	end
	local okInfo, info = call(C_Spell and C_Spell.GetSpellInfo, RIGHTEOUS_FURY_NAME)
	survey.byName = okInfo and (type(info) == "table" and show(info.spellID) or show(info)) or "error"
	out("C_Spell.GetSpellInfo(\"" .. RIGHTEOUS_FURY_NAME .. "\") spell ID:", survey.byName)

	-- The player's buffs, one by one.
	local byIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
	if type(byIndex) == "function" then
		for i = 1, 40 do
			local ok, aura = pcall(byIndex, "player", i, "HELPFUL")
			if not ok then
				survey.auras[#survey.auras + 1] = "error: " .. tostring(aura)
				out("  buff " .. i .. ": |cffff5555error|r", tostring(aura))
				break
			end
			if aura == nil then break end
			local line = auraText(aura) .. rfMark(aura)
			survey.auras[#survey.auras + 1] = line
			out("  buff " .. i .. ":", line)
		end
		out("Buffs read:", #survey.auras)
	end

	survey.lookup = tostring(rfLookup())
	out("GetPlayerAuraBySpellID (Righteous Fury):", survey.lookup)
	local okByName, aura = call(C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName, "player", RIGHTEOUS_FURY_NAME, "HELPFUL")
	survey.lookupByName = okByName and auraText(aura) or tostring(aura)
	out("GetAuraDataBySpellName:", survey.lookupByName)

	survey.roles, survey.savedRoles = lfgRoles(), lfgRoles("GetSavedRoles")
	survey.listing, survey.boxes = lfgListing(), roleBoxes()
	out("Group Finder roles:", survey.roles)
	out("Saved roles:", survey.savedRoles)
	out("Group Finder listing:", survey.listing)
	out("Group Finder boxes:", survey.boxes)
	local okAvail, a, b, c = call(UnitGetAvailableRoles, "player")
	survey.available = okAvail and (show(a) .. ", " .. show(b) .. ", " .. show(c)) or tostring(a)
	out("UnitGetAvailableRoles (tank, healer, damage):", survey.available)

	out("Run this with Righteous Fury on and off, and once in combat. Then try |cffffcc00watch|r and |cffffcc00set|r.")
end

-- `watch`: UNIT_AURA's payload, casts of Righteous Fury, role and queue events.
local tankRoleWatcher = nil
local tankRoleState = { instance = nil, lookup = nil }

local function onTankRoleEvent(_, event, ...)
	if event == "UNIT_AURA" then
		local unit, info = ...
		if unit ~= "player" then return end
		if isSecret(info) then tankRoleLog("UNIT_AURA: |cffff5555payload is secret|r") return end
		if type(info) ~= "table" then
			tankRoleLog("UNIT_AURA: no payload (" .. show(info) .. ")")
		else
			if info.isFullUpdate then tankRoleLog("UNIT_AURA: full update") end
			if isSecret(info.addedAuras) or isSecret(info.removedAuraInstanceIDs) then
				tankRoleLog("UNIT_AURA: |cffff5555added or removed list is secret|r")
				return
			end
			for _, aura in ipairs(info.addedAuras or {}) do
				tankRoleLog("UNIT_AURA added: " .. auraText(aura) .. rfMark(aura))
				if isRighteousFury(aura) and not isSecret(aura.auraInstanceID) then
					tankRoleState.instance = aura.auraInstanceID
				end
			end
			for _, id in ipairs(info.removedAuraInstanceIDs or {}) do
				local isRf = tankRoleState.instance ~= nil and not isSecret(id) and id == tankRoleState.instance
				tankRoleLog("UNIT_AURA removed: instance " .. show(id)
					.. (isRf and " |cff40ff40<- Righteous Fury|r" or ""))
				if isRf then tankRoleState.instance = nil end
			end
		end
		local lookup = rfLookup()
		if lookup ~= tankRoleState.lookup then
			tankRoleLog("Lookup now says Righteous Fury: " .. tostring(lookup) .. " (combat " .. yn(inCombat()) .. ")")
			tankRoleState.lookup = lookup
		end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local unit, _, spellID = ...
		if unit ~= "player" then return end
		if isSecret(spellID) then tankRoleLog("Cast: |cffff5555spell ID is secret|r") return end
		local okName, name = call(C_Spell and C_Spell.GetSpellName, spellID)
		name = okName and name or nil
		local isRf = false
		for _, id in ipairs(RIGHTEOUS_FURY_IDS) do if spellID == id then isRf = true end end
		if isRf or (name and not isSecret(name) and name == RIGHTEOUS_FURY_NAME) then
			tankRoleLog("Cast Righteous Fury: spell " .. show(spellID))
		end
	elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
		tankRoleLog(event == "PLAYER_REGEN_DISABLED" and "-- combat starts --" or "-- combat ends --")
	else
		tankRoleLog(event .. ": roles " .. lfgRoles() .. " | listing " .. lfgListing())
	end
end

local function tankRoleWatch()
	if tankRoleWatcher then
		tankRoleWatcher:UnregisterAllEvents()
		tankRoleWatcher = nil
		tankRoleLog("Watch stopped.")
		return
	end
	tankRoleWatcher = CreateFrame("Frame")
	tankRoleWatcher:SetScript("OnEvent", onTankRoleEvent)
	local registered = {}
	for _, event in ipairs({ "UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED" }) do
		if eventExists(event) then
			local ok = pcall(tankRoleWatcher.RegisterUnitEvent, tankRoleWatcher, event, "player")
			if ok then registered[#registered + 1] = event end
		end
	end
	for _, event in ipairs({ "LFG_LIST_ROLE_UPDATE", "LFG_LIST_ACTIVE_ENTRY_UPDATE", "PLAYER_ROLES_ASSIGNED", "ROLE_CHANGED_INFORM",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
		if eventExists(event) then
			tankRoleWatcher:RegisterEvent(event)
			registered[#registered + 1] = event
		end
	end
	tankRoleState.lookup = rfLookup()
	tankRoleLog("Watch started (" .. table.concat(registered, ", ") .. "). Righteous Fury now: "
		.. tostring(tankRoleState.lookup) .. ". Cast and cancel it, in and out of combat. Again to stop.")
end

-- `set`: set Tank only, read it back, wait, read again, then put the old
-- roles back. Run it once unlisted, once while listed in the Group Finder,
-- and once in combat.
local function tankRoleSet()
	local set, get = lfgApi("SetRoles"), lfgApi("GetRoles")
	if type(set) ~= "function" or type(get) ~= "function" then
		out("|cffff5555C_LFGListRoles.SetRoles or GetRoles is absent.|r")
		return
	end
	local ok, roles = pcall(get)
	if not ok or isSecret(roles) or type(roles) ~= "table"
		or isSecret(roles.tank) or isSecret(roles.healer) or isSecret(roles.dps) then
		out("|cffff5555Can't read the current roles|r, so they couldn't be put back. Not setting.")
		return
	end
	-- A copy: the client may hand out the same table again.
	local old = { tank = roles.tank and true or false, healer = roles.healer and true or false,
		dps = roles.dps and true or false }
	local blockedBefore = #blocked
	-- Setting what is already set would prove nothing: start from Damage.
	if old.tank and not old.healer and not old.dps then
		pcall(set, { tank = false, healer = false, dps = true })
		tankRoleLog("set: already Tank only, so switched to Damage first")
	end
	local updates = 0
	local listener = CreateFrame("Frame")
	listener:SetScript("OnEvent", function() updates = updates + 1 end)
	if eventExists("LFG_LIST_ROLE_UPDATE") then listener:RegisterEvent("LFG_LIST_ROLE_UPDATE") end
	tankRoleLog("set: before " .. lfgRoles() .. " | boxes " .. roleBoxes() .. " | " .. lfgListing() .. " | combat " .. yn(inCombat()))
	local okSet, result = pcall(set, { tank = true, healer = false, dps = false })
	tankRoleLog("SetRoles(tank only): " .. (okSet and ("returned " .. show(result))
		or ("|cffff5555error|r " .. tostring(result))))
	tankRoleLog("  right after: " .. lfgRoles() .. " | saved " .. lfgRoles("GetSavedRoles")
		.. " | boxes " .. roleBoxes())
	local okLoad, errLoad = call(LFGListingFrame and LFGListingFrame.LoadSoloRoles, LFGListingFrame)
	tankRoleLog("  after LoadSoloRoles (" .. (okLoad and "ok" or tostring(errLoad)) .. "): boxes " .. roleBoxes())
	C_Timer.After(TANKROLE_SET_SECONDS, function()
		listener:UnregisterAllEvents()
		tankRoleLog("  after " .. TANKROLE_SET_SECONDS .. " s: " .. lfgRoles() .. " | " .. lfgListing()
			.. " | boxes " .. roleBoxes() .. " | new blocked actions " .. (#blocked - blockedBefore)
			.. " | LFG_LIST_ROLE_UPDATE fired " .. updates .. "x")
		local okBack, errBack = pcall(set, old)
		call(LFGListingFrame and LFGListingFrame.LoadSoloRoles, LFGListingFrame)
		tankRoleLog("  put back: " .. (okBack and lfgRoles() or ("|cffff5555error|r " .. tostring(errBack))))
	end)
end

--------------------------------------------------------------------------------
-- Tank role, buffs (feature F-4): what can addon code learn about the
-- player's own buffs, and where? Folded in from the buff watcher probe.
--
-- The question that decides its design is whether a
-- MISSING buff can be told apart from a HIDDEN one: GetPlayerAuraBySpellID is
-- documented to return nothing in both cases. `watch` records the same set of
-- readings as the player moves between town, group, dungeon and combat.
--
-- Nothing secret is ever compared, used as a key or saved.
--------------------------------------------------------------------------------

local BUFF_DEFAULT = "Righteous Fury"
local BUFF_LOG_MAX = 300

local BUFF_API = {
	"C_UnitAuras.GetAuraDataByIndex", "C_UnitAuras.GetPlayerAuraBySpellID",
	"C_UnitAuras.GetAuraDataBySpellName", "C_UnitAuras.GetAuraDataByAuraInstanceID",
	"C_UnitAuras.GetUnitAuraInstanceIDs", "C_UnitAuras.GetUnitAuras",
	"C_UnitAuras.GetAuraDuration", "C_UnitAuras.AddAuraSound", "AuraUtil.FindAuraByName",
	"C_Secrets.HasSecretRestrictions", "C_Secrets.ShouldAurasBeSecret",
	"C_Secrets.ShouldSpellAuraBeSecret", "C_Secrets.GetSpellAuraSecrecy",
	"C_Secrets.ShouldUnitAuraIndexBeSecret", "C_Secrets.ShouldUnitAuraInstanceBeSecret",
	"C_RestrictedActions.IsAddOnRestrictionActive", "C_RestrictedActions.GetAddOnRestrictionState",
	"Enum.AddOnRestrictionType", "C_Spell.GetSpellInfo", "IsPlayerSpell", "C_SpellBook.IsSpellKnown",
	"IsInInstance", "GetInstanceInfo", "IsInGroup", "IsInRaid", "GetNumGroupMembers",
	"UnitGroupRolesAssigned", "IsResting", "IsMounted", "UnitIsDeadOrGhost", "UnitOnTaxi",
	"GetShapeshiftForm", "PlaySound",
}

local BUFF_EVENTS = {
	"PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE",
	"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ADDON_RESTRICTION_STATE_CHANGED",
	"ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
	"PLAYER_UPDATE_RESTING", "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ROLES_ASSIGNED",
	"UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
}

-- Events after which restrictions may settle a moment later: read again.
local BUFF_REREAD = { PLAYER_ENTERING_WORLD = true, PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true }

local function buffState()
	local state = DyrutilitiesProbeDB.buffs
	if type(state) ~= "table" then
		state = {}
		DyrutilitiesProbeDB.buffs = state
	end
	state.target = state.target or BUFF_DEFAULT
	state.log = state.log or {}
	return state
end

--- Any value as something safe to print, compare and save.
local function plain(value)
	if isSecret(value) then return "<secret>" end
	if value == nil then return "nil" end
	local kind = type(value)
	if kind == "string" or kind == "number" or kind == "boolean" then return value end
	return "<" .. kind .. ">"
end

--- The first result of an API call, as a plain value.
local function reading(path, ...)
	local fn = resolve(path)
	if type(fn) ~= "function" then return "(absent)" end
	local ok, value = pcall(fn, ...)
	if not ok then return "error: " .. tostring(plain(value)) end
	return plain(value)
end

local function field(tbl, key)
	local ok, value = pcall(function() return tbl[key] end)
	if not ok then return "<unreadable>" end
	return plain(value)
end

--- An aura (or the lack of one) as one line: "name #spellID @instance".
local function auraText(aura)
	if isSecret(aura) then return "<secret>" end
	if aura == nil then return "nil" end
	if type(aura) ~= "table" then return "<" .. type(aura) .. ">" end
	return tostring(field(aura, "name")) .. " #" .. tostring(field(aura, "spellId"))
		.. " @" .. tostring(field(aura, "auraInstanceID"))
end

local function auraCall(path, ...)
	local fn = resolve(path)
	if type(fn) ~= "function" then return "(absent)" end
	local ok, aura = pcall(fn, ...)
	if not ok then return "error: " .. tostring(plain(aura)) end
	return auraText(aura)
end

--- A list of instance IDs as plain values, or a word saying why not.
local function idList(list)
	if isSecret(list) then return "<secret>" end
	if list == nil then return "nil" end
	local copy = {}
	local ok = pcall(function()
		for i = 1, #list do copy[i] = plain(list[i]) end
	end)
	if not ok then return "<unreadable>" end
	return copy
end

local function contains(list, value)
	if type(list) ~= "table" or value == nil then return "unknown" end
	local unreadable = false
	for _, entry in ipairs(list) do
		if entry == value then return "yes" end
		if type(entry) ~= "number" then unreadable = true end
	end
	return unreadable and "unknown" or "no"
end

local function resolveTarget(state)
	local id = tonumber(state.target)
	if id then
		state.spellID = id
		local name = reading("C_Spell.GetSpellName", id)
		state.spellName = name ~= "nil" and name or nil
		return
	end
	state.spellName = state.target
	local fn = resolve("C_Spell.GetSpellInfo")
	if type(fn) ~= "function" then return end
	local ok, info = pcall(fn, state.target)
	if ok and not isSecret(info) and type(info) == "table" then
		local spellID = field(info, "spellID")
		if type(spellID) == "number" then state.spellID = spellID end
	end
end

local function contextReading()
	local context = {
		inCombat = reading("InCombatLockdown"),
		affectingCombat = reading("UnitAffectingCombat", "player"),
		inGroup = reading("IsInGroup"),
		inRaid = reading("IsInRaid"),
		groupMembers = reading("GetNumGroupMembers"),
		role = reading("UnitGroupRolesAssigned", "player"),
		resting = reading("IsResting"),
		mounted = reading("IsMounted"),
		deadOrGhost = reading("UnitIsDeadOrGhost", "player"),
		onTaxi = reading("UnitOnTaxi", "player"),
		form = reading("GetShapeshiftForm"),
		encounter = reading("IsEncounterInProgress"),
	}
	if type(IsInInstance) == "function" then
		local ok, inInstance, kind = pcall(IsInInstance)
		context.inInstance = ok and plain(inInstance) or "error"
		context.instanceType = ok and plain(kind) or "error"
	end
	if type(GetInstanceInfo) == "function" then
		local ok, name, kind, difficulty, difficultyName, _, _, _, mapID = pcall(GetInstanceInfo)
		if ok then
			context.instance = table.concat({ tostring(plain(name)), tostring(plain(kind)),
				tostring(plain(difficulty)), tostring(plain(difficultyName)), tostring(plain(mapID)) }, " / ")
		end
	end
	return context
end

local function secrecyReading(spellID)
	local secrecy = {
		hasRestrictions = reading("C_Secrets.HasSecretRestrictions"),
		aurasSecret = reading("C_Secrets.ShouldAurasBeSecret"),
		firstAuraSecret = reading("C_Secrets.ShouldUnitAuraIndexBeSecret", "player", 1, "HELPFUL"),
	}
	if spellID then
		secrecy.watchedSpellSecret = reading("C_Secrets.ShouldSpellAuraBeSecret", spellID)
		secrecy.watchedSpellSecrecy = reading("C_Secrets.GetSpellAuraSecrecy", spellID)
	end
	local types = Enum and Enum.AddOnRestrictionType
	if type(types) == "table" then
		local parts = {}
		for name, value in pairs(types) do
			parts[#parts + 1] = name .. "=" .. tostring(reading("C_RestrictedActions.GetAddOnRestrictionState", value))
		end
		table.sort(parts)
		secrecy.restrictions = table.concat(parts, " ")
	end
	return secrecy
end

--- Every way of asking about the watched buff, plus the whole helpful list.
local function auraReading(state)
	local watched, auras = {}, {}
	local foundInList, listReadable = nil, true

	local getByIndex = resolve("C_UnitAuras.GetAuraDataByIndex")
	if type(getByIndex) == "function" then
		for i = 1, 40 do
			local ok, aura = pcall(getByIndex, "player", i, "HELPFUL")
			if not ok then
				auras[#auras + 1] = "error: " .. tostring(plain(aura))
				listReadable = false
				break
			end
			if not isSecret(aura) and aura == nil then break end
			auras[#auras + 1] = auraText(aura)
			if isSecret(aura) then
				listReadable = false
			else
				local name, spellID = field(aura, "name"), field(aura, "spellId")
				if name == "<secret>" or spellID == "<secret>" then listReadable = false end
				if (state.spellID and spellID == state.spellID) or (state.spellName and name == state.spellName) then
					foundInList = { spellID = spellID, instanceID = field(aura, "auraInstanceID"),
						duration = field(aura, "duration"), expires = field(aura, "expirationTime") }
				end
			end
		end
	else
		listReadable = false
	end

	if foundInList then
		watched.inList = "found"
		watched.duration, watched.expires = foundInList.duration, foundInList.expires
		if type(foundInList.instanceID) == "number" then state.instanceID = foundInList.instanceID end
		if type(foundInList.spellID) == "number" then state.spellID = foundInList.spellID end
	else
		watched.inList = listReadable and "not found" or "unreadable"
	end

	if state.spellID then
		watched.byID = auraCall("C_UnitAuras.GetPlayerAuraBySpellID", state.spellID)
		watched.known = reading("IsPlayerSpell", state.spellID)
	end
	if state.spellName then
		watched.byName = auraCall("C_UnitAuras.GetAuraDataBySpellName", "player", state.spellName, "HELPFUL")
	end

	local ids = "(absent)"
	local getIDs = resolve("C_UnitAuras.GetUnitAuraInstanceIDs")
	if type(getIDs) == "function" then
		local ok, list = pcall(getIDs, "player", "HELPFUL")
		if ok then ids = idList(list) else ids = "error: " .. tostring(plain(list)) end
	end

	-- The possible way round secrecy: an instance ID learned while readable.
	if state.instanceID then
		watched.trackedInstance = state.instanceID
		watched.trackedStillListed = contains(ids, state.instanceID)
		watched.byInstance = auraCall("C_UnitAuras.GetAuraDataByAuraInstanceID", "player", state.instanceID)
	end

	return watched, auras, ids
end

--- A stable text form, to tell whether anything changed since the last entry.
local function serialize(value)
	if type(value) ~= "table" then return tostring(value) end
	local keys = {}
	for key in pairs(value) do keys[#keys + 1] = key end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	local parts = {}
	for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. serialize(value[key]) end
	return "{" .. table.concat(parts, ",") .. "}"
end

local lastSignature, lastLine

local function summaryLine(entry)
	local c, s, w = entry.context, entry.secrecy, entry.watched
	return "combat=" .. tostring(c.inCombat) .. " group=" .. tostring(c.inGroup)
		.. " instance=" .. tostring(c.instanceType) .. " aurasSecret=" .. tostring(s.aurasSecret)
		.. " | list=" .. tostring(w.inList) .. " byID=" .. tostring(w.byID)
		.. " trackedListed=" .. tostring(w.trackedStillListed)
end

--- Record one reading. `extra` is what the triggering event carried.
local function snapshot(trigger, extra, always)
	local state = buffState()
	if not state.spellID then resolveTarget(state) end
	local watched, auras, ids = auraReading(state)
	local entry = {
		trigger = trigger, extra = extra, target = state.target, spellID = state.spellID,
		context = contextReading(), secrecy = secrecyReading(state.spellID),
		watched = watched, auras = auras, instanceIDs = ids,
	}

	local signature = serialize(entry)
	local log = state.log
	if signature == lastSignature and log[#log] and not always then
		log[#log].repeats = (log[#log].repeats or 0) + 1
		return entry
	end
	lastSignature = signature
	entry.time = date("%H:%M:%S")
	log[#log + 1] = entry
	while #log > BUFF_LOG_MAX do table.remove(log, 1) end

	local line = summaryLine(entry)
	if line ~= lastLine or always then
		lastLine = line
		out("[" .. trigger .. "]", line)
	end
	return entry
end

local function auraUpdateText(info)
	if isSecret(info) then return "updateInfo=<secret>" end
	if type(info) ~= "table" then return "updateInfo=" .. tostring(plain(info)) end
	local state = buffState()
	local parts = { "full=" .. tostring(field(info, "isFullUpdate")) }
	local ok = pcall(function()
		local added = info.addedAuras
		if isSecret(added) then
			parts[#parts + 1] = "added=<secret>"
		elseif added then
			for i = 1, #added do parts[#parts + 1] = "added " .. auraText(added[i]) end
		end
		for _, key in ipairs({ "updatedAuraInstanceIDs", "removedAuraInstanceIDs" }) do
			local list = idList(info[key])
			if type(list) == "table" then
				local text = {}
				for i, value in ipairs(list) do text[i] = tostring(value) end
				parts[#parts + 1] = key .. "=" .. table.concat(text, ",")
				if key == "removedAuraInstanceIDs" and contains(list, state.instanceID) == "yes" then
					parts[#parts + 1] = "TRACKED-REMOVED"
					out("the watched buff's instance was reported removed")
				end
			elseif list ~= "nil" then
				parts[#parts + 1] = key .. "=" .. list
			end
		end
	end)
	if not ok then parts[#parts + 1] = "<unreadable>" end
	return table.concat(parts, "; ")
end

local buffFrame

local function onBuffEvent(_, event, ...)
	local extra
	if event == "UNIT_AURA" or event == "UNIT_SPELLCAST_SUCCEEDED" then
		local unit = ...
		if isSecret(unit) or unit ~= "player" then return end
		if event == "UNIT_AURA" then
			local _, info = ...
			extra = auraUpdateText(info)
		else
			local _, _, spellID = ...
			local name = "<secret>"
			if not isSecret(spellID) then name = reading("C_Spell.GetSpellName", spellID) end
			extra = "cast #" .. tostring(plain(spellID)) .. " " .. tostring(name)
			out(extra)
		end
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		local addon, what = ...
		if plain(addon) ~= "Dyrutilities_Probe" then return end
		extra = "blocked: " .. tostring(plain(what))
		out(extra)
	else
		local a, b = ...
		if select("#", ...) > 0 then extra = tostring(plain(a)) .. " " .. tostring(plain(b)) end
	end

	snapshot(event, extra)
	if BUFF_REREAD[event] and C_Timer and C_Timer.After then
		C_Timer.After(1, function()
			if buffState().watching then snapshot(event .. " +1s") end
		end)
	end
end

local function startWatching()
	if not buffFrame then
		buffFrame = CreateFrame("Frame")
		buffFrame:SetScript("OnEvent", onBuffEvent)
	end
	local state = buffState()
	state.watching = true
	state.events = {}
	for _, event in ipairs(BUFF_EVENTS) do
		local ok = false
		if eventExists(event) ~= false then
			if (event == "UNIT_AURA" or event == "UNIT_SPELLCAST_SUCCEEDED") and buffFrame.RegisterUnitEvent then
				ok = pcall(buffFrame.RegisterUnitEvent, buffFrame, event, "player")
			else
				ok = pcall(buffFrame.RegisterEvent, buffFrame, event)
			end
		end
		state.events[event] = ok and true or false
	end
end

local function stopWatching()
	buffState().watching = false
	if buffFrame then buffFrame:UnregisterAllEvents() end
end

local castButton

--- A click-to-cast button, to learn whether an alert could cast the buff.
local function toggleButton()
	if type(InCombatLockdown) == "function" and InCombatLockdown() then
		out("|cffff5555Leave combat first:|r a secure button can't be set up or hidden in combat.")
		return
	end
	if castButton and castButton:IsShown() then
		castButton:Hide()
		out("Cast button hidden.")
		return
	end
	local state = buffState()
	resolveTarget(state)
	if not castButton then
		local ok, button = pcall(CreateFrame, "Button", "DyrutilitiesProbeCastButton", UIParent,
			"SecureActionButtonTemplate")
		if not ok then
			out("|cffff5555Could not build a secure button:|r", tostring(button))
			return
		end
		button:SetSize(48, 48)
		button:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
		button.icon = button:CreateTexture(nil, "ARTWORK")
		button.icon:SetAllPoints()
		button:RegisterForClicks("AnyUp", "AnyDown")
		button:SetScript("PostClick", function(_, mouseButton, down)
			out("cast button clicked", tostring(mouseButton), down and "(down)" or "(up)")
		end)
		castButton = button
	end
	castButton:SetAttribute("type", "spell")
	castButton:SetAttribute("spell", state.spellName or state.spellID)
	castButton.icon:SetTexture(state.spellID and C_Spell and C_Spell.GetSpellTexture
		and C_Spell.GetSpellTexture(state.spellID) or "Interface\\Icons\\INV_Misc_QuestionMark")
	castButton:Show()
	out("Cast button shown below the centre of the screen: click it to cast " .. tostring(state.target)
		.. ", in and out of combat. /dyruprobe tankrole buffs button hides it.")
end

local function buffSurvey()
	header("Player buffs")
	local state = buffState()
	resolveTarget(state)
	state.api = {}
	local absent = {}
	for _, path in ipairs(BUFF_API) do
		state.api[path] = exists(path)
		if not state.api[path] then absent[#absent + 1] = path end
	end
	out("watching for:", tostring(state.target), "spell ID:", tostring(state.spellID))
	out("absent:", #absent > 0 and table.concat(absent, ", ") or "nothing")

	local entry = snapshot("manual", nil, true)
	out("your buffs (" .. #entry.auras .. "):")
	for _, text in ipairs(entry.auras) do out("  " .. text) end
	out("secrecy: spell=" .. tostring(entry.secrecy.watchedSpellSecret)
		.. " level=" .. tostring(entry.secrecy.watchedSpellSecrecy))
	out("restrictions:", tostring(entry.secrecy.restrictions))
end

local function buffsProbe(rest)
	local word, argument = rest:match("^(%S*)%s*(.-)%s*$")
	word = word:lower()
	local state = buffState()

	if word == "" then
		buffSurvey()
	elseif word == "target" and argument ~= "" then
		state.target = argument
		state.spellID, state.spellName, state.instanceID = nil, nil, nil
		resolveTarget(state)
		out("Now watching for", argument, "spell ID:", tostring(state.spellID))
	elseif word == "watch" then
		if state.watching then
			stopWatching()
			out("Stopped recording.", #state.log, "entries kept; /reload to write them to disk.")
		else
			startWatching()
			out("|cff40ff40Recording|r, and it carries on through reloads and zoning until you run this again.")
			snapshot("start", nil, true)
		end
	elseif word == "mark" and argument ~= "" then
		snapshot("mark", argument, true)
		out("Marked:", argument)
	elseif word == "button" then
		toggleButton()
	elseif word == "clear" then
		state.log, state.instanceID, lastSignature, lastLine = {}, nil, nil, nil
		out("Buff log cleared.")
	else
		out("Usage: /dyruprobe tankrole buffs [target <name or ID> | watch | mark <note> | button | clear]")
	end
end

-- Saved variables replace the file-load table later, so resume at login.
local buffResume = CreateFrame("Frame")
buffResume:RegisterEvent("PLAYER_LOGIN")
buffResume:SetScript("OnEvent", function()
	if DyrutilitiesProbeDB.buffs and DyrutilitiesProbeDB.buffs.watching then
		startWatching()
		out("Still recording buffs (/dyruprobe tankrole buffs watch to stop).")
	end
end)

local TANKROLE_USAGE = "Usage: /dyruprobe tankrole [watch | set | clear | buffs]"

local function tankRoleProbe(arg)
	local sub = ((arg or ""):match("^(%S*)") or ""):lower()
	local record = tankRoleRecord()
	if sub == "" then tankRoleSurvey(record) out(TANKROLE_USAGE)
	elseif sub == "watch" then tankRoleWatch()
	elseif sub == "set" then tankRoleSet()
	elseif sub == "clear" then record.log = {} out("Tank role log emptied.")
	elseif sub == "buffs" then buffsProbe(((arg or ""):match("^%S*%s*(.-)%s*$")) or "")
	else
		out("|cffff5555Unknown tankrole probe '" .. sub .. "'.|r")
		out(TANKROLE_USAGE)
	end
end

local function dump()
	local record = DyrutilitiesProbeDB.survey
	if not record then
		out("No survey stored. Run |cffffcc00/dyruprobe|r first.")
		return
	end
	out("Survey from", record.timestamp, "version", record.version, "build", record.build, "toc", record.tocVersion)
	out("Options route:", tostring(record.optionsRoute), " secret(1):", tostring(record.secretPlainNumber))
end

--------------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------------

local function usage()
	out("Usage: |cffffcc00/dyruprobe|r [survey | settings | compartment | globals <pattern> | ns <Name> | "
		.. "lootframes [move] | editmode [watch] | enchants | castbar [watch | move | compare] | tankrole [watch | set | buffs] | dump]")
end

SLASH_DYRUTILITIESPROBE1 = "/dyruprobe"

SlashCmdList["DYRUTILITIESPROBE"] = function(input)
	local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	rest = rest or ""

	if cmd == "" or cmd == "survey" then
		survey()
	elseif cmd == "settings" then
		settingsProbe()
	elseif cmd == "compartment" then
		compartmentProbe()
	elseif cmd == "globals" then
		globalsProbe(rest)
	elseif cmd == "ns" then
		namespaceProbe(rest)
	elseif cmd == "lootframes" then
		lootFramesProbe(rest)
	elseif cmd == "editmode" then
		editModeProbe(rest)
	elseif cmd == "enchants" then
		enchantsProbe()
	elseif cmd == "castbar" then
		castBarProbe(rest)
	elseif cmd == "tankrole" then
		tankRoleProbe(rest)
	elseif cmd == "dump" then
		dump()
	else
		-- Never run a default probe for an unrecognised word: on DyrueWoWTools
		-- that once made a missing subcommand look exactly like a success.
		out("|cffff5555Unknown probe '" .. cmd .. "'.|r /reload if it was added since you logged in.")
		usage()
	end
end

DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffDyru probe|r loaded. |cffffcc00/dyruprobe|r runs the survey.")
