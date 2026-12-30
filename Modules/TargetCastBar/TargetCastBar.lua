-- Modules/TargetCastBar/TargetCastBar.lua
--
-- Pin the target's cast bar to one place, whatever the target is (friendly,
-- enemy, player), and optionally change its scale and width. See README.md
-- beside this file, and SPEC §11 (F-3) for the decisions.
--
-- Shape of it: we own one anchor frame. While Edit Mode is open, the shared
-- Dyrutilities panel (Core/EditModePanel.lua) offers a "Target Cast Bar" box,
-- and ticking it shows a draggable handle on the anchor. Compat holds
-- Blizzard's bar CENTER-on-CENTER to that anchor, re-applying after every
-- change Blizzard makes to it. Compat is the only code that touches the bar.
-- With nothing saved, nothing of Blizzard's is touched at all.

local ADDON, ns = ...

local Compat = ns.Compat
local Widgets = ns.Widgets
local EditModePanel = ns.EditModePanel

local HANDLE_COLOR = { 0.1, 0.5, 1, 0.45 }   -- as Loot Frame Positions (verified visible over Edit Mode)
local HANDLE_STRATA = "FULLSCREEN_DIALOG"

-- Used when Blizzard's own size can't be read. Retail's bar is about 150x10.
local FALLBACK_WIDTH, FALLBACK_HEIGHT = 150, 10
local HANDLE_MIN_HEIGHT = 30   -- the bar itself is too thin to grab

local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 2.0, 0.1
local WIDTH_MIN, WIDTH_MAX, WIDTH_STEP = 80, 400, 10

local M = ns:RegisterModule("targetcastbar", {
	title = "Target Cast Bar",
	summary = "Pin your target's cast bar to one place, so it no longer jumps around depending on "
		.. "whether the target is friendly, an enemy or a player. Open Edit Mode, tick Target Cast Bar "
		.. "in the Dyrutilities panel under Edit Mode's window, and drag. Scale and width are in the "
		.. "settings here.",
	defaults = {
		-- point / scale / width: nil = Blizzard's. Point shape: { "CENTER", "UIParent", "CENTER", x, y }.
		showHandle = false,
	},
})

--------------------------------------------------------------------------------
-- Availability
--------------------------------------------------------------------------------

function M:Available()
	if not Compat.hasEditModeCallbacks then
		return false, "this client does not report when Edit Mode opens"
	end
	if not Compat.TargetCastBarAvailable() then
		return false, "this client has no target cast bar to hold"
	end
	return true
end

--------------------------------------------------------------------------------
-- Values
--------------------------------------------------------------------------------

local function round(value, step)
	return math.floor(value / step + 0.5) * step
end

local function clamp(value, low, high)
	if value < low then return low end
	if value > high then return high end
	return value
end

--- The scale and width in effect: ours if set, else Blizzard's.
function M:EffectiveSize()
	local blizzWidth, blizzHeight, blizzScale = Compat.GetTargetCastBarDefaults()
	local width = self.db.width or blizzWidth or FALLBACK_WIDTH
	local height = blizzHeight or FALLBACK_HEIGHT
	local scale = self.db.scale or blizzScale or 1
	return width, height, scale
end

--------------------------------------------------------------------------------
-- Anchor and handle (our own frames only)
--------------------------------------------------------------------------------

local function savePoint(frame)
	local cx, cy = frame:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if not (cx and cy and ux and uy) then return nil end
	return { "CENTER", "UIParent", "CENTER", cx - ux, cy - uy }
end

local function restorePoint(frame, point)
	frame:ClearAllPoints()
	local ok = type(point) == "table" and pcall(frame.SetPoint, frame,
		point[1], UIParent, point[3], point[4], point[5])
	return ok and true or false
end

