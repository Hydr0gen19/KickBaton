local _, ns = ...

local Data = ns:NewModule("Data")

Data.MARKER_COUNT = 8

-- English fallback for the localised RAID_TARGET_1..8 globals.
local FALLBACK_MARKER_NAMES = {
	"Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull",
}

function Data:MarkerName(index)
	return _G["RAID_TARGET_" .. index] or FALLBACK_MARKER_NAMES[index] or tostring(index)
end

function Data:MarkerTexturePath(index)
	return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. index
end

-- Inline texture escape, for use inside FontStrings.
function Data:MarkerIcon(index, size)
	return string.format("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:%d|t",
		index, size or 0)
end

function Data:MarkerIcons(markers, size)
	if not markers or #markers == 0 then return "" end
	local parts = {}
	for i = 1, #markers do
		parts[#parts + 1] = self:MarkerIcon(markers[i], size)
	end
	return table.concat(parts)
end

--------------------------------------------------------------------------------
-- Interrupt spells for own and party casts; cd is the baseline. Check IDs with C_Spell.GetSpellInfo.
--------------------------------------------------------------------------------

ns.INTERRUPTS = {
	DEATHKNIGHT = {
		{ spellID = 47528,  cd = 15 },                              -- Mind Freeze
	},
	DEMONHUNTER = {
		{ spellID = 183752, cd = 15 },                              -- Disrupt
	},
	DRUID = {
		{ spellID = 78675,  cd = 60, specs = { [102] = true } },    -- Solar Beam (Balance)
		{ spellID = 106839, cd = 15, specs = { [103] = true, [104] = true } }, -- Skull Bash
	},
	EVOKER = {
		{ spellID = 351338, cd = 40 },                              -- Quell
	},
	HUNTER = {
		{ spellID = 187707, cd = 15, specs = { [255] = true } },    -- Muzzle (Survival)
		{ spellID = 147362, cd = 24, specs = { [253] = true, [254] = true } }, -- Counter Shot
	},
	MAGE = {
		{ spellID = 2139,   cd = 24 },                              -- Counterspell
	},
	MONK = {
		{ spellID = 116705, cd = 15 },                              -- Spear Hand Strike
	},
	PALADIN = {
		{ spellID = 96231,  cd = 15 },                              -- Rebuke
	},
	PRIEST = {
		{ spellID = 15487,  cd = 45, specs = { [258] = true } },    -- Silence (Shadow)
	},
	ROGUE = {
		{ spellID = 1766,   cd = 15 },                              -- Kick
	},
	SHAMAN = {
		{ spellID = 57994,  cd = 12 },                              -- Wind Shear
	},
	WARLOCK = {
		-- Pet abilities arrive on the "pet" unit, so SelfReport registers it too.
		{ spellID = 19647,  cd = 24, pet = true },                  -- Spell Lock (Felhunter)
		{ spellID = 89766,  cd = 30, pet = true },                  -- Axe Toss (Felguard)
	},
	WARRIOR = {
		{ spellID = 6552,   cd = 15 },                              -- Pummel
	},
}

-- The spec API moved between expansions, so try the modern namespace first and return nil on failure.
local function GetActiveSpecID()
	local index
	if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
		local ok, result = pcall(C_SpecializationInfo.GetSpecialization)
		if ok then index = result end
	end
	if not index and GetSpecialization then
		local ok, result = pcall(GetSpecialization)
		if ok then index = result end
	end
	if not index then return nil end

	local getInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo)
		or GetSpecializationInfo
	if not getInfo then return nil end

	local ok, specID = pcall(getInfo, index)
	if not ok then return nil end
	return specID
end

Data.GetActiveSpecID = function() return GetActiveSpecID() end

-- Returns spellID -> baseline cooldown; without a known spec, every class candidate is included.
function Data:GetPlayerInterruptMap()
	local _, class = UnitClass("player")
	local candidates = ns.INTERRUPTS[class]
	if not candidates then return {}, 0 end

	local specID = GetActiveSpecID()
	local map, count = {}, 0

	for i = 1, #candidates do
		local entry = candidates[i]
		if not entry.specs or not specID or entry.specs[specID] then
			map[entry.spellID] = entry.cd
			count = count + 1
		end
	end

	return map, count
end

-- Every interrupt by spell ID, used to recognise a party member's kick.
function Data:GetAllInterruptSpells()
	if self.allInterrupts then return self.allInterrupts end

	local all = {}
	for _, candidates in pairs(ns.INTERRUPTS) do
		for i = 1, #candidates do
			all[candidates[i].spellID] = candidates[i].cd
		end
	end

	self.allInterrupts = all
	return all
end
