-- X-Perl UnitFrames
-- Author: Zek <Boodhoof-EU>
-- License: GNU GPL v3, 29 June 2007 (see LICENSE.txt)

local addonName = ...		-- folder name, which the AddOn memory/CPU functions expect
local conf
local percD	= "%d"..PERCENT_SYMBOL
local perc1F = "%.1f"..PERCENT_SYMBOL

XPerl_RequestConfig(function(New) conf = New end, "$Revision$")
XPerl_SetModuleRevision("$Revision$")

--Some local copies for speed
local strsub = strsub
local format = format
local cos, sin, abs = cos, sin, abs
local max = math.max
local min = math.min
local IsSpellInRange = C_Spell.IsSpellInRange
local GetDebuffDataByIndex = XPerlAPI.GetDebuffDataByIndex			-- secret-safe, see XPerl_Api.lua
local UnitCanAssist = UnitCanAssist
local UnitInRange = UnitInRange
local UnitIsUnit = UnitIsUnit
local UnitPlayerOrPetInParty = UnitPlayerOrPetInParty
local UnitPlayerOrPetInRaid = UnitPlayerOrPetInRaid
local UnitCanAttack = UnitCanAttack
local UnitClass = UnitClass
local UnitExists = UnitExists
local UnitFactionGroup = UnitFactionGroup
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitIsEnemy = UnitIsEnemy
local UnitIsPVP = XPerlAPI.UnitIsPVP
local UnitIsVisible = UnitIsVisible
local UnitPlayerControlled = UnitPlayerControlled
local UnitReaction = UnitReaction
local largeNumDiv = XPERL_LOC_LARGENUMDIV
local largeNumTag = XPERL_LOC_LARGENUMTAG
local hugeNumDiv = XPERL_LOC_HUGENUMDIV
local hugeNumTag = XPERL_LOC_HUGENUMTAG
local hugeNumDiv10 = hugeNumDiv * 10
local largeNumDiv100 = largeNumDiv * 100
local ArcaneExclusions = XPerl_ArcaneExclusions
local GetDifficultyColor = GetCreatureDifficultyColor or GetQuestDifficultyColor		-- by level (GetDifficultyColor takes a difficulty enum)

--[===[@debug@
local function d(...)
	ChatFrame1:AddMessage(format(...))
end
--@end-debug@]===]

------------------------------------------------------------------------------
-- Re-usable tables
local FreeTables = setmetatable({}, {__mode = "k"})
function XPerl_GetReusableTable(...)
	for t in pairs(FreeTables) do
		FreeTables[t] = nil
		for i = 1, select("#", ...) do
			t[i] = select(i, ...)
		end
		return t
	end
	return {...}
end
function XPerl_FreeTable(t, deep)
	if (t) then
		if (type(t) ~= "table") then
			error("Usage: XPerl_FreeTable([table])")
		end
		if (FreeTables[t]) then
			error("XPerl_FreeTable - Table already freed")
		end

		FreeTables[t] = true
		for k,v in pairs(t) do
			if (deep and type(v) == "table") then
				XPerl_FreeTable(v, true)
			end
			t[k] = nil
		end
		t[''] = 0
		t[''] = nil
	end
end

local new, del = XPerl_GetReusableTable, XPerl_FreeTable

local function rotate(angle)
	local A = cos(angle)
	local B = sin(angle)
	local ULx, ULy = -0.5 * A - -0.5 * B, -0.5 * B + -0.5 * A
	local LLx, LLy = -0.5 * A - 0.5 * B, -0.5 * B + 0.5 * A
	local URx, URy = 0.5 * A - -0.5 * B, 0.5 * B + -0.5 * A
	local LRx, LRy = 0.5 * A - 0.5 * B, 0.5 * B + 0.5 * A
	return ULx+0.5, ULy+0.5, LLx+0.5, LLy+0.5, URx+0.5, URy+0.5, LRx+0.5, LRy+0.5
end

-- meta table for string based colours. Allows for other mods changing class colours and things all working
XPerlColourTable = setmetatable({},{
	__index = function(self, class)
		local c = (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[strupper(class or "")]
		if (c) then
			c = format("|c00%02X%02X%02X", 255 * c.r, 255 * c.g, 255 * c.b)
		else
			c = "|c00808080"
		end
		self[class] = c
		return c
	end
})

--XPerl_Percent = setmetatable({},
--	{__mode = "kv",
--	__index = function(self, i)
--		if (type(i) == "number" and i >= 0) then
--			self[i] = format(percD, i)
--			return self[i]
--		end
--		return ""
--	end
--	})
--local xpPercent = XPerl_Percent

XPerl_AnchorList = {"TOP", "LEFT", "BOTTOM", "RIGHT"}

-- Status icons of the unit frames (Units/UnitFrame.lua): their settings keys, in the order icons line up
-- when several share a spot
XPerl_StatusIcons = {"raidTarget", "leader", "assistant", "masterLooter", "mainAssist", "mainTank", "role", "combat"}

-- Spots on a unit frame a status icon can take; "NONE" hides it
XPerl_StatusIconSpots = {"TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT"}

-- Default spots per settings section ("partytarget": the party targets, party.target.icons): the raid
-- target icon, the group icons (leader, assistant, master looter, main assist, main tank), the combat icon, the
-- role icon. The group icons and the role icon line up from the left end of the name bar (the top row, which
-- starts past the portrait, Units/UnitFrame.lua) and close up over the hidden ones; the combat icon keeps the
-- top right. The role icon sits left of the combat icon in the raid frames' top right corner instead; frames
-- that never showed roles leave it hidden. The party frames' raid target sits on the portrait's top left
-- (Units/Party.lua). The raid frames keep only the raid target at the side.
local statusIconDefaults = {
	player			= {"TOPLEFT", "TOPLEFT", "TOPRIGHT", "TOPLEFT"},
	pet			= {"TOPLEFT", "TOPLEFT", "TOPRIGHT", "NONE"},
	party			= {"TOPLEFT", "TOPLEFT", "TOPRIGHT", "TOPLEFT"},
	partypet		= {"TOPLEFT", "TOPLEFT", "TOPRIGHT", "NONE"},
	partytarget		= {"RIGHT", "NONE", "RIGHT", "NONE"},
	target			= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "TOPLEFT"},
	focus			= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "TOPLEFT"},
	targettarget		= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "NONE"},
	targettargettarget	= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "NONE"},
	focustarget		= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "NONE"},
	pettarget		= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "NONE"},
	boss			= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "NONE"},
	arena			= {"TOPRIGHT", "TOPLEFT", "TOPRIGHT", "NONE"},
	raid			= {"LEFT", "TOPLEFT", "TOPRIGHT", "TOPRIGHT"},
	raidpet			= {"LEFT", "LEFT", "RIGHT", "NONE"},
}

-- XPerl_DefaultStatusIcons(section)
-- A fresh table of the section's default status icon spots ({[icon key] = spot})
function XPerl_DefaultStatusIcons(section)
	local d = statusIconDefaults[section]
	local raidTarget, group, combat, role = d[1], d[2], d[3], d[4]
	return {
		raidTarget = raidTarget,
		leader = group,
		assistant = group,
		masterLooter = group,
		mainAssist = group,
		mainTank = group,
		role = role,
		combat = combat,
	}
end

-- XPerl_StatusIconSections: the settings sections with status icons (the party targets' are party.target.icons)
XPerl_StatusIconSections = {"player", "pet", "party", "partypet", "target", "focus", "targettarget", "targettargettarget",
	"focustarget", "pettarget", "boss", "arena", "raid", "raidpet"}

-- XPerl_CanCheckInteractDistance(unit)
-- Whether add-on code may call CheckInteractDistance on unit: in combat it's a protected call, except on units
-- you can attack
function XPerl_CanCheckInteractDistance(unit)
	return not InCombatLockdown() or UnitCanAttack("player", unit)
end

-- A do-nothing placeholder until XPerl_StartupSpellRange has checked the range finder settings
function XPerl_UpdateSpellRange()
	return
end

-- HasCurableDebuff(unit)
-- Whether unit has a debuff you can cure, not counting XPerl_ArcaneExclusions. A restricted (secret) debuff name
-- can't be looked up, so that debuff counts as curable
local function HasCurableDebuff(unit)
	for i = 1, 100 do
		local aura = GetDebuffDataByIndex(unit, i, "RAID")
		if (not aura) then
			return false
		end
		if (issecretvalue(aura.name) or not ArcaneExclusions[aura.name]) then
			return true
		end
	end
	return false
end

-- Within40Yards(unit)
-- UnitInRange's 40 yards: true, false or a restricted (secret) boolean. The game measures it only for your party
-- or raid members and their pets, and says out of range for you and anyone else. Its checkedRange return is secret,
-- so a unit it can't measure counts as in range here, as on Blizzard's raid frames
local function Within40Yards(unit)
	if (not (UnitPlayerOrPetInParty(unit) or UnitPlayerOrPetInRaid(unit))) then
		return true
	end
	local isMe = UnitIsUnit(unit, "player")
	if (not issecretvalue(isMe) and isMe) then
		return true
	end
	return (UnitInRange(unit))
end

-- DoRangeCheck(unit, opt)
-- Whether unit counts as in range for a range finder row (rangeFinder.Main/NameFrame/StatsFrame): true, false, or a
-- restricted (secret) boolean that only widgets can read (see SetRangeAlpha)
local function DoRangeCheck(unit, opt)
	if (opt.PlusDebuff and not HasCurableDebuff(unit)) then
		return false		-- Nothing to cure, so it fades whatever the distance
	end
	if (opt.spell and not opt.interact) then
		local inRange = IsSpellInRange(opt.spell, unit)
		if (issecretvalue(inRange) or inRange ~= nil) then
			return inRange
		end
		-- nil: the spell can't check this unit (not one you know, or one that can't target it)
	end
	-- 40 yards, also when there's no usable spell
	return Within40Yards(unit)
end

-- RangeSpell(opt): the spell a range finder row checks, or nil for 40 yards
local function RangeSpell(opt)
	return not opt.interact and opt.spell or nil
end

-- SameRangeCheck(a, b)
-- Whether two range finder rows check the same thing, so one result serves both
local function SameRangeCheck(a, b)
	return RangeSpell(a) == RangeSpell(b) and (not a.PlusDebuff) == (not b.PlusDebuff)
end

-- RangePick(inRange, inAlpha, outAlpha)
-- inAlpha or outAlpha by a range check result. The client picks for a restricted (secret) result, and the alpha it
-- gives back is secret too, which only widgets can use
local function RangePick(inRange, inAlpha, outAlpha)
	if (issecretvalue(inRange)) then
		return C_CurveUtil.EvaluateColorValueFromBoolean(inRange, inAlpha, outAlpha)
	elseif (inRange) then
		return inAlpha
	end
	return outAlpha
end

-- SetRangeAlpha(region, inRange, inAlpha, outAlpha)
-- Sets region's alpha by a range check result, which may be restricted (secret)
local function SetRangeAlpha(region, inRange, inAlpha, outAlpha)
	if (issecretvalue(inRange)) then
		region:SetAlphaFromBoolean(inRange, inAlpha, outAlpha)
	elseif (inRange) then
		region:SetAlpha(inAlpha)
	else
		region:SetAlpha(outAlpha)
	end
end

-- XPerl_UpdateSpellRange(self, overrideUnit, isRaidFrame)
-- Fades the frame (rangeFinder.Main), its name (NameFrame) and its stats (StatsFrame) while the unit is out of
-- range or out of sight, and the whole frame while the unit is offline
local function UpdateSpellRange(self, overrideUnit, isRaidFrame)
	local unit
	if (overrideUnit) then
		unit = overrideUnit
	else
		unit = self:GetAttribute("unit")
		if (not unit) then
			unit = SecureButton_GetUnit(self)
		end
	end
	if (unit) then
		local rf = conf.rangeFinder
		local frameA = conf.transparency.frame
		local mainIn, nameIn, statsIn = true, true, true		-- true, false or a restricted (secret) boolean

		if (rf.enabled and (isRaidFrame or not rf.raidOnly)) then
			if (not UnitIsVisible(unit)) or UnitInVehicle(unit) then
				-- Out of sight: the whole frame fades if that's enabled, otherwise its parts do
				if (rf.Main.enabled) then
					mainIn = false
				else
					nameIn = not rf.NameFrame.enabled
					statsIn = not rf.StatsFrame.enabled
				end

			elseif (UnitCanAssist("player", unit)) then
				if (rf.Main.enabled) then
					mainIn = DoRangeCheck(unit, rf.Main)
				end
				if (rf.NameFrame.enabled) then
					if (rf.Main.enabled and SameRangeCheck(rf.Main, rf.NameFrame)) then
						nameIn = mainIn
					else
						nameIn = DoRangeCheck(unit, rf.NameFrame)
					end
				end
				if (rf.StatsFrame.enabled) then
					if (rf.Main.enabled and SameRangeCheck(rf.Main, rf.StatsFrame)) then
						statsIn = mainIn
					else
						statsIn = DoRangeCheck(unit, rf.StatsFrame)
					end
				end
			end
		end

		local nameFrame, statsFrame = self.nameFrame, self.statsFrame
		if (not issecretvalue(mainIn) and mainIn and not UnitIsConnected(unit)) then
			-- Offline: the whole frame fades, and its parts with it
			local offA = frameA * rf.Main.FadeAmount
			self:SetAlpha(offA)
			if (nameFrame) then
				nameFrame:SetAlpha(offA)
			end
			if (statsFrame) then
				statsFrame:SetAlpha(offA)
			end
			return
		end

		SetRangeAlpha(self, mainIn, frameA, frameA * rf.Main.FadeAmount)
		if (nameFrame or statsFrame) then
			-- A part in range shows in full while the whole frame is faded
			local partA = RangePick(mainIn, frameA, 1)
			if (nameFrame) then
				SetRangeAlpha(nameFrame, nameIn, partA, rf.NameFrame.FadeAmount)
			end
			if (statsFrame) then
				SetRangeAlpha(statsFrame, statsIn, partA, rf.StatsFrame.FadeAmount)
			end
		end
	end
end

-- SetupRangeRow(opt, defaultSpell)
-- A spell the player can't use becomes the class's default range spell, or none (40 yards)
local function SetupRangeRow(opt, defaultSpell)
	if (type(opt.spell) ~= "string" or not C_Spell.GetSpellName(opt.spell)) then
		opt.spell = defaultSpell
	end
	if (not opt.FadeAmount) then
		opt.FadeAmount = 0.3
	end
end

