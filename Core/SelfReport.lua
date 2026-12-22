local _, ns = ...

local L = ns.L
local SelfReport = ns:NewModule("SelfReport")

-- Watches kicks: your own casts on player and pet, plus party members' casts on party1-4.

SelfReport.available = false
SelfReport.interrupts = {}
SelfReport.spellCount = 0
SelfReport.primarySpellID = nil

-- RegisterUnitEvent takes two units per frame, so player, pet and party slots share a small pool.
local frames = {}
SelfReport.partyWatch = false

function SelfReport:RefreshSpells()
	local map, count = ns.Data:GetPlayerInterruptMap()
	self.interrupts = map
	self.spellCount = count

	self.primarySpellID = nil
	local bestCooldown
	for spellID, cooldown in pairs(map) do
		if not bestCooldown or cooldown < bestCooldown then
			bestCooldown, self.primarySpellID = cooldown, spellID
		end
	end
end

-- Own cooldowns can be secret values and comparing one errors, so pcall wraps the comparison too.
function SelfReport:GetOwnCooldown(spellID)
	spellID = spellID or self.primarySpellID
	if not spellID then return 0 end

	local baseline = self.interrupts[spellID] or 0

	local function readLive()
		if C_Spell and C_Spell.GetSpellCooldownDuration then
			local duration = C_Spell.GetSpellCooldownDuration(spellID)
			if type(duration) == "number" and duration > 0 then
				return duration
			end
		end
		if C_Spell and C_Spell.GetSpellCooldown then
			local info = C_Spell.GetSpellCooldown(spellID)
			if type(info) == "table" and type(info.duration) == "number" and info.duration > 0 then
				return info.duration
			end
		end
		return nil
	end

	local ok, live = pcall(readLive)
	if ok and live then return live end
	return baseline
end

function SelfReport:IsEnabled()
	return self.available and ns.db.selfReport ~= false
end

local function OnCastSucceeded(_, _, spellID)
	if not SelfReport:IsEnabled() then return end

	local cooldown = SelfReport.interrupts[spellID]
	if not cooldown then return end

	local actual = SelfReport:GetOwnCooldown(spellID)

	-- Broadcast first, then apply locally, so both sides move from the same event.
	if ns.Comm then
		ns.Comm:BroadcastKick(actual)
	end
	ns.Rotation:RegisterKick(GetUnitName("player", true), actual)
end

-- Party kicks work without addon messages, but the spell ID may be secret, so reads are guarded.
local function OnPartyCast(unit, spellID)
	if not SelfReport:IsEnabled() then return end

	local ok, cooldown = pcall(function()
		return ns.Data:GetAllInterruptSpells()[spellID]
	end)
	if not ok or not cooldown then return end

	local name = GetUnitName(unit, true)
	if not name then return end

	SelfReport.partyWatch = true
	ns.Rotation:RegisterKick(name, cooldown)
end

local function WatchUnits(...)
	local frame = CreateFrame("Frame")
	local ok = pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", ...)
	if not ok then return nil end

	frames[#frames + 1] = frame
	return frame
end

function SelfReport:OnEnable()
	self:RefreshSpells()

	-- If a patch blocks this event, registration fails here and manual mode takes over.
	local frame = WatchUnits("player", "pet")

	if not frame then
		self.available = false
		ns:Print(L["STATUS_SELFREPORT_OFF"])
		return
	end

	self.available = true
	frame:SetScript("OnEvent", function(_, _, unit, castGUID, spellID)
		OnCastSucceeded(unit, castGUID, spellID)
	end)

	-- Keeps turns moving when messages are blocked; RegisterKick drops the duplicate when both arrive.
	for _, pair in ipairs({ { "party1", "party2" }, { "party3", "party4" } }) do
		local partyFrame = WatchUnits(pair[1], pair[2])
		if partyFrame then
			partyFrame:SetScript("OnEvent", function(_, _, unit, _, spellID)
				OnPartyCast(unit, spellID)
			end)
		end
	end

	for _, event in ipairs({
		"PLAYER_SPECIALIZATION_CHANGED",
		"PLAYER_TALENT_UPDATE",
		"PLAYER_ENTERING_WORLD",
	}) do
		ns:RegisterEvent(event, function()
			SelfReport:RefreshSpells()
		end)
	end
end

--------------------------------------------------------------------------------
-- /kickbaton status
--------------------------------------------------------------------------------

function ns.Status()
	ns:Print(L["STATUS_HEADER"])

	local chat = DEFAULT_CHAT_FRAME or ChatFrame1
	local function line(text)
		if chat then chat:AddMessage("  |cffaaaaaa" .. text .. "|r") end
	end

	if SelfReport:IsEnabled() then
		line(L["STATUS_SELFREPORT_ON"])
	else
		line(L["STATUS_SELFREPORT_OFF"])
	end

	if SelfReport.spellCount > 0 then
		line(L["STATUS_SPELLS"]:format(SelfReport.spellCount))
	else
		line(L["STATUS_NO_SPELLS"])
	end

	local squadIndex = ns.Squads:FindSquadOf(GetUnitName("player", true))
	if squadIndex then
		line(L["STATUS_SQUAD"]:format(squadIndex))
	else
		line(L["STATUS_NO_SQUAD"])
	end

	-- Whether a party member's kick was seen without addon messages.
	if SelfReport.partyWatch then
		line(L["STATUS_PARTY_SEEN"])
	else
		line(L["STATUS_PARTY_WAITING"])
	end

	-- Whether the game currently allows addon messages.
	local blocked = ns.Restrictions:ChatBlocked()
	if blocked == true then
		line(L["STATUS_CHAT_BLOCKED"])
		if ns.Restrictions:InKeystone() == true then
			line(L["STATUS_KEYSTONE"])
		end
	elseif blocked == false then
		line(L["STATUS_CHAT_OK"])
	else
		line(L["STATUS_CHAT_UNKNOWN"])
	end

	local state = ns.Board:VisibilityState()
	if state == "shown" then
		line(L["STATUS_BOARD_SHOWN"])
	elseif state == "empty" then
		line(L["STATUS_BOARD_EMPTY"])
	elseif state == "manual" then
		line(L["STATUS_BOARD_MANUAL"])
	elseif state == "solo" then
		line(L["STATUS_BOARD_SOLO"])
	end
end
