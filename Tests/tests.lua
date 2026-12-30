-- Tests/tests.lua
--
-- The regression suite. Loads the addon into a real Lua 5.1 interpreter against
-- Tests/wowstub.lua and drives it. See Tests/README.md.
--
-- There are no real features yet, so the modules here are FIXTURES, one per
-- shape the framework must handle: plain, reload-to-disable, reload-to-enable,
-- unavailable, and one whose OnEnable throws.

local root = REPO_ROOT

local function loadFile(path)
	local chunk, err = loadfile(root .. "/" .. path)
	if not chunk then error("could not load " .. path .. ": " .. tostring(err)) end
	return chunk
end

dofile(root .. "/Tests/wowstub.lua")

--------------------------------------------------------------------------------
-- Assertions
--------------------------------------------------------------------------------

local checks, failures = 0, 0
local currentSuite = "?"
local suites = {}

local function suite(name, fn) suites[#suites + 1] = { name = name, fn = fn } end

local function fail(message)
	failures = failures + 1
	print(string.format("  FAIL [%s] %s", currentSuite, message))
end

local function check(condition, message)
	checks = checks + 1
	if not condition then fail(message) end
	return condition
end

local function eq(actual, expected, message)
	checks = checks + 1
	if actual ~= expected then
		fail(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)))
		return false
	end
	return true
end

--------------------------------------------------------------------------------
-- Fixture modules
--------------------------------------------------------------------------------

local counts = {}
local function bump(key) counts[key] = (counts[key] or 0) + 1 end

local function registerFixtures(_, ns)
	ns:RegisterModule("alpha", {
		title = "Alpha",
		summary = "A plain live-toggle feature.",
		defaults = { size = 3, list = { 1, 2 } },
		OnInitialize = function() bump("alpha:init") end,
		OnEnable = function(self)
			bump("alpha:enable")
			self:RegisterEvent("BAG_UPDATE", function() bump("alpha:bag") end)
		end,
		OnDisable = function() bump("alpha:disable") end,
		BuildSettings = function(self, panel)
			bump("alpha:build")
			panel.box = ns.Widgets:Checkbox(panel, 20, function(checked) self:Set("flag", checked) end)
		end,
		OnSettingChanged = function(_, key, value) counts["alpha:changed"] = key .. "=" .. tostring(value) end,
	})

	ns:RegisterModule("hooky", {
		title = "Hooky",
		reloadToDisable = true,
		OnEnable = function() bump("hooky:enable") end,
		OnDisable = function() bump("hooky:disable") end,
	})

	ns:RegisterModule("latey", {
		title = "Latey",
		reloadToEnable = true,
		OnEnable = function() bump("latey:enable") end,
	})

	ns:RegisterModule("nope", {
		title = "Nope",
		Available = function() return false, "needs a thing this client lacks" end,
		OnEnable = function() bump("nope:enable") end,
	})

	ns:RegisterModule("broken", {
		title = "Broken",
		OnEnable = function() error("boom") end,
	})
end

--------------------------------------------------------------------------------
-- Load the addon in TOC order, fixtures where Modules\ files would go
--------------------------------------------------------------------------------

local CORE = { "Core/Compat.lua", "Core/Errors.lua", "Core/DB.lua", "Core/Module.lua", "Core/Widgets.lua", "Core/EditModePanel.lua" }
local UI = { "UI/MainWindow.lua", "UI/SettingsStub.lua", "Core/Core.lua" }

local function loadAddon(withFixtures)
	local ns = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", ns) end
	if withFixtures then registerFixtures("Dyrutilities", ns) end
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", ns) end
	return ns
end

local ns = loadAddon(true)
local M = ns.modules
local W = ns.MainWindow

--------------------------------------------------------------------------------
-- Suites
--------------------------------------------------------------------------------