-- XPerl_StartupSpellRange()
function XPerl_StartupSpellRange()
	local _, playerClass = UnitClass("player")
	local default = XPerl_DefaultRangeSpells[playerClass]
	local defaultSpell = default and default.spell

	local rf = conf.rangeFinder
	SetupRangeRow(rf.Main, defaultSpell)
	SetupRangeRow(rf.NameFrame, defaultSpell)
	SetupRangeRow(rf.StatsFrame, defaultSpell)

	-- Put the real work function in place
	XPerl_UpdateSpellRange = UpdateSpellRange
end

XPerl_RegisterOptionChanger(XPerl_StartupSpellRange)

-- XPerl_StatsFrame_SetGrey
local function XPerl_StatsFrame_SetGrey(self, r, g, b)
	if (not r) then
		r, g, b = 0.5, 0.5, 0.5
	end

	self.healthBar:SetStatusBarColor(r, g, b, 1)
	self.healthBar.bg:SetVertexColor(r, g, b, 0.5)
	if (self.manaBar) then
		self.manaBar:SetStatusBarColor(r, g, b, 1)
		self.manaBar.bg:SetVertexColor(r, g, b, 0.5)
	end
	self.greyMana = true
end

-- XPerl_SetChildMembers - Recursive
-- This iterates a frame's child frames and regions and assigns member variables
-- based on the sub-set part of the child's name compared to the parent frame name
function XPerl_SetChildMembers(self)
	local n = self:GetName()
	if (n) then
		local match = "^"..n.."(.+)$"

		local function AddList(list)
			for k,v in pairs(list) do
				local t = v:GetName()
				if (t) then
					local found = strmatch(t, match)
					if (found) then
						--if (self[found] == v) then
						--	break		-- Already done
						--end
						self[found] = v
					end
				end
			end
		end

		AddList({self:GetRegions()})

		local c = {self:GetChildren()}
		AddList(c, true)

		for k,v in pairs(c) do
			if (v:GetName()) then
				XPerl_SetChildMembers(v)
			end
			v:SetScript("OnLoad", nil)
		end

		self:SetScript("OnLoad", nil)
	end
end

do
	local shortlist
	local list
	local media

	-- XPerl_RegisterSMBarTextures
	function XPerl_RegisterSMBarTextures()
		if (LibStub) then
			media = LibStub("LibSharedMedia-3.0", true)
		end

		shortlist = {
			{"Perl v2", "Interface\\Addons\\XPerl\\Images\\XPerl_StatusBar"},
		}
		for i = 1,9 do
			local name = i == 2 and "BantoBar" or "X-Perl "..i
			tinsert(shortlist, {name, "Interface\\Addons\\XPerl\\Images\\XPerl_StatusBar"..(i + 1)})
		end

		if (media) then
			for k,v in pairs(shortlist) do
				media:Register("statusbar", v[1], v[2])
			end

			media:Register("border", "X-Perl Thin", "Interface\\Addons\\XPerl\\images\\XPerl_ThinEdge")
		end
	end

	-- XPerl_AllBarTextures
	function XPerl_AllBarTextures(short)
		if (not list) then
			if (short) then
				return shortlist
			end

			if (media) then
				list = {}
				local smlBars = media:List("statusbar")
				for k,v in pairs(smlBars) do
					tinsert(list, {v, media:Fetch("statusbar", v)})
				end
			else
				list = shortlist
			end
		end

		return list
	end
end

-- XPerl_GetBarTexture
function XPerl_GetBarTexture()
	return (conf and conf.bar and conf.bar.texture and conf.bar.texture[2]) or "Interface\\TargetingFrame\\UI-StatusBar"
end

-- XPerl_StatsFrame_Setup
function XPerl_StatsFrame_Setup(self)
	XPerl_SetChildMembers(self)
	self.SetGrey = XPerl_StatsFrame_SetGrey
end

