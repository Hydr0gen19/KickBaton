local _, ns = ...

local L = ns.L
local Rotation = ns:NewModule("Rotation")

-- Runtime only: turns per squad and cooldown expiries from broadcasts or baseline values, never read from others.

Rotation.turn = {}
Rotation.cooldowns = {}

function Rotation:TurnIndex(squadIndex)
	return self.turn[squadIndex] or 1
end

function Rotation:CurrentPlayer(squadIndex)
	local squad = ns.Squads:Get(squadIndex)
	if not squad then return nil end
	return squad.members[self:TurnIndex(squadIndex)]
end

function Rotation:CooldownRemaining(name)
	local key = ns.Roster:Key(name)
	if not key then return 0 end

	local expiry = self.cooldowns[key]
	if not expiry then return 0 end

	local remaining = expiry - GetTime()
	if remaining <= 0 then
		self.cooldowns[key] = nil
		return 0
	end
	return remaining
end

function Rotation:IsMyTurn()
	local squadIndex, memberIndex = ns.Squads:FindSquadOf(GetUnitName("player", true))
	if not squadIndex then return false end
	return self:TurnIndex(squadIndex) == memberIndex, squadIndex
end

-- Moves to the next member off cooldown, or to whoever comes back soonest if none is.
function Rotation:AdvancePast(squadIndex, memberIndex)
	local squad = ns.Squads:Get(squadIndex)
	if not squad then return end

	local count = #squad.members
	if count == 0 then return end

	local fallbackIndex, fallbackRemaining

	for offset = 1, count do
		local candidate = ((memberIndex - 1 + offset) % count) + 1
		local remaining = self:CooldownRemaining(squad.members[candidate])

		if remaining <= 0 then
			self.turn[squadIndex] = candidate
			ns:Fire("ROTATION_CHANGED")
			return
		end

		if not fallbackRemaining or remaining < fallbackRemaining then
			fallbackRemaining, fallbackIndex = remaining, candidate
		end
	end

	self.turn[squadIndex] = fallbackIndex or 1
	ns:Fire("ROTATION_CHANGED")
end

-- A kick can arrive twice, as a unit event and a message; real cooldowns are at least 12s.
local DUPLICATE_WINDOW = 2
local lastKick = {}

function Rotation:RegisterKick(playerName, cooldownSeconds)
	local squadIndex, memberIndex = ns.Squads:FindSquadOf(playerName)
	if not squadIndex then return false end

	local key = ns.Roster:Key(playerName)

	if key then
		local now = GetTime()
		if lastKick[key] and now - lastKick[key] < DUPLICATE_WINDOW then
			return false
		end
		lastKick[key] = now
	end
	if key and cooldownSeconds and cooldownSeconds > 0 then
		self.cooldowns[key] = GetTime() + cooldownSeconds
	end

	self:AdvancePast(squadIndex, memberIndex)
	return true
end

-- Keybind path: broadcasts like a detected cast, so it also works with detection off.
function Rotation:AdvanceManual()
	local name = GetUnitName("player", true)
	local squadIndex = ns.Squads:FindSquadOf(name)
	if not squadIndex then
		ns:Print(L["ROT_NOT_IN_SQUAD"])
		return
	end

	local cooldown = ns.SelfReport and ns.SelfReport:GetOwnCooldown() or 0

	if ns.Comm then
		ns.Comm:BroadcastKick(cooldown)
	end
	self:RegisterKick(name, cooldown)

	local nextPlayer = self:CurrentPlayer(squadIndex)
	if nextPlayer then
		ns:Print(L["ROT_ADVANCED"], ns.Roster:Display(nextPlayer))
	end
end

function Rotation:Reset()
	wipe(self.turn)
	wipe(lastKick)
	ns:Fire("ROTATION_CHANGED")
end

function Rotation:OnEnable()
	-- Each pull starts from the top of every squad, so the order is predictable.
	ns:RegisterEvent("PLAYER_REGEN_ENABLED", function()
		Rotation:Reset()
	end)

	-- Squad indices shift when the roster changes, so held turns are meaningless afterwards.
	ns:On("SQUADS_CHANGED", function()
		wipe(Rotation.turn)
	end)
end