suite("load and bootstrap", function()
	check(ns.Compat and ns.Errors and ns.DB and ns.Widgets and ns.MainWindow and ns.SettingsStub,
		"every namespace exists")
	eq(#ns.moduleOrder, 5, "fixtures registered in order")
	eq(ns.moduleOrder[1].name, "alpha", "registration order is menu order")
	check(_G.Dyrutilities == ns, "the namespace is published as a global")

	stub.fire("ADDON_LOADED", "SomeOtherAddon")
	check(ns.DB.db == nil, "another addon's ADDON_LOADED is ignored")

	stub.fire("ADDON_LOADED", "Dyrutilities")
	check(type(_G.DyrutilitiesCharDB) == "table", "the per-character table exists")
	eq(_G.DyrutilitiesCharDB.version, 1, "stamped with the schema version")
	eq(counts["alpha:init"], 1, "OnInitialize ran")
	for _, module in ipairs(ns.moduleOrder) do
		check(module.initialized, module.name .. " initialized")
	end
end)

suite("everything defaults to off", function()
	for _, module in ipairs(ns.moduleOrder) do
		eq(_G.DyrutilitiesCharDB.modules[module.name].enabled, false, module.name .. " saved off")
		check(not module:IsWanted(), module.name .. " not wanted")
	end

	stub.reset()
	stub.fire("PLAYER_LOGIN")
	for _, module in ipairs(ns.moduleOrder) do
		check(not module.running, module.name .. " not started at login")
	end
	eq(counts["alpha:enable"], nil, "no OnEnable ran")
end)

suite("defaults are filled and copied", function()
	local alpha = M.alpha
	eq(alpha.db.size, 3, "scalar default filled")
	check(type(alpha.db.list) == "table" and alpha.db.list[2] == 2, "table default filled")
	check(alpha.db.list ~= alpha.defaults.list, "a table default is copied, not aliased")
	check(_G.DyrutilitiesCharDB.modules.alpha.settings == alpha.db, "self.db is the saved settings table")
	eq(_G.DyrutilitiesCharDB.modules.alpha.settings.enabled, nil, "enabled is not mixed into settings")
end)

suite("first-run message and Options entry", function()
	stub.runTimers()
	check(stub.chatMatches("/dyru"), "the welcome line names the command")
	eq(_G.DyrutilitiesCharDB.firstRun, false, "and is not shown again for this character")
	eq(stub.countCalls("RegisterCanvasLayoutCategory"), 1, "Options page registered once")
	eq(stub.lastCall("RegisterCanvasLayoutCategory")[2], "Dyrutilities", "under our name")
	eq(stub.countCalls("RegisterAddOnCategory"), 1, "and added to the AddOns list")
	eq(ns.Compat.optionsRoute, "settings", "via the modern Settings API")
end)

suite("live toggle", function()
	stub.reset()
	local alpha = M.alpha
	check(alpha:SetWanted(true), "accepted")
	check(alpha.running, "running immediately")
	eq(counts["alpha:enable"], 1, "OnEnable once")
	eq(_G.DyrutilitiesCharDB.modules.alpha.enabled, true, "choice saved")
	eq(alpha:Status(), "on", "status on")

	stub.fire("BAG_UPDATE", 0)
	eq(counts["alpha:bag"], 1, "its event reaches it while running")

	alpha:SetWanted(false)
	check(not alpha.running, "stopped")
	eq(counts["alpha:disable"], 1, "OnDisable once")
	stub.fire("BAG_UPDATE", 0)
	eq(counts["alpha:bag"], 1, "its event no longer reaches it")
	eq(alpha:Status(), "off", "status off")
	check(not ns:AnyPendingReload(), "nothing pending")
end)

suite("reloadToDisable", function()
	local hooky = M.hooky
	hooky:SetWanted(true)
	check(hooky.running, "turning on is live")

	hooky:SetWanted(false)
	check(hooky.running, "turning off does NOT stop it")
	eq(counts["hooky:disable"], nil, "OnDisable not called")
	eq(_G.DyrutilitiesCharDB.modules.hooky.enabled, false, "but the choice is saved")
	eq(hooky:Status(), "pending-off", "status pending-off")
	check(ns:AnyPendingReload(), "a reload is pending")

	hooky:SetWanted(true)
	eq(hooky:Status(), "on", "flipping back clears the pending state")
	check(not ns:AnyPendingReload(), "nothing pending")
end)

suite("reloadToEnable", function()
	local latey = M.latey
	latey:SetWanted(true)
	check(not latey.running, "turning on does NOT start it")
	eq(latey:Status(), "pending-on", "status pending-on")
	check(ns:AnyPendingReload(), "a reload is pending")

	-- What the next login does.
	ns:StartWantedModules()
	check(latey.running, "a login starts it")
	eq(counts["latey:enable"], 1, "OnEnable once")
	check(not ns:AnyPendingReload(), "nothing pending after the reload")

	latey:SetWanted(false)
	check(not latey.running, "turning off is live")
end)

suite("unavailable modules are refused", function()
	local nope = M.nope
	stub.reset()
	check(not nope:SetWanted(true), "refused")
	eq(_G.DyrutilitiesCharDB.modules.nope.enabled, false, "choice not saved")
	eq(counts["nope:enable"], nil, "never started")
	local status, reason = nope:Status()
	eq(status, "unavailable", "status unavailable")
	eq(reason, "needs a thing this client lacks", "with the module's reason")
	check(stub.chatMatches("cannot run"), "and says so")
end)

suite("a module whose OnEnable throws", function()
	local broken = M.broken
	stub.reset()
	broken:SetWanted(true)
	check(not broken.running, "is not left half-started")
	eq(_G.DyrutilitiesCharDB.modules.broken.enabled, true, "the user's choice stands; next login retries")
	local status, reason = broken:Status()
	eq(status, "failed", "status failed")
	check(reason and reason:find("boom"), "with the error")
	check(stub.chatMatches("failed to start"), "and says so")
	broken:SetWanted(false)
end)

suite("settings writes", function()
	local alpha = M.alpha
	counts["alpha:changed"] = nil
	alpha:Set("size", 5)
	eq(alpha.db.size, 5, "written while off")
	eq(counts["alpha:changed"], nil, "OnSettingChanged not called while off")
	alpha:SetWanted(true)
	alpha:Set("size", 6)
	eq(counts["alpha:changed"], "size=6", "called while running")
	alpha:SetWanted(false)
end)

suite("per-character storage", function()
	local DB = ns.DB
	local realDB = _G.DyrutilitiesCharDB

	-- A new character: SavedVariablesPerCharacter starts empty.
	_G.DyrutilitiesCharDB = nil
	DB:Initialize()
	local entry = DB:Module("alpha", M.alpha.defaults)
	eq(entry.enabled, false, "a new character starts with everything off")
	eq(entry.settings.size, 3, "and the module's defaults, not another character's")

	-- Garbage on disk.
	_G.DyrutilitiesCharDB = "corrupt"
	DB:Initialize()
	check(type(_G.DyrutilitiesCharDB) == "table", "a non-table saved value is replaced")

	-- Written by a newer version.
	stub.reset()
	_G.DyrutilitiesCharDB = { version = 99 }
	DB:Initialize()
	check(stub.chatMatches("newer version"), "a newer file is warned about")
	eq(_G.DyrutilitiesCharDB.version, 99, "and its version stamp is left alone")

	_G.DyrutilitiesCharDB = realDB
	DB:Initialize()
end)

suite("circuit breaker", function()
	local Errors = ns.Errors
	stub.reset()
	for _ = 1, 7 do Errors:Safe("test:boom", function() error("x") end) end
	check(Errors:IsDisabled("test:boom"), "switched off after the threshold")
	local lines = 0
	for _, line in ipairs(stub.chat) do
		if line:find("switched off") then lines = lines + 1 end
	end
	eq(lines, 1, "said once, not per failure")

	Errors:Reset()
	check(not Errors:IsDisabled("test:boom"), "reset re-arms it")

	local ok, a, b, c = Errors:Safe("test:returns", function() return 1, nil, 3 end)
	check(ok and a == 1 and b == nil and c == 3, "returns survive, including a nil in the middle")
end)

suite("slash commands", function()
	local handler = SlashCmdList.DYRUTILITIES
	eq(SLASH_DYRUTILITIES1, "/dyru", "short command")
	eq(SLASH_DYRUTILITIES2, "/dyrutilities", "long command")

	handler("")
	check(W:IsShown(), "bare /dyru opens the menu")
	handler("   ")
	check(not W:IsShown(), "and closes it")

	stub.reset()
	handler("frobnicate")
	check(stub.chatMatches("Unknown command 'frobnicate'"), "an unknown word is reported")
	check(stub.chatMatches("Commands:"), "with help")
	check(not W:IsShown(), "and does NOT fall through to opening the menu")

	stub.reset()
	handler("HELP")
	check(stub.chatMatches("/dyru reset"), "help is case-insensitive")

	stub.reset()
	handler("compat")
	check(stub.chatMatches("tocVersion = 16001"), "compat reports the TOC version")

	local before = ns.DB.db.debug
	handler("debug")
	eq(ns.DB.db.debug, not before, "debug toggles")
	handler("debug")

	ns.Errors:Safe("test:once", function() error("y") end)
	stub.reset()
	handler("errors")
	check(stub.chatMatches("test:once"), "errors lists what failed")
	handler("errors reset")
	stub.reset()
	handler("errors")
	check(stub.chatMatches("No errors"), "errors reset clears them")
end)

suite("menu window: rows and checkboxes", function()
	W:Show()
	local frame = W.frame
	check(frame and frame:IsShown(), "shown")
	eq(frame.strata, "DIALOG", "above the game UI")
	check(frame.list.empty == nil, "no empty-state label when modules exist")

	local found = false
	for _, name in ipairs(UISpecialFrames) do
		if name == "DyrutilitiesMainWindow" then found = true end
	end
	check(found, "Escape closes it (UISpecialFrames)")

	-- Rows are found through the checkbox fixture's frame parentage.
	local rowsByName = {}
	for _, f in ipairs(stub.frames) do
		if f.module and f.check then rowsByName[f.module.name] = f end
	end
	eq(rowsByName.alpha and rowsByName.alpha.label:GetText(), "Alpha", "a row per module, titled")
	check(rowsByName.nope ~= nil and rowsByName.broken ~= nil, "every module has a row")

	local alphaRow = rowsByName.alpha
	check(not alphaRow.check:GetChecked(), "checkbox reflects off")
	alphaRow.check:Click()
	check(M.alpha.running, "clicking the checkbox turns the feature on")
	check(alphaRow.check:GetChecked(), "and the box stays checked")
	alphaRow.check:Click()
	check(not M.alpha.running, "clicking again turns it off")

	local nopeRow = rowsByName.nope
	check(not nopeRow.check:IsEnabled(), "an unavailable module's checkbox is disabled")
	nopeRow.check:Click()
	check(not M.nope:IsWanted(), "and cannot be clicked on")

	-- Selection
	rowsByName.hooky:Click()
	eq(ns.DB.db.window.selected, "hooky", "clicking a row selects it, remembered per character")
	eq(frame.detail.title:GetText(), "Hooky", "the detail pane follows")
	-- hooky was left on by the reloadToDisable suite.
	eq(frame.detail.status:GetText(), "On", "with its status")
	check(frame.detail.noSettings:IsShown(), "a module without settings says so")

	rowsByName.nope:Click()
	check(frame.detail.status:GetText():find("needs a thing"), "an unavailable module shows why")
end)

suite("menu window: settings panels", function()
	local frame = W.frame
	-- alpha is first, so it was selected (and built) when the window first opened.
	eq(counts["alpha:build"], 1, "BuildSettings ran when the module was first shown")
	W:Select("alpha")
	check(not frame.detail.noSettings:IsShown(), "and the no-settings label hides")
	W:Select("hooky")
	W:Select("alpha")
	eq(counts["alpha:build"], 1, "and only once")

	-- Its own controls write through Module:Set.
	local panel
	for _, f in ipairs(stub.frames) do
		if f.box and f.parent == frame.detail.host then panel = f end
	end
	check(panel ~= nil, "the panel is parented to the detail pane")
	panel.box:Click()
	eq(M.alpha.db.flag, true, "a settings checkbox writes the setting")
end)

suite("menu window: reload banner", function()
	local frame = W.frame
	W:Refresh()
	check(not frame.banner:IsShown(), "hidden when nothing is pending")

	M.latey:SetWanted(false)
	ns:StartWantedModules()   -- make sure latey is stopped and wanted off
	M.latey:SetWanted(true)
	check(frame.banner:IsShown(), "shown while a change is pending")
	W:Select("latey")
	eq(frame.detail.status:GetText(), "On after reload", "the status says when it applies")

	stub.reset()
	frame.banner.button:Click()
	eq(stub.countCalls("ReloadUI"), 1, "the button reloads")

	M.latey:SetWanted(false)
	check(not frame.banner:IsShown(), "and hides when the change is undone")
end)

suite("menu window: position", function()
	local frame = W.frame
	frame.cx, frame.cy = 620, 380
	frame.titleBar:Fire("OnDragStop")
	local point = ns.DB.db.window.point
	check(point and point[1] == "CENTER" and point[4] == 120 and point[5] == -20,
		"a drag saves the centre offset from UIParent")
	eq(frame.userPlaced, false, "and opts out of the client's own layout cache")

	SlashCmdList.DYRUTILITIES("reset")
	eq(ns.DB.db.window.point, nil, "/dyru reset forgets it")
	local last = frame.points[#frame.points]
	check(last and last[1] == "CENTER" and last[4] == 0, "and recentres the window")

	frame.closeButton:Click()
	check(not W:IsShown(), "the close button closes it")
end)

suite("addon compartment", function()
	check(type(Dyrutilities_OnAddonCompartmentClick) == "function", "the TOC-named global exists")
	Dyrutilities_OnAddonCompartmentClick("Dyrutilities", "LeftButton")
	check(W:IsShown(), "click opens the menu")
	Dyrutilities_OnAddonCompartmentClick("Dyrutilities", "LeftButton")
	check(not W:IsShown(), "click again closes it")

	GameTooltip.lines = nil
	Dyrutilities_OnAddonCompartmentEnter("Dyrutilities", "not a frame")
	eq(GameTooltip.lines, nil, "an unexpected argument shape shows nothing and does not error")
	local button = CreateFrame("Button")
	Dyrutilities_OnAddonCompartmentEnter("Dyrutilities", button)
	eq(GameTooltip.lines and GameTooltip.lines[1], "Dyrutilities", "a frame gets a tooltip")
	eq(GameTooltip.owner, button, "anchored to it")
	Dyrutilities_OnAddonCompartmentLeave()
end)

suite("Options page", function()
	local page = ns.SettingsStub.frame
	check(page ~= nil, "built at login")
	check(type(page.OnCommit) == "function" and type(page.OnRefresh) == "function", "canvas no-ops present")

	local openButton
	for _, f in ipairs(stub.frames) do
		if f.parent == page and f.text == "Open Dyrutilities" then openButton = f end
	end
	check(openButton ~= nil, "has an Open button")
	SettingsPanel:Show()
	stub.reset()
	openButton:Click()
	eq(stub.countCalls("HideUIPanel"), 1, "which closes the Options panel")
	check(W:IsShown(), "and opens the menu")
	W:Hide()

	-- The fallbacks, exercised through Compat directly.
	local Compat = ns.Compat
	local savedCanvas = Compat.hasSettingsCanvas
	Compat.hasSettingsCanvas = false
	Compat.hasLegacyInterfaceOptions = true
	_G.InterfaceOptions_AddCategory = function(f) stub.log("InterfaceOptions_AddCategory", f.name) end
	eq(Compat.RegisterOptionsPage(CreateFrame("Frame"), "X"), "legacy", "falls back to the legacy call")
	Compat.hasLegacyInterfaceOptions = false
	eq(Compat.RegisterOptionsPage(CreateFrame("Frame"), "X"), nil, "and to nothing, without erroring")
	Compat.hasSettingsCanvas = savedCanvas
	_G.InterfaceOptions_AddCategory = nil
end)

suite("template fallbacks", function()
	local Widgets = ns.Widgets
	stub.templates.UICheckButtonTemplate = nil
	stub.templates.UIPanelButtonTemplate = nil
	stub.templates.UIPanelCloseButton = nil

	local got
	local box = Widgets:Checkbox(UIParent, 20, function(checked) got = checked end)
	check(box ~= nil and box.normalTexture ~= nil, "a checkbox is hand-built without the template")
	box:Click()
	eq(got, true, "and still toggles")

	local button = Widgets:Button(UIParent, "Hi", 80, 20)
	check(button:GetFontString() ~= nil and button:GetFontString():GetText() == "Hi",
		"a button is hand-built with its own label")

	local close = Widgets:CloseButton(UIParent, function() end)
	check(close:GetFontString() ~= nil, "so is the close button")

	stub.templates.UICheckButtonTemplate = true
	stub.templates.UIPanelButtonTemplate = true
	stub.templates.UIPanelCloseButton = true
end)

suite("empty state", function()
	-- A second, independent copy of the addon with no modules at all, as v0.1
	-- actually ships.
	local savedDB = _G.DyrutilitiesCharDB
	_G.DyrutilitiesCharDB = nil
	local empty = loadAddon(false)
	stub.fire("ADDON_LOADED", "Dyrutilities")
	empty.MainWindow:Show()
	check(empty.MainWindow.frame.list.empty ~= nil, "the list says there are no features")
	check(empty.MainWindow.frame.detail.nothing:IsShown(), "the detail pane says so too")
	check(not empty.MainWindow.frame.banner:IsShown(), "no banner")
	empty.MainWindow:Hide()
	_G.DyrutilitiesCharDB = savedDB
end)

suite("probe", function()
	stub.reset()
	_G.DyrutilitiesProbeDB = nil
	loadFile("Probe/Dyrutilities_Probe/Probe.lua")("Dyrutilities_Probe")
	local probe = SlashCmdList.DYRUTILITIESPROBE
	check(probe ~= nil, "/dyruprobe registered")

	stub.reset()
	probe("nonsense")
	check(stub.chatMatches("Unknown probe"), "an unknown subcommand is reported")
	check(DyrutilitiesProbeDB.survey == nil, "and does NOT run the survey")

	probe("")
	local survey = DyrutilitiesProbeDB.survey
	check(survey ~= nil, "the survey runs and is saved")
	eq(survey.tocVersion, 16001, "with the TOC version")
	eq(survey.projects.WOW_PROJECT_CAMELOT, 18, "WOW_PROJECT_* globals are enumerated")
	check(stub.chatMatches("WOW_PROJECT_CAMELOT = 18%s+<%- this client"), "and the client's own is marked")
	check(not stub.chatMatches("TOC is not 16001"), "a numeric 16001 is not mistaken for a mismatch")
	eq(survey.templates.UICheckButtonTemplate, true, "templates are tested by building them")
	eq(survey.templates.PortraitFrameTemplate, false, "and a missing one reports false")
	eq(survey.optionsRoute, "settings", "verdict: options route")
	eq(survey.secretPlainNumber, false, "a plain number is recorded as not secret (not as an error)")
	eq(survey.secretPlayerHealth, false, "and so is player health out of combat, here")

	probe("settings")
	eq(DyrutilitiesProbeDB.settings.register, "ok", "settings probe registers a page")
	eq(stub.lastCall("OpenToCategory")[1], 42, "and opens it by id")

	probe("compartment")
	eq(DyrutilitiesProbeDB.compartment.tocFunc, "Dyrutilities_OnAddonCompartmentClick",
		"compartment probe reads the TOC function back")

	probe("globals ^Dyrutilities_On")
	eq(#DyrutilitiesProbeDB.globals.found, 3, "globals finds the three compartment functions")
	stub.reset()
	probe("globals [")
	check(stub.chatMatches("Not a valid Lua pattern"), "a bad pattern is reported, not thrown")

	probe("ns Settings")
	eq(#DyrutilitiesProbeDB.namespaces.Settings, 3, "ns lists a namespace's members")
end)

suite("probe: loot frames", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	stub.reset()
	probe("lootframes")
	local record = DyrutilitiesProbeDB.lootframes
	check(record.frames.GroupLootContainer.exists, "GroupLootContainer described")
	check(record.frames.GroupLootContainer.points:find("BOTTOM %-> UIParent:BOTTOM"), "with its anchor")
	eq(record.frames.BonusRollFrame.exists, false, "an absent frame is reported absent, not an error")
	eq(record.move, nil, "without 'move', nothing is moved")

	-- Move test where nothing fights back.
	stub.layoutReanchors = false
	probe("lootframes move")
	local move = DyrutilitiesProbeDB.lootframes.move
	eq(move.GroupLootContainer.set, "ok", "SetPoint is attempted")
	eq(move.preview, "ok", "a preview toast is raised")
	eq(stub.lastCall("LootAlertSystem:AddAlert")[1], "|Hitem:6948|h[Hearthstone]|h", "with a real item link")
	stub.runTimers()
	eq(move.GroupLootContainer.after1s, "held", "an unchallenged move is reported as held")
	eq(move.AlertFrame.afterRelayout, "held", "including after a relayout")
	local p = { GroupLootContainer:GetPoint(1) }
	check(p[1] == "BOTTOM" and p[5] == 152, "and the frame is restored afterwards")

	-- Move test where Blizzard's layout code puts it back.
	stub.layoutReanchors = true
	probe("lootframes move")
	move = DyrutilitiesProbeDB.lootframes.move
	stub.runTimers()
	check(move.GroupLootContainer.afterRelayout ~= "held", "a re-anchor by the layout code is detected")
	check(stub.chatMatches("RE%-ANCHORED"), "and reported")
	stub.layoutReanchors = false

	-- Refuses in combat.
	stub.inCombat = true
	stub.reset()
	probe("lootframes move")
	check(stub.chatMatches("In combat"), "the move test refuses in combat")
	stub.inCombat = false
end)

suite("probe: managed stack, simulation, alert anchor, roll watch", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	local record = DyrutilitiesProbeDB.lootframes

	stub.reset()
	probe("lootframes frobnicate")
	check(stub.chatMatches("Unknown lootframes probe"), "an unknown lootframes subcommand is reported")
	check(not stub.chatMatches("== Loot frames =="), "and does not run the survey")

	-- Something anchored to the roll container must be noticed.
	local leaner = CreateFrame("Frame", "LeansOnLoot", UIParent)
	leaner:SetPoint("BOTTOM", GroupLootContainer, "TOP", 0, 4)
	BottomManagedFrameContainer.showingFrames[leaner] = true
	leaner.layoutIndex = 4

	probe("lootframes managed")
	eq(record.managed.name, "BottomManagedFrameContainer", "the stack is found through layoutParent")
	check(record.managed.children[1]:find("#3.0 GroupLootContainer"), "its children are listed in layout order")
	check(record.managed.anchoredToLoot[1] and record.managed.anchoredToLoot[1]:find("LeansOnLoot"),
		"a frame anchored to the roll container is found")
	BottomManagedFrameContainer.showingFrames[leaner] = nil
	leaner:ClearAllPoints()

	stub.layoutReanchors = false
	probe("lootframes simulate")
	stub.runTimers()
	eq(record.simulate.show, "ok", "simulate shows the container")
	eq(record.simulate.afterLayout, "held", "a move that the stack leaves alone is reported held")
	check(not GroupLootContainer:IsShown(), "and the container is hidden again afterwards")

	stub.layoutReanchors = true
	GroupLootContainer:ClearAllPoints()
	probe("lootframes simulate")
	stub.runTimers()
	check(record.simulate.afterLayout:find("BottomManagedFrameContainer:TOP"),
		"a stack that re-anchors it is caught, naming where it went")
	stub.layoutReanchors = false

	stub.reset()
	probe("lootframes alertanchor")
	eq(record.alertAnchor.set, "ok", "SetBaseAnchorFrame is called")
	check(AlertFrame.baseAnchor == DyrutilitiesProbeAlertAnchor, "with our anchor frame")
	stub.runTimers()
	eq(record.alertAnchor.reset, "ok", "and ResetBaseAnchorFrame afterwards")
	eq(AlertFrame.baseAnchor, nil, "leaving AlertFrame as it was")
	eq(stub.countCalls("LootAlertSystem:AddAlert"), 2, "with a preview before and after")

	probe("lootframes watch")
	GroupLootContainer:Show()
	GroupLootFrame1:SetPoint("BOTTOM", GroupLootContainer, "BOTTOM", 0, 0)
	GroupLootFrame1:Show()
	stub.fire("START_LOOT_ROLL", 7, 60)
	stub.runTimers()
	eq(#record.rolls, 1, "a real roll is recorded")
	check(record.rolls[1].frames[1]:find("GroupLootFrame1 at BOTTOM %-> GroupLootContainer"),
		"with where its frame was put")
	GroupLootFrame1:Hide()
	GroupLootContainer:Hide()

	probe("lootframes")
	eq(#record.rolls, 1, "re-running the survey keeps the recorded rolls")
end)

suite("probe: edit mode and blocked actions", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	stub.reset()
	probe("editmode")
	local record = DyrutilitiesProbeDB.editmode
	eq(#record.systems, 3, "Edit Mode systems listed")
	eq(#record.lootSystems, 0, "no native loot system found in this stub")
	check(stub.chatMatches("no native loot or alert system"), "and that is said plainly")
	eq(record.registered[1], "MinimapCluster", "registered system frames listed by name")
	check(record.accountSettings, "AccountSettings panel detected")

	probe("editmode watch")
	EventRegistry:TriggerEvent("EditMode.Enter")
	check(record.seen["EventRegistry:enter"], "EventRegistry enter is seen")
	check(DyrutilitiesProbeDB.editmode.seen and _G.DyrutilitiesProbeEditModeOverlay:IsShown(),
		"the test overlay shows while Edit Mode is open")
	EditModeManagerFrame:ExitEditMode()
	check(DyrutilitiesProbeDB.editmode.seen["ExitEditMode:exit"], "the ExitEditMode hook is seen")
	check(not DyrutilitiesProbeEditModeOverlay:IsShown(), "and the overlay hides")

	stub.reset()
	stub.fire("ADDON_ACTION_BLOCKED", "SomeoneElse", "CastSpell()")
	check(not stub.chatMatches("BLOCKED"), "other addons' blocked actions are ignored")
	stub.fire("ADDON_ACTION_BLOCKED", "Dyrutilities", "Frame:SetPoint()")
	check(stub.chatMatches("BLOCKED.*Dyrutilities"), "ours are reported")
end)

suite("module: loot frame positions", function()
	-- A separate copy of the addon carrying the real module, as the TOC loads it.
	local savedDB = _G.DyrutilitiesCharDB
	_G.DyrutilitiesCharDB = nil
	stub.reset()
	AlertFrame.baseAnchor = nil
	EditModeManagerFrame:Hide()

	local real = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", real) end
	loadFile("Modules/LootFramePositions/LootFramePositions.lua")("Dyrutilities", real)
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", real) end
	stub.fire("ADDON_LOADED", "Dyrutilities")

	local mod = real.modules.lootframepositions
	check(mod ~= nil, "the module registers under its key")
	eq(mod:IsWanted(), false, "and defaults to off")
	eq(mod.db.showAlertHandle, false, "the Alerts handle defaults to hidden")
	eq(mod.db.showRollHandle, false, "the Loot Rolls handle defaults to hidden")
	eq(mod.db.alertPoint, nil, "no saved toast position")
	check((mod:IsAvailable()), "available: Edit Mode callbacks and the alert anchor exist")

	check(mod:SetWanted(true), "turning it on is accepted")
	check(mod:IsRunning(), "and starts it live, no reload")
	eq(AlertFrame.baseAnchor, nil, "with no saved position, toasts are left alone")
	local alert, roll = mod.kinds.alert, mod.kinds.roll
	check(not mod.panel:IsShown(), "the panel is hidden outside Edit Mode")

	EditModeManagerFrame:EnterEditMode()
	EventRegistry:TriggerEvent("EditMode.Enter")
	check(mod.panel:IsShown(), "the panel shows when Edit Mode opens")
	eq(mod.panel:GetFrameStrata(), "FULLSCREEN_DIALOG", "above Edit Mode")
	check(not alert.handle:IsShown(), "no handle until its box is ticked")
	local rollBox, alertBox = mod.panel.boxes.roll, mod.panel.boxes.alert
	check(real.Compat.hasLootRollAnchor, "the roll anchor is available where GroupLootContainer_Update exists")
	eq(rollBox:IsEnabled(), true, "so Loot Rolls can be ticked")

	alertBox:Click()
	eq(mod.db.showAlertHandle, true, "ticking Alerts is saved")
	check(alert.handle:IsShown(), "and shows its handle")
	rollBox:Click()
	check(roll.handle:IsShown(), "ticking Loot Rolls shows its handle")

	-- A roll before the prompts are moved: Blizzard's layout is left alone.
	GroupLootFrame1:Show()
	GroupLootContainer_Update(GroupLootContainer)
	eq(select(2, GroupLootFrame1:GetPoint()), GroupLootContainer, "unmoved, prompts stay in Blizzard's container")

	-- Drag the Loot Rolls handle: a showing prompt follows at once.
	roll.anchor.cx, roll.anchor.cy = UIParent.cx - 300, UIParent.cy + 10
	roll.handle:Fire("OnDragStop")
	check(mod.db.rollPoint and mod.db.rollPoint[4] == -300, "the roll position is saved")
	eq(select(2, GroupLootFrame1:GetPoint()), roll.anchor, "a showing prompt moves to our anchor")
	-- Blizzard lays the prompts out again with a second roll: ours wins, stacked.
	GroupLootFrame2:Show()
	GroupLootContainer_Update(GroupLootContainer)
	eq(select(2, GroupLootFrame1:GetPoint()), roll.anchor, "after Blizzard's relayout the first prompt is ours")
	eq(select(2, GroupLootFrame2:GetPoint()), roll.anchor, "and so is the second")
	eq(select(5, GroupLootFrame2:GetPoint()), 71, "stacked above the first (67 + 4)")
	check(not GroupLootContainer.points[1] or GroupLootContainer.points[1][2] ~= roll.anchor,
		"the container itself is never moved")
	GroupLootFrame3:Hide(); GroupLootFrame3:Fire("OnShow")
	check(true, "an OnShow with nothing new is harmless")

	-- Drag the Alerts handle.
	alert.handle:Fire("OnDragStart")
	eq(stub.countCalls("StartMoving"), 1, "dragging moves our anchor")
	alert.anchor.cx, alert.anchor.cy = UIParent.cx + 120, UIParent.cy - 40
	alert.handle:Fire("OnDragStop")
	local point = mod.db.alertPoint
	check(point and point[4] == 120 and point[5] == -40, "the drop is saved as a centre offset")
	check(AlertFrame.baseAnchor == alert.anchor, "and toasts now follow our anchor")

	EventRegistry:TriggerEvent("EditMode.Exit")
	check(not mod.panel:IsShown(), "the panel hides when Edit Mode closes")
	check(not alert.handle:IsShown(), "and so does the handle")

	-- Turning it off undoes the toast change at once; on again re-applies it.
	mod:SetWanted(false)
	eq(AlertFrame.baseAnchor, nil, "turning it off resets the toast anchor")
	GroupLootContainer_Update(GroupLootContainer)
	eq(select(2, GroupLootFrame1:GetPoint()), GroupLootContainer, "and the prompts go back to Blizzard's layout")
	EventRegistry:TriggerEvent("EditMode.Enter")
	check(not mod.panel:IsShown(), "a stopped module ignores Edit Mode")
	EventRegistry:TriggerEvent("EditMode.Exit")
	mod:SetWanted(true)
	check(AlertFrame.baseAnchor == alert.anchor, "turning it on again re-applies the saved position")
	eq(select(2, GroupLootFrame1:GetPoint()), roll.anchor, "for the prompts too")
	eq(#(stub.callbacks["EditMode.Enter"] or {}) >= 1, true, "Edit Mode is hooked")
	local hooks = #stub.callbacks["EditMode.Enter"]
	mod:SetWanted(false); mod:SetWanted(true)
	eq(#stub.callbacks["EditMode.Enter"], hooks, "and hooked only once across toggles")

	-- Settings pane and reset.
	local panel = CreateFrame("Frame", nil, UIParent)
	mod:BuildSettings(panel)
	check(mod.statusLabels.alert:GetText():find("moved"), "settings show the toasts as moved")
	check(mod.statusLabels.roll:GetText():find("moved"), "and the roll prompts as moved")
	mod.resetButton:Click()
	eq(mod.db.alertPoint, nil, "Reset positions forgets the toast position")
	eq(mod.db.rollPoint, nil, "and the roll position")
	GroupLootContainer_Update(GroupLootContainer)
	eq(select(2, GroupLootFrame1:GetPoint()), GroupLootContainer, "Blizzard's next layout of the prompts stands")
	GroupLootFrame1:Hide(); GroupLootFrame2:Hide()
	eq(AlertFrame.baseAnchor, nil, "and gives toasts back to Blizzard")
	check(mod.statusLabels.alert:GetText():find("default"), "and the settings say so")

	mod:SetWanted(false)
	EditModeManagerFrame:Hide()
	_G.DyrutilitiesCharDB = savedDB
end)

suite("module: loot frame positions, Blizzard's loot code loading late", function()
	-- Not the case on Forever today (measured), but guarded against: the loot code arriving after us.
	local savedDB = _G.DyrutilitiesCharDB
	local update, container, frame1 = GroupLootContainer_Update, GroupLootContainer, GroupLootFrame1
	_G.GroupLootContainer_Update, _G.GroupLootContainer, _G.GroupLootFrame1 = nil, nil, nil
	_G.DyrutilitiesCharDB = { version = 1, modules = { lootframepositions = { enabled = true,
		settings = { rollPoint = { "CENTER", "UIParent", "CENTER", -200, 0 } } } } }
	stub.reset()
	EditModeManagerFrame:Hide()

	local late = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", late) end
	loadFile("Modules/LootFramePositions/LootFramePositions.lua")("Dyrutilities", late)
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", late) end
	stub.fire("ADDON_LOADED", "Dyrutilities")
	eq(late.Compat.hasLootRollAnchor, false, "absent at load is seen as absent")
	late:StartWantedModules()
	local mod = late.modules.lootframepositions
	check(mod:IsRunning(), "the module still starts")

	EditModeManagerFrame:EnterEditMode()
	EventRegistry:TriggerEvent("EditMode.Enter")
	eq(mod.panel.boxes.roll:IsEnabled(), false, "Loot Rolls is unavailable while the code is missing")
	EventRegistry:TriggerEvent("EditMode.Exit")
	EditModeManagerFrame:Hide()

	-- Blizzard's loot code arrives.
	_G.GroupLootContainer_Update, _G.GroupLootContainer, _G.GroupLootFrame1 = update, container, frame1
	EditModeManagerFrame:EnterEditMode()
	EventRegistry:TriggerEvent("EditMode.Enter")
	eq(mod.panel.boxes.roll:IsEnabled(), true, "once it exists, Loot Rolls is offered without a reload")
	EventRegistry:TriggerEvent("EditMode.Exit")
	EditModeManagerFrame:Hide()

	stub.fire("ADDON_LOADED", "Blizzard_SomethingLoot")
	GroupLootFrame1:Show()
	GroupLootContainer_Update(GroupLootContainer)
	eq(select(2, GroupLootFrame1:GetPoint()), mod.kinds.roll.anchor,
		"the position saved earlier is hooked up when the code appears")

	mod:SetWanted(false)
	GroupLootFrame1:Hide()
	_G.DyrutilitiesCharDB = savedDB
end)

--------------------------------------------------------------------------------
-- Enchant Finder (SPEC F-2) and module subcommands (SPEC Â§5.5)
--------------------------------------------------------------------------------

local function loadWithEnchantFinder()
	_G.DyrutilitiesCharDB = nil
	stub.reset()
	local real = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", real) end
	loadFile("Modules/EnchantFinder/EnchantData.lua")("Dyrutilities", real)
	loadFile("Modules/EnchantFinder/EnchantFinder.lua")("Dyrutilities", real)
	loadFile("Modules/EnchantFinder/EnchantList.lua")("Dyrutilities", real)
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", real) end
	stub.fire("ADDON_LOADED", "Dyrutilities")
	return real
end

--- A set of gear covering each rule.
local function equipTestGear()
	local L = stub.itemLink
	stub.equipped = {
		[9]  = { link = L(101, "Rare Bracers"), quality = 3, equipLoc = "INVTYPE_WRIST" },              -- missing
		[5]  = { link = L(102, "Rare Robe", 1891), quality = 3, equipLoc = "INVTYPE_CHEST" },           -- enchanted
		[15] = { link = L(103, "Green Cloak"), quality = 2, equipLoc = "INVTYPE_CLOAK" },               -- below quality
		[1]  = { link = L(104, "Rare Helm"), quality = 3, equipLoc = "INVTYPE_HEAD" },                  -- slot off
		[16] = { link = L(105, "Epic Sword"), quality = 4, equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 7 }, -- missing
		[17] = { link = L(106, "Rare Orb", 3001), quality = 3, equipLoc = "INVTYPE_HOLDABLE" },         -- enchanted
		[10] = { link = L(107, "Mystery Gloves") },                                                     -- quality unreadable: counted
	}
	stub.playerLevel = 60
end

local function missingKeys(result)
	local keys = {}
	for _, entry in ipairs(result.missing) do keys[#keys + 1] = entry.slot.key end
	return table.concat(keys, ",")
end

suite("module: enchant finder", function()
	local savedDB = _G.DyrutilitiesCharDB
	local real = loadWithEnchantFinder()
	local mod = real.modules.enchantfinder
	check(mod ~= nil, "the module registers under its key")
	eq(mod:IsWanted(), false, "and defaults to off")
	eq(mod.db.minLevel, 50, "minimum level defaults to 50")
	eq(mod.db.minQuality, 3, "minimum quality defaults to rare")
	for _, key in ipairs({ "neck", "back", "chest", "wrist", "hands", "feet", "mainhand", "offhand" }) do
		eq(mod.db["slot_" .. key], true, key .. " is counted by default")
	end
	for _, key in ipairs({ "head", "shoulder", "legs", "ranged" }) do
		eq(mod.db["slot_" .. key], false, key .. " is not counted by default")
	end
	check((mod:IsAvailable()), "available where equipped items can be read")

	-- The command while off (SPEC F-2.6, D-19).
	stub.reset()
	real:HandleSlash("enchantfinder")
	check(stub.chatMatches("Enchant Finder is off"), "the command says the feature is off")
	check(mod.window == nil, "and opens nothing")
	stub.reset()
	real:HandleSlash("help")
	check(not stub.chatMatches("enchantfinder"), "help does not list it while off")

	mod:SetWanted(true)
	check(mod:IsRunning(), "turning it on starts it live")
	stub.reset()
	real:HandleSlash("help")
	check(stub.chatMatches("/dyru enchantfinder"), "help lists it while on")

	-- The scan.
	equipTestGear()
	stub.reset()
	real:HandleSlash("ENCHANTFINDER")
	check(mod.window and mod.window:IsShown(), "the command opens the window (case-insensitive)")
	eq(stub.lastCall("Raise")[1], "DyrutilitiesEnchantFinder", "raised above the /dyru menu when opened")
	eq(mod.window.toplevel, true, "and raised when clicked")
	real.MainWindow:Show()
	eq(stub.lastCall("Raise")[1], "DyrutilitiesMainWindow", "opening the menu raises it in turn")
	real.MainWindow:Hide()
	eq(missingKeys(mod.lastScan), "wrist,hands,mainhand", "missing: unenchanted, quality-filtered, enchantable slots only")
	eq(mod.lastScan.counted, 5, "counted: wrist, chest, hands, main hand, off hand")
	check(stub.findText("3|r items are missing"), "the window says how many")
	check(mod.window.rows[1].itemLabel:GetText():find("Rare Bracers"), "and lists the item link")
	eq(mod.window.rows[1].slotLabel:GetText(), "Wrist", "with the slot")
	mod.window.rows[1]:Fire("OnEnter")
	eq(stub.lastCall("GameTooltip:SetInventoryItem")[2], 9, "hovering a row shows the item's tooltip")

	real:HandleSlash("enchantfinder")
	check(not mod.window:IsShown(), "the command again closes it (SPEC F-2.7)")

	-- Live refresh (SPEC F-2.13).
	mod:ShowWindow()
	stub.equipped[9].link = stub.itemLink(101, "Rare Bracers", 1883)
	stub.fire("PLAYER_EQUIPMENT_CHANGED", 9, false)
	stub.runTimers()
	eq(missingKeys(mod.lastScan), "hands,mainhand", "enchanting an item refreshes the open window")
	check(not mod.window.rows[3]:IsShown(), "and spare rows are hidden")

	-- Settings change what counts.
	mod:Set("slot_head", true)
	eq(missingKeys(mod.lastScan), "head,hands,mainhand", "ticking a slot counts it, live")
	mod:Set("minQuality", 4)
	eq(missingKeys(mod.lastScan), "hands,mainhand", "raising the quality drops rare items; unreadable quality still counts")
	mod:Set("minQuality", 3)
	mod:Set("slot_head", false)

	-- Level (SPEC F-2.5, F-2.11).
	stub.playerLevel = 42
	mod:RefreshWindow()
	check(mod.lastScan.belowLevel, "below the minimum level nothing is checked")
	eq(#mod.lastScan.missing, 0, "and nothing is listed")
	check(stub.findText("you are level 42"), "and the window says why")
	stub.playerLevel = 60
	stub.secretValues[60] = true
	mod:RefreshWindow()
	eq(mod.lastScan.levelKnown, false, "a secret level is not used")
	eq(missingKeys(mod.lastScan), "hands,mainhand", "and gear is checked anyway")
	check(stub.findText("could not be read"), "and the window says so")
	stub.secretValues[60] = nil

	-- A secret link.
	stub.secretValues[stub.equipped[16].link] = true
	mod:RefreshWindow()
	eq(missingKeys(mod.lastScan), "hands", "a secret link is not judged")
	eq(mod.lastScan.unreadable[1].key, "mainhand", "but reported as unreadable")
	stub.secretValues = {}

	-- Off-hand and ranged rules.
	stub.equipped[17].link = stub.itemLink(106, "Rare Orb")
	mod:RefreshWindow()
	check(missingKeys(mod.lastScan):find("offhand"), "an unenchanted held item counts (F-2.4, amended)")
	stub.equipped[17].equipLoc = "INVTYPE_SHIELD"
	mod:RefreshWindow()
	check(missingKeys(mod.lastScan):find("offhand"), "a shield counts")
	stub.equipped[16].subclassID = 20
	mod:RefreshWindow()
	check(not missingKeys(mod.lastScan):find("mainhand"), "a fishing pole does not (SPEC F-2.10)")
	mod:Set("slot_ranged", true)
	stub.equipped[18] = { link = stub.itemLink(108, "Wand"), quality = 3, equipLoc = "INVTYPE_RANGEDRIGHT", classID = 2, subclassID = 19 }
	mod:RefreshWindow()
	check(not missingKeys(mod.lastScan):find("ranged"), "a wand does not (SPEC F-2.9)")
	stub.equipped[18].subclassID = 3
	mod:RefreshWindow()
	check(missingKeys(mod.lastScan):find("ranged"), "a gun does")
	mod:Set("slot_ranged", false)

	-- Nothing missing.
	stub.equipped = { [5] = stub.equipped[5] }
	mod:RefreshWindow()
	check(stub.findText("Everything counted is enchanted"), "all enchanted says so")

	-- The settings pane (SPEC F-2.14).
	local panel = CreateFrame("Frame", nil, UIParent)
	mod:BuildSettings(panel)
	eq(mod.levelValue:GetText(), "50", "the level shows")
	mod.levelPlus:Click()
	eq(mod.db.minLevel, 51, "+ raises it")
	eq(mod.levelValue:GetText(), "51", "and the label follows")
	mod.levelMinus:Click(); mod.levelMinus:Click()
	eq(mod.db.minLevel, 49, "- lowers it")
	mod.db.minLevel = 1
	mod.levelMinus:Click()
	eq(mod.db.minLevel, 1, "and stops at 1")
	mod.db.minLevel = 50
	check(mod.qualityButton:GetText():find("Rare"), "the quality button shows Rare")
	mod.qualityButton:Click()
	eq(mod.db.minQuality, 4, "clicking cycles to Epic")
	mod.qualityButton:Click(); mod.qualityButton:Click()
	eq(mod.db.minQuality, 0, "and wraps from Legendary to Poor")
	mod.db.minQuality = 3
	mod.slotBoxes.legs:Click()
	eq(mod.db.slot_legs, true, "a slot box saves")
	mod.slotBoxes.legs:Click()
	check(mod.slotBoxes.ranged ~= nil, "the ranged slot is offered where it exists")

	-- Turning off.
	mod:ShowWindow()
	mod:SetWanted(false)
	check(not mod.window:IsShown(), "turning it off closes the window")
	stub.reset()
	real:HandleSlash("enchantfinder")
	check(stub.chatMatches("is off"), "and the command is refused again")

	stub.equipped = {}
	_G.DyrutilitiesCharDB = savedDB
end)

suite("module: enchant finder, enchant list", function()
	local savedDB = _G.DyrutilitiesCharDB
	local real = loadWithEnchantFinder()
	local mod = real.modules.enchantfinder
	local data = real.EnchantData

	-- The data table is well-formed.
	local slotKeys = {}
	for _, slot in ipairs(mod.SLOTS) do slotKeys[slot.key] = true end
	local bad = {}
	for index, entry in ipairs(data) do
		local targets = (entry.slot and 1 or 0) + (entry.slots and 1 or 0) + (entry.fits and 1 or 0)
		local ok = (entry.spell or entry.item) and not (entry.spell and entry.item)
			and type(entry.name) == "string" and targets == 1
			and (not entry.spell or type(entry.skill) == "number")
			and (not entry.item or type(entry.level) == "number")
			and (not entry.slot or slotKeys[entry.slot])
			and (not entry.fits or mod.FITS[entry.fits])
		if entry.slots then for _, key in ipairs(entry.slots) do ok = ok and slotKeys[key] end end
		if not ok then bad[#bad + 1] = tostring(entry.name or index) end
	end
	eq(table.concat(bad, ", "), "", "every data entry is well-formed")
	check(#data >= 230, "the data holds Wowhead's list (" .. #data .. " entries)")

	mod:SetWanted(true)
	equipTestGear()
	mod:ShowWindow()

	-- Opening it from a row (F-2.16, F-2.21).
	local wristRow = mod.window.rows[1]
	eq(wristRow.slotId, 9, "the first row is the wrist")
	wristRow.enchantsButton:Click()
	local list = mod.listWindow
	check(list and list:IsShown(), "the row's Enchants button opens the list")
	eq(list.slotId, 9, "for that item")
	eq(select(2, list:GetPoint()), mod.window, "beside the finder")
	eq(stub.lastCall("Raise")[1], "DyrutilitiesEnchantList", "and on top")
	check(stub.findText("Enchants: Wrist"), "titled with the slot")

	local entries = mod.lastEnchantList
	local wristSpells = 0
	for _, entry in ipairs(data) do if entry.slot == "wrist" then wristSpells = wristSpells + 1 end end
	eq(#entries, wristSpells, "every bracer enchant, nothing else")
	local highest = 0
	for _, entry in ipairs(entries) do highest = math.max(highest, entry.skill) end
	eq(entries[1].skill, highest, "highest skill first")
	local sorted = true
	for i = 2, #entries do if entries[i].skill > entries[i - 1].skill then sorted = false end end
	check(sorted, "ordered by Enchanting skill, high to low (F-2.19)")
	eq(entries[#entries].spell, 7418, "lowest skill last")
	local top = entries[1]
	eq(list.headers[1].text:GetText(), "Enchanting", "under an Enchanting heading")
	check(not list.headers[2] or not list.headers[2]:IsShown(), "and no other-sources heading for a wrist")
	eq(list.rows[1].requirement:GetText(), "Enchanting " .. top.skill, "each row shows the skill")
	eq(list.rows[1].name:GetText(), "Spell " .. top.spell, "and the client's name")
	list.rows[1]:Fire("OnEnter")
	eq(stub.lastCall("GameTooltip:SetSpellByID")[1], top.spell, "hovering shows the client's tooltip")

	wristRow.enchantsButton:Click()
	check(not list:IsShown(), "the same button again closes it")
	wristRow.enchantsButton:Click()
	mod.window.rows[3].enchantsButton:Click()
	eq(list.slotId, 16, "another row's button switches it")
	check(list:IsShown(), "without closing")

	-- A one-handed sword: weapon enchants and a chain, nothing two-handed.
	local function has(field, id)
		for _, entry in ipairs(mod.lastEnchantList) do if entry[field] == id then return true end end
		return false
	end
	check(has("spell", 20034), "Crusader fits a one-hander")
	check(not has("spell", 20030), "2H Superior Impact does not")
	check(has("item", 6041), "a weapon chain fits")
	check(not has("item", 6043), "a counterweight does not")
	local firstItem
	for i, entry in ipairs(mod.lastEnchantList) do if entry.item then firstItem = firstItem or i end end
	check(firstItem and not mod.lastEnchantList[firstItem - 1].item, "other sources come after Enchanting")
	eq(list.headers[2].text:GetText(), "Other sources", "under their own heading")

	stub.equipped[16].equipLoc = "INVTYPE_2HWEAPON"
	stub.equipped[16].subclassID = 8
	mod:ShowEnchantList(16)
	check(has("spell", 20030) and has("spell", 20034), "a two-hander takes both 2H and weapon enchants")
	check(has("item", 6043), "and a counterweight")
	stub.equipped[16].subclassID = 10
	mod:ShowEnchantList(16)
	check(not has("item", 6043), "but not a staff")

	-- Off hand: shield vs held.
	stub.equipped[17].link = stub.itemLink(106, "Rare Orb")
	mod:ShowEnchantList(17)
	check(has("spell", 1219579), "a held item takes Off-Hand enchants")
	check(not has("spell", 20017), "not shield enchants")
	stub.equipped[17].equipLoc = "INVTYPE_SHIELD"
	mod:ShowEnchantList(17)
	check(has("spell", 20017) and has("item", 12645), "a shield takes shield enchants and spikes")
	check(not has("spell", 1219579), "not Off-Hand ones")

	-- Head: arcanums; raid idols hidden until asked (F-2.20).
	mod:ShowEnchantList(1)
	check(has("item", 18329), "arcanums fit the head")
	check(not has("item", 19782), "raid idols are hidden by default")
	list.raidBox:Click()
	eq(mod.db.showRaid, true, "the raid box saves")
	check(has("item", 19782), "and shows them")
	check(stub.findText("Zul'Gurub"), "labelled with their raid")
	list.raidBox:Click()

	-- Names: the client's, else Wowhead's.
	stub.uncachedItems[18330] = true
	mod:RefreshEnchantList()
	local names = {}
	for _, row in ipairs(list.rows) do if row:IsShown() then names[row.name:GetText()] = true end end
	check(names["Arcanum of Focus"], "an uncached item falls back to Wowhead's name")
	check(names["Lesser Arcanum of Voracity (Strength)"], "the look-alike Voracity arcanums keep their stat")
	check(names["Item 18329"], "otherwise the client's name")
	stub.uncachedItems = {}

	-- Neck and ranged.
	stub.equipped[2] = { link = stub.itemLink(110, "Rare Choker"), quality = 3, equipLoc = "INVTYPE_NECK" }
	mod:ShowEnchantList(2)
	check(has("spell", 1249059), "a necklace takes Necklace enchants")
	stub.equipped[18] = { link = stub.itemLink(108, "Gun"), quality = 3, equipLoc = "INVTYPE_RANGEDRIGHT", classID = 2, subclassID = 3 }
	mod:ShowEnchantList(18)
	check(has("item", 279272), "a gun takes scopes")
	stub.equipped[18].subclassID = 19
	mod:ShowEnchantList(18)
	eq(#mod.lastEnchantList, 0, "a wand takes nothing")
	check(stub.findText("no known enchant fits"), "and says so")

	-- It follows the item, and the finder.
	stub.equipped[18] = nil
	stub.fire("PLAYER_EQUIPMENT_CHANGED", 18, true)
	stub.runTimers()
	check(not list:IsShown(), "taking the item off closes its list")
	mod:ShowEnchantList(9)
	mod.window.closeButton:Click()
	check(not list:IsShown(), "closing the finder closes the list")
	mod:ShowWindow(); mod:ShowEnchantList(9)
	mod:SetWanted(false)
	check(not list:IsShown(), "turning the feature off closes it")

	stub.equipped = {}
	_G.DyrutilitiesCharDB = savedDB
end)

suite("module: enchant finder, edge cases", function()
	local savedDB = _G.DyrutilitiesCharDB
	local real = loadWithEnchantFinder()
	local C = real.Compat
	eq(C.ParseEnchantId(stub.itemLink(1, "x")), 0, "an empty enchant field is 0")
	eq(C.ParseEnchantId(stub.itemLink(1, "x", 2564)), 2564, "a set one is read")
	eq(C.ParseEnchantId("|Hitem:1:0:0|h[x]|h"), 0, "an explicit 0 is 0")
	eq(C.ParseEnchantId("|Hspell:1|h"), nil, "a non-item link is nil")

	-- A client without a ranged slot.
	stub.slotIds.RangedSlot = nil
	local slots = real.modules.enchantfinder:AvailableSlots()
	local hasRanged = false
	for _, slot in ipairs(slots) do if slot.key == "ranged" then hasRanged = true end end
	eq(hasRanged, false, "no ranged slot on the client hides it from settings")
	stub.slotIds.RangedSlot = 18

	-- A module command that clashes with a core command fails at load.
	local clash = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", clash) end
	clash:RegisterModule("clashing", { commands = { reset = { run = function() end } } })
	local ok, err = pcall(function()
		for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", clash) end
	end)
	eq(ok, false, "a module command named like a core command is refused")
	check(tostring(err):find("core command"), "and says why")
	local dup = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", dup) end
	dup:RegisterModule("one", { commands = { thing = { run = function() end } } })
	local okDup = pcall(dup.RegisterModule, dup, "two", { commands = { thing = { run = function() end } } })
	eq(okDup, false, "two modules cannot share a command")

	_G.DyrutilitiesCharDB = savedDB
end)

suite("probe: enchants", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	stub.reset()
	stub.equipped = { [9] = { link = stub.itemLink(101, "Rare Bracers", 1883), quality = 3, equipLoc = "INVTYPE_WRIST" } }
	probe("enchants")
	local record = DyrutilitiesProbeDB.enchants
	check(record ~= nil, "the probe saves a record")
	local wrist
	for _, entry in ipairs(record.slots) do if entry.slotName == "WristSlot" then wrist = entry end end
	eq(wrist.enchantField, "1883", "it reads the enchant field")
	eq(wrist.equipLoc, "INVTYPE_WRIST", "and the equip location")
	check(record.level.value == 60 and record.level.secret == false, "and the level and its secrecy")
	check(stub.chatMatches("enchant field"), "and prints it")
	stub.equipped = {}
end)

suite("probe: tankrole buffs", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	stub.reset()
	DyrutilitiesProbeDB.buffs = nil
	stub.spellNames[25780] = "Righteous Fury"
	stub.auras = { { name = "Righteous Fury", spellId = 25780, auraInstanceID = 7, duration = 1800 } }

	for _, event in ipairs({ "UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED" }) do stub.validEvents[event] = true end
	stub.secretValues["secret-aura"] = true

	probe("tankrole buffs target 25780")
	probe("tankrole buffs")
	local state = DyrutilitiesProbeDB.buffs
	local entry = state.log[#state.log]
	eq(entry.watched.inList, "found", "a readable buff is found in the list")
	eq(entry.watched.byID, "Righteous Fury #25780 @7", "and by spell ID")
	eq(state.instanceID, 7, "and its instance ID is remembered")
	check(state.api["C_Secrets.ShouldAurasBeSecret"], "with the APIs present recorded")

	probe("tankrole buffs watch")
	check(state.watching, "watch starts recording")
	local count = #state.log
	stub.fire("UNIT_AURA", "player", { isFullUpdate = false })
	stub.fire("UNIT_AURA", "player", { isFullUpdate = false })
	eq(#state.log, count + 1, "identical readings are counted, not repeated")
	eq(state.log[#state.log].repeats, 1, "as repeats")
	stub.fire("UNIT_AURA", "party1", {})
	eq(#state.log, count + 1, "other units are ignored")

	stub.aurasSecret = true
	stub.fire("PLAYER_REGEN_DISABLED")
	entry = state.log[#state.log]
	eq(entry.watched.inList, "unreadable", "a secret list is not mistaken for a missing buff")
	eq(entry.watched.byID, "nil", "the by-ID lookup's answer is recorded as given")
	eq(entry.auras[1], "<secret>", "no secret value is saved")
	eq(entry.watched.trackedStillListed, "yes", "the remembered instance is still listed")
	stub.runTimers()

	stub.auras = {}
	stub.fire("UNIT_AURA", "player", { removedAuraInstanceIDs = { 7 } })
	entry = state.log[#state.log]
	check(entry.extra:find("TRACKED%-REMOVED"), "losing the tracked instance is noted")
	eq(entry.watched.trackedStillListed, "no", "and it leaves the list")

	stub.aurasSecret = false
	stub.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", 25780)
	check(stub.chatMatches("cast #25780 Righteous Fury"), "the player's casts are recorded")

	probe("tankrole buffs mark buff is off")
	eq(state.log[#state.log].extra, "buff is off", "marks are recorded")
	probe("tankrole buffs watch")
	count = #state.log
	stub.fire("UNIT_AURA", "player", {})
	eq(#state.log, count, "watch stops recording")
	probe("tankrole buffs clear")
	eq(#state.log, 0, "clear empties the log")
	stub.reset()
	probe("tankrole buffs frobnicate")
	check(stub.chatMatches("Usage: /dyruprobe tankrole buffs"), "an unknown word prints usage")
	eq(#state.log, 0, "and records nothing")
	stub.auras = {}
	stub.secretValues["secret-aura"] = nil
end)

suite("probe: load timing", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	stub.reset()
	probe("lootframes timing")
	local timing = DyrutilitiesProbeDB.loadTiming
	check(timing and timing.atProbeLoad:find("Update:yes"), "presence at load is recorded")
	check(#timing.events > 0 and timing.events[1]:find("ADDON_LOADED"), "and each load event after it")
	check(stub.chatMatches("load timing"), "and printed")
end)

suite("module: target cast bar", function()
	local savedDB = _G.DyrutilitiesCharDB
	_G.DyrutilitiesCharDB = nil
	stub.reset()
	EditModeManagerFrame:Hide()
	local bar = TargetFrameSpellBar
	stub.placeTargetCastBar("enemy")

	-- Both Edit Mode modules, as the TOC loads them, to exercise the shared panel.
	local real = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", real) end
	loadFile("Modules/LootFramePositions/LootFramePositions.lua")("Dyrutilities", real)
	loadFile("Modules/TargetCastBar/TargetCastBar.lua")("Dyrutilities", real)
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", real) end
	stub.fire("ADDON_LOADED", "Dyrutilities")

	local mod = real.modules.targetcastbar
	local loot = real.modules.lootframepositions
	check(mod ~= nil, "the module registers under its key")
	eq(mod:IsWanted(), false, "and defaults to off")
	eq(mod.db.showHandle, false, "the handle defaults to hidden")
	eq(mod.db.point, nil, "no saved position")
	eq(mod.db.scale, nil, "no saved scale")
	eq(mod.db.width, nil, "no saved width")
	check((mod:IsAvailable()), "available: Edit Mode callbacks and a target cast bar exist")

	check(mod:SetWanted(true), "turning it on is accepted")
	check(mod:IsRunning(), "and starts it live")
	eq(real.Compat.IsTargetCastBarHeld(), false, "with nothing saved, the bar is not held")
	stub.placeTargetCastBar("friendly")
	eq(select(2, bar:GetPoint()), TargetFrame, "and Blizzard places it as usual")
	eq(select(5, bar:GetPoint()), -20, "where it puts it for a friendly target")

	-- Edit Mode and the shared panel.
	local panel = mod.panel
	check(not panel:IsShown(), "the panel is hidden outside Edit Mode")
	EditModeManagerFrame:EnterEditMode()
	EventRegistry:TriggerEvent("EditMode.Enter")
	check(panel:IsShown(), "the panel shows when Edit Mode opens")
	local box = panel.boxes.targetcastbar
	check(box and box:IsShown(), "with a Target Cast Bar box")
	check(not panel.boxes.roll:IsShown() and not panel.boxes.alert:IsShown(),
		"and no Loot Frame Positions rows while that feature is off")
	eq(panel.height, 24 + 6 + 26, "sized for one row")
	check(not mod.handle:IsShown(), "no handle until the box is ticked")

	box:Click()
	eq(mod.db.showHandle, true, "ticking the box is saved")
	check(mod.handle:IsShown(), "and shows the handle")
	eq(mod.handle:GetFrameStrata(), "FULLSCREEN_DIALOG", "above Edit Mode")

	loot:SetWanted(true)
	check(panel.boxes.roll:IsShown() and panel.boxes.alert:IsShown(), "turning on Loot Frame Positions adds its rows")
	eq(panel.height, 24 + 6 + 3 * 26, "and the panel grows to three rows")
	eq(select(3, panel.boxes.targetcastbar:GetPoint()), -24 - 2 * 26, "ours below theirs, in TOC order")
	loot:SetWanted(false)
	check(not panel.boxes.roll:IsShown(), "and off again removes them")
	eq(select(3, panel.boxes.targetcastbar:GetPoint()), -24, "ours moves back up")

	-- Drag: the bar now sits on our anchor.
	mod.anchor.cx, mod.anchor.cy = UIParent.cx + 40, UIParent.cy - 150
	mod.handle:Fire("OnDragStop")
	local point = mod.db.point
	check(point and point[4] == 40 and point[5] == -150, "the drop is saved as a centre offset")
	eq(select(2, bar:GetPoint()), mod.anchor, "the bar follows our anchor at once")
	eq(bar:GetNumPoints(), 1, "with one point only")

	-- Blizzard re-places it for each kind of target: ours stands every time.
	for _, kind in ipairs({ "enemy", "player", "friendly" }) do
		stub.placeTargetCastBar(kind)
		eq(select(2, bar:GetPoint()), mod.anchor, "after Blizzard places it for a " .. kind .. " target, it is ours")
		eq(select(1, bar:GetPoint()), "CENTER", "centred on our anchor")
	end

	-- Offsets shifted without a SetPoint, as measured on Forever (42, 27).
	local function centred(message)
		local p, relativeTo, _, x, y = bar:GetPoint()
		check(bar:GetNumPoints() == 1 and p == "CENTER" and relativeTo == mod.anchor and x == 0 and y == 0, message)
	end
	bar:SetPointsOffset(42, 27)
	centred("SetPointsOffset cannot shift the bar off the handle")
	bar:AdjustPointsOffset(5, 5)
	centred("nor can AdjustPointsOffset")
	bar:Hide()
	bar.points[1][4], bar.points[1][5] = 42, 27   -- a mover no hook sees
	bar:Show()
	centred("and a shift no hook saw is undone when the bar shows")
	mod:SetWanted(false)
	eq(select(4, bar:GetPoint()), 47, "turned off, Blizzard's own offsets are what comes back")
	eq(select(5, bar:GetPoint()), 32, "both of them")
	mod:SetWanted(true)

	-- Blizzard adding its point without clearing ours first.
	bar:SetPoint("TOPLEFT", TargetFrame, "BOTTOMLEFT", 25, 3)
	centred("a SetPoint with no ClearAllPoints leaves only our point")
	mod:SetWanted(false)
	eq(bar:GetNumPoints(), 1, "and our point is not handed back as Blizzard's")
	eq(select(2, bar:GetPoint()), TargetFrame, "only Blizzard's is")
	mod:SetWanted(true)

	-- The bar inherits the target frame's scale; the handle has to match it.
	local plainScale = TargetFrame.GetEffectiveScale
	TargetFrame.GetEffectiveScale = function() return 1.4 end
	mod:RefreshHandle()
	check(math.abs(mod.anchor:GetWidth() - 210) < 0.01, "the handle allows for the target frame's scale")
	TargetFrame.GetEffectiveScale = plainScale
	mod:RefreshHandle()
	check(math.abs(mod.anchor:GetWidth() - 150) < 0.01, "and follows it back")

	-- Scale and width, held against Blizzard too.
	mod:StepScale(1)
	eq(mod.db.scale, 1.1, "+ scale saves 110%")
	eq(bar:GetScale(), 1.1, "and applies it")
	bar:SetScale(1)
	eq(bar:GetScale(), 1.1, "Blizzard setting the scale back is undone")
	mod:StepWidth(1)
	eq(mod.db.width, 160, "+ width starts from Blizzard's 150")
	eq(bar:GetWidth(), 160, "and applies it")
	bar:SetWidth(150)
	eq(bar:GetWidth(), 160, "Blizzard setting the width back is undone")
	bar:SetSize(150, 10)
	eq(bar:GetWidth(), 160, "through SetSize too")
	check(math.abs(mod.anchor:GetWidth() - 176) < 0.01, "the handle covers the bar's scaled width")
	for _ = 1, 30 do mod:StepScale(-1) end
	eq(mod.db.scale, 0.5, "scale stops at 50%")
	for _ = 1, 40 do mod:StepWidth(1) end
	eq(mod.db.width, 400, "width stops at 400")
	mod:Set("scale", 1.1)
	mod:Set("width", 160)

	-- A protected bar in combat waits for combat to end (a guard: retail's isn't protected).
	bar.protected = true
	stub.inCombat = true
	stub.placeTargetCastBar("enemy")
	eq(select(2, bar:GetPoint()), TargetFrame, "a protected bar is left alone in combat")
	stub.inCombat = false
	stub.fire("PLAYER_REGEN_ENABLED")
	eq(select(2, bar:GetPoint()), mod.anchor, "and taken back when combat ends")
	bar.protected = nil

	EventRegistry:TriggerEvent("EditMode.Exit")
	EditModeManagerFrame:Hide()
	check(not panel:IsShown(), "the panel hides when Edit Mode closes")
	check(not mod.handle:IsShown(), "and so does the handle")

	-- Off: everything goes back to Blizzard's last values; on again re-applies.
	mod:SetWanted(false)
	eq(select(2, bar:GetPoint()), TargetFrame, "turning it off gives the bar back to Blizzard's place")
	eq(select(5, bar:GetPoint()), 7, "its last one, for the enemy target")
	eq(bar:GetScale(), 1, "Blizzard's scale")
	eq(bar:GetWidth(), 150, "and Blizzard's width")
	stub.placeTargetCastBar("player")
	eq(select(5, bar:GetPoint()), -42, "and Blizzard's next placement stands")
	mod:SetWanted(true)
	eq(select(2, bar:GetPoint()), mod.anchor, "turning it on again re-applies the position")
	eq(bar:GetScale(), 1.1, "and the scale")

	-- Settings pane and resets.
	local host = CreateFrame("Frame", nil, UIParent)
	mod:BuildSettings(host)
	check(mod.statusLabel:GetText():find("pinned"), "settings say the bar is pinned")
	check(mod.scaleValue:GetText():find("110%%"), "and show the scale")
	check(mod.widthValue:GetText():find("160"), "and the width")
	mod.resetPositionButton:Click()
	eq(mod.db.point, nil, "Reset position forgets the position")
	eq(select(2, bar:GetPoint()), TargetFrame, "and the bar goes back to Blizzard's place")
	eq(bar:GetScale(), 1.1, "but keeps the scale")
	stub.placeTargetCastBar("friendly")
	eq(select(5, bar:GetPoint()), -20, "Blizzard places it again")
	eq(bar:GetScale(), 1.1, "while the scale is still held")
	check(mod.statusLabel:GetText():find("Blizzard"), "and settings say so")
	mod.resetSizeButton:Click()
	eq(mod.db.scale, nil, "Reset size forgets the scale")
	eq(mod.db.width, nil, "and the width")
	eq(bar:GetScale(), 1, "Blizzard's scale is back")
	eq(bar:GetWidth(), 150, "and Blizzard's width")
	eq(real.Compat.IsTargetCastBarHeld(), false, "and nothing is held any more")
	check(mod.scaleValue:GetText():find("default"), "settings show the defaults")

	mod:SetWanted(false)
	stub.placeTargetCastBar("enemy")
	bar:Hide()
	_G.DyrutilitiesCharDB = savedDB
end)

suite("module: target cast bar, missing bar", function()
	local savedDB = _G.DyrutilitiesCharDB
	_G.DyrutilitiesCharDB = nil
	local bar, frame = _G.TargetFrameSpellBar, _G.TargetFrame
	_G.TargetFrameSpellBar, _G.TargetFrame = nil, nil
	local real = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", real) end
	loadFile("Modules/TargetCastBar/TargetCastBar.lua")("Dyrutilities", real)
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", real) end
	stub.fire("ADDON_LOADED", "Dyrutilities")
	local mod = real.modules.targetcastbar
	local available, reason = mod:IsAvailable()
	eq(available, false, "with no target cast bar the feature is unavailable")
	check(reason and reason:find("cast bar"), "and says why")
	eq(mod:SetWanted(true), false, "and refuses to start")
	_G.TargetFrameSpellBar, _G.TargetFrame = bar, frame
	_G.DyrutilitiesCharDB = savedDB
end)

local RIGHTEOUS_FURY = { name = "Righteous Fury", spellId = 25780, auraInstanceID = 7 }

local function loadTankRole()
	local real = {}
	for _, path in ipairs(CORE) do loadFile(path)("Dyrutilities", real) end
	loadFile("Modules/TankRole/TankRole.lua")("Dyrutilities", real)
	for _, path in ipairs(UI) do loadFile(path)("Dyrutilities", real) end
	stub.fire("ADDON_LOADED", "Dyrutilities")
	return real.modules.tankrole, real
end

suite("module: tank role", function()
	local savedDB = _G.DyrutilitiesCharDB
	_G.DyrutilitiesCharDB = nil
	stub.reset()
	stub.auras, stub.aurasSecret, stub.inCombat = {}, false, false
	stub.lfgRoles = { tank = false, healer = true, dps = true }

	local mod = loadTankRole()
	eq(mod:IsWanted(), false, "defaults to off")
	check((mod:IsAvailable()), "available to a paladin")

	local function setCalls() return stub.countCalls("SetRoles") end
	local function buff(on)
		stub.auras = on and { RIGHTEOUS_FURY } or {}
		stub.fire("UNIT_AURA", "player", {})
	end
	-- Expect `n` role changes since the last call, then give the roles back.
	local seen = 0
	local function expect(n, message)
		eq(setCalls() - seen, n, message)
		seen = setCalls()
		stub.lfgRoles = { tank = false, healer = true, dps = true }
	end

	buff(true)
	expect(0, "off: Righteous Fury does nothing")

	-- Turned on with the buff already up.
	check(mod:SetWanted(true), "turning it on is accepted")
	stub.runTimers()
	stub.fire("UNIT_AURA", "player", {})
	expect(0, "a buff already on does not trigger it")

	buff(false)
	expect(0, "nor does the buff ending")
	stub.fire("UNIT_AURA", "party1", {})
	expect(0, "nor another unit's auras")

	stub.chat = {}
	LFGListingFrame:LoadSoloRoles()
	eq(stub.roleBoxes(), "-HD", "the finder's boxes start on the old roles")
	buff(true)
	eq(stub.roleBoxes(), "T--", "coming on updates the finder's boxes too")
	local roles = stub.lfgRoles
	check(roles.tank == true and roles.healer == false and roles.dps == false, "coming on sets Tank only")
	check(stub.chatMatches("Group Finder role is now Tank"), "and says so")
	expect(1, "once")
	stub.fire("UNIT_AURA", "player", {})
	expect(0, "and not again while it stays on")

	-- Already Tank only.
	buff(false)
	LFGListingFrame:LoadSoloRoles()
	stub.lfgRoles = { tank = true, healer = false, dps = false }
	stub.chat = {}
	buff(true)
	eq(stub.roleBoxes(), "T--", "already Tank only: out-of-date boxes are still put right")
	expect(0, "nothing is set")
	check(not stub.chatMatches("Tank"), "and nothing is said")

	-- The window loads on demand, so it may not exist yet.
	local window = _G.LFGListingFrame
	_G.LFGListingFrame = nil
	buff(false)
	stub.chat = {}
	buff(true)
	stub.runTimers()
	check(stub.chatMatches("now Tank"), "with no finder window loaded, the roles are still set")
	expect(1, "once")
	_G.LFGListingFrame = window

	-- Hidden auras are not missing auras.
	stub.inCombat, stub.aurasSecret = true, true
	stub.fire("UNIT_AURA", "player", {})
	stub.inCombat, stub.aurasSecret = false, false
	stub.fire("PLAYER_REGEN_ENABLED")
	stub.runTimers()
	expect(0, "a buff hidden during combat is not taken for one that came back")
	buff(false)
	stub.inCombat, stub.aurasSecret = true, true
	buff(true)
	expect(0, "coming on while hidden does nothing yet")
	stub.inCombat, stub.aurasSecret = false, false
	stub.fire("PLAYER_REGEN_ENABLED")
	stub.runTimers()
	expect(1, "and is acted on once combat ends")

	-- With no secrecy API at all, combat itself counts as hidden.
	local secrets = _G.C_Secrets
	_G.C_Secrets = nil
	buff(false)
	stub.inCombat = true
	buff(true)
	expect(0, "without C_Secrets, combat is not trusted")
	stub.inCombat = false
	_G.C_Secrets = secrets
	stub.fire("PLAYER_REGEN_ENABLED")
	stub.runTimers()
	expect(1, "and it catches up afterwards")

	-- A secret unit token must not be compared.
	stub.secretValues["secret-unit"] = true
	stub.fire("UNIT_AURA", "secret-unit", {})
	stub.secretValues["secret-unit"] = nil
	expect(0, "a secret unit is ignored")

	-- Zoning: the list may be empty for a moment.
	stub.fire("PLAYER_LEAVING_WORLD")
	buff(false)
	stub.runTimers()
	stub.fire("PLAYER_ENTERING_WORLD")
	buff(false)
	buff(true)
	stub.runTimers()
	expect(0, "a buff list refilling after a loading screen is not the buff coming on")
	buff(false)
	buff(true)
	expect(1, "and it works again afterwards")

	-- Refused by the client.
	buff(false)
	stub.lfgRolesRefused = true
	stub.chat = {}
	buff(true)
	check(stub.chatMatches("refused"), "a refusal is reported, not claimed as done")
	stub.lfgRolesRefused = false
	expect(1, "after one try")

	mod:SetWanted(false)
	buff(false)
	buff(true)
	expect(0, "turned off, it stops")

	-- A login, with the choice saved and the buff already on.
	mod = loadTankRole()
	stub.auras = {}
	mod.entry.enabled = true
	stub.fire("PLAYER_LOGIN")
	buff(true)
	stub.fire("PLAYER_ENTERING_WORLD")
	stub.runTimers()
	check(mod:IsRunning(), "it starts at login")
	expect(0, "and logging in with the buff on does nothing")
	mod:SetWanted(false)

	stub.auras = {}
	stub.lfgRoles = { tank = false, healer = false, dps = true }
	stub.reset()
	_G.DyrutilitiesCharDB = savedDB
end)

suite("module: tank role, unavailable", function()
	local savedDB = _G.DyrutilitiesCharDB
	_G.DyrutilitiesCharDB = nil
	stub.class = "WARRIOR"
	local mod = loadTankRole()
	local available, reason = mod:IsAvailable()
	eq(available, false, "unavailable to other classes")
	check(reason and reason:find("paladin"), "and says why")
	stub.class = "PALADIN"
	local api = _G.C_LFGListRoles
	_G.C_LFGListRoles = nil
	available, reason = mod:IsAvailable()
	eq(available, false, "unavailable without Group Finder roles")
	check(reason and reason:find("Group Finder"), "and says why")
	_G.C_LFGListRoles = api
	_G.DyrutilitiesCharDB = savedDB
end)

suite("probe: tankrole", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	stub.reset()
	DyrutilitiesProbeDB.tankrole = nil
	stub.lfgRoles = { tank = false, healer = true, dps = true }
	probe("tankrole")
	local record = DyrutilitiesProbeDB.tankrole
	check(record.survey.apis["C_LFGListRoles.SetRoles"], "the survey finds Forever's role API")
	eq(record.survey.roles, "tank false, healer true, damage true", "and reads the roles")
	probe("tankrole set")
	check(stub.lfgRoles.tank and not stub.lfgRoles.healer and not stub.lfgRoles.dps, "set makes them Tank only")
	stub.runTimers()
	check(not stub.lfgRoles.tank and stub.lfgRoles.healer and stub.lfgRoles.dps, "then puts them back")
	check(#record.log >= 4, "and logs each step")
	eq(stub.roleBoxes(), "-HD", "with the finder's boxes put back too")
	stub.lfgRoles = { tank = true, healer = false, dps = false }
	probe("tankrole set")
	check(stub.chatMatches("switched to Damage first"), "already Tank only: it makes a real change to test")
	stub.runTimers()
	check(stub.lfgRoles.tank and not stub.lfgRoles.dps, "and still ends where it began")
	stub.lfgRoles = { tank = false, healer = false, dps = true }
end)

suite("probe: target cast bar", function()
	local probe = SlashCmdList.DYRUTILITIESPROBE
	local bar = TargetFrameSpellBar
	stub.reset()
	stub.placeTargetCastBar("enemy")
	probe("castbar")
	local record = DyrutilitiesProbeDB.castbar
	check(record and record.survey, "the survey is saved")
	eq(record.survey.targetFrameSpellBarGlobal, true, "it finds TargetFrameSpellBar")
	eq(record.survey.sameFrame, true, "and that it is TargetFrame.spellbar")
	check(record.survey.target:find("enemy:yes"), "and reads the target's kind")
	check(stub.chatMatches("Target cast bar"), "and prints")

	probe("castbar compare")
	check(record.compare and record.compare.bar, "compare saves the bar's screen rectangle")
	check(stub.chatMatches("vs its handle"), "and prints it")

	probe("castbar nonsense")
	check(stub.chatMatches("Unknown castbar probe"), "an unknown castbar subcommand is reported")

	probe("castbar watch")
	stub.placeTargetCastBar("friendly")
	local logged = false
	for _, line in ipairs(record.log) do if line:find("SetPoint%(TOPLEFT") then logged = true end end
	check(logged, "watch logs Blizzard's SetPoint with its arguments")
	probe("castbar watch")
	check(stub.chatMatches("Stopped watching"), "and a second watch stops it")

	probe("castbar move")
	local anchor = _G.DyrutilitiesProbeCastBarAnchor
	eq(select(2, bar:GetPoint()), anchor, "move holds the bar to the test box")
	stub.placeTargetCastBar("player")
	eq(select(2, bar:GetPoint()), anchor, "against Blizzard's placement")
	eq(bar:GetScale(), 1.3, "scaled for the test")
	stub.runTimers()
	eq(select(2, bar:GetPoint()), TargetFrame, "when it ends the bar goes back")
	eq(bar:GetScale(), 1, "at its own scale")
	check(record.move and record.move.reanchors >= 1, "and the result is saved")
	stub.placeTargetCastBar("enemy")
	eq(select(2, bar:GetPoint()), TargetFrame, "afterwards the probe's hooks are inert")
	bar:Hide()
end)

--------------------------------------------------------------------------------
-- Run
--------------------------------------------------------------------------------

for _, entry in ipairs(suites) do
	currentSuite = entry.name
	local ok, err = pcall(entry.fn)
	if not ok then
		failures = failures + 1
		print(string.format("  ERROR [%s] %s", entry.name, tostring(err)))
	end
end

print(string.format("%d suite(s), %d check(s), %d failure(s)", #suites, checks, failures))

RESULT_FAILURES = failures