-- XPerl_GetClassColour
local defaultColour = {r = 0.5, g = 0.5, b = 1}
-- A restricted (secret) class can't be used as a table key. C_ClassColor.GetClassColor takes it and answers with
-- Blizzard's colour (not CUSTOM_CLASS_COLORS), with secret r, g, b: fine for FontString:SetTextColor, not for arithmetic.
function XPerl_GetClassColour(class)
	if (not class) then
		return defaultColour
	end
	if (issecretvalue(class)) then
		return C_ClassColor.GetClassColor(class) or defaultColour
	end
	return (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[class] or defaultColour
end

---------------------------------
--Loading Function             --
---------------------------------

-- Blizzard frames we replace are reparented here so nothing (Edit Mode, other mods) can make them visible
local blizzHiddenParent = CreateFrame("Frame")
blizzHiddenParent:Hide()

-- blizzFrameOnShow
local function blizzFrameOnShow(self)
	if (not InCombatLockdown()) then
		self:Hide()
	end
end

-- Parts of Blizzard's unit frames that register events of their own
local blizzFrameParts = {"healthbar", "manabar", "powerBarAlt", "spellbar", "PetFrame", "castBar", "CastingBarFrame",
	"CcRemoverFrame", "DebuffFrame"}

-- blizzFrameSilence: a Blizzard unit frame and its parts stop handling events
local function blizzFrameSilence(self)
	self:UnregisterAllEvents()
	for _, key in ipairs(blizzFrameParts) do
		local part = self[key]
		if (part) then
			part:UnregisterAllEvents()
		end
	end
end

-- blizzFrameDisable
local function blizzFrameDisable(self, keepParent)
	UnregisterUnitWatch(self)		-- Should stop Archaeologist from re-showing target frame
	self:Hide()
	if (not keepParent) then
		self:SetParent(blizzHiddenParent)
	end
	if (not self.XPerlDisabled) then
		self.XPerlDisabled = true
		self:HookScript("OnShow", blizzFrameOnShow)
	end
	blizzFrameSilence(self)

	-- Target of target (TargetFrame.totFrame) lives inside the target frame, an old arena frame's pet
	-- (petFrame) inside the arena frame
	if (self.totFrame) then
		blizzFrameDisable(self.totFrame, true)
	end
	if (self.petFrame) then
		blizzFrameDisable(self.petFrame, true)
	end
end

-- blizzArenaSilence
-- Blizzard's arena frames (CompactArenaFrame) are compact unit frames, which handle their unit's events
-- whether they are shown or not. Every RefreshMembers (roster changes, Edit Mode) registers some again.
local function blizzArenaSilence(arenaFrame)
	for _, frame in ipairs(arenaFrame.memberUnitFrames) do
		blizzFrameSilence(frame)
	end
	for _, frame in ipairs(arenaFrame.petUnitFrames) do
		blizzFrameSilence(frame)
	end
end

local pendingDisable = {}

-- blizzFrameDisablePending
local function blizzFrameDisablePending()
	for frame, keepParent in pairs(pendingDisable) do
		pendingDisable[frame] = nil
		blizzFrameDisable(frame, keepParent)
	end
end

-- blizzFrameDisableSafe
local function blizzFrameDisableSafe(frame, keepParent)
	if (InCombatLockdown()) then
		pendingDisable[frame] = keepParent or false
		XPerl_ProtectedCall(blizzFrameDisablePending)
	else
		blizzFrameDisable(frame, keepParent)
	end
end

local blizzArenaHooked

-- XPerl_BlizzFrameDisable
function XPerl_BlizzFrameDisable(self)
	if (not self) then
		return
	end

	blizzFrameDisableSafe(self)

	if (self == PartyFrame) then
		-- Party members are pooled children of PartyFrame; they go hidden with their parent
		if (PartyFrame.PartyMemberFramePool) then
			for frame in PartyFrame.PartyMemberFramePool:EnumerateActive() do
				blizzFrameDisableSafe(frame, true)
			end
		else
			for i = 1, 4 do
				local frame = PartyFrame["MemberFrame"..i]
				if (frame) then
					blizzFrameDisableSafe(frame, true)
				end
			end
		end
	elseif (self == CompactArenaFrame) then
		blizzArenaSilence(self)
		if (not blizzArenaHooked) then
			blizzArenaHooked = true
			hooksecurefunc(self, "RefreshMembers", blizzArenaSilence)
		end
	elseif (self == ArenaEnemyFramesContainer) then
		-- Blizzard's old arena frames, which show the battleground flag carriers (arena units outside arenas)
		for _, frame in ipairs(ArenaEnemyMatchFramesContainer.UnitFrames) do
			blizzFrameDisableSafe(frame, true)
		end
	end
end

-- smoothColor
local function smoothColor(percentage)
	local r, g, b
	if (percentage < 0.5) then
		r = 1
		g = min(1, max(0, 2*percentage))
		b = 0
	else
		g = 1
		r = min(1, max(0, 2*(1 - percentage)))
		b = 0
	end

	return r, g, b
end

---------------------------------
--Smooth Health Bar Color      --
---------------------------------
function XPerl_SetSmoothBarColor(self, percentage)
	if (self) then
		local r, g, b
		if (conf.colour.classic) then
			r, g, b = smoothColor(percentage)
		else
			local c = conf.colour.bar
			r = min(1, max(0, c.healthEmpty.r + ((c.healthFull.r - c.healthEmpty.r) * percentage)))
			g = min(1, max(0, c.healthEmpty.g + ((c.healthFull.g - c.healthEmpty.g) * percentage)))
			b = min(1, max(0, c.healthEmpty.b + ((c.healthFull.b - c.healthEmpty.b) * percentage)))
		end

		self:SetStatusBarColor(r, g, b)

		if (self.bg) then
			self.bg:SetVertexColor(r, g, b, 0.25)
		end
	end
end

local barColours
function XPerl_ResetBarColourCache()
	barColours = setmetatable({}, {
		__index = function(self, k)
			local c = (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[k]
			if (c) then
				if (not conf.colour.classbarBright) then
					conf.colour.classbarBright = 1
				end
				self[k] = {	r = max(0, min(1, c.r * conf.colour.classbarBright)),
						g = max(0, min(1, c.g * conf.colour.classbarBright)),
						b = max(0, min(1, c.b * conf.colour.classbarBright))}
				return self[k]
			end
		end
	})
end
XPerl_ResetBarColourCache()

-- The same colours as a colour curve, for restricted (secret) health: the client evaluates it from the unit's health
-- (UnitHealthPercent), so the bar keeps its gradient in combat. Rebuilt whenever the options change.
local healthColourCurve
local function BuildHealthColourCurve()
	if (healthColourCurve) then
		healthColourCurve:ClearPoints()
	else
		healthColourCurve = C_CurveUtil.CreateColorCurve()
	end
	if (conf.colour.classic) then
		-- smoothColor: red, through yellow at half health, to green
		healthColourCurve:AddPoint(0, CreateColor(1, 0, 0))
		healthColourCurve:AddPoint(0.5, CreateColor(1, 1, 0))
		healthColourCurve:AddPoint(1, CreateColor(0, 1, 0))
	else
		local c = conf.colour.bar
		healthColourCurve:AddPoint(0, CreateColor(c.healthEmpty.r, c.healthEmpty.g, c.healthEmpty.b))
		healthColourCurve:AddPoint(1, CreateColor(c.healthFull.r, c.healthFull.g, c.healthFull.b))
	end
end
XPerl_RegisterOptionChanger(BuildHealthColourCurve)

-- XPerl_SetSmoothBarColorFromUnit(bar, unit)
-- XPerl_SetSmoothBarColor by the unit's own health, which may be restricted (secret). Predicted like UnitHealth,
-- so the colour changes with the bar's fill.
function XPerl_SetSmoothBarColorFromUnit(bar, unit)
	if (not healthColourCurve) then
		BuildHealthColourCurve()
	end
	local r, g, b = UnitHealthPercent(unit, true, healthColourCurve):GetRGB()
	bar:SetStatusBarColor(r, g, b)
	if (bar.bg) then
		bar.bg:SetVertexColor(r, g, b, 0.25)
	end
end

-- XPerl_ColourHealthBar(self, healthPct, partyid)
-- healthPct is the health fraction (0 to 1); nil colours the bar from the unit's health, for restricted (secret) health
function XPerl_ColourHealthBar(self, healthPct, partyid)
	if (not partyid) then
		partyid = self.partyid
	end
	local bar = self.statsFrame.healthBar
	if (conf.colour.classbar and UnitIsPlayer(partyid)) then
		local class = select(2, UnitClass(partyid))
		if (class and not issecretvalue(class)) then
			local c = barColours[class]
			if (c) then
				bar:SetStatusBarColor(c.r, c.g, c.b)
				if (bar.bg) then
					bar.bg:SetVertexColor(c.r, c.g, c.b, 0.25)
				end
				return
			end
		end
	end

	if (healthPct) then
		XPerl_SetSmoothBarColor(bar, healthPct)
	else
		XPerl_SetSmoothBarColorFromUnit(bar, partyid)
	end
end
local XPerl_ColourHealthBar = XPerl_ColourHealthBar

-- Restricted (secret) health and power values can be handed to widgets and to the client's own formatting
-- helpers, but can't be used in Lua arithmetic, comparisons or as table keys. These build display text from them.
local secretPercentCurve = C_CurveUtil.CreateCurve()
secretPercentCurve:AddPoint(0, 0)
secretPercentCurve:AddPoint(1, 100)
local percentSuffix = format(PERCENT_SYMBOL)

-- XPerl_UnitHealthPercentText
function XPerl_UnitHealthPercentText(unit)
	return C_StringUtil.RoundToNearestString(UnitHealthPercent(unit, true, secretPercentCurve))..percentSuffix
end

-- XPerl_UnitPowerPercentText
function XPerl_UnitPowerPercentText(unit, powerType)
	return C_StringUtil.RoundToNearestString(UnitPowerPercent(unit, powerType, false, secretPercentCurve))..percentSuffix
end

-- XPerl_UnitHealthDeficitText
-- Missing health as "-1234", or an empty string at full health
function XPerl_UnitHealthDeficitText(unit)
	return C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(UnitHealthMissing(unit)), "-")
end

-- XPerl_NumberText
-- A health or power value for display text: abbreviated by the client (12.3K), or in full with the Full Numbers
-- option. Takes restricted (secret) values, so the result is only for concatenating into text.
function XPerl_NumberText(value)
	if (conf.bar.fullNumbers) then
		return value
	end
	return AbbreviateNumbers(value)
end

-- XPerl_SetValuedText
function XPerl_SetValuedText(self, current, Max, suffix)
	if (conf.bar.fullNumbers) then
		-- Concatenation takes restricted (secret) values too
		self:SetText(current.."/"..Max..(suffix or ""))
		return
	end

	if (issecretvalue(current) or issecretvalue(Max)) then
		-- Restricted values can't be measured or divided, so let the client abbreviate them
		self:SetText(AbbreviateNumbers(current).."/"..AbbreviateNumbers(Max)..(suffix or ""))
		return
	end

	if (Max >= hugeNumDiv) then
		if (abs(current) < largeNumDiv100) then
			-- 123/12.3M
			self:SetFormattedText("%d/%.1f%s%s", current, Max / hugeNumDiv, hugeNumTag, suffix or "")
		else
			if (abs(current) >= hugeNumDiv) then
				-- 1.2M/12.3M
				self:SetFormattedText("%.1f%s/%.1f%s%s", current / hugeNumDiv, hugeNumTag, Max / hugeNumDiv, hugeNumTag, suffix or "")
			else
				-- 12.3K/12.3M
				self:SetFormattedText("%.1f%s/%.1f%s%s", current / largeNumDiv, largeNumTag, Max / hugeNumDiv, hugeNumTag, suffix or "")
			end
		end
	else
		if (Max > largeNumDiv100) then
			if (abs(current) < largeNumDiv100) then
				-- 123/123.4K
				self:SetFormattedText("%d/%.1f%s%s", current, Max / largeNumDiv, largeNumTag, suffix or "")
			else
				-- 12345/123.4K
				self:SetFormattedText("%.1f%s/%.1f%s%s", current / largeNumDiv, largeNumTag, Max / largeNumDiv, largeNumTag, suffix or "")
			end
		else
			-- 12345/12345
			self:SetFormattedText("%d/%d%s", current, Max, suffix or "")
		end
	end
end
local SetValuedText = XPerl_SetValuedText

-- SetSecretHealthBar
-- Restricted (secret) health can't be turned into a percentage here, so the bar's colour comes from the client's
-- colour curve and the texts come from the client's formatting helpers
local function SetSecretHealthBar(self, bar, hp, Max)
	local unit = self.partyid
	if (conf.bar.inverse) then
		bar:SetValue(UnitHealthMissing(unit))
	else
		bar:SetValue(hp)
	end

	XPerl_ColourHealthBar(self)
	if (bar.percent) then
		if (self.conf.healerMode and self.conf.healerMode.enable and self.conf.healerMode.type == 2) then
			bar.percent:SetText(XPerl_UnitHealthDeficitText(unit))
		else
			bar.percent:SetText(XPerl_UnitHealthPercentText(unit))
		end
	end

	if (bar.text) then
		local hbt = bar.text
		if (self.conf.healerMode and self.conf.healerMode.enable and self.conf.healerMode.type ~= 2) then
			if (self.conf.healerMode.type == 1) then
				hbt:SetText("-"..XPerl_NumberText(UnitHealthMissing(unit)).."/"..XPerl_NumberText(Max))
			else
				hbt:SetText(XPerl_UnitHealthDeficitText(unit))
			end
		else
			SetValuedText(hbt, hp, Max)
		end
	end
	self:UpdateHealPrediction()
end

-- XPerl_SetHealthBar
-- The StatusBar crops its fill texture to the value itself, secret values included, so bar textures never get
-- texture coordinates here: the client puts its crop back shortly after, and every refresh would flash the whole
-- texture squeezed into the fill (the target of target refreshes five times a second).
function XPerl_SetHealthBar(self, hp, Max)
	local bar = self.statsFrame.healthBar
	--print(self.partyid .. hp .. ":" .. Max)
	bar:SetMinMaxValues(0, Max)
	if (issecretvalue(hp) or issecretvalue(Max)) then
		SetSecretHealthBar(self, bar, hp, Max)
		return
	end
	local percent
	if hp >= 1 and Max == 0 then--For some dumb reason max HP is 0, normal HP is not, so lets use normal HP as max
		Max = hp
		percent = 100
	elseif hp == 0 and Max == 0 then--Both are 0, so it's probably dead since usually current HP returns correctly when Max HP fails.
		percent = 0
	else
		percent = hp / Max
	end		
	if (percent > 1) then percent = 1 end -- a fraction: never more than full
	if (conf.bar.inverse) then
		bar:SetValue(Max - hp)
	else
		bar:SetValue(hp)
	end

	XPerl_ColourHealthBar(self, percent)
	if (bar.percent) then
		if (self.conf.healerMode and self.conf.healerMode.enable and self.conf.healerMode.type == 2) then
			bar.percent:SetText(hp - Max)
		else
			local show = percent * 100
			if (show < 10) then
				bar.percent:SetFormattedText(perc1F or "%.1f%%", show + 0.05)
			else
				bar.percent:SetFormattedText(percD or "%d%%", show + 0.5)
			end
		end
	end

	if (bar.text) then
		local hbt = bar.text
		if (self.conf.healerMode and self.conf.healerMode.enable and self.conf.healerMode.type ~= 2) then
			local health = hp - Max
			if (self.conf.healerMode.type == 1) then
				SetValuedText(hbt, health, Max)
			else
				if (conf.bar.fullNumbers or abs(health) < largeNumDiv100) then
					hbt:SetFormattedText("%d", health)
				elseif (abs(health) >= hugeNumDiv10) then
					hbt:SetFormattedText("%d%s", health / hugeNumDiv, hugeNumTag)
				else
					hbt:SetFormattedText("%d%s", health / largeNumDiv, largeNumTag)
				end
			end
		else
			SetValuedText(hbt, hp, Max)
		end
	end
	self:UpdateHealPrediction()
end

---------------------------------
--Class Icon Location Functions--
---------------------------------
--local ClassPos = {
--	WARRIOR	= {0,    0.25,    0,	0.25},
--	MAGE	= {0.25, 0.5,     0,	0.25},
--	ROGUE	= {0.5,  0.75,    0,	0.25},
--	DRUID	= {0.75, 1,       0,	0.25},
--	HUNTER	= {0,    0.25,    0.25,	0.5},
--	SHAMAN	= {0.25, 0.5,     0.25,	0.5},
--	PRIEST	= {0.5,  0.75,    0.25,	0.5},
--	WARLOCK	= {0.75, 1,       0.25,	0.5},
--	PALADIN	= {0,    0.25,    0.5,	0.75},
--	none	= {0.25, 0.5, 0.5, 0.75},
--}
--function XPerl_ClassPos(class)
--	return unpack(ClassPos[class] or ClassPos.none)
--end

local ClassPos = CLASS_ICON_TCOORDS
function XPerl_ClassPos(class)
	local b = class and not issecretvalue(class) and ClassPos[class]		-- Blizzard's CLASS_ICON_TCOORDS; a secret class gets the unknown icon
	if (b) then
		return unpack(b)
	end
	return 0.25, 0.5, 0.5, 0.75
end

-- XPerl_SetClassIcon(texture, class, classID): the class icon for UnitClass's class file name and class ID.
-- Both are secret for an enemy player whose identity is restricted (battlegrounds). A secret value can't be
-- looked up or tested and SetTexture refuses a secret path, but SetSpriteSheetCell takes a secret cell.
-- Images\XPerl_ClassIcons holds the UI-CharacterCreate-Classes icons in a 4x4 grid by class ID, plus the
-- Evoker (13), which that sheet lacks: ClassIcon_Evoker in the same frame.
local CLASS_ICON_FILE = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local CLASS_ID_SHEET = "Interface\\AddOns\\XPerl\\Images\\XPerl_ClassIcons"
local CLASS_ID_SHEET_COUNT = 13
function XPerl_SetClassIcon(texture, class, classID)
	if (issecretvalue(classID) or (classID and classID >= 1 and classID <= CLASS_ID_SHEET_COUNT)) then
		texture:SetTexture(CLASS_ID_SHEET)
		texture:SetSpriteSheetCell(classID, 4, 4)
	else
		texture:SetTexture(CLASS_ICON_FILE)
		texture:SetTexCoord(XPerl_ClassPos(class))
	end
end

-- Raid class columns
-- When the raid frames sort by class there's one column (XPerl_Raid_GrpN) per class the client has
-- (Classic clients lack the later ones, and name only theirs in LOCALIZED_CLASS_NAMES_MALE). This is the
-- default order; Demon Hunter and Evoker came after the original eleven.
local defaultRaidClasses = {}
for _, class in ipairs({"WARRIOR", "DEATHKNIGHT", "ROGUE", "HUNTER", "MAGE", "WARLOCK", "PRIEST", "DRUID", "SHAMAN", "PALADIN", "MONK", "DEMONHUNTER", "EVOKER"}) do
	if (LOCALIZED_CLASS_NAMES_MALE[class]) then
		tinsert(defaultRaidClasses, class)
	end
end
XPERL_RAID_CLASS_COUNT = #defaultRaidClasses

-- XPerl_DefaultRaidClasses
function XPerl_DefaultRaidClasses()
	local list = {}
	for i, class in ipairs(defaultRaidClasses) do
		list[i] = {enable = true, name = class}
	end
	return list
end

-- XPerl_ValidateRaidClasses
-- Makes raid.class list every playable class exactly once, keeping the user's order and choices.
-- Lists saved before a class existed get it added, enabled, at the end; classes the client lacks go.
function XPerl_ValidateRaidClasses(raid)
	local known, seen, list = {}, {}, {}
	for i, class in ipairs(defaultRaidClasses) do
		known[class] = true
	end
	if (type(raid.class) == "table") then
		for i, info in ipairs(raid.class) do
			if (type(info) == "table" and known[info.name] and not seen[info.name]) then
				seen[info.name] = true
				tinsert(list, info)
			end
		end
	end
	for i, class in ipairs(defaultRaidClasses) do
		if (not seen[class]) then
			tinsert(list, {enable = true, name = class})
		end
	end
	raid.class = list
end

-- XPerl_Toggle
-- Goes by whether the options window is actually up, so it still opens if the window was hidden some other
-- way than XPerl_LockFrames (which would otherwise leave XPerlLocked at 0 and make this "close" it again)
function XPerl_Toggle()
	if (XPerl_Options and XPerl_Options:IsShown() and XPerl_Options.Fading ~= "out") then
		XPerl_LockFrames()
	else
		XPerl_UnlockFrames()
	end
end

-- XPerl_UnlockFrames
-- Opens the options window in the middle of the screen; while it is open frames can be dragged and show their
-- placeholders (the preview callbacks given to XPerl_EditMode_Register)
function XPerl_UnlockFrames()
	XPerlLocked = 0

	if (XPerl_Options) then
		-- Centred here, not in the window's OnShow, which also runs when the window is hidden and shown again to
		-- refresh it; a window still fading out is reopened where it is
		if (not XPerl_Options:IsShown()) then
			XPerl_OptionsAnchor:ClearAllPoints()
			XPerl_OptionsAnchor:SetPoint("CENTER")
		end
		XPerl_Options:Show()
		XPerl_Options:SetAlpha(0)
		XPerl_Options.Fading = "in"
	end

	XPerl_EditMode_RefreshPreviews()
end

-- XPerl_LockFrames
function XPerl_LockFrames()
	XPerlLocked = 1
	if (XPerl_Options) then
		XPerl_Options.Fading = "out"
	end

	XPerl_EditMode_RefreshPreviews()

	XPerl_OptionActions()
end

-- Minimap Icon
-- MinimapMenuInitialize: the minimap button's right-click menu and its submenus
local function MinimapMenuInitialize(self, level)
	local info

	if (level == 2) then
		if (UIDROPDOWNMENU_MENU_VALUE == "raidbuffs") then
			info = UIDropDownMenu_CreateInfo()
			info.isTitle = 1
			info.text = XPERL_MINIMENU_RAIDBUFF
			UIDropDownMenu_AddButton(info, level)

			info = UIDropDownMenu_CreateInfo()
			info.notCheckable = 1
			info.text = BINDING_NAME_TOGGLEBUFFCASTABLE
			info.func = function() XPerl_ToggleRaidBuffs(1) end
			UIDropDownMenu_AddButton(info, level)

			info = UIDropDownMenu_CreateInfo()
			info.notCheckable = 1
			info.text = BINDING_NAME_TOGGLEBUFFTYPE
			info.func = function() XPerl_ToggleRaidBuffs() end
			UIDropDownMenu_AddButton(info, level)

		elseif (UIDROPDOWNMENU_MENU_VALUE == "raidsort") then

			info = UIDropDownMenu_CreateInfo()
			info.isTitle = 1
			info.text = XPERL_MINIMENU_RAIDSORT
			UIDropDownMenu_AddButton(info, level)

			info = UIDropDownMenu_CreateInfo()
			info.checked = not XPerlDB.raid.sortByClass
			info.text = XPERL_MINIMENU_RAIDSORT_GROUP
			info.func = function() XPerl_ToggleRaidSort("group") end
			UIDropDownMenu_AddButton(info, level)

			info = UIDropDownMenu_CreateInfo()
			info.checked = XPerlDB.raid.sortByClass and true or false
			info.text = XPERL_MINIMENU_RAIDSORT_CLASS
			info.func = function() XPerl_ToggleRaidSort("class") end
			UIDropDownMenu_AddButton(info, level)
		end
		return
	end

	info = UIDropDownMenu_CreateInfo()
	info.isTitle = 1
	info.text = XPerl_ProductName
	UIDropDownMenu_AddButton(info)

	info = UIDropDownMenu_CreateInfo()
	info.notCheckable = 1
	info.func = XPerl_Toggle
	info.text = XPERL_MINIMENU_OPTIONS
	UIDropDownMenu_AddButton(info)

	info = UIDropDownMenu_CreateInfo()
	info.notCheckable = 1
	info.text = XPERL_MINIMENU_RAIDBUFF
	info.hasArrow = 1
	info.value = "raidbuffs"
	UIDropDownMenu_AddButton(info)

	info = UIDropDownMenu_CreateInfo()
	info.notCheckable = 1
	info.text = XPERL_MINIMENU_RAIDSORT
	info.hasArrow = 1
	info.value = "raidsort"
	UIDropDownMenu_AddButton(info)
end

-- MinimapMenu: opens the right-click menu at the cursor
local function MinimapMenu()
	if (not XPerl_Minimap_Dropdown) then
		local menu = CreateFrame("Frame", "XPerl_Minimap_Dropdown")
		menu.displayMode = "MENU"
		UIDropDownMenu_Initialize(menu, MinimapMenuInitialize)
	end

	ToggleDropDownMenu(1, nil, XPerl_Minimap_Dropdown, "cursor", 0, 0)
end

function XPerl_MinimapButton_OnClick(self, button)
	GameTooltip:Hide()
	if (button == "LeftButton") then
		XPerl_Toggle()
	elseif (button == "RightButton") then
		MinimapMenu()
	end
end

local xpStartupMemory = 0

-- Minimap button orbit: conf.minimap.pos is the angle in degrees, counted from the left going clockwise over the
-- top (180 = right), conf.minimap.distance how far past the minimap's edge the button sits (Alt-drag sets it).
-- The radius follows the minimap's current size, which differs between clients and Edit Mode settings.
local MINIMAP_EDGE, MINIMAP_MAX_DISTANCE = 10, 70

local function MinimapRadius()
	return Minimap:GetWidth() / 2 + MINIMAP_EDGE + (conf.minimap.distance or 0)
end

-- UpdateMinimapButtonPosition
local function UpdateMinimapButtonPosition(self)
	local angle, radius = math.rad(conf.minimap.pos or 186), MinimapRadius()
	self:ClearAllPoints()
	self:SetPoint("CENTER", Minimap, "CENTER", -radius * math.cos(angle), radius * math.sin(angle))
end

-- XPerl_MinimapButton_Init
function XPerl_MinimapButton_Init(self)
	self.time = 0
	collectgarbage()
	UpdateAddOnMemoryUsage()
	xpStartupMemory = GetAddOnMemoryUsage(addonName) or 0

	UpdateMinimapButtonPosition(self)
	-- Edit Mode's minimap size setting changes the orbit
	Minimap:HookScript("OnSizeChanged", function() UpdateMinimapButtonPosition(self) end)

	if (conf.minimap.enable) then
		self:Show()
	else
		self:Hide()
	end

	self.UpdateTooltip = XPerl_MinimapButton_OnEnter

	XPerl_MinimapButton_Init = nil
end

-- XPerl_MinimapButton_Dragging
function XPerl_MinimapButton_Dragging(self, elapsed)
	local scale = Minimap:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	local mx, my = Minimap:GetCenter()
	local dx, dy = cx / scale - mx, cy / scale - my

	if (IsAltKeyDown()) then
		local beyond = (dx * dx + dy * dy) ^ 0.5 - Minimap:GetWidth() / 2 - MINIMAP_EDGE
		conf.minimap.distance = max(0, min(MINIMAP_MAX_DISTANCE, beyond))
	end

	local angle = math.deg(math.atan2(dy, -dx))
	if (angle < 0) then
		angle = angle + 360
	end
	conf.minimap.pos = angle

	UpdateMinimapButtonPosition(self)
end

-- DiffColour(diff, val)
local function DiffColour(val)
	local r, g, b, offset
	offset = max(0, min(0.5, 0.5 * min(1, val)))
	if (val < 0) then
		r = 0.5 + offset
		g = 0.5 - offset
		b = r
	else
		r = 0.5 + offset
		g = 0.5 - offset
		b = g
	end
	return format("|c00%02X%02X%02X", 255 * r, 255 * g, 255 * b)
end

-- XPerl_MinimapButton_OnEnter
function XPerl_MinimapButton_OnEnter(self)
	if (self.dragging) then
		return
	end

	GameTooltip:SetOwner(self or UIParent, "ANCHOR_LEFT")
	XPerl_MinimapButton_Details(GameTooltip)
end

-- XPerl_MinimapButton_Details
function XPerl_MinimapButton_Details(tt, ldb)
	tt:SetText(XPerl_Version.." "..XPerl_GetRevision(), 1, 1, 1)
	tt:AddLine(XPERL_MINIMAP_HELP1)
	if (not ldb) then
		tt:AddLine(XPERL_MINIMAP_HELP2)
	end
	if (UpdateAddOnMemoryUsage) then
		if (IsAltKeyDown()) then
			tt:AddLine(XPERL_MINIMAP_HELP6)
		elseif (not IsShiftKeyDown()) then
			tt:AddLine(XPERL_MINIMAP_HELP5)
		end
	end

	if (UpdateAddOnMemoryUsage and IsAltKeyDown()) then
		local showDiff = IsShiftKeyDown()

		local allAddonsCPU = 0
		for i = 1,C_AddOns.GetNumAddOns() do
			allAddonsCPU = allAddonsCPU + GetAddOnCPUUsage(i)
		end

		-- Show X-Perl memory usage
		UpdateAddOnMemoryUsage()
		UpdateAddOnCPUUsage()
		local usedKB = GetAddOnMemoryUsage(addonName) or 0
		local usedCPU = GetAddOnCPUUsage(addonName) or 0
		if (showDiff) then
			local diff = usedKB - xpStartupMemory
			tt:AddDoubleLine("Total", format("%.1fkb (%s%.1fkb|r)", usedKB, DiffColour(diff / 2000), diff), 1, 1, 1, 1, 1, 1)
		else
			tt:AddDoubleLine("Total", format("%.1fkb", usedKB), 1, 1, 1, 1, 1, 1)
		end

		if (usedCPU > 0 and allAddonsCPU > 0) then
			tt:AddDoubleLine(" XPerl CPU Usage Comparison", format("%.2f%%", 100 * (usedCPU / allAddonsCPU)), 0.5, 0.5, 1, 0.5, 0.5, 1)
		end
	end

	tt:Show()
	tt.updateTooltip = 1
end

function XPerl_GetDisplayedPowerType(unitID) -- copied from CompactUnitFrame.lua
	local barInfo = GetUnitPowerBarInfo(unitID);
	if ( barInfo and barInfo.showOnRaid and (UnitInParty(unitID) or UnitInRaid(unitID)) ) then
		return Enum.PowerType.Alternate;
	else
		return UnitPowerType(unitID);
	end
end

-- XPerl_SetManaBarType
-- The power types without a colour setting (vehicles' and bosses' odd ones) take the game's colour, so the bar
-- never keeps the previous unit's or power's colour
local ManaColours = {
	[Enum.PowerType.Mana] = "mana",
	[Enum.PowerType.Rage] = "rage",
	[Enum.PowerType.Focus] = "focus",
	[Enum.PowerType.Energy] = "energy",
	[Enum.PowerType.Runes] = "runes",
	[Enum.PowerType.RunicPower] = "runic_power",
	[Enum.PowerType.LunarPower] = "lunar_power",
	[Enum.PowerType.Maelstrom] = "maelstrom",
	[Enum.PowerType.Insanity] = "insanity",
	[Enum.PowerType.Fury] = "fury",
	[Enum.PowerType.Alternate] = "energy", -- used by some bosses, show it as energy bar
}
function XPerl_SetManaBarType(self)
	local m = self.statsFrame.manaBar
	if (m and not self.statsFrame.greyMana) then
		local unit = self.partyid		-- SecureButton_GetUnit(self)
		if (unit) then
			local p = XPerl_GetDisplayedPowerType(unit)
			if (p) then
				local c = conf.colour.bar[ManaColours[p]] or PowerBarColor[p]
				if (c) then
					m:SetStatusBarColor(c.r, c.g, c.b, 1)
					m.bg:SetVertexColor(c.r, c.g, c.b, 0.25)
				end
			end
		end
	end
end

-- XPerl_SetPowerBar(self, current, maxPower, powerType, exactText)
-- Power bar value and texts for every unit frame. The value text is "current/max" (exactText) or
-- abbreviated; the percent text shows a percentage for mana and the plain value for other power types.
-- Restricted (secret) power can't be compared or divided, so the client formats it then.
local powerPercent = "%.0f"..PERCENT_SYMBOL
function XPerl_SetPowerBar(self, current, maxPower, powerType, exactText)
	local mb = self.statsFrame.manaBar
	if (issecretvalue(current) or issecretvalue(maxPower)) then
		mb:SetMinMaxValues(0, maxPower)
		mb:SetValue(current)
		if (exactText) then
			mb.text:SetText(current.."/"..maxPower)
		else
			XPerl_SetValuedText(mb.text, current, maxPower)
		end
		if (powerType == 0) then
			mb.percent:SetText(XPerl_UnitPowerPercentText(self.partyid, powerType))
		else
			mb.percent:SetText(current)
		end
		return
	end

	-- A unit with power but no maximum (it happens) counts as full; 0/0 as empty
	local fraction
	if (maxPower == 0) then
		fraction = current > 0 and 1 or 0
		maxPower = current
	else
		fraction = current / maxPower
	end
	mb:SetMinMaxValues(0, maxPower)
	mb:SetValue(current)

	if (exactText) then
		mb.text:SetFormattedText("%d/%d", current, maxPower)
	else
		XPerl_SetValuedText(mb.text, current, maxPower)
	end
	if (powerType == 0 and maxPower > 0) then
		mb.percent:SetFormattedText(powerPercent, fraction * 100)
	else
		mb.percent:SetText(current)
	end
end

-- TooltipModifierPressed(buffs)
local function TooltipModifierPressed(buffs)
	local mod, ic
	if (buffs) then
		if (not conf.tooltip.enableBuffs) then
			return
		end
		mod = conf.tooltip.buffModifier
		ic = conf.tooltip.buffHideInCombat
	else
		if (not conf.tooltip.enable) then
			return
		end
		mod = conf.tooltip.modifier
		ic = conf.tooltip.hideInCombat
	end

	if (mod == "alt") then
		mod = IsAltKeyDown()
	elseif (mod == "shift") then
		mod = IsShiftKeyDown()
	elseif (mod == "control") then
		mod = IsControlKeyDown()
	else
		mod = true
	end

	mod = mod and (not ic or not InCombatLockdown())

	return mod
end

-- XPerl_PlayerTip
function XPerl_PlayerTip(self, unitid)
	if (not unitid) then
		unitid = SecureButton_GetUnit(self)
	end

	if (not unitid or XPerlLocked == 0) then
		return
	end

	if (not TooltipModifierPressed()) then
		return
	end

	if (SpellIsTargeting()) then
		if (SpellCanTargetUnit(unitid)) then
			SetCursor("CAST_CURSOR")
		else
			SetCursor("CAST_ERROR_CURSOR")
		end
	end

	GameTooltip_SetDefaultAnchor(GameTooltip, self)
	GameTooltip:SetUnit(unitid)

	XPerl_RaidTipExtra(unitid)

	XPerl_Highlight:TooltipInfo(unitid)
end

-- XPerl_PlayerTipHide
function XPerl_PlayerTipHide()
	if (conf.tooltip.fading) then
		GameTooltip:FadeOut()
	else
		GameTooltip:Hide()
	end
end

-- XPerl_ColourFriendlyUnit
function XPerl_ColourFriendlyUnit(self, partyid)
	local color
	if (UnitCanAttack("player", partyid) and UnitIsEnemy("player", partyid)) then	-- For dueling
		color = conf.colour.reaction.enemy
	else
		if (conf.colour.class) then
			color = XPerl_GetClassColour(select(2, UnitClass(partyid)))
		else
			if (UnitIsPVP(partyid)) then
				color = conf.colour.reaction.friend
			else
				color = conf.colour.reaction.none
			end
		end
	end

	self:SetTextColor(color.r, color.g, color.b, conf.transparency.text)
end

-- XPerl_ReactionColour
function XPerl_ReactionColour(argUnit)
	if (UnitPlayerControlled(argUnit) or not UnitIsVisible(argUnit)) then
		if (UnitFactionGroup("player") == UnitFactionGroup(argUnit)) then
			if (UnitIsEnemy("player", argUnit)) then
				-- Dueling
				return conf.colour.reaction.enemy

			elseif (UnitIsPVP(argUnit)) then
				return conf.colour.reaction.friend
			end
		else
			-- An enemy player's PvP flag is secret while its identity is restricted (battlegrounds, arenas);
			-- XPerlAPI.UnitIsPVP gives nil (not false) then, and whether we can attack them tells the same
			local flagged = UnitIsPVP(argUnit)
			if (flagged == nil) then
				flagged = UnitCanAttack("player", argUnit)
			end
			if (flagged) then
				if (UnitIsPVP("player")) then
					return conf.colour.reaction.enemy
				else
					return conf.colour.reaction.neutral
				end
			end
		end
	else
		if (UnitIsTapDenied(argUnit)) then
			return conf.colour.reaction.tapped
		else
			local reaction = UnitReaction(argUnit, "player")
			if (reaction) then
				if (reaction >= 5) then
					return conf.colour.reaction.friend
				elseif (reaction <= 2) then
					return conf.colour.reaction.enemy
				elseif (reaction == 3) then
					return conf.colour.reaction.unfriendly
				else
					return conf.colour.reaction.neutral
				end
			else
				if (UnitFactionGroup("player") == UnitFactionGroup(argUnit)) then
					return conf.colour.reaction.friend
				elseif (UnitIsEnemy("player", argUnit)) then
					return conf.colour.reaction.enemy
				else
					return conf.colour.reaction.neutral
				end
			end
		end
	end

	return conf.colour.reaction.none
end

-- XPerl_SetUnitNameColor
function XPerl_SetUnitNameColor(self, unit)
	local color
	if (UnitIsPlayer(unit) or not UnitIsVisible(unit)) then			-- Changed UnitPlayerControlled to UnitIsPlayer for 2.3.5
		-- 1.8.3 - Changed to override pvp name colours
		if (conf.colour.class) then
			color = XPerl_GetClassColour(select(2, UnitClass(unit)))
		else
			color = XPerl_ReactionColour(unit)
		end
	else
		if (UnitIsTapDenied(unit)) then
			color = conf.colour.reaction.tapped
		else
			color = XPerl_ReactionColour(unit)
		end
	end

	self:SetTextColor(color.r, color.g, color.b, conf.transparency.text)
end

-- XPerl_CombatFlashSet
function XPerl_CombatFlashSet(self, elapsed, argNew, argGreen)
	if (not conf.combatFlash) then
		self.PlayerFlash = nil
		return
	end

	if (self) then
		if (argNew) then
			self.PlayerFlash = 1.5
			self.PlayerFlashGreen = argGreen
		else
			if (elapsed and self.PlayerFlash) then
				self.PlayerFlash = self.PlayerFlash - elapsed

				if (self.PlayerFlash <= 0) then
					self.PlayerFlash = 0
					self.PlayerFlashGreen = nil
				end
			else
				return
			end
		end

		return true
	end
end

-- XPerl_CombatFlashSetFrames
function XPerl_CombatFlashSetFrames(self)
	if (self.PlayerFlash) then
		local baseColour = conf.colour.border

		local r, g, b, a
		if (self.PlayerFlash > 0) then
			local flashOffsetColour = min(self.PlayerFlash,1) / 2
			if (self.PlayerFlashGreen) then
				r = min(1, max(0, baseColour.r - flashOffsetColour))
				g = min(1, max(0, baseColour.g + flashOffsetColour))
			else
				r = min(1, max(0, baseColour.r + flashOffsetColour))
				g = min(1, max(0, baseColour.g - flashOffsetColour))
			end
			b = min(1, max(0, baseColour.b - flashOffsetColour))
			a = min(1, max(0, baseColour.a + flashOffsetColour))
		else
			r, g, b, a = baseColour.r, baseColour.g, baseColour.b, baseColour.a
			self.PlayerFlash = false
		end

		for i, frame in pairs(self.FlashFrames) do
			frame:SetBackdropBorderColor(r, g, b, a)
		end
	end
end

local normalEdge = "Interface\\Tooltips\\UI-Tooltip-Border"

-- BackdropTemplateMixin:SetBackdrop ignores the table a frame already holds, so each
-- edge/size/inset combination gets its own cached table instead of one shared mutated table
local bgDefs = {}
local function GetBgDef(edgeFile, edgeSize, edgeInsets)
	local bySize = bgDefs[edgeFile]
	if (not bySize) then
		bySize = {}
		bgDefs[edgeFile] = bySize
	end
	local byInsets = bySize[edgeSize]
	if (not byInsets) then
		byInsets = {}
		bySize[edgeSize] = byInsets
	end
	local bgDef = byInsets[edgeInsets]
	if (not bgDef) then
		bgDef = {bgFile = "Interface\\Addons\\XPerl\\Images\\XPerl_FrameBack",
			edgeFile = edgeFile,
			tile = true, tileEdge = true, tileSize = 32, edgeSize = edgeSize,
			insets = { left = edgeInsets, right = edgeInsets, top = edgeInsets, bottom = edgeInsets }
		}
		byInsets[edgeInsets] = bgDef
	end
	return bgDef
end

-- XPerl_ApplyFrameBackdrop(self)
-- Gives the frame's borders (self.FlashFrames) their backdrop (self.edgeFile/edgeSize/edgeInsets) and the configured
-- frame and border colours
function XPerl_ApplyFrameBackdrop(self)
	if (not self.FlashFrames) then
		return
	end
	local bgDef = GetBgDef(self.edgeFile or normalEdge, self.edgeSize or 16, self.edgeInsets or 5)
	local frame, border = conf.colour.frame, conf.colour.border
	for i, f in pairs(self.FlashFrames) do
		f:SetBackdrop(bgDef)
		f:SetBackdropColor(frame.r, frame.g, frame.b, frame.a)
		f:SetBackdropBorderColor(border.r, border.g, border.b, border.a)
	end
end

--[[
local colourList = {}
for class,localClass in pairs(LOCALIZED_CLASS_NAMES_MALE) do
	colourList[localClass] = class
end
for class,localClass in pairs(LOCALIZED_CLASS_NAMES_FEMALE) do
	colourList[localClass] = class
end

-- XPerl_WhoList_Update
function XPerl_WhoList_Update()
	if (conf.colour.class and conf.colour.guildList) then
		local numWhos, totalCount = GetNumWhoResults()
		local whoOffset = FauxScrollFrame_GetOffset(WhoListScrollFrame)

		local myZone = GetRealZoneText()
		local myRace = UnitRace("player")
		local myGuild = GetGuildInfo("player")

		for i=1, WHOS_TO_DISPLAY, 1 do
			local name, guild, level, race, class, zone = GetWhoInfo(whoOffset + i)
			local color
			if (not name) then
				break
			end

			_G["WhoFrameButton"..i.."Name"]:SetTextColor(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
			if (conf.tooltip.xperlInfo and XPerl_GetUsage) then
				local u = XPerl_GetUsage(name)
				if (u) then
					_G["WhoFrameButton"..i.."Name"]:SetTextColor(1, 0.4, 0.4)
				end
			end

			if (conf.colour.class and conf.colour.guildList) then
				if (UIDropDownMenu_GetSelectedID(WhoFrameDropDown) == 1) then
					-- Zone
					if (zone == myZone) then
						_G["WhoFrameButton"..i.."Variable"]:SetTextColor(0, 1, 0)
					else
						_G["WhoFrameButton"..i.."Variable"]:SetTextColor(1, 1, 1)
					end
				elseif (UIDropDownMenu_GetSelectedID(WhoFrameDropDown) == 2) then
					if (guild == myGuild) then
						_G["WhoFrameButton"..i.."Variable"]:SetTextColor(0, 1, 0)
					else
						_G["WhoFrameButton"..i.."Variable"]:SetTextColor(1, 1, 1)
					end

				elseif (UIDropDownMenu_GetSelectedID(WhoFrameDropDown) == 3) then
					if (race == myRace) then
						_G["WhoFrameButton"..i.."Variable"]:SetTextColor(0, 1, 0)
					else
						_G["WhoFrameButton"..i.."Variable"]:SetTextColor(1, 1, 1)
					end
				end

				_G["WhoFrameButton"..i.."Class"]:SetTextColor(1, 1, 1)
				class = colourList[class]
				if (class) then
					local color = XPerl_GetClassColour(class)
					if (color) then
						_G["WhoFrameButton"..i.."Class"]:SetTextColor(color.r, color.g, color.b)
					end
				end

				local color = GetDifficultyColor(level)
				_G["WhoFrameButton"..i.."Level"]:SetTextColor(color.r, color.g, color.b)
			else
				_G["WhoFrameButton"..i.."Variable"]:SetTextColor(1, 1, 1)
				_G["WhoFrameButton"..i.."Level"]:SetTextColor(1, 1, 1)
				_G["WhoFrameButton"..i.."Class"]:SetTextColor(1, 1, 1)
			end
		end
	end
end

hooksecurefunc("WhoList_Update", XPerl_WhoList_Update)
]]

-- RegisterClickCastFrame: makes the frame known to click-cast add-ons
local function RegisterClickCastFrame(self)
	if (not ClickCastFrames) then
		ClickCastFrames = {}
	end
	ClickCastFrames[self] = true
end

-- XPerl_SecureUnitButton_OnLoad: left click targets the unit, right click opens Blizzard's unit menu
-- (the secure "togglemenu" action)
function XPerl_SecureUnitButton_OnLoad(self, unit)
	self:SetAttribute("*type1", "target")
	self:SetAttribute("type2", "togglemenu")
	if (unit) then
		self:SetAttribute("unit", unit)
	end

	RegisterClickCastFrame(self)
end

------------------------------------------------------------------------------
-- Aura rows
--
-- Unit frame buffs and debuffs are drawn by the client's custom aura containers (Blizzard_AuraContainer).
-- While aura restrictions are in force (combat, encounters, keystones, PvP matches) add-on code can't read
-- auras at all, but a container still shows them: X-Perl picks the filters, sizes and placement, and the
-- client fills in the icons.
--
-- Each unit frame gets a buff container and a debuff container, each with its own settings and in a holder
-- of its own (buffFrame, debuffFrame) that the frame places. A container holds a group for
-- the player's own auras followed by one for everybody else's (or a single group, for raid frames). Icons
-- are built AURA_ICON pixels square and the container is scaled to the configured size; own auras can be
-- drawn double size. Once a container lays out auras its size is secret, so the only thing anchored to one
-- is the other container (both carry the "no untrusted layout scripts" aspect that makes this legal).
-- Add-on code can't touch the icons while auras are secret either, so restyling existing icons (double
-- size, cooldown swipe, countdown text) waits until they aren't.
--
-- A unit out of sight (in another zone, or beyond the client's view range) is the exception: the client
-- doesn't know who cast its auras, and the PLAYER filter then matches every one of them, negated or not, so
-- the own auras group and everybody else's would each show them all. Such a unit's rows don't split by
-- caster (Auras_OutOfSight).
--
-- A container can miss an aura's removal and keep its icon: seen on WoW: Forever 1.60.1 for auras removed while
-- auras were secret (in combat), e.g. your Leader of the Pack giving way to another druid's; a rebuild drops
-- the icon. The likely cause: the container keeps its auras in a table keyed by instance ID, and a secret ID
-- doesn't find an entry stored under the plain one. Rows are therefore rebuilt from scratch whenever their
-- unit loses auras (XPerl_Auras_OnUnitAura).

local AURA_ICON = 32
local AURA_ICON_CROP = 0.078125
-- Buffs some classes' talents leave on the targets of their critical heals. Nobody casts them, so the castable
-- test (the RAID filter: auras the player can apply) isn't relied on for them: with castable-only on they get
-- groups of their own and the other groups leave them out, so they show once, whoever's heal set them off.
local CastableProcIDsByClass = {
	PRIEST = {
		[14893] = true,				-- Inspiration (rank 1)
		[15357] = true,				-- Inspiration (rank 2)
		[15359] = true,				-- Inspiration (rank 3)
	},
	SHAMAN = {
		[16177] = true,				-- Ancestral Fortitude (rank 1)
		[16236] = true,				-- Ancestral Fortitude (rank 2)
		[16237] = true,				-- Ancestral Fortitude (rank 3)
	},
}
local CastableProcIDs = CastableProcIDsByClass[select(2, UnitClass("player"))]

-- Group keys per row, in display order. On units we can attack, buffs others cast are split by whether we or
-- someone in our group can purge or spellsteal them (the RAID_PLAYER_DISPELLABLE filter, Auras_ApplyFilters),
-- so those sit with our own, wear the turning steal glow (conf.buffs.purgeGlow) and are drawn big with
-- conf.buffs.bigStealable. The aura's isStealable flag isn't used: it is documented as Spellsteal only. The
-- proc groups (CastableProcIDs) only exist for classes with procs, and are styled as the group
-- AuraProcGroupStyle names.
local AuraGroupKeys = {buffs = {"mine", "mineProc", "steal", "otherProc", "other"}, debuffs = {"mine", "other"}}
local AuraSingleGroupKeys = {buffs = {"all", "allProc"}, debuffs = {"all"}}
local AuraProcGroupStyle = {mineProc = "mine", otherProc = "other", allProc = "all"}
local AuraProcCandidates = {includeSpellIDs = CastableProcIDs}
local AuraGroupCandidates = {
	buffs = {mineProc = AuraProcCandidates, otherProc = AuraProcCandidates, allProc = AuraProcCandidates},
	debuffs = {},
}

-- Debuffs left off aura rows: seasonal ones when conf.debuffs.ignoreSeasonal is set, and on raid frames also
-- the lockout ones. Only spells the client never keeps secret can be filtered by ID on friendly units.
local SeasonalDebuffIDs = {
	[26004] = true,					-- Mistletoe
	[26680] = true,					-- Adored
	[26898] = true,					-- Heartbroken
	[64805] = true,					-- Bested Darnassus
	[64808] = true,					-- Bested the Exodar
	[64809] = true,					-- Bested Gnomeregan
	[64810] = true,					-- Bested Ironforge
	[64811] = true,					-- Bested Orgrimmar
	[64812] = true,					-- Bested Sen'jin
	[64813] = true,					-- Bested Silvermoon City
	[64814] = true,					-- Bested Stormwind
	[64815] = true,					-- Bested Thunder Bluff
	[64816] = true,					-- Bested the Undercity
	[36900] = true,					-- Soul Split: Evil!
	[36901] = true,					-- Soul Split: Good
	[36899] = true,					-- Transporter Malfunction
	[24755] = true,					-- Tricked or Treated
	[69127] = true,					-- Chill of the Throne
	[69438] = true,					-- Sample Satisfaction
}
local RaidIgnoredDebuffIDs = {
	[26013] = true,					-- Deserter
	[71041] = true,					-- Dungeon Deserter
	[71328] = true,					-- Dungeon Cooldown
}
local SeasonalAndRaidDebuffIDs = {}
for id in pairs(SeasonalDebuffIDs) do SeasonalAndRaidDebuffIDs[id] = true end
for id in pairs(RaidIgnoredDebuffIDs) do SeasonalAndRaidDebuffIDs[id] = true end

-- AuraCountdownCurve(kind)
-- Countdown text only shows for the last conf.buffs.countdownStart (or conf.debuffs.countdownStart) seconds:
-- its colour comes from a step curve over the remaining time that turns transparent above that. Buffs and
-- debuffs have a curve each.
local auraCountdownCurves, auraCountdownStarts = {}, {}
local function AuraCountdownCurve(kind)
	local start = tonumber(conf[kind].countdownStart) or 20
	local curve = auraCountdownCurves[kind]
	if (not curve) then
		curve = C_CurveUtil.CreateColorCurve()
		curve:SetType(Enum.LuaCurveType.Step)
		auraCountdownCurves[kind] = curve
	end
	if (start ~= auraCountdownStarts[kind]) then
		auraCountdownStarts[kind] = start
		curve:ClearPoints()
		curve:AddPoint(0, CreateColor(1, 1, 0, 1))
		curve:AddPoint(start, CreateColor(1, 1, 0, 0))
	end
	return curve
end

-- AuraCountdownFormatter
-- Countdown text is the bare number of seconds left, with tenths in the last second. The client's default
-- aura duration text carries a unit ("12 s") that is too wide for the icon and shows as "...".
local AuraCountdownFormatter = C_StringUtil.CreateNumericRuleFormatter()
AuraCountdownFormatter:SetBreakpoints({
	{threshold = 0, format = "%.1f", step = 0.1, rounding = Enum.NumericRuleFormatRounding.Down},
	{threshold = 1, format = "%d", step = 1, rounding = Enum.NumericRuleFormatRounding.Down},
})

-- AuraButton_Style
-- style.external hands the countdown to cooldown text add-ons (tullaCTC, OmniCC GODMODE): the icon shows
-- the cooldown's own countdown numbers, which those add-ons restyle, instead of X-Perl's countdown text.
-- The cooldown then stays visible, style.cooldown only switching its swipe.
local function AuraButton_Style(button, style)
	button:SetSize(style.size, style.size)
	-- The container's scale already follows the row's icon size. Double size icons are built bigger rather than
	-- scaled, so the stack count and countdown text take that factor through their holders' scale.
	local textScale = style.size / AURA_ICON
	button.TextHolder:SetScale(textScale)
	button.CountdownHolder:SetScale(textScale)
	local cooldown = button.CooldownHolder.Cooldown
	-- Icons made before the first XPerl_Auras_Configure have neither set
	local swipe, external = style.cooldown and true or false, style.external and true or false
	button.CooldownHolder:SetAlpha((swipe or external) and 1 or 0)
	cooldown:SetDrawSwipe(swipe)
	cooldown:SetDrawEdge(swipe)
	cooldown:SetDrawBling(swipe)

	-- The countdown numbers are only switched when the mode changes (the template starts them hidden): OmniCC
	-- GODMODE's Retail engine turns them back on whenever add-on code hides them, as its themes show
	-- numbers on every cooldown it hasn't been told to leave alone. noCooldownCount (tullaCTC, OmniCC) and
	-- noOCC (OmniCC GODMODE on WoW: Forever) are the flags that tell them to.
	-- Those add-ons take up a cooldown when it is set, through hooks on the cooldown methods. The container
	-- sets it from the client's secure environment, which those hooks may not see, so it is set (or
	-- cleared, to let them drop it) here, and handing it to the icon again has the container reapply the
	-- aura's duration.
	cooldown.noCooldownCount = (not external) or nil
	cooldown.noOCC = (not external) or nil
	if ((button.externalTimer or false) ~= external) then
		button.externalTimer = external
		if (external) then
			cooldown:SetHideCountdownNumbers(false)
			cooldown:SetCooldown(0, 0)
		else
			cooldown:Clear()
			cooldown:SetHideCountdownNumbers(true)
		end
		button:SetDurationCooldown(cooldown)
	end

	if (style.countdown and not external) then
		button:SetDurationText(button.CountdownHolder.Countdown, {
			textFormatter = AuraCountdownFormatter,
			textColor = {curve = AuraCountdownCurve(style.kind), property = Enum.DurationTextBindingProperty.RemainingDuration},
		})
		button.CountdownHolder:SetAlpha(1)
	else
		button:ClearDurationText()
		button.CountdownHolder:SetAlpha(0)
	end
	-- Only the steal group's icons have the glow's turn (AuraButton_Init)
	button.Steal:SetShown(style.glow and true or false)
	-- Icons made before the settings are loaded get this from the first XPerl_Auras_Configure
	if (conf) then
		button:SetHideTooltipInCombat(conf.tooltip.buffHideInCombat and true or false)
	end
end

-- AuraButton_Init(button, kind, style, setup, steal)
-- Runs once per icon as the container creates it, before the client locks the icon away from add-on code.
-- steal: the icon is in the steal group (buffs that can be purged or stolen), whose steal glow turns while
-- the icon shows, as it did before 12.0. Whether the glow shows is style.glow (AuraButton_Style).
local function AuraButton_Init(button, kind, style, setup, steal)
	local textLevel = button.CooldownHolder.Cooldown:GetFrameLevel() + 1
	button.TextHolder:SetFrameLevel(textLevel)
	button.CountdownHolder:SetFrameLevel(textLevel)

	button:SetIcon(button.Icon)
	button:SetApplicationCount(button.TextHolder.Count)
	button:SetDurationCooldown(button.CooldownHolder.Cooldown)

	if (kind == "debuffs") then
		button:AddDispelTypeTexture(button.Border, {
			showWhenHarmful = true,
			showWithoutDispelType = true,
			style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
		})
	elseif (setup.cancel) then
		button:SetCancelAuraButtons("RightButtonUp")
	end

	if (steal) then
		local turn = button.Steal:CreateAnimationGroup()
		turn:SetLooping("REPEAT")
		local rotation = turn:CreateAnimation("Rotation")
		rotation:SetDegrees(-360)
		rotation:SetDuration(4)
		button:AddAuraShownAnimation(turn)
	end

	if (setup.crop) then
		button.Icon:SetTexCoord(AURA_ICON_CROP, 1 - AURA_ICON_CROP, AURA_ICON_CROP, 1 - AURA_ICON_CROP)
	end
	button:SetTooltipAnchorPoint(setup.tooltipAnchor or "ANCHOR_BOTTOMRIGHT")

	AuraButton_Style(button, style)
end

-- Auras_CreateContainer
local function Auras_CreateContainer(holder, kind, setup)
	local container = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate")
	local styles = {}
	for i, key in ipairs((setup.single and AuraSingleGroupKeys or AuraGroupKeys)[kind]) do
		if (CastableProcIDs or not AuraProcGroupStyle[key]) then
			local style = {size = AURA_ICON, kind = kind}
			styles[key] = style
			container:AddAuraGroup(key, (kind == "buffs") and "HELPFUL" or "HARMFUL", {
				templateNames = {"XPerl_AuraButtonTemplate"},
				initializeFrame = function(button) AuraButton_Init(button, kind, style, setup, key == "steal") end,
				candidateFilters = AuraGroupCandidates[kind][key],
				layout = {elementSpacing = (kind == "debuffs") and 2 or 1, lineSpacing = 1, layoutIndex = i},
			})
		end
	end
	return container, styles
end

-- Auras_RestyleNow
local function Auras_RestyleNow(self)
	local auras = self.auras
	for _, kind in ipairs({"buffs", "debuffs"}) do
		local container = auras[kind]
		for key, style in pairs(auras.style[kind]) do
			for i = 1, container:GetAuraGroupFrameCount(key) do
				AuraButton_Style(container:GetAuraGroupFrame(key, i), style)
			end
		end
	end
	for _, button in ipairs(auras.enchants) do
		AuraButton_Style(button, auras.style.buffs.mine)
	end
end

-- Auras_Restyle
-- Icons are off limits to add-on code while auras are secret, so a restyle then waits until they aren't
local auraRestyleQueue, auraRestyleWatcher = {}
local function Auras_Restyle(self)
	if (not C_Secrets.ShouldAurasBeSecret()) then
		auraRestyleQueue[self] = nil
		Auras_RestyleNow(self)
		return
	end

	auraRestyleQueue[self] = true
	if (not auraRestyleWatcher) then
		auraRestyleWatcher = CreateFrame("Frame")
		auraRestyleWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
		auraRestyleWatcher:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
		auraRestyleWatcher:SetScript("OnEvent", function()
			if (not C_Secrets.ShouldAurasBeSecret()) then
				for frame in pairs(auraRestyleQueue) do
					auraRestyleQueue[frame] = nil
					Auras_RestyleNow(frame)
				end
			end
		end)
	end
end

-- Auras_On
-- Old option values are 1/0 numbers (0 being "off") as well as booleans
local function Auras_On(value)
	return value == 1 or value == true
end

-- Auras_ConfigureRow
local function Auras_ConfigureRow(self, kind)
	local auras = self.auras
	local opts = auras.opts
	local row = opts[kind]
	local container = auras[kind]

	local enabled = row.enable and true or false
	container:SetEnabled(enabled)
	if (not enabled) then
		return
	end

	local scale = (tonumber(row.size) or 20) / AURA_ICON
	container:SetScale(scale)

	local Dir = AnchorUtil.FlowDirection
	container:SetFlowLayoutAxis(row.vertical and AnchorUtil.FlowLayoutAxis.Vertical or AnchorUtil.FlowLayoutAxis.Horizontal)
	container:SetFlowLayoutAnchorPoint((row.above and "BOTTOM" or "TOP")..(opts.flip and "RIGHT" or "LEFT"))
	container:SetFlowLayoutGrowthDirection(opts.flip and Dir.Left or Dir.Right, row.above and Dir.Up or Dir.Down)

	-- Line length is in the container's own (scaled) units. The row limit caps each group on its own (the
	-- groups' aura counts are secret), so with more than one group showing, wrapped rows can run past it. A
	-- one-row limit is kept by not wrapping at all: the line can then run past lineWidth instead.
	local lineSize = row.lineWidth and (row.lineWidth / scale) or nil
	local oneRow = not row.max and row.rows and row.rows <= 1
	container:SetFlowLayoutMaximumLineSize((not oneRow) and lineSize or nil)

	local maxCount = row.max or math.huge
	if (not row.max and lineSize and row.rows) then
		local spacing = (kind == "debuffs") and 2 or 1
		maxCount = max(1, floor((lineSize + spacing) / (AURA_ICON + spacing))) * row.rows
	end
	auras.maxCount[kind] = maxCount

	for key, style in pairs(auras.style[kind]) do
		local as = AuraProcGroupStyle[key] or key
		local mine = as == "mine" or as == "all"
		local big = (as == "mine" and row.big) or (as == "steal" and row.bigStealable)
		style.size = big and (AURA_ICON * 2) or AURA_ICON
		style.glow = as == "steal" and row.purgeGlow and true or false
		style.cooldown = row.cooldown and (mine or row.cooldownAny) and true or false
		style.countdown = row.countdown and (mine or row.countdownAny) and true or false
		style.external = style.countdown and row.countdownExternal and true or false
	end
end

-- Auras_OutOfSight(auras, unit)
-- Whether the rows can't tell the unit's own auras from everybody else's (see the top of this section).
-- Raid rows only go by caster while one is set to own-only.
local function Auras_OutOfSight(auras, unit)
	local opts = auras.opts
	local byCaster = not auras.setup.single or (opts and (opts.buffs.onlyMine or opts.debuffs.onlyMine))
	return byCaster and UnitExists(unit) and not UnitIsVisible(unit) and true or false
end

-- Auras_Candidates(kind, key, exclude)
-- A group's candidate filters with the spells in the exclude set (or none) left out
local function Auras_Candidates(kind, key, exclude)
	local candidates = AuraGroupCandidates[kind][key]
	if (not exclude) then
		return candidates
	end
	local filters = {excludeSpellIDs = exclude}
	if (candidates) then
		for field, value in pairs(candidates) do
			filters[field] = value
		end
	end
	return filters
end

-- Auras_ApplyFilters
-- Filters and limits that depend on the unit: whether it's hostile, and whether it's out of sight. Out of
-- sight the own auras group stays empty and the others' groups drop the !PLAYER filter, so every aura shows
-- once at normal size (and none with own-only on, as none can be told to be ours). On a unit we can attack,
-- others' buffs go to the steal group when we or someone in our group can purge or steal them, to the other
-- group when not; on any other unit the steal group stays empty. The proc groups only show with castable-only
-- on, and then the other buff groups leave CastableProcIDs out.
local function Auras_ApplyFilters(self)
	local auras = self.auras
	local opts = auras.opts
	local hostile = auras.hostile
	local outOfSight = auras.outOfSight
	local others = outOfSight and "" or "|!PLAYER"

	for _, kind in ipairs({"buffs", "debuffs"}) do
		local row = opts[kind]
		if (row.enable) then
			local container = auras[kind]
			local base, raid, onlyMine
			local purgeable, notPurgeable = "", ""
			if (kind == "buffs") then
				base, raid, onlyMine = "HELPFUL", Auras_On(row.castable), row.onlyMine
				if (hostile) then
					purgeable, notPurgeable = "|RAID_PLAYER_DISPELLABLE", "|!RAID_PLAYER_DISPELLABLE"
				end
			else
				-- Curable-only applies to friendly units
				base, raid, onlyMine = "HARMFUL", Auras_On(row.curable) and not hostile, row.onlyMine
			end
			local suffix = raid and "|RAID" or ""
			local maxCount = auras.maxCount[kind]
			-- A single group's own-only: the group itself takes the PLAYER filter
			local own = onlyMine and "|PLAYER" or ""
			local hidden = onlyMine and outOfSight

			local exclude
			if (kind == "debuffs") then
				if (auras.setup.raid) then
					exclude = conf.debuffs.ignoreSeasonal and SeasonalAndRaidDebuffIDs or RaidIgnoredDebuffIDs
				elseif (conf.debuffs.ignoreSeasonal) then
					exclude = SeasonalDebuffIDs
				end
			elseif (raid) then
				exclude = CastableProcIDs
			end
			local procCount = raid and maxCount or 0

			for key in pairs(auras.style[kind]) do
				if (key == "all") then
					container:SetAuraGroupFilterString(key, base..own..suffix)
					container:SetAuraGroupMaxFrameCount(key, hidden and 0 or maxCount)
				elseif (key == "allProc") then
					container:SetAuraGroupFilterString(key, base..own)
					container:SetAuraGroupMaxFrameCount(key, hidden and 0 or procCount)
				elseif (key == "mine") then
					container:SetAuraGroupFilterString(key, base.."|PLAYER"..suffix)
					container:SetAuraGroupMaxFrameCount(key, outOfSight and 0 or maxCount)
				elseif (key == "mineProc") then
					container:SetAuraGroupFilterString(key, base.."|PLAYER")
					container:SetAuraGroupMaxFrameCount(key, outOfSight and 0 or procCount)
				elseif (key == "steal") then
					container:SetAuraGroupFilterString(key, base..others..purgeable..suffix)
					container:SetAuraGroupMaxFrameCount(key, (onlyMine or not hostile) and 0 or maxCount)
				elseif (key == "otherProc") then
					container:SetAuraGroupFilterString(key, base..others)
					container:SetAuraGroupMaxFrameCount(key, onlyMine and 0 or procCount)
				else
					container:SetAuraGroupFilterString(key, base..others..notPurgeable..suffix)
					container:SetAuraGroupMaxFrameCount(key, onlyMine and 0 or maxCount)
				end

				if (not AuraProcGroupStyle[key] and auras.exclude[container] ~= exclude) then
					container:SetAuraGroupCandidateFilters(key, Auras_Candidates(kind, key, exclude))
				end
			end
			auras.exclude[container] = exclude
		end
	end
end

-- XPerl_Auras_Arrange
-- Places the rows in their holders, each in the corner it grows away from. With opts.apart the rows are in
-- different places and each takes its own holder's corner. Otherwise the unit frame has both holders in the
-- same place: the first row takes the corner and the second follows it (below/above, or alongside with
-- opts.across).
function XPerl_Auras_Arrange(self)
	local auras = self.auras
	local opts = auras and auras.opts
	if (not opts) then
		return
	end

	local first, second = "buffs", "debuffs"
	if (not opts.apart and (opts.order == "debuffs" or (opts.order == "reaction" and auras.hostile))) then
		first, second = second, first
	end

	local h = opts.flip and "RIGHT" or "LEFT"
	local above = opts[first].above
	local v = above and "BOTTOM" or "TOP"
	local point = v..h

	local row = auras[first]
	row:ClearAllPoints()
	row:SetPoint(point, auras.holder[first], point, 0, 0)

	local other = auras[second]
	other:ClearAllPoints()
	if (opts.apart) then
		point = (opts[second].above and "BOTTOM" or "TOP")..h
		other:SetPoint(point, auras.holder[second], point, 0, 0)
	elseif (opts.across) then
		other:SetPoint(point, row, v..(opts.flip and "LEFT" or "RIGHT"), opts.flip and -1 or 1, 0)
	else
		-- A disabled row is empty and so has no size; the other row just takes its place
		other:SetPoint(point, row, (above and "TOP" or "BOTTOM")..h, 0, above and 2 or -2)
	end
end

-- XPerl_Auras_Init(self, setup)
-- Creates the buff container on self.buffFrame, and the debuff container on a holder of its own,
-- self.debuffFrame. That holder is a child of buffFrame, for its strata and visibility, and placed apart
-- from it. setup (all optional):
--	single		one group per row instead of own auras + everybody else's (raid frames)
--	raid		raid frame rules (lockout debuffs left out)
--	crop		trim the icon edges
--	cancel		right-clicking an own buff cancels it (player frame)
--	enchants	temporary weapon enchants lead the buff row (player frame)
--	tooltipAnchor	GameTooltip anchor for the icons (default ANCHOR_BOTTOMRIGHT)
function XPerl_Auras_Init(self, setup)
	setup = setup or {}
	local debuffFrame = CreateFrame("Frame", nil, self.buffFrame)
	debuffFrame:SetSize(1, 1)
	self.debuffFrame = debuffFrame

	local auras = {setup = setup, style = {}, maxCount = {}, exclude = {}, enchants = {}, hostile = false,
		outOfSight = false, unit = "none", holder = {buffs = self.buffFrame, debuffs = debuffFrame}}
	self.auras = auras
	auras.buffs, auras.style.buffs = Auras_CreateContainer(self.buffFrame, "buffs", setup)
	auras.debuffs, auras.style.debuffs = Auras_CreateContainer(debuffFrame, "debuffs", setup)

	if (setup.enchants) then
		local style = auras.style.buffs.mine
		for _, slot in ipairs({AuraContainerItemEnchantmentSlot.MainHand, AuraContainerItemEnchantmentSlot.OffHand}) do
			tinsert(auras.enchants, auras.buffs:AddItemEnchantment(slot, {
				templateNames = {"XPerl_AuraButtonTemplate"},
				initializeFrame = function(button) AuraButton_Init(button, "buffs", style, setup) end,
			}))
		end
	end
end

-- XPerl_Auras_Configure(self, opts)
-- (Re)applies the aura row settings:
--	buffs, debuffs	the two rows, each with its own settings:
--		enable, size
--		big		own auras double size
--		bigStealable	others' buffs we or our group can purge or steal double size (units we can attack)
--		purgeGlow	those buffs wear the turning steal glow
--		castable (buffs), curable (debuffs), onlyMine	filters
--		lineWidth	wrap width in the unit frame's pixels (nil: one line)
--		rows		row limit of a wrapped row (1 keeps it on one unwrapped line)
--		max		icon limit per group, instead of the row limit
--		above		the row grows upwards
--		vertical	icons stack in columns (lineWidth is the column height then)
--		cooldown, cooldownAny, countdown, countdownAny	swipe/countdown on own auras, or on all of them
--		countdownExternal	the countdown is left to cooldown text add-ons (AuraButton_Style)
--	flip		rows grow right to left
--	apart		the rows are in different places, each in its own holder (XPerl_Auras_Arrange)
--	order		"buffs" (default) or "debuffs" row first, or "reaction" (debuffs first on hostile units)
--	across		the second row continues beside the first instead of below/above it
function XPerl_Auras_Configure(self, opts)
	local auras = self.auras
	auras.opts = opts
	auras.outOfSight = Auras_OutOfSight(auras, auras.unit)
	Auras_ConfigureRow(self, "buffs")
	Auras_ConfigureRow(self, "debuffs")
	Auras_ApplyFilters(self)
	XPerl_Auras_Arrange(self)
	Auras_Restyle(self)

	self.buffFrame:SetShown((opts.buffs.enable or opts.debuffs.enable) and true or false)
end

-- Auras_UnitRow(row, set, timers, lineWidth)
-- Fills a row's XPerl_Auras_Configure settings from a unit frame's conf.buffs or conf.debuffs (set) and that
-- kind's timer settings for every frame (timers: conf.buffs or conf.debuffs)
local function Auras_UnitRow(row, set, timers, lineWidth)
	row.enable = set.enable
	row.size = set.size
	row.big = set.big
	row.bigStealable = set.bigStealable
	row.castable = set.castable
	row.curable = set.curable
	row.onlyMine = set.onlyMine
	row.lineWidth = lineWidth
	row.rows = set.rows
	row.above = set.above
	row.cooldown = timers.cooldown
	row.cooldownAny = timers.cooldownAny
	row.countdown = timers.countdown
	row.countdownAny = timers.countdownAny
	row.countdownExternal = timers.countdownExternal
	row.purgeGlow = timers.purgeGlow
end

-- XPerl_Auras_UnitOptions(self, buffWidth, debuffWidth)
-- XPerl_Auras_Configure options for a regular unit frame, kept with the frame: each row from its own
-- settings in self.conf, its timer settings for every frame, and its wrap width. The frame adds the rest.
function XPerl_Auras_UnitOptions(self, buffWidth, debuffWidth)
	local auras = self.auras
	local opts = auras.unitOpts
	if (not opts) then
		opts = {buffs = {}, debuffs = {}}
		auras.unitOpts = opts
	end
	Auras_UnitRow(opts.buffs, self.conf.buffs, conf.buffs, buffWidth)
	Auras_UnitRow(opts.debuffs, self.conf.debuffs, conf.debuffs, debuffWidth)
	return opts
end

-- XPerl_Auras_SetUnit(self, unit)
-- Points the rows at a unit (nil for none) and refreshes them. Call it whenever the unit behind the frame
-- may have changed, even if the token is the same (target changes, roster changes): containers only follow
-- UNIT_AURA by themselves.
function XPerl_Auras_SetUnit(self, unit)
	local auras = self.auras
	if (not auras) then
		return
	end

	unit = unit or "none"
	auras.unit = unit
	local hostile = UnitCanAttack("player", unit) and true or false
	local outOfSight = Auras_OutOfSight(auras, unit)
	if (hostile ~= auras.hostile or outOfSight ~= auras.outOfSight) then
		auras.hostile = hostile
		auras.outOfSight = outOfSight
		if (auras.opts) then
			Auras_ApplyFilters(self)
			XPerl_Auras_Arrange(self)
		end
	end

	auras.buffs:SetUnit(unit)
	auras.debuffs:SetUnit(unit)
	auras.buffs:UpdateAllAuras()
	auras.debuffs:UpdateAllAuras()
end

-- XPerl_Auras_OnUnitAura(self, info)
-- Unit frames hand it their UNIT_AURA payloads: an update that removes auras rebuilds the rows (see the top of
-- this section). In combat the removal list is secret, but whether the update has one is not.
function XPerl_Auras_OnUnitAura(self, info)
	local auras = self.auras
	local removed = auras and info and info.removedAuraInstanceIDs
	if (issecretvalue(removed) or removed ~= nil) then
		auras.buffs:UpdateAllAuras()
		auras.debuffs:UpdateAllAuras()
	end
end

-- XPerl_Auras_CheckSight(self)
-- Regroups the rows when their unit came into or went out of sight, which no event reports. Unit frames call
-- it on their tick.
function XPerl_Auras_CheckSight(self)
	local auras = self.auras
	local outOfSight = Auras_OutOfSight(auras, auras.unit)
	if (outOfSight ~= auras.outOfSight) then
		auras.outOfSight = outOfSight
		if (auras.opts) then
			Auras_ApplyFilters(self)
		end
	end
end

------------------------------------------------------------------------------
-- Flashing frames handler. Is hidden when there's nothing to do.
local FlashFrame = CreateFrame("Frame", "XPerl_FlashFrame")
FlashFrame.list = {}

-- FrameFlashOnUpdate(self, elapsed)
local function FrameFlashOnUpdate(self, elapsed)
	for k,v in pairs(self.list) do
		if (k.frameFlash.out) then
			k.frameFlash.alpha = k.frameFlash.alpha - elapsed
			if (k.frameFlash.alpha < 0.2) then
				k.frameFlash.alpha = 0.2
				k.frameFlash.out = nil

				if (k.frameFlash.method == "out") then
					XPerl_FrameFlashStop(k)
				end
			end
		else
			k.frameFlash.alpha = k.frameFlash.alpha + elapsed
			if (k.frameFlash.alpha > 1) then
				k.frameFlash.alpha = 1
				k.frameFlash.out = true

				if (k.frameFlash.method == "in") then
					XPerl_FrameFlashStop(k)
				end
			end
		end

		if (k.frameFlash) then
			k:SetAlpha(k.frameFlash.alpha)
		end
	end
end

FlashFrame:SetScript("OnUpdate", FrameFlashOnUpdate)

-- XPerl_FrameFlash
function XPerl_FrameFlash(self)
	if (not FlashFrame.list[self]) then
		if (self.frameFlash) then
			error("X-Perl ["..self:GetName()..".frameFlash is set with no entry in FlashFrame.list]")
		end

		self.frameFlash = XPerl_GetReusableTable()
		self.frameFlash.out = true
		self.frameFlash.alpha = 1
		self.frameFlash.shown = self:IsShown()
		--self.frameFlash = {out = true, alpha = 1, shown = self:IsShown()}

		FlashFrame.list[self] = true
		FlashFrame:Show()
		self:Show()
	end
end

-- XPerl_FrameIsFlashing(self)
function XPerl_FrameIsFlashing(self)
	return self.frameFlash		--FlashFrame.list[self]
end

-- XPerl_FrameFlashStop
function XPerl_FrameFlashStop(self, method)
	if (not self.frameFlash) then
		return
	end

	if (method) then
		self.frameFlash.method = method
		return
	end

	if (not self.frameFlash.shown) then
		self:Hide()
	end

	XPerl_FreeTable(self.frameFlash)
	self.frameFlash = nil

	self:SetAlpha(1)

	FlashFrame.list[self] = nil

	if (not next(FlashFrame.list)) then
		FlashFrame:Hide()
	end
end

-- XPerl_ProtectedCall(func, self)
-- Runs func(self) now, or once combat ends. Queued without an argument it's kept as false, because a nil
-- value would leave it out of the queue.
function XPerl_ProtectedCall(func, self)
	if (func) then
		if (InCombatLockdown()) then
			XPerl_OutOfCombatQueue[func] = self or false
			--if (self) then
			--	tinsert(XPerl_OutOfCombatQueue, {func, self})
			--else
			--	tinsert(XPerl_OutOfCombatQueue, func)
			--end
		else
			func(self)
		end
	end
end

-- XPerl_Unit_UpdatePortrait(self, event)
-- The 2D portrait is always painted, so it can stand in for the model. A model needs the unit's identity
-- (PlayerModel:SetUnit is guarded by it), which the game keeps secret for creatures in instances and for
-- target chains through them; SetUnit then draws nothing. Those units, and units the model can't draw (out
-- of range), get the 2D portrait.
-- Reloading a model blanks it until its file streams back in, so a model that already shows the unit (same
-- GUID, file loaded) is kept; full refreshes (party roster updates and the like) would blink it otherwise.
-- A model can stop drawing and still report its file, so UNIT_MODEL_CHANGED (the unit's looks changed) and
-- PLAYER_ENTERING_WORLD (after a loading screen) always reload, and hiding the frame clears model.guid.
function XPerl_Unit_UpdatePortrait(self, event)
	local c = self.conf
	if (not c or not c.portrait) then
		return
	end
	local pf, unit = self.portraitFrame, self.partyid
	local model = pf.portrait3D
	SetPortraitTexture(pf.portrait, unit)
	local show3D = c.portrait3D and UnitIsVisible(unit) and not (C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret(unit))
	if (show3D) then
		local guid = UnitGUID(unit)
		if (issecretvalue(guid)) then
			guid = nil
		end
		-- type(): the file ID can be secret
		local loaded = guid and model.guid == guid and model:IsShown() and type(model:GetModelFileID()) ~= "nil"
		if (not loaded or event == "UNIT_MODEL_CHANGED" or event == "PLAYER_ENTERING_WORLD") then
			model.guid = guid
			model:Show()
			model:ClearModel()
			show3D = model:SetUnit(unit) == true
			if (show3D) then
				model:SetPortraitZoom(1)
			end
		end
	end
	pf.portrait:SetShown(not show3D)
	model:SetShown(show3D)
end

-- XPerl_Unit_UpdateLevel
function XPerl_Unit_UpdateLevel(self)
	local level = UnitLevel(self.partyid)
	local color = GetDifficultyColor(level)
	if (self.levelFrame) then
		self.levelFrame.text:SetTextColor(color.r,color.g,color.b)
		self.levelFrame.text:SetText(level)
	elseif (self.nameFrame.level) then
		if (level == 0) then
			level = ""
		end
		self.nameFrame.level:SetTextColor(color.r,color.g,color.b)
		self.nameFrame.level:SetText(level)
	end
end

-- XPerl_Unit_GetHealth
--This function sucks, it needs reworking so it self corrects /0 problems here. But i haven't quite figured out how to approach it here yet. So i just fix stuff at sethealth functions.
function XPerl_Unit_GetHealth(self)
	local partyid = self.partyid
	local hp, hpMax = UnitHealth(partyid), UnitHealthMax(partyid)

	-- Restricted (secret) health can't be compared or clamped, so it's passed on as it is
	if (issecretvalue(hp) or issecretvalue(hpMax)) then
		return hp, hpMax, false
	end

	if (hp > hpMax) then
		if (UnitIsDeadOrGhost(partyid)) then
			hp = 0
		else
			hp = hpMax
		end
	end

	return hp or 0, hpMax or 1, (hpMax == 100)
end

-- XPerl_Unit_OnEnter
function XPerl_Unit_OnEnter(self)
	XPerl_PlayerTip(self)
	if (self.highlight) then
		self.highlight:Select()
	end

	if (self.statsFrame and self.statsFrame.healthBar and self.statsFrame.healthBar.text and not self.statsFrame.healthBar.text:IsShown()) then
		self.hideValues = true
		self.statsFrame.healthBar.text:Show()
		if (self.statsFrame.manaBar) then
			self.statsFrame.manaBar.text:Show()
		end
		if (self.statsFrame.xpBar and self.statsFrame.xpBar:IsShown()) then
			self.statsFrame.xpBar.text:Show()
		end
		if (self.statsFrame.repBar and self.statsFrame.repBar:IsShown()) then
			self.statsFrame.repBar.text:Show()
		end
	end
end

-- XPerl_Unit_OnLeave
function XPerl_Unit_OnLeave(self)
	XPerl_PlayerTipHide()
	if (self.highlight) then
		self.highlight:Deselect()
	end

	if (self.hideValues) then
		self.hideValues = nil

		self.statsFrame.healthBar.text:Hide()
		if (self.statsFrame.manaBar) then
			self.statsFrame.manaBar.text:Hide()
		end
		if (self.statsFrame.xpBar and self.statsFrame.xpBar:IsShown()) then
			self.statsFrame.xpBar.text:Hide()
		end
		if (self.statsFrame.repBar and self.statsFrame.repBar:IsShown()) then
			self.statsFrame.repBar.text:Hide()
		end
	end
end

-- XPerl_Unit_UpdateReadyState
function XPerl_Unit_UpdateReadyState(self)
	local status = conf.showReadyCheck and self.partyid and GetReadyCheckStatus(self.partyid)
	if (status) then
		self.statsFrame.ready:Show()
		if (status == "ready") then
			self.statsFrame.ready.check:SetTexture(READY_CHECK_READY_TEXTURE)
		elseif (status == "waiting") then
			self.statsFrame.ready.check:SetTexture(READY_CHECK_WAITING_TEXTURE)
		else -- "notready"
			self.statsFrame.ready.check:SetTexture(READY_CHECK_NOT_READY_TEXTURE)
		end
	else
		self.statsFrame.ready:Hide()
	end
end

-- SwitchAnchor(self, new)
-- Re-anchors a frame that has one anchor between the same corners (e.g. TOPLEFT to TOPLEFT) to another corner
-- of the same region, without moving it
local function SwitchAnchor(self, new)
	if (self:GetNumPoints() ~= 1) then
		return
	end
	local point, relativeTo, relativePoint = self:GetPoint(1)
	if (point ~= relativePoint or point == new) then
		return
	end
	relativeTo = relativeTo or self:GetParent()

	local left, bottom, width, height = self:GetRect()
	local rLeft, rBottom, rWidth, rHeight = relativeTo:GetRect()
	if (not (left and rLeft)) then
		return
	end
	-- The other region's rectangle in this frame's units
	local ratio = relativeTo:GetEffectiveScale() / self:GetEffectiveScale()
	rLeft, rBottom, rWidth, rHeight = rLeft * ratio, rBottom * ratio, rWidth * ratio, rHeight * ratio

	local h = strmatch(new, "LEFT") or strmatch(new, "RIGHT")
	local v = strmatch(new, "TOP") or strmatch(new, "BOTTOM")
	local x, y
	if (h == "LEFT") then
		x = left - rLeft
	elseif (h == "RIGHT") then
		x = (left + width) - (rLeft + rWidth)
	else
		x = (left + width / 2) - (rLeft + rWidth / 2)
	end
	if (v == "BOTTOM") then
		y = bottom - rBottom
	elseif (v == "TOP") then
		y = (bottom + height) - (rBottom + rHeight)
	else
		y = (bottom + height / 2) - (rBottom + rHeight / 2)
	end

	self:ClearAllPoints()
	self:SetPoint(new, relativeTo, new, x, y)
end

---------------------------------
-- Scaling frame corner thingy --
---------------------------------
-- Seems a convoluted way of doing things, rather than just anchoring bottomleft, topright.. but
-- doing that introduces a really ugly latency between the anchor moving and the frame scaling because
-- the OnSizeChanged event is fired on the frame after the actual resize took place.

local scaleIndication

local function scaleMouseDown(self)

	GameTooltip:Hide()

	if (self.resizable and IsShiftKeyDown()) then
		self.sizing = true
	elseif (self.scalable) then
		self.scaling = true
	end

	if (not scaleIndication) then
		scaleIndication = CreateFrame("Frame", nil, UIParent)
		scaleIndication:SetWidth(100)
		scaleIndication:SetHeight(18)
		scaleIndication.text = scaleIndication:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		scaleIndication.text:SetAllPoints()
		scaleIndication.text:SetJustifyH("LEFT")
	end

	scaleIndication:Show()
	scaleIndication:ClearAllPoints()
	scaleIndication:SetPoint("LEFT", self, "RIGHT", 4, 0)

	if (self.scaling) then
		scaleIndication.text:SetFormattedText("%.1f%%", self.frame:GetScale() * 100)
	else
		scaleIndication.text:SetFormattedText("%dx%d", self.frame:GetWidth(), self.frame:GetHeight())
	end

	self.anchor:StartSizing(self.resizeTop and "TOPRIGHT")

	self.oldBdBorder = {self.frame:GetBackdropBorderColor()}
	self.frame:SetBackdropBorderColor(1, 1, 0.5, 1)
end

local function scaleMouseUp(self)
	self.anchor:StopMovingOrSizing()

	scaleIndication:Hide()

	if (self.resizeTop) then
		SwitchAnchor(self.anchor, "BOTTOMLEFT")
	end

	if (self.scaling) then
		if (self.onScaleChanged) then
			self:onScaleChanged(self.frame:GetScale())
		elseif (self.onSizeChanged) then
			self:onSizeChanged(self.frame:GetWidth(), self.frame:GetHeight())
		end
	end

	if (self.oldBdBorder) then
		self.frame:SetBackdropBorderColor(unpack(self.oldBdBorder))
		self.oldBdBorder = nil
	end

	self.scaling = nil
	self.sizing = nil
end

local function scaleMouseChange(self)
	if (self.corner.sizing) then
		self.corner.frame:SetWidth(self:GetWidth() / self.corner.frame:GetScale())
		self.corner.frame:SetHeight(self:GetHeight() / self.corner.frame:GetScale())

		self.corner.startSize.w = self.corner.frame:GetWidth()
		self.corner.startSize.h = self.corner.frame:GetHeight()

		if (scaleIndication and scaleIndication:IsShown()) then
			scaleIndication.text:SetFormattedText("|c00FFFF80%d|c00808080x|c00FFFF80%d", self.corner.frame:GetWidth(), self.corner.frame:GetHeight())
		end

	elseif (self.corner.scaling) then
		local w = self:GetWidth()
		if (w) then
			self.corner.scaling = nil
			local ratio = self.corner.frame:GetWidth() / self.corner.frame:GetHeight()
			local s = min(self.corner.maxScale, max(self.corner.minScale, w / self.corner.startSize.w))	-- New Scale

			w = self.corner.startSize.w * s		-- Set height and width of anchor window to match ratio of actual
			if (self.corner.resizeTop) then
				SwitchAnchor(self, "BOTTOMLEFT")
				local bottom, left = self:GetBottom(), self:GetLeft()
				self:SetWidth(w)
				self:SetHeight(w / ratio)
			else
				self:SetWidth(w)
				self:SetHeight(w / ratio)
			end

			if (scaleIndication and scaleIndication:IsShown()) then
				scaleIndication.text:SetFormattedText("%.1f%%", s * 100)
			end

			self.corner.frame:SetScale(s)
			self.corner.scaling = true
		end
	end
end

-- scaleMouseEnter
local function scaleMouseEnter(self)
	self.tex:SetVertexColor(1, 1, 1, 1)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if (self.scalable) then
		GameTooltip:SetText(XPERL_DRAGHINT1, nil, nil, nil, nil, true)
	end
	if (self.resizable) then
		GameTooltip:AddLine(XPERL_DRAGHINT2, nil, nil, nil, true)
	end
	GameTooltip:Show()
end

-- scaleMouseLeave
local function scaleMouseLeave(self)
	self.tex:SetVertexColor(1, 1, 1, 0.5)
	GameTooltip:Hide()
end

-- XPerl_RegisterScalableFrame
function XPerl_RegisterScalableFrame(self, anchorFrame, minScale, maxScale, resizeTop, resizable, scalable)
	if (scalable == nil) then
		scalable = true
	end

	if (not self.corner) then
		self.corner = CreateFrame("Frame", nil, self)
		self.corner:SetFrameLevel(self:GetFrameLevel() + 3)
		self.corner:EnableMouse(true)
		self.corner:SetScript("OnMouseDown", scaleMouseDown)
		self.corner:SetScript("OnMouseUp", scaleMouseUp)
		self.corner:SetScript("OnEnter", scaleMouseEnter)
		self.corner:SetScript("OnLeave", scaleMouseLeave)
		self.corner:SetHeight(12)
		self.corner:SetWidth(12)

		anchorFrame:SetScript("OnSizeChanged", scaleMouseChange)
		anchorFrame.corner = self.corner

		self.corner.tex = self.corner:CreateTexture(nil, "BORDER")
		self.corner.tex:SetTexture("Interface\\Addons\\XPerl\\images\\XPerl_Elements")
		self.corner.tex:SetAllPoints()
		self.corner.tex:SetVertexColor(1, 1, 1, 0.5)

		self.corner.anchor = anchorFrame
		self.corner.frame = self
	end

	self:SetResizeBounds(10, 10)

	self.corner.scalable = scalable
	self.corner.resizable = resizable
	self.corner.resizeTop = resizeTop
	self.corner.minScale = minScale or 0.4
	self.corner.maxScale = maxScale or 5
	self.corner.startSize = {w = self:GetWidth(), h = self:GetHeight()}

	local bgDef = self:GetBackdrop()

	self.corner:ClearAllPoints()
	if (resizeTop) then
		self.corner.tex:SetTexCoord(0.78125, 1, 0.5, 0.703125)
		self.corner:SetPoint("TOPRIGHT", -bgDef.insets.right, -bgDef.insets.top)
		self.corner:SetHitRectInsets(0, -6, -6, 0)		-- So the click area extends over the tooltip border
	else
		self.corner.tex:SetTexCoord(0.78125, 1, 0.78125, 1)
		self.corner:SetPoint("BOTTOMRIGHT", -bgDef.insets.right, bgDef.insets.bottom)
		self.corner:SetHitRectInsets(0, -6, 0, -6)		-- So the click area extends over the tooltip border
	end

	self.corner.scaling = true
	scaleMouseChange(anchorFrame)
	self.corner.scaling = nil
end

-- Threat Display
local function DrawHand(self, percent)
	local angle = 360 - (percent * 2.7 - 135)
	local ULx, ULy, LLx, LLy, URx, URy, LRx, LRy = rotate(angle)
	self.needle:SetTexCoord(ULx, ULy, LLx, LLy, URx, URy, LRx, LRy)
end

local function DrawSlider(self, percent)
	local offset = (self:GetWidth() - 9) / 100 * percent
	self.needle:ClearAllPoints()
	self.needle:SetPoint("CENTER", self, "TOPLEFT", offset + 5, -2)

	local r, g, b
	if (percent <= 70) then
		r, g, b = 0, 1, 0
	else
		r, g, b = smoothColor(abs((percent - 100) / 30))
	end

	self.needle:SetVertexColor(r, g, b)
end

-- XPerl_ThreatDisplayOnLoad
function XPerl_ThreatDisplayOnLoad(self, mode)
	XPerl_SetChildMembers(self)
	self:SetFrameLevel(self:GetParent():GetFrameLevel() + 4)
	self.text:SetWidth(100)
	self.current, self.target = 0, 0
	self.mode = mode

	if (mode == "nameFrame") then
		self.Draw = DrawSlider
	else
		self.Draw = DrawHand
	end
	self:Draw(0)
end

-- threatOnUpdate
local function threatOnUpdate(self, elapsed)
	local diff = (self.target - self.current) * 0.2
	self.current = min(100, max(0, self.current + diff))
	if (abs(self.current - self.target) <= 0.01) then
		self.current = self.target
		self:SetScript("OnUpdate", nil)
	end

	self:Draw(self.current)
end

-- SetNameThreatInset(self, t)
-- The name bar threat percentage sits at the bar's left; while it shows (t: the shown name bar gauge, else nil)
-- the name text's left edge moves past it so a long name can't run under it. The text's own TOPLEFT anchor
-- (each unit type lays its name out differently) is kept and put back when the percentage hides.
-- The anchors read back secret while the text holds a secret name (restricted units), and the name's width
-- can't be measured then either, so the name is assumed long enough to need the inset and the last readable
-- anchor is used; none read yet means the template's own (XPerl_UnitNameFrameTemplate: TOPLEFT, no offset).
local function SetNameThreatInset(self, t)
	local text = self.nameFrame and self.nameFrame.text
	if (not text) then
		return
	end
	local anchor = self.nameTextAnchor
	if (not anchor) then
		anchor = {self.nameFrame, "TOPLEFT", 0, 0}
		self.nameTextAnchor = anchor
	end
	if (not self.nameThreatInset) then
		-- The name sits at its own anchor; keep the copy current while it can be read
		for i = 1, text:GetNumPoints() do
			local point, relativeTo, relativePoint, x, y = text:GetPoint(i)
			if (issecretvalue(point) or issecretvalue(relativeTo) or issecretvalue(relativePoint) or issecretvalue(x) or issecretvalue(y)) then
				break
			end
			if (point == "TOPLEFT") then
				anchor[1], anchor[2], anchor[3], anchor[4] = relativeTo, relativePoint, x, y
				break
			end
		end
	end
	if ((t ~= nil) == (self.nameThreatInset ~= nil)) then
		return
	end
	if (t) then
		if (not t.reserve) then
			-- Widest percentage, measured once so the name doesn't shift as the number changes
			local current = t.text:GetText()
			t.text:SetText("100%")
			local width = t.text:GetStringWidth()
			t.text:SetText(current)
			if (width > 0) then
				t.reserve = width
			end
		end
		local reserve = 4 + (t.reserve or 24) + 3		-- the percentage's 4px inset (XPerl_ThreatTemplatenameFrame), a gap
		self.nameThreatInset = true
		text:SetPoint("TOPLEFT", anchor[1], anchor[2], max(anchor[3], reserve), anchor[4])
	else
		self.nameThreatInset = nil
		text:SetPoint("TOPLEFT", anchor[1], anchor[2], anchor[3], anchor[4])
	end
end

-- XPerl_Unit_ThreatStatus
function XPerl_Unit_ThreatStatus(self, relative, immediate)
	if (not self.partyid or not self.conf) then
		return
	end

	local mode = self.conf.threatMode or (self.conf.portrait and "portraitFrame" or "nameFrame")
	local t = self.threatFrames and self.threatFrames[mode]
	if (not self.conf.threat) then
		if (t) then
			t:Hide()
		end
		SetNameThreatInset(self, nil)
		return
	end

	if (not t) then
		if (self.threatFrames) then
			for mode,frame in pairs(self.threatFrames) do
				frame:SetScript("OnUpdate", nil)
				frame.current, frame.target = 0, 0
				frame:Hide()
			end
		else
			self.threatFrames = {}
		end
		SetNameThreatInset(self, nil)
		if (self[mode]) then		-- If desired parent frame exists
			t = CreateFrame("Frame", self:GetName().."Threat"..mode, self[mode], "XPerl_ThreatTemplate"..mode)
			t:SetAllPoints()
			self.threatFrames[mode] = t
		end

		self.threat = self.threatFrames[mode]
	end

	if (t) then
		local isTanking, state, scaledPercent, rawPercent, threatValue
		local one, two
		if (UnitAffectingCombat(self.partyid) or (relative and UnitAffectingCombat(relative))) then
			if (relative and UnitCanAttack(relative, self.partyid)) then
				one, two = relative, self.partyid
			else
				if (UnitExists("target") and UnitCanAttack(self.partyid, "target")) then
					one, two = self.partyid, "target"
				elseif (UnitCanAttack("player", self.partyid)) then
					one, two = "player", self.partyid
				elseif (UnitCanAttack(self.partyid, self.partyid.."target")) then
					one, two = self.partyid, self.partyid.."target"
				end
			end

			if (one) then
				-- scaledPercent is 0% - 100%, 100 means you pull agro
				-- rawPercent is before normalization so can go up to 110% or 130% before you pull agro
				isTanking, state, scaledPercent, rawPercent, threatValue = UnitDetailedThreatSituation(one, two)
			end
		end

		-- Restricted (secret) threat can't be compared or drawn, so the gauge hides then
		if (scaledPercent and not issecretvalue(scaledPercent)) then
			if (scaledPercent ~= t.target) then
				t.target = scaledPercent
				if (immediate) then
					t.current = scaledPercent
				end
				t.one = one
				t.two = two
				t:SetScript("OnUpdate", threatOnUpdate)
			end

			t.text:SetFormattedText("%d%%", scaledPercent)
			local r, g, b = smoothColor(1 - scaledPercent / 100)		-- green, turning red as you near pulling aggro
			t.text:SetTextColor(r, g, b)

			SetNameThreatInset(self, mode == "nameFrame" and t or nil)
			t:Show()
			return
		end

		SetNameThreatInset(self, nil)
		t:Hide()
	end
end