function M:BuildAnchor()
	if self.anchor then return end
	local anchor = CreateFrame("Frame", "DyrutilitiesTargetCastBarAnchor", UIParent)
	anchor:SetSize(FALLBACK_WIDTH, HANDLE_MIN_HEIGHT)
	anchor:SetMovable(true)
	anchor:SetClampedToScreen(true)

	local handle = CreateFrame("Button", nil, anchor)
	handle:SetFrameStrata(HANDLE_STRATA)
	handle:SetAllPoints(anchor)
	Widgets:Box(handle, HANDLE_COLOR, { 0.3, 0.7, 1, 1 })
	local title = Widgets:Label(handle, "Target Cast Bar", "GameFontHighlight")
	title:SetPoint("CENTER")

	handle:EnableMouse(true)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function() anchor:StartMoving() end)
	handle:SetScript("OnDragStop", function()
		anchor:StopMovingOrSizing()
		if anchor.SetUserPlaced then pcall(anchor.SetUserPlaced, anchor, false) end
		self:Safe("drag", self.OnHandleMoved, self)
	end)
	handle:Hide()

	self.anchor, self.handle = anchor, handle
end

--- Size our anchor to the bar's footprint on screen (the handle is at least grabbable).
function M:SizeAnchor()
	if not self.anchor then return end
	local width, height, scale = self:EffectiveSize()
	-- The bar is also scaled by the target frame it belongs to; our anchor isn't.
	scale = scale * Compat.GetTargetCastBarParentScale()
	self.anchor:SetSize(width * scale, math.max(height * scale, HANDLE_MIN_HEIGHT))
end

--- Hold the bar to what is saved, or give it back to Blizzard.
function M:Apply()
	if not self.anchor then return end
	local point, scale, width = self.db.point, self.db.scale, self.db.width
	local anchored = point and restorePoint(self.anchor, point) or false
	if anchored or scale or width then
		self.applied = Compat.SetTargetCastBarLayout({
			anchor = anchored and self.anchor or nil, scale = scale, width = width,
		}) and true or false
	elseif self.applied then
		Compat.ResetTargetCastBar()
		self.applied = false
	end
	-- After the layout, so an unanchored handle reads where Blizzard put the bar.
	if not anchored then Compat.AnchorAtTargetCastBar(self.anchor) end
	self:SizeAnchor()
end

function M:OnHandleMoved()
	self.db.point = savePoint(self.anchor)
	if self.running then self:Apply() end
	self:RefreshSettings()
end

--------------------------------------------------------------------------------
-- Edit Mode
--------------------------------------------------------------------------------

EditModePanel:AddToggle(M, "targetcastbar", {
	label = "Target Cast Bar",
	available = function() return Compat.TargetCastBarAvailable() end,
	checked = function() return M.db and M.db.showHandle end,
	onToggle = function(checked)
		M:Set("showHandle", checked)
		M:RefreshHandle()
	end,
})

function M:RefreshHandle()
	EditModePanel:Refresh()
	if not self.handle then return end
	local show = self.running and self.editing and self.db.showHandle and true or false
	if show and not self.db.point then
		-- Not moved yet: start the handle where Blizzard has the bar now.
		Compat.AnchorAtTargetCastBar(self.anchor)
	end
	-- The target frame's size may have changed since the last look.
	if show then self:SizeAnchor() end
	self.handle:SetShown(show)
end

function M:OnEditModeEnter()
	self.editing = true
	if self.running then self:RefreshHandle() end
end

function M:OnEditModeExit()
	self.editing = false
	self:RefreshHandle()
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

function M:OnEnable()
	self:BuildAnchor()
	self.panel = EditModePanel:Frame()
	self:Apply()
	-- Registered once; the callbacks check `running`.
	if not self.editModeHooked then
		self.editModeHooked = Compat.OnEditMode(self.name,
			function() self:OnEditModeEnter() end,
			function() self:OnEditModeExit() end)
	end
	self.editing = Compat.IsEditModeActive()
	self:RefreshHandle()
	self:RefreshSettings()
end

function M:OnDisable()
	if self.applied then Compat.ResetTargetCastBar() end
	self.applied = false
	self:RefreshHandle()
	self:RefreshSettings()
end

function M:OnSettingChanged(key)
	if key == "scale" or key == "width" or key == "point" then self:Apply() end
end

--------------------------------------------------------------------------------
-- Settings changes (the buttons in /dyru)
--------------------------------------------------------------------------------

