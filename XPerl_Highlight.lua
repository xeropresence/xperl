-- X-Perl UnitFrames
-- Author: Zek <Boodhoof-EU>
-- License: GNU GPL v3, 29 June 2007 (see LICENSE.txt)
--
-- Status highlights on unit frames: aggro and your target, as a border colour; debuffs, as a glow of the same
-- shape and/or a tint of the frame's background in the debuff type's colour; your HoTs, as a blue glow or a timer
-- bar on the health bar, with a burst of sparkles for a new one; and a count of the unit's HoTs. Heal prediction
-- and absorbs on the health bar are the unit frames' own (Units/UnitFrame.lua).
--
-- Unit code tells this module about its frames through XPerl_Highlight:UnitFrameChanged(frame) whenever a
-- frame's unit (frame.partyid) changes or the frame is shown; XPerl_ForEachUnitFrame finds every frame when
-- options change. Visuals go on frame.highlight (the XPerl_HighlightTemplate child).
--
-- 12.x secret values: UnitThreatSituation(unit) for a single unit is not secret, and a secret GUID simply
-- doesn't match your target. Add-on code can't tell auras apart while add-on restrictions are active (every
-- aura index reads as secret, filled or not), so the client draws every aura highlight (see "Aura highlights"
-- below).

local conf
XPerl_RequestConfig(function(new) conf = new end, "$Revision$")

local UnitCanAssist = UnitCanAssist
local UnitExists = UnitExists
local UnitGUID = UnitGUID
local UnitThreatSituation = UnitThreatSituation
local UnitPlayerOrPetInParty = UnitPlayerOrPetInParty
local UnitPlayerOrPetInRaid = UnitPlayerOrPetInRaid
local issecretvalue = issecretvalue

local colours = {
	AGGRO = {r = 0.8, g = 0, b = 0},
	TARGET = {r = 0.7167, g = 0.6833, b = 0.31467},		-- colour * 1.2 == selection colour
}
local SELECTION = {r = 0.86, g = 0.82, b = 0.41}
local borderOrder = {"AGGRO", "TARGET"}		-- both shown as a gradient when both apply
local tooltipOrder = {"AGGRO"}

local xpHigh = CreateFrame("Frame", "XPerl_Highlight")

local frameUnit = {}		-- frame -> unit token it shows
local unitFrames = {}		-- unit token -> {frame = true}
local unitState = {}		-- unit token -> state table (keys AGGRO, TARGET)
local pendingUnits = {}
local pendingRescans = {}	-- unit token -> true: its aura highlights get a full rescan with its next refresh
local pendingAll, pendingThreat, pendingTarget
local targetGUID

---------------------------------------------------------------------------------------------------------------
-- Frame decorations
---------------------------------------------------------------------------------------------------------------

-- Border colour on frame.highlight.tex; without highlights it keeps the plain selection look
local function ShowBorder(frame, st)
	local h = frame.highlight
	local tex = h.tex
	local c1, c2
	if (st) then
		local hc = conf.highlight
		for _, key in ipairs(borderOrder) do
			if (st[key] and hc[key]) then
				if (not c1) then
					c1 = colours[key]
				else
					c2 = colours[key]
					break
				end
			end
		end
	end

	if (c1) then
		local m = h.sel and 1.2 or 1
		if (c2) then
			tex:SetGradient("HORIZONTAL", CreateColor(min(c1.r * m, 1), min(c1.g * m, 1), min(c1.b * m, 1), 1),
							CreateColor(min(c2.r * m, 1), min(c2.g * m, 1), min(c2.b * m, 1), 1))
		else
			tex:SetVertexColor(min(c1.r * m, 1), min(c1.g * m, 1), min(c1.b * m, 1))
		end
		tex:Show()
		tex:SetAlpha(1)
	else
		tex:SetVertexColor(SELECTION.r, SELECTION.g, SELECTION.b)
		if (h.sel and conf and conf.highlightSelection) then
			tex:Show()
			tex:SetAlpha(1)
		else
			tex:Hide()
		end
	end
end

local function RenderUnit(unit)
	local st = unitState[unit]
	local set = unitFrames[unit]
	if (set) then
		for frame in pairs(set) do
			ShowBorder(frame, st)
		end
	end
end

---------------------------------------------------------------------------------------------------------------
-- Aura highlights
---------------------------------------------------------------------------------------------------------------
-- Add-on code can't tell which auras a unit has, so these highlights are custom aura containers the client
-- fills. An aura slot shows its button while the unit has an aura for the slot's filter and hides it otherwise,
-- and drives what is registered on the button (dispel type colour, duration bar, animations). Everything on a
-- button is set up as the container creates it, before the client locks it away from add-on code. Nothing tells
-- add-on code that a highlight is showing, so the glows add to the aggro and target colours instead of taking a
-- side of their gradient. Units get them while they get status highlights (they exist and the player can assist
-- them).
-- Containers follow their unit token's aura events themselves; a token that comes to show another unit (a
-- polled targettarget, a raid slot after a roster change) needs a full rescan. A secret GUID can't be compared,
-- so it always gets one. Rescanning every time would restart the HoT bars' animations at every poll.
-- A unit that lost auras gets a rescan too (events.UNIT_AURA): a container can miss a removal and keep showing
-- the aura (see "Aura rows" in XPerl.lua). That restarts the HoT bars' last seconds pulse and mutes the extra
-- sparkles for a burst's length.
local frameGUIDs = {}		-- frame -> GUID its containers last scanned, nil when unknown

-- UnitChanged(frame, unit): whether frame's containers need a full rescan for unit (nil: none)
local function UnitChanged(frame, unit)
	local guid = unit and UnitGUID(unit)
	if (guid and not issecretvalue(guid)) then
		local changed = guid ~= frameGUIDs[frame]
		frameGUIDs[frame] = guid
		return changed
	end
	frameGUIDs[frame] = nil
	return true
end

-- InitSlotButton(button, parent): the slot's button covers parent, at its frame level, and leaves clicks and
-- tooltips to the unit frame
local function InitSlotButton(button, parent)
	button:SetUsingParentLevel(true)
	button:EnableMouse(false)
	button:SetAllPoints(parent)
end

