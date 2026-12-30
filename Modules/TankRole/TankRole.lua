-- Modules/TankRole/TankRole.lua
--
-- When a paladin turns on Righteous Fury, set their Group Finder roles to Tank
-- only. See README.md beside this file, and SPEC §11 (F-4) for the decisions.
--
-- Shape of it: remember whether the buff was on the last time it could be
-- read, and act when a reading goes from off to on. The client can hide auras
-- from addons (in combat, for one), and a hidden buff looks exactly like a
-- missing one, so Compat answers "can't tell" (nil) then and the last real
-- reading stands. Nothing is ever set when the buff ends.

local ADDON, ns = ...

local Compat = ns.Compat

-- What makes a class count as tanking. A second class adds an entry here
-- (SPEC F-4.9); Righteous Fury is the only one supported (F-4.8).
local TRIGGERS = {
	PALADIN = { spellID = 25780, name = "Righteous Fury" },
}

local SETTLE_SECONDS = 2     -- after a login, reload or zone change, before auras are trusted
local COMBAT_SECONDS = 0.5   -- after combat, before auras are read again
local BOXES_SECONDS = 0.5    -- after setting the roles, before a second look at the finder's boxes

local M = ns:RegisterModule("tankrole", {
	title = "Tank Role",
	summary = "When you turn on Righteous Fury, ticks Tank as your role in the Group Finder and unticks "
		.. "Healer and Damage. It never changes them back. Your role in a party or raid is left alone. "
		.. "Paladins only.",
})

local function trigger()
	local class = Compat.GetPlayerClass()
	return class and TRIGGERS[class] or nil
end

function M:Available()
	if not Compat.HasGroupFinderRoles() then
		return false, "this client has no Group Finder roles to set"
	end
	if not Compat.hasPlayerAuraLookup then
		return false, "this client does not let addons look up your buffs"
	end
	if not trigger() then return false, "only paladins have Righteous Fury" end
	return true
end

function M:SetTank()
	local roles = Compat.GetGroupFinderRoles()
	if roles and roles.tank and not roles.healer and not roles.dps then
		Compat.RefreshGroupFinderBoxes()   -- the boxes can be out of date even so
		return
	end
	local name = trigger().name
	if Compat.SetGroupFinderRoles(true, false, false) then
		-- Blizzard's window doesn't follow an addon's change by itself. Again a
		-- moment later, in case the client is slow to report the new roles.
		Compat.RefreshGroupFinderBoxes()
		self:Schedule("boxes", BOXES_SECONDS, Compat.RefreshGroupFinderBoxes)
		self:Print(name .. " is on, so your Group Finder role is now Tank.")
	else
		self:Print(name .. " is on, but the game refused to set your Group Finder role to Tank.")
	end
end

--- Read the buff, and act if it has come on since the last real reading. The
-- first reading only sets the baseline: a buff already on does nothing.
function M:Check()
	if self.settling then return end
	local on = Compat.PlayerHasAura(trigger().spellID)
	if on == nil then return end
	local before = self.active
	self.active = on
	if on and before == false then self:SetTank() end
end

--- Ignore the buff list until it has had time to fill in: right after a
-- loading screen it may be empty, which would look like the buff ending and
-- coming back.
function M:Settle()
	self.settling = true
	self:Schedule("settle", SETTLE_SECONDS, function()
		if self.loading then return end   -- another loading screen; its end settles again
		self.settling = false
		self:Check()
	end)
end

function M:OnEnable()
	self.active = nil
	self.loading = false

	self:RegisterEvent("UNIT_AURA", function(_, _, unit)
		-- Every unit's auras arrive here. A secret unit can't be compared.
		if Compat.IsSecret(unit) or unit ~= "player" then return end
		self:Check()
	end)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
		self:Schedule("combat", COMBAT_SECONDS, self.Check)
	end)
	self:RegisterEvent("PLAYER_LEAVING_WORLD", function()
		self.loading, self.settling = true, true
	end)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		self.loading = false
		self:Settle()
	end)

	self:Settle()
end