function M:StepScale(direction)
	local _, _, scale = self:EffectiveSize()
	self:Set("scale", clamp(round(scale + direction * SCALE_STEP, 0.05), SCALE_MIN, SCALE_MAX))
	self:RefreshSettings()
end

function M:StepWidth(direction)
	local width = self:EffectiveSize()
	self:Set("width", clamp(round(width + direction * WIDTH_STEP, WIDTH_STEP), WIDTH_MIN, WIDTH_MAX))
	self:RefreshSettings()
end

function M:ResetPosition()
	self.db.point = nil
	if self.running then self:Apply() end
	self:RefreshSettings()
	self:Print("position reset to Blizzard's.")
end

function M:ResetSize()
	self.db.scale = nil
	self.db.width = nil
	if self.running then self:Apply() end
	self:RefreshSettings()
	self:Print("scale and width reset to Blizzard's.")
end

--------------------------------------------------------------------------------
-- Settings pane in /dyru
--------------------------------------------------------------------------------

local function stepper(panel, labelText, anchorTo, onStep)
	local label = Widgets:Label(panel, labelText, "GameFontHighlight")
	label:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -14)
	local minus = Widgets:Button(panel, "-", 22, 20, function() onStep(-1) end)
	minus:SetPoint("LEFT", label, "LEFT", 80, 0)
	local value = Widgets:Label(panel, "", "GameFontHighlight")
	value:SetPoint("LEFT", minus, "RIGHT", 6, 0)
	value:SetWidth(110)
	local plus = Widgets:Button(panel, "+", 22, 20, function() onStep(1) end)
	plus:SetPoint("LEFT", value, "RIGHT", 6, 0)
	return label, value, minus, plus
end

function M:BuildSettings(panel)
	local how = Widgets:Label(panel,
		"To move it: turn this feature on, open Edit Mode (Esc > Edit Mode), tick Target Cast Bar "
		.. "in the Dyrutilities panel under Edit Mode's window, then drag the blue box. The bar then "
		.. "appears there for every target. Settings are saved for this character.", "GameFontHighlightSmall")
	how:SetPoint("TOPLEFT")
	how:SetPoint("TOPRIGHT")
	how:SetJustifyH("LEFT")
	how:SetWordWrap(true)

	local status = Widgets:Label(panel, "", "GameFontHighlight")
	status:SetPoint("TOPLEFT", how, "BOTTOMLEFT", 0, -12)
	self.statusLabel = status

	local scaleLabel, scaleValue = stepper(panel, "Scale", status, function(d) self:StepScale(d) end)
	local _, widthValue = stepper(panel, "Width", scaleLabel, function(d) self:StepWidth(d) end)
	self.scaleValue, self.widthValue = scaleValue, widthValue

	local resetPosition = Widgets:Button(panel, "Reset position", 120, 22, function() self:ResetPosition() end)
	resetPosition:SetPoint("TOPLEFT", scaleLabel, "BOTTOMLEFT", 0, -44)
	local resetSize = Widgets:Button(panel, "Reset size", 120, 22, function() self:ResetSize() end)
	resetSize:SetPoint("LEFT", resetPosition, "RIGHT", 8, 0)
	self.resetPositionButton, self.resetSizeButton = resetPosition, resetSize

	self:RefreshSettings()
end

function M:RefreshSettings()
	if not self.statusLabel then return end
	local where
	if not Compat.TargetCastBarAvailable() then
		where = "|cff808080not available on this client|r"
	elseif self.db.point then
		where = "|cff40ff40pinned|r"
	else
		where = "Blizzard's (moves with the target)"
	end
	self.statusLabel:SetText("Position: " .. where)
	local width, _, scale = self:EffectiveSize()
	self.scaleValue:SetText(string.format("%d%%", math.floor(scale * 100 + 0.5))
		.. (self.db.scale and "" or " |cff808080(default)|r"))
	self.widthValue:SetText(tostring(math.floor(width + 0.5))
		.. (self.db.width and "" or " |cff808080(default)|r"))
end