-- CreateSlotContainer(parent, slot, filter, options): an aura container covering parent, at its frame level,
-- with one aura slot
local function CreateSlotContainer(parent, slot, filter, options)
	local container = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
	container:SetUsingParentLevel(true)
	container:SetAllPoints(parent)
	container:AddAuraSlot(slot, filter, options)
	return container
end

-- PointContainer(container, unit, on, rescan): points container at unit (nil: none)
local function PointContainer(container, unit, on, rescan)
	container:SetUnit(unit or "none")
	container:SetEnabled(on)
	if (rescan) then
		container:UpdateAllAuras()
	end
end

-- Debuff highlight (conf.highlight.DEBUFF)
-- A unit with a Magic, Curse, Disease or Poison debuff (with conf.highlight.curable, only one the player can
-- cure) is highlighted in that debuff type's colour, as conf.highlight.debuffStyle says: "border" is a second
-- copy of the border art (the glow), "background" tints the frame's sections (frame.FlashFrames, whose
-- backdrops the old debuff highlight coloured), "both" does both. The glow and each tint get a container whose
-- slot holds the unit's first such debuff; the client colours the texture on the slot's button by its type.
-- /xperl debuffs shows a preview of it.
-- Every container and button takes its parent's frame level: the glow's sit on frame.highlight, a tint's on its
-- section, so the tint draws with the section and before its children (bars, 3D portrait, icons). The tint is
-- added to what's below it, so the section's own text stays readable. The portrait gets no tint: the 2D
-- portrait is a texture of the portrait frame itself, which the tint would cover.
local DEBUFF_SLOT = "debuff"
local DebuffTypes = {"Magic", "Curse", "Disease", "Poison"}
local DebuffCandidates = {includeDispelTypes = {Magic = true, Curse = true, Disease = true, Poison = true}}
local debuffGlows = {}		-- frame -> aura container drawing its glow, made the first time it's needed
local debuffTints = {}		-- frame -> {aura container drawing a section's tint, ...}, made the first time they're needed
local debuffPreviews = {}	-- frame -> {glow = preview, tints = {preview, ...}}: X-Perl's own copies, for /xperl debuffs
local debuffPreviewType		-- dispel type /xperl debuffs shows, nil when it's off

-- CreateGlow(parent, frame): a copy of frame's border art, on parent
local function CreateGlow(parent, frame)
	local h = frame.highlight
	local glow = parent:CreateTexture(nil, "OVERLAY")
	glow:SetTexture("Interface\\Addons\\XPerl\\images\\XPerl_Highlight")
	glow:SetTexCoord(XPerl_GetHighlightTexCoords(h))
	glow:SetBlendMode("ADD")
	glow:SetAllPoints(h)
	return glow
end

-- CreateTint(parent, inset): the backdrop's own background texture, inset from parent's edges as far as the
-- backdrop's. Added to the default black background, it comes out as the debuff colour on that texture, the
-- old debuff highlight's look; on top of the backdrop's background and below its edge.
local function CreateTint(parent, inset)
	local tint = parent:CreateTexture(nil, "BACKGROUND", nil, 7)
	tint:SetTexture("Interface\\Addons\\XPerl\\Images\\XPerl_FrameBack")
	tint:SetBlendMode("ADD")
	tint:SetPoint("TOPLEFT", inset, -inset)
	tint:SetPoint("BOTTOMRIGHT", -inset, inset)
	return tint
end

-- CreateTints(frame, create): create(section, createTint) for each section of frame that gets a tint, where
-- createTint(parent) makes that section's tint on parent; returns the results
local function CreateTints(frame, create)
	local list = {}
	local inset = frame.edgeInsets or 5		-- as XPerl_ApplyFrameBackdrop
	local function createTint(parent)
		return CreateTint(parent, inset)
	end
	for _, section in ipairs(frame.FlashFrames) do
		if (section ~= frame.portraitFrame) then
			list[#list + 1] = create(section, createTint)
		end
	end
	return list
end

-- InitDebuffButton(button, parent, createTexture): the client colours createTexture(button) by the debuff's type
local function InitDebuffButton(button, parent, createTexture)
	InitSlotButton(button, parent)
	button:AddDispelTypeTexture(createTexture(button), {
		showWhenHarmful = true,
		style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
	})
end

-- CreateDebuffContainer(parent, createTexture): an aura container covering parent, at its frame level, that
-- shows createTexture(button) on its slot's button
local function CreateDebuffContainer(parent, createTexture)
	return CreateSlotContainer(parent, DEBUFF_SLOT, "HARMFUL", {
		candidateFilters = DebuffCandidates,
		initializeFrame = function(button) InitDebuffButton(button, parent, createTexture) end,
	})
end

-- SetDebuffContainer(container, unit, on, filter, rescan): points container at unit (nil: none)
local function SetDebuffContainer(container, unit, on, filter, rescan)
	container:SetAuraSlotFilterString(DEBUFF_SLOT, filter)
	PointContainer(container, unit, on, rescan)
end

-- UpdateDebuffHighlight(frame, unit, rescan): points frame's glow and tints at unit (nil: none). Frames can show
-- before the settings arrive; no highlight exists then.
local function UpdateDebuffHighlight(frame, unit, rescan)
	local hc = conf and conf.highlight
	local on = unit and hc and hc.enable and hc.DEBUFF and true or false
	local glowOn = on and hc.debuffStyle ~= "background"
	local tintOn = on and hc.debuffStyle ~= "border"
	local filter = hc and hc.curable and "HARMFUL|RAID" or "HARMFUL"

	local glow = debuffGlows[frame]
	if (not glow and glowOn) then
		glow = CreateDebuffContainer(frame.highlight, function(button) return CreateGlow(button, frame) end)
		debuffGlows[frame] = glow
	end
	if (glow) then
		SetDebuffContainer(glow, unit, glowOn, filter, rescan)
	end

	local tints = debuffTints[frame]
	if (not tints and tintOn and frame.FlashFrames) then
		tints = CreateTints(frame, CreateDebuffContainer)
		debuffTints[frame] = tints
	end
	if (tints) then
		for _, container in ipairs(tints) do
			SetDebuffContainer(container, unit, tintOn, filter, rescan)
		end
	end
end

-- CreatePreview(parent, createTexture): a frame covering parent, at its frame level, showing createTexture(frame)
local function CreatePreview(parent, createTexture)
	local preview = CreateFrame("Frame", nil, parent)
	preview:SetUsingParentLevel(true)
	preview:SetAllPoints(parent)
	preview.texture = createTexture(preview)
	return preview
end

-- ShowPreview(preview, colour): shows preview in colour, or hides it without one
local function ShowPreview(preview, colour)
	if (colour) then
		preview.texture:SetVertexColor(colour:GetRGBA())
		preview:Show()
	else
		preview:Hide()
	end
end

-- ShowDebuffPreview(frame)
-- X-Perl's own copies of the glow and tints, in the colour the client gives debuffPreviewType, on every frame
-- with status highlights whatever its unit
local function ShowDebuffPreview(frame)
	local hc = conf.highlight
	local colour = debuffPreviewType and frame.active and hc.enable and hc.DEBUFF and AuraUtil.GetAuraBorderColor(debuffPreviewType)
	local glowColour = hc.debuffStyle ~= "background" and colour or nil
	local tintColour = hc.debuffStyle ~= "border" and colour or nil
	local preview = debuffPreviews[frame]
	if (not preview) then
		if (not colour) then
			return
		end
		preview = {}
		debuffPreviews[frame] = preview
	end

	if (glowColour and not preview.glow) then
		preview.glow = CreatePreview(frame.highlight, function(parent) return CreateGlow(parent, frame) end)
	end
	if (preview.glow) then
		ShowPreview(preview.glow, glowColour)
	end

	if (tintColour and not preview.tints and frame.FlashFrames) then
		preview.tints = CreateTints(frame, CreatePreview)
	end
	if (preview.tints) then
		for _, tint in ipairs(preview.tints) do
			ShowPreview(tint, tintColour)
		end
	end
end

local function ShowDebuffPreviews()
	XPerl_ForEachUnitFrame(function(frame)
		if (frame.highlight) then
			ShowDebuffPreview(frame)
		end
	end)
end

-- HoT highlight (conf.highlight.HOT)
-- Your HoTs are your helpful auras whose spell is in HOT_SPELLS. The containers match spell IDs themselves
-- (candidate filters), in combat too: the client allows that for helpful auras on units the player can assist.
-- Aura filter strings can't single out HoTs (RAID_IN_COMBAT lets most buffs through), so the list decides.
-- A unit with one gets a timer bar along the top of its health bar with conf.highlight.sparkles (frames
-- without a health bar keep the border), otherwise a blue copy of the border art. The slot holds the HoT with
-- the most time left, so the bar times it, over that HoT's own length: the client sets the bar's range, so it
-- can't keep the longest length seen as the old bar did. The client runs the bar and plays the button's
-- animations: the bar's sparkles turn and flicker while it shows.
local HOT_SLOT = "hot"
local MY_HOTS = "HELPFUL|PLAYER"
local ALL_HOTS = "HELPFUL"
-- Heal over time auras by spell ID. Old X-Perl knew HoTs by name; containers match IDs, so this is every aura
-- with a healer's HoT's name that heals periodically in the client's spell data (SpellEffect's periodic heal
-- aura, joined with SpellName): every rank and talent version, and the NPC spells of the same name. Shields,
-- Atonement, Prayer of Mending and Echo aren't periodic heals. WoW: Forever has its own spells, with ranks.
local function SpellSet(ids)
	local set = {}
	for _, id in ipairs(ids) do
		set[id] = true
	end
	return set
end
local HOT_SPELLS = SpellSet(XPerlAPI.isForever and {
	-- Rejuvenation
	774, 1058, 1430, 2090, 2091, 3627, 8070, 8910, 9839, 9840, 9841, 12160, 15981, 20664, 20701, 25299, 27532,
	417057, 417058, 417059, 417060, 417061, 417062, 417063, 417064, 417065, 417066, 417068, 1236307, 1280564,
	1308568, 1310499, 1310502, 1317516,
	-- Regrowth
	8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858, 16561, 20665, 22373, 22695, 27637, 436937, 436938,
	436939, 436940, 436942, 436943, 436944, 436945, 436946,
	-- Lifebloom
	408124,
	-- Wild Growth
	408120, 1238214, 1238215,
	-- Tranquility
	740, 8918, 9862, 9863, 21791, 25817, 1253568, 1280634, 1324542,
	-- Renew
	139, 6074, 6075, 6076, 6077, 6078, 8362, 10927, 10928, 10929, 11640, 22168, 23895, 25058, 25315, 27606,
	425268, 425269, 425270, 425271, 425272, 425273, 425274, 425275, 425276, 425277, 438341, 1232734, 1236151,
	1289450,
	-- Riptide
	408521, 1239242, 1239243,
	-- Earthliving
	415292,
	-- Rapid Regeneration
	401460,
	-- Mass Regeneration
	412510,
} or {
	-- Rejuvenation
	774, 8070, 12160, 15981, 20664, 20701, 27532, 31782, 32131, 38657, 42544, 53607, 62804, 65735, 66065,
	69898, 70691, 80304, 84472, 96679, 97425, 98098, 102048, 165752, 172819, 182854, 224526, 262162, 264118,
	279716, 419204, 452112,
	-- Rejuvenation (Germination)
	155777, 419205,
	-- Regrowth
	8936, 16561, 20665, 22373, 27637, 39000, 39125, 66067, 69882, 72932, 84158, 97426, 98099, 102047, 165753,
	173791, 176218, 224527, 283745, 292627, 292734, 311571, 338857, 419287, 452113, 468923, 1236647,
	-- Lifebloom
	33763, 43421, 52551, 53608, 57762, 59990, 66093, 186371, 188550, 290754, 419207,
	-- Wild Growth
	48438, 168247, 173170, 182874, 419344,
	-- Cenarion Ward
	102352,
	-- Spring Blossoms
	207386,
	-- Grove Tending
	279793, 383193,
	-- Tranquility
	21791, 25817, 34550, 38659, 51972, 63241, 63554, 66086, 1236573, 1269491,
	-- Adaptive Swarm
	325748, 391891,
	-- Renewing Bloom
	364686,
	-- Symbiotic Blooms
	439530,
	-- Renew
	139, 11640, 22168, 25058, 27606, 31325, 34423, 36679, 37260, 37978, 38210, 41456, 44174, 46563, 47079,
	56332, 57777, 60004, 61967, 62333, 62441, 66537, 71932, 84824, 93094, 165737, 172717, 192149, 224528,
	240164, 258615, 266967, 273769, 290108, 294342, 314657, 413928, 430529, 451522,
	-- Echo of Light
	77489,
	-- Riptide
	61295, 66053, 75367, 90399, 90914, 130824, 241892, 254419, 258787, 460436,
	-- Earthliving Weapon
	382024,
	-- Renewing Mist
	119611, 127735, 144080, 448430, 1238851,
	-- Enveloping Mist
	124682, 209193, 212414, 227345, 317602, 344008,
	-- Soothing Mist
	115175, 172826, 198533, 209525, 248887, 328283, 1260617,
	-- Enveloping Breath
	325209, 358560,
	-- Aspect of Harmony
	450769,
	-- Reversion
	366155, 367364,
	-- Dream Breath
	355941, 376788, 400943, 423808,
	-- Dream Flight
	363502,
	-- Renewing Breath
	381923,
	-- Eternal Flame
	156322, 461432,
	-- Dawnlight
	431381,
	-- Sun Sear
	431415,
	-- Gift of the Naaru
	28880, 59542, 59543, 59544, 59545, 59547, 59548, 121093, 370626, 416250,
})
local HOT_FILTERS = {includeSpellIDs = HOT_SPELLS}
local HOT_COLOUR = {r = 0.2, g = 0.4, b = 0.8}
local hotGlows = {}		-- frame -> aura container drawing its HoT border, made the first time it's needed
local hotBars = {}		-- frame -> aura container drawing its HoT timer bar, made the first time it's needed
local hotBursts = {}		-- frame -> its new HoT sparkles (see CreateHotBurst), made the first time they're needed

local function HealthBar(frame)
	return frame.healthBar or (frame.statsFrame and frame.statsFrame.healthBar)
end

-- Last seconds
-- The old bar's sparkles and the old border pulsed for the HoT's last LAST_SECONDS seconds; here the whole bar
-- does, as its two small sparkles alone are easy to miss. Add-on code can't read the time left and no animation
-- hook runs on it, but the button's duration text is formatted from it, and
-- text has a width. The "switch" is an invisible duration text that is a space with more time left than that
-- and a long row of letters with less, so its right edge jumps far to the right for the last seconds. Two
-- clipping windows hang off that edge: the steady one covers the highlight until the jump takes it away, the
-- last seconds' one sits left of the highlight until the jump brings it over. Each holds a copy of the
-- visuals, anchored to the highlight and not to its window, so only the copy whose window is over it shows;
-- the last seconds' window pulses all the time.
-- The windows are SWITCH_WIDTH wide and overlap the switch's right edge by SWITCH_PAD, which leaves the row of
-- letters a wide range it may measure: more than the highlight's width and the pad, less than the window's
-- width. Highlights are under 400 wide.
local LAST_SECONDS = 5
local SWITCH_TEXT = string.rep("W", 64)
local SWITCH_PAD = 32
local SWITCH_WIDTH, SWITCH_HEIGHT = 1200, 400

local lastSecondsFormatter = C_StringUtil.CreateNumericRuleFormatter()
lastSecondsFormatter:SetBreakpoints({
	{threshold = 0, format = SWITCH_TEXT},
	{threshold = LAST_SECONDS, format = " "},
})

-- CreateLastSeconds(button, region): the switch at region's left edge and its two windows, centred on region's
-- height; returns the steady window and the last seconds' one
local function CreateLastSeconds(button, region)
	local holder = CreateFrame("Frame", nil, button)
	holder:SetAllPoints(button)
	holder:SetAlpha(0)
	local switch = holder:CreateFontString(nil, "ARTWORK")
	switch:SetFont("Fonts\\FRIZQT__.TTF", 12, "")
	switch:SetPoint("LEFT", region, "LEFT")
	button:SetDurationText(switch, {textFormatter = lastSecondsFormatter})

	local function CreateWindow(point)
		local window = CreateFrame("Frame", nil, button)
		window:SetClipsChildren(true)
		window:SetSize(SWITCH_WIDTH, SWITCH_HEIGHT)
		window:SetPoint(point, switch, "RIGHT", -SWITCH_PAD, 0)
		return window
	end
	return CreateWindow("LEFT"), CreateWindow("RIGHT")
end

-- AddPulse(button, region, low, duration): region's alpha goes down to low and back, duration each way, while
-- the button shows
local function AddPulse(button, region, low, duration)
	local pulse = region:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local alpha = pulse:CreateAnimation("Alpha")
	alpha:SetFromAlpha(1)
	alpha:SetToAlpha(low)
	alpha:SetDuration(duration)
	button:AddAuraShownAnimation(pulse)
end

-- AddFade(group, order, from, to, delay): half a second of alpha from from to to, delay into group's step order
local function AddFade(group, order, from, to, delay)
	local alpha = group:CreateAnimation("Alpha")
	alpha:SetOrder(order)
	alpha:SetFromAlpha(from)
	alpha:SetToAlpha(to)
	alpha:SetDuration(0.5)
	alpha:SetStartDelay(delay)
end

-- Spells\SparkleBlue, by file ID: the client only finds Interface\ files by path
local SPARKLE_TEXTURE = 166928

-- AddSparkle(button, parent, delay): a sparkle on parent that turns and flickers while the button shows. The old
-- sparkles dimmed to half at random, either dipping and coming back or dimming and snapping back; add-on code
-- can't drive that on a button's texture, so each sparkle repeats one of each, delay apart from the others.
local function AddSparkle(button, parent, delay)
	local sparkle = parent:CreateTexture(nil, "OVERLAY")
	sparkle:SetTexture(SPARKLE_TEXTURE)
	sparkle:SetBlendMode("ADD")
	sparkle:SetSize(12, 12)

	local turn = sparkle:CreateAnimationGroup()
	turn:SetLooping("REPEAT")
	local rotation = turn:CreateAnimation("Rotation")
	rotation:SetDegrees(-360)
	rotation:SetDuration(2 * math.pi)		-- a radian a second, as before
	button:AddAuraShownAnimation(turn)

	local flicker = sparkle:CreateAnimationGroup()
	flicker:SetLooping("REPEAT")
	AddFade(flicker, 1, 1, 0.5, delay)
	AddFade(flicker, 2, 0.5, 1, 0)
	AddFade(flicker, 3, 1, 0.5, 0.3)
	button:AddAuraShownAnimation(flicker)
	return sparkle
end

-- InitHotGlow(button, frame): the blue border, flashing for the last seconds as fast as the old one
local function InitHotGlow(button, frame)
	InitSlotButton(button, frame.highlight)
	local steady, last = CreateLastSeconds(button, button)
	for _, window in ipairs({steady, last}) do
		window:SetUsingParentLevel(true)
		local glow = CreateGlow(window, frame)
		glow:SetVertexColor(HOT_COLOUR.r, HOT_COLOUR.g, HOT_COLOUR.b)
	end
	AddPulse(button, last, 0.2, 0.8)
end

local HOT_BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

-- InitHotBar(button, healthBar): the timer bar along the top of the health bar, with a sparkle at the end of its
-- fill and one at its start. The status bar itself is invisible: its fill only gives the bar's extent, and each
-- window draws the bar over it, so the bar and its sparkles pulse together for the last seconds.
local function InitHotBar(button, healthBar)
	InitSlotButton(button, healthBar)
	local bar = CreateFrame("StatusBar", nil, button)
	bar:SetPoint("TOPLEFT")
	bar:SetPoint("BOTTOMRIGHT", button, "TOPRIGHT", 0, -4)
	bar:SetStatusBarTexture(HOT_BAR_TEXTURE)
	bar:SetStatusBarColor(1, 1, 0, 0)
	local fill = bar:GetStatusBarTexture()
	fill:SetHorizTile(false)
	fill:SetVertTile(false)
	button:SetDurationBar(bar, {direction = Enum.StatusBarTimerDirection.RemainingTime})

	local steady, last = CreateLastSeconds(button, bar)
	for _, window in ipairs({steady, last}) do
		window:SetFrameLevel(bar:GetFrameLevel() + 1)
		local drawn = window:CreateTexture(nil, "ARTWORK")
		drawn:SetTexture(HOT_BAR_TEXTURE)
		drawn:SetVertexColor(1, 1, 0)
		drawn:SetAllPoints(fill)
		AddSparkle(button, window, 0):SetPoint("CENTER", fill, "RIGHT")
		AddSparkle(button, window, 0.6):SetPoint("CENTER", bar, "LEFT")
	end
	AddPulse(button, last, 0.3, 0.35)
end

-- CreateHotContainer(parent, initButton): an aura container covering parent whose slot holds your HoT with the
-- most time left
local function CreateHotContainer(parent, initButton)
	return CreateSlotContainer(parent, HOT_SLOT, MY_HOTS, {
		sortMethod = AuraContainerSortMethod.ExpirationOnly,
		sortDirection = AuraContainerSortDirection.Reverse,
		candidateFilters = HOT_FILTERS,
		initializeFrame = initButton,
	})
end

-- UpdateHotHighlight(frame, unit, rescan): points frame's HoT border or bar at unit (nil: none)
local function UpdateHotHighlight(frame, unit, rescan)
	local hc = conf and conf.highlight
	local on = unit and hc and hc.enable and hc.HOT and true or false
	local healthBar = HealthBar(frame)
	local barOn = on and hc.sparkles and healthBar and true or false
	local glowOn = on and not barOn

	local glow = hotGlows[frame]
	if (not glow and glowOn) then
		glow = CreateHotContainer(frame.highlight, function(button) InitHotGlow(button, frame) end)
		hotGlows[frame] = glow
	end
	if (glow) then
		PointContainer(glow, unit, glowOn, rescan)
	end

	local bar = hotBars[frame]
	if (not bar and barOn) then
		bar = CreateHotContainer(healthBar, function(button) InitHotBar(button, healthBar) end)
		hotBars[frame] = bar
	end
	if (bar) then
		PointContainer(bar, unit, barOn, rescan)
	end
end

-- Extra sparkles (conf.highlight.extraSparkles)
-- A burst of sparkles rises off the health bar when you put a new HoT on the unit: three every tenth of a
-- second across the bar's lower half, each fading in fast, drifting up and fading out over a second. The old
-- ones came with every tick of your HoT, which nothing tells add-on code now. An aura group gives each of your
-- HoTs a button of its own, and a button plays its aura assigned animation when a HoT gets it; a refreshed HoT
-- keeps its button. The buttons draw nothing but their sparkles, which are placed on the health bar when the
-- button is made.
-- A container that reads a unit's auras afresh assigns every HoT the unit already has, so its holder goes
-- transparent for a burst's length whenever that happens.
local BURST_GROUP = "burst"
local BURST_WAVES, BURST_WAVE_TIME = 3, 0.1
local BURST_FADE_IN, BURST_FADE_OUT = 1 / 6, 1
local BURST_COLOUR = {r = 1, g = 1, b = 0.5}
local BURST_TIME = (BURST_WAVES - 1) * BURST_WAVE_TIME + BURST_FADE_IN + BURST_FADE_OUT

-- AddBurstSpark(button, burst, healthBar, x, y, delay): a sparkle that appears x, y from healthBar's bottom left
-- delay into burst, and rises its own size a second
local function AddBurstSpark(button, burst, healthBar, x, y, delay)
	local size = 8 + math.random(6)
	local life = BURST_FADE_IN + BURST_FADE_OUT
	local spark = button:CreateTexture(nil, "OVERLAY")
	spark:SetTexture(SPARKLE_TEXTURE)
	spark:SetBlendMode("ADD")
	spark:SetVertexColor(BURST_COLOUR.r, BURST_COLOUR.g, BURST_COLOUR.b)
	spark:SetAlpha(0)
	spark:SetSize(size, size)
	spark:SetPoint("CENTER", healthBar, "BOTTOMLEFT", x, y)

	local fadeIn = burst:CreateAnimation("Alpha")
	fadeIn:SetTarget(spark)
	fadeIn:SetFromAlpha(0)
	fadeIn:SetToAlpha(1)
	fadeIn:SetDuration(BURST_FADE_IN)
	fadeIn:SetStartDelay(delay)
	local fadeOut = burst:CreateAnimation("Alpha")
	fadeOut:SetTarget(spark)
	fadeOut:SetFromAlpha(1)
	fadeOut:SetToAlpha(0)
	fadeOut:SetDuration(BURST_FADE_OUT)
	fadeOut:SetStartDelay(delay + BURST_FADE_IN)
	local rise = burst:CreateAnimation("Translation")
	rise:SetTarget(spark)
	rise:SetOffset(0, size * life)
	rise:SetDuration(life)
	rise:SetStartDelay(delay)
	local rotation = burst:CreateAnimation("Rotation")
	rotation:SetTarget(spark)
	rotation:SetRadians(-life)
	rotation:SetDuration(life)
	rotation:SetStartDelay(delay)
end

-- InitBurstButton(button, healthBar): the button's burst, a sparkle in each third of healthBar's width per wave
local function InitBurstButton(button, healthBar)
	button:EnableMouse(false)
	local width, height = healthBar:GetSize()
	local burst = button:CreateAnimationGroup()
	for wave = 0, BURST_WAVES - 1 do
		for third = 0, 2 do
			local x = (third + math.random()) * width / 3
			AddBurstSpark(button, burst, healthBar, x, math.random() * height / 2, wave * BURST_WAVE_TIME)
		end
	end
	button:AddAuraAssignedAnimation(burst)
end

-- CreateHotBurst(healthBar): {container = the aura container with a button per HoT of yours, mute = the
-- animation that keeps its holder transparent for a burst's length}
local function CreateHotBurst(healthBar)
	local holder = CreateFrame("Frame", nil, healthBar)
	holder:SetAllPoints(healthBar)
	local mute = holder:CreateAnimationGroup()
	local alpha = mute:CreateAnimation("Alpha")
	alpha:SetFromAlpha(0)
	alpha:SetToAlpha(0)
	alpha:SetDuration(BURST_TIME + 0.25)		-- the container may assign a frame or two after it's told to

	local container = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
	container:SetPoint("TOPLEFT")
	container:AddAuraGroup(BURST_GROUP, MY_HOTS, {
		candidateFilters = HOT_FILTERS,
		initializeFrame = function(button) InitBurstButton(button, healthBar) end,
		layout = {elementWidth = 1, elementHeight = 1},
	})
	return {container = container, mute = mute}
end

-- UpdateHotBurst(frame, unit, rescan): points frame's new HoT sparkles at unit (nil: none). The container reads
-- the unit's auras afresh on a rescan and when its unit token changes (switching it on changes it from none).
local function UpdateHotBurst(frame, unit, rescan)
	local hc = conf and conf.highlight
	local healthBar = HealthBar(frame)
	local on = unit and hc and hc.enable and hc.HOT and hc.extraSparkles and healthBar and true or false
	local burst = hotBursts[frame]
	if (not burst and on) then
		burst = CreateHotBurst(healthBar)
		hotBursts[frame] = burst
	end
	if (burst) then
		local shown = on and unit or nil
		if (shown and (rescan or shown ~= burst.unit)) then
			burst.mute:Stop()
			burst.mute:Play()
		end
		burst.unit = shown
		PointContainer(burst.container, unit, on, rescan)
	end
end

-- HoT count (conf.highlight.HOTCOUNT)
-- How many HoTs (auras in HOT_SPELLS) the unit has from anyone, up to HOT_COUNT_MAX: green when one of
-- them is yours, red otherwise. Add-on code can't count auras, so the client's layout does:
--   * The "all" container lays out a COUNT_WIDTH wide button per HoT and sizes itself to them, so with n HoTs
--     it is n digits wide (1 x 1 when empty, the layout's floor). Its right edge is the left edge of a clipping
--     window one digit in size.
--   * Two strips of the digits 1 to HOT_COUNT_MAX, red and green, start one digit (and a pixel, for the empty
--     container's width) right of that container's left edge: each HoT moves them a digit to the left, so the
--     window shows digit n, and none without HoTs.
--   * The "mine" container, at the same top left, lays out one COUNT_HEIGHT tall button for your HoT. The strips
--     hang from its bottom: your HoT moves the red strip down out of the window and the green one into it.
-- What stays in the window of an empty container (a pixel) is the blank margin of a digit's cell. The buttons
-- draw nothing. Frames anchored to a container that has an aura group must carry the
-- UntrustedLayoutScriptExecution aspect, hence the strips' template.
local COUNT_GROUP = "hots"
local HOT_COUNT_MAX = 9
local COUNT_WIDTH, COUNT_HEIGHT = 16, 20		-- a digit's cell
local COUNT_MINE = {r = 0, g = 1, b = 0}
local COUNT_OTHERS = {r = 0.8, g = 0, b = 0}
local hotCounts = {}		-- frame -> {all = container, mine = container}, made the first time it's needed

local function InitCountButton(button)
	button:EnableMouse(false)
end

-- CreateCountContainer(parent, filter, maxCount, width): an aura container that lays out a width x COUNT_HEIGHT
-- button for each of up to maxCount auras for filter, in a row from its top left
local function CreateCountContainer(parent, filter, maxCount, width)
	local container = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
	container:SetUsingParentLevel(true)
	container:AddAuraGroup(COUNT_GROUP, filter, {
		maxFrameCount = maxCount,
		candidateFilters = HOT_FILTERS,
		initializeFrame = InitCountButton,
		layout = {elementWidth = width, elementHeight = COUNT_HEIGHT},
	})
	return container
end

-- CreateCountStrip(window, mine, y, colour, small): the digits 1 to HOT_COUNT_MAX in colour, a cell each in a row,
-- from one digit and a pixel right of mine's left edge and y above its bottom
local function CreateCountStrip(window, mine, y, colour, small)
	local strip = CreateFrame("Frame", nil, window, "DisableUntrustedLayoutScriptsTemplate")
	strip:SetSize(HOT_COUNT_MAX * COUNT_WIDTH, COUNT_HEIGHT)
	strip:SetPoint("TOPLEFT", mine, "BOTTOMLEFT", COUNT_WIDTH + 1, y)
	for i = 1, HOT_COUNT_MAX do
		local digit = strip:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
		if (small) then
			digit:SetTextHeight(15)
		end
		digit:SetSize(COUNT_WIDTH, COUNT_HEIGHT)
		digit:SetPoint("TOPLEFT", (i - 1) * COUNT_WIDTH, 0)
		digit:SetJustifyH("LEFT")
		digit:SetTextColor(colour.r, colour.g, colour.b)
		digit:SetText(i)
	end
end

-- CreateHotCount(frame): the count's window, where the old count's text was, with its containers and strips.
-- Raid-sized frames get smaller digits.
local function CreateHotCount(frame)
	local small = frame:GetHeight() < 45
	local window = CreateFrame("Frame", nil, frame.highlight)
	window:SetSize(COUNT_WIDTH, COUNT_HEIGHT)
	window:SetClipsChildren(true)
	if (frame.statsFrame) then
		window:SetPoint("TOPLEFT", frame.statsFrame, "TOPLEFT", small and 3 or 5, small and -3 or -8)
	elseif (small) then
		window:SetPoint("TOPLEFT", 3, -3)
	else
		window:SetPoint("CENTER")
	end

	local all = CreateCountContainer(window, ALL_HOTS, HOT_COUNT_MAX, COUNT_WIDTH)
	all:SetPoint("TOPRIGHT", window, "TOPLEFT")
	local mine = CreateCountContainer(window, MY_HOTS, 1, 1)
	mine:SetPoint("TOPLEFT", all)
	-- The red strip's top is the window's while mine is empty (1 high), the green one's while it has your HoT
	CreateCountStrip(window, mine, 1, COUNT_OTHERS, small)
	CreateCountStrip(window, mine, COUNT_HEIGHT, COUNT_MINE, small)
	return {all = all, mine = mine}
end

-- UpdateHotCount(frame, unit, rescan): points frame's HoT count at unit (nil: none). A disabled container drops
-- its buttons and shrinks to 1 x 1, so the window empties.
local function UpdateHotCount(frame, unit, rescan)
	local hc = conf and conf.highlight
	local on = unit and hc and hc.enable and hc.HOTCOUNT and true or false
	local count = hotCounts[frame]
	if (not count and on) then
		count = CreateHotCount(frame)
		hotCounts[frame] = count
	end
	if (count) then
		PointContainer(count.all, unit, on, rescan)
		PointContainer(count.mine, unit, on, rescan)
	end
end

-- UpdateAuraHighlights(frame, unit, rescan): points frame's aura highlights at unit (nil: none); rescan forces a
-- full rescan
local function UpdateAuraHighlights(frame, unit, rescan)
	rescan = UnitChanged(frame, unit) or rescan
	UpdateDebuffHighlight(frame, unit, rescan)
	UpdateHotHighlight(frame, unit, rescan)
	UpdateHotBurst(frame, unit, rescan)
	UpdateHotCount(frame, unit, rescan)
end

---------------------------------------------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------------------------------------------

local function ScanThreat(unit, st)
	local status = UnitThreatSituation(unit)
	st.AGGRO = not issecretvalue(status) and status and status >= 2 or nil
end

local function UpdateTargetGUID()
	targetGUID = nil
	if (UnitExists("target") and (UnitPlayerOrPetInParty("target") or UnitPlayerOrPetInRaid("target"))) then
		local guid = UnitGUID("target")
		if (not issecretvalue(guid)) then
			targetGUID = guid
		end
	end
end

-- Your target, on frames other than the target frame itself
local function ScanTarget(unit, st)
	st.TARGET = nil
	if (targetGUID and unit ~= "target") then
		local guid = UnitGUID(unit)
		if (not issecretvalue(guid) and guid == targetGUID) then
			st.TARGET = true
		end
	end
end

-- RefreshUnit: rebuild unit's whole state and redraw its frames. Only units you can assist get status
-- highlights (a hostile target or target-of-target shows none).
local function RefreshUnit(unit)
	local rescan = pendingRescans[unit]
	pendingRescans[unit] = nil
	if (not UnitExists(unit) or not UnitCanAssist("player", unit)) then
		unitState[unit] = nil
	else
		local st = unitState[unit]
		if (not st) then
			st = {}
			unitState[unit] = st
		end
		ScanThreat(unit, st)
		ScanTarget(unit, st)
	end
	RenderUnit(unit)

	local set = unitFrames[unit]
	if (set) then
		local auraUnit = unitState[unit] and unit
		for frame in pairs(set) do
			UpdateAuraHighlights(frame, auraUnit, rescan)
		end
	end
end

-- Units without events of their own (targettarget, party1target, ...) are polled
local function IsPolled(unit)
	return unit ~= "target" and strfind(unit, "target$") ~= nil
end

---------------------------------------------------------------------------------------------------------------
-- Update loop
---------------------------------------------------------------------------------------------------------------
local PROCESS_INTERVAL, POLL_INTERVAL = 0.1, 0.5
local sinceProcess, sincePoll = 0, 0

local function Process()
	if (pendingAll) then
		pendingAll, pendingThreat, pendingTarget = nil, nil, nil
		wipe(pendingUnits)
		for unit in pairs(unitFrames) do
			RefreshUnit(unit)
		end
		return
	end

	for unit in pairs(pendingUnits) do
		pendingUnits[unit] = nil
		if (unitFrames[unit]) then
			RefreshUnit(unit)
		end
	end

	if (pendingThreat or pendingTarget) then
		local threat, target = pendingThreat, pendingTarget
		pendingThreat, pendingTarget = nil, nil
		for unit, st in pairs(unitState) do
			local aggro, isTarget = st.AGGRO, st.TARGET
			if (threat) then
				ScanThreat(unit, st)
			end
			if (target) then
				ScanTarget(unit, st)
			end
			if (st.AGGRO ~= aggro or st.TARGET ~= isTarget) then
				RenderUnit(unit)
			end
		end
	end
end

-- Poll: units without events
local function Poll()
	for unit in pairs(unitFrames) do
		if (IsPolled(unit)) then
			RefreshUnit(unit)
		end
	end
end

local function OnUpdate(self, elapsed)
	sinceProcess = sinceProcess + elapsed
	if (sinceProcess >= PROCESS_INTERVAL) then
		sinceProcess = 0
		Process()
	end

	sincePoll = sincePoll + elapsed
	if (sincePoll >= POLL_INTERVAL) then
		sincePoll = 0
		Poll()
	end
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------
local events = {}

-- UNIT_THREAT_SITUATION_UPDATE fires once per unit (not for every token showing it)
function events.UNIT_THREAT_SITUATION_UPDATE()
	pendingThreat = true
end

-- An update that removes auras has the unit's aura highlights rescanned (see "Aura highlights"). In combat the
-- removal list is secret, but whether the update has one is not.
function events.UNIT_AURA(unit, info)
	if (unitState[unit] and unitFrames[unit]) then
		local removed = info and info.removedAuraInstanceIDs
		if (issecretvalue(removed) or removed ~= nil) then
			pendingUnits[unit] = true
			pendingRescans[unit] = true
		end
	end
end

function events.PLAYER_TARGET_CHANGED()
	UpdateTargetGUID()
	pendingTarget = true
	-- The target frame keeps its unit token while the unit behind it changes
	for unit in pairs(unitFrames) do
		if (strfind(unit, "^target")) then
			pendingUnits[unit] = true
		end
	end
end

function events.PLAYER_FOCUS_CHANGED()
	for unit in pairs(unitFrames) do
		if (strfind(unit, "^focus")) then
			pendingUnits[unit] = true
		end
	end
end

-- Roster, pets, zoning, and every change of the add-on restrictions that make data secret
local function RefreshAll()
	pendingAll = true
end
events.GROUP_ROSTER_UPDATE = RefreshAll
events.UNIT_PET = RefreshAll
events.PLAYER_ENTERING_WORLD = RefreshAll
events.PLAYER_REGEN_DISABLED = RefreshAll
events.PLAYER_REGEN_ENABLED = RefreshAll
events.ADDON_RESTRICTION_STATE_CHANGED = RefreshAll

xpHigh:SetScript("OnEvent", function(self, event, ...)
	events[event](...)
end)

local function SetEvents(on)
	for event in pairs(events) do
		if (not on) then
			xpHigh:UnregisterEvent(event)
		elseif (not C_EventUtils or C_EventUtils.IsEventValid(event)) then
			xpHigh:RegisterEvent(event)
		end
	end
end

---------------------------------------------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------------------------------------------

-- XPerl_Highlight:UnitFrameChanged(frame)
-- Unit code calls this whenever frame.partyid changes, the frame is shown, or its selection changes
function xpHigh:UnitFrameChanged(frame)
	if (not frame.highlight) then
		return
	end

	local unit = frame.active and frame.partyid or nil		-- frames of disabled types are not tracked
	local old = frameUnit[frame]
	if (old ~= unit) then
		if (old) then
			local set = unitFrames[old]
			set[frame] = nil
			if (not next(set)) then
				unitFrames[old] = nil
				unitState[old] = nil
			end
		end
		frameUnit[frame] = unit
		if (unit) then
			local set = unitFrames[unit]
			if (not set) then
				set = {}
				unitFrames[unit] = set
			end
			set[frame] = true
		end
	end

	if (conf and conf.highlight.enable and unit) then
		RefreshUnit(unit)
	else
		ShowBorder(frame, nil)
		UpdateAuraHighlights(frame, nil)
	end
end

-- XPerl_Highlight:TooltipInfo(unit)
-- Adds the unit's active status highlights to GameTooltip
function xpHigh:TooltipInfo(unit)
	local st = unit and conf and conf.highlight.enable and not issecretvalue(unit) and unitState[unit]
	if (not st) then
		return
	end

	local str
	for _, key in ipairs(tooltipOrder) do
		local desc = XPERL_LOC_STATUSTIPLIST[key]
		if (st[key] and conf.highlight[key] and desc) then
			local c = colours[key]
			local entry = format("|cFF%02X%02X%02X%s|r", 255 * c.r, 255 * c.g, 255 * c.b, desc)
			str = str and (str..", "..entry) or (XPERL_LOC_STATUSTIP..entry)
		end
	end

	if (str) then
		GameTooltip:AddLine(str)
		GameTooltip:Show()
	end
end

-- DebuffTypeName(dispelType): the type's name in its colour
local function DebuffTypeName(dispelType)
	return AuraUtil.GetAuraBorderColor(dispelType):WrapTextInColorCode(dispelType)
end

-- XPerl_DebuffHighlightPreview(which)
-- /xperl debuffs: the debuff highlight's four colours in turn, two seconds each; with a type ("magic", ...) that one
-- alone. Run again without a type to stop.
local previewTicker
function XPerl_DebuffHighlightPreview(which)
	if (not (conf.highlight.enable and conf.highlight.DEBUFF)) then
		XPerl_Notice(XPERL_DEBUFFS_PREVIEW_OFF)
		return
	end
	local fixed
	if (which) then
		for _, dispelType in ipairs(DebuffTypes) do
			if (strlower(dispelType) == which) then
				fixed = dispelType
			end
		end
		if (not fixed) then
			XPerl_Notice(XPERL_DEBUFFS_PREVIEW_USAGE)
			return
		end
	end

	if (previewTicker) then
		previewTicker:Cancel()
		previewTicker = nil
	end
	if (fixed) then
		debuffPreviewType = fixed
		XPerl_Notice(XPERL_DEBUFFS_PREVIEW_ONE, DebuffTypeName(fixed))
	elseif (debuffPreviewType) then
		debuffPreviewType = nil
		XPerl_Notice(XPERL_DEBUFFS_PREVIEW_STOPPED)
	else
		local names = {}
		for i, dispelType in ipairs(DebuffTypes) do
			names[i] = DebuffTypeName(dispelType)
		end
		local index = 1
		debuffPreviewType = DebuffTypes[index]
		previewTicker = C_Timer.NewTicker(2, function()
			index = index % #DebuffTypes + 1
			debuffPreviewType = DebuffTypes[index]
			ShowDebuffPreviews()
		end)
		XPerl_Notice(XPERL_DEBUFFS_PREVIEW_CYCLE, table.concat(names, ", "))
	end
	ShowDebuffPreviews()
end

-- OptionChange: (re)apply XPerlDB.highlight
local function OptionChange()
	local enabled = conf.highlight.enable

	wipe(unitState)
	wipe(pendingUnits)
	wipe(pendingRescans)
	pendingAll, pendingThreat, pendingTarget = nil, nil, nil

	SetEvents(enabled)
	if (enabled) then
		UpdateTargetGUID()
		xpHigh:SetScript("OnUpdate", OnUpdate)
	else
		xpHigh:SetScript("OnUpdate", nil)
	end

	local done = {}
	XPerl_ForEachUnitFrame(function(frame)
		done[frame] = true
		xpHigh:UnitFrameChanged(frame)
	end)
	for frame in pairs(frameUnit) do
		if (not done[frame]) then
			xpHigh:UnitFrameChanged(frame)
		end
	end
	ShowDebuffPreviews()
end

XPerl_RegisterOptionChanger(OptionChange)
