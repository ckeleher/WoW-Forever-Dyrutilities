-- Core/EditModePanel.lua
--
-- The one small "Dyrutilities" panel shown under Edit Mode's window (SPEC
-- F-1.5, shared since D-26). A module adds checkboxes to it with AddToggle; a
-- row shows only while its module is running, and the panel shows only while
-- Edit Mode is open and at least one row does. What a box DOES (showing a
-- handle, say) is the module's business: the panel only draws the boxes.
--
-- Edit Mode itself is reached through Compat.OnEditMode, as everywhere else.

local ADDON, ns = ...

local Compat = ns.Compat
local Widgets = ns.Widgets

local Panel = {}
ns.EditModePanel = Panel

local STRATA = "FULLSCREEN_DIALOG"   -- verified visible over Edit Mode (COMPAT_FINDINGS "Edit Mode")
local WIDTH = 230
local ROW_HEIGHT = 26
local TOP = 24

Panel.rows = {}      -- in registration order, which is TOC order
local byKey = {}

--- Add a checkbox row.
-- @param module the owning module (the row shows only while it runs)
-- @param key    unique across every module; also the key in `frame.boxes`
-- @param def    label; available() -> boolean; checked() -> boolean;
--               onToggle(checked) on a user click
function Panel:AddToggle(module, key, def)
	assert(type(key) == "string" and byKey[key] == nil, "Edit Mode panel key taken: " .. tostring(key))
	local row = { module = module, key = key, label = def.label or key,
		available = def.available, checked = def.checked, onToggle = def.onToggle }
	byKey[key] = row
	self.rows[#self.rows + 1] = row
	if self.frame then self:BuildRow(row) end
	return row
end

function Panel:BuildRow(row)
	local frame = self.frame
	local box = Widgets:Checkbox(frame, 22, function(checked)
		if row.onToggle then row.module:Safe("editmode:" .. row.key, row.onToggle, checked) end
		self:Refresh()
	end)
	local label = Widgets:Label(box, row.label, "GameFontHighlight")
	label:SetPoint("LEFT", box, "RIGHT", 4, 0)
	box.label = label
	box.rowKey = row.key
	frame.boxes[row.key] = box
	row.box = box
end

--- The panel's frame, built on first use.
function Panel:Frame()
	if self.frame then return self.frame end
	local frame = CreateFrame("Frame", "DyrutilitiesEditModePanel", UIParent)
	frame:SetSize(WIDTH, TOP + 6 + ROW_HEIGHT)
	frame:SetFrameStrata(STRATA)
	frame:EnableMouse(true)
	Widgets:Box(frame)
	local title = Widgets:Label(frame, "Dyrutilities", "GameFontNormal")
	title:SetPoint("TOPLEFT", 10, -8)
	frame.boxes = {}
	frame:Hide()
	self.frame = frame
	for _, row in ipairs(self.rows) do self:BuildRow(row) end

	self.editing = Compat.IsEditModeActive()
	Compat.OnEditMode("editmodepanel",
		function() self.editing = true self:Refresh() end,
		function() self.editing = false self:Refresh() end)
	return frame
end

local function isAvailable(row)
	if not row.available then return true end
	local ok, available = pcall(row.available)
	return ok and available and true or false
end

local function isChecked(row)
	if not row.checked then return false end
	local ok, checked = pcall(row.checked)
	return ok and checked and true or false
end

--- Lay out the rows of running modules and show or hide the panel to match
-- Edit Mode. Modules call this when they start or stop.
function Panel:Refresh()
	local frame = self.frame
	if not frame then return end
	local shownRows = 0
	for _, row in ipairs(self.rows) do
		local box = row.box
		if row.module.running then
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", 8, -TOP - shownRows * ROW_HEIGHT)
			box:Show()
			shownRows = shownRows + 1
			if isAvailable(row) then
				box:Enable()
				box:SetChecked(isChecked(row))
				box.label:SetTextColor(1, 1, 1)
				box.label:SetText(row.label)
			else
				box:Disable()
				box:SetChecked(false)
				box.label:SetTextColor(0.5, 0.5, 0.5)
				box.label:SetText(row.label .. " (not available yet)")
			end
		else
			box:Hide()
		end
	end
	if shownRows > 0 and self.editing then
		frame:SetHeight(TOP + 6 + shownRows * ROW_HEIGHT)
		Compat.AnchorBelowEditMode(frame)
		frame:Show()
	else
		frame:Hide()
	end
end
