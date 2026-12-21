-- X-Perl UnitFrames
-- Author: Zek <Boodhoof-EU>
-- License: GNU GPL v3, 29 June 2007 (see LICENSE.txt)

local addonName = ...		-- folder name; ADDON_LOADED reports this, not the TOC title

XPerlLocked		= 1
local conf
local ConfigRequesters = {}
XPerl_OutOfCombatQueue	= {}
local realmKey, playerName		-- XPerlAPI.SettingsOwner()
local iFixed1
local totalBlocked = 0
local xperlBlocked = 0
local maxRevision

function XPerl_GetRevision()
	return (maxRevision and "r"..maxRevision) or ""
end
function XPerl_SetModuleRevision(rev)
	if (rev) then
		rev = strmatch(rev, "Revision: (%d+)")
		if (rev) then
			rev = tonumber(rev)
			if (not maxRevision or rev > maxRevision) then
				maxRevision = rev
			end
		end
	end
end
local AddRevision = XPerl_SetModuleRevision

XPerl_SetModuleRevision("$Revision$")

function XPerl_Notice(...)
	if (DEFAULT_CHAT_FRAME) then
		DEFAULT_CHAT_FRAME:AddMessage(XPerl_ProductName.." - |c00FFFF80"..format(...))
	end
end

do
	local function DisableOther(modName, issues)
		if (C_AddOns.DoesAddOnExist(modName) and XPerlAPI.IsAddOnEnabled(modName)) then
			C_AddOns.DisableAddOn(modName)
			local notice = "Disabled '"..modName.."' addon. It is not compatible or needed with X-Perl"
			if (issues) then
				notice = notice..", and creates display issues."
			end
			XPerl_Notice(notice)
		end
	end

	DisableOther("PerlButton")		-- PerlButton was made for Nymbia's Perl UnitFrames. We have our own minimap button
	DisableOther("WT_ZoningTimeFix", true)

	DisableOther("CT_PartyBuffs", true)

	if (XPerlAPI.IsAddOnEnabled("XPerl_GrimReaper")) then
		C_AddOns.DisableAddOn("XPerl_GrimReaper")
		XPerl_Notice("Disabled XPerl_GrimReaper. This has been replaced by a standalone version 'GrimReaper' available on the WoW Ace Updater or from files.wowace.com")
	end
end

-- Settings sections that belong to a unit frame type (frame settings). Edit Mode dialogs edit these
-- (XPerl_EditModeSettings.lua); they used to be kept per Edit Mode layout (XPerl_EditMode.lua).
XPerl_FrameConfigKeys = {"player", "pet", "target", "focus", "targettarget", "focustarget", "targettargettarget",
	"pettarget", "party", "partypet", "raid", "raidpet", "boss", "arena"}

-- Top-level XPerlConfigNew keys that are not realm tables of per-character settings slots
XPerl_ConfigReservedKeys = {global = true, savedPositions = true, editMode = true, perCharacter = true}

-- XPerl_RequestConfig
-- Setup a callback to give config around to local variables
function XPerl_RequestConfig(getConfig, rev)
	tinsert(ConfigRequesters, getConfig)
	if (XPerlDB) then
		getConfig(XPerlDB)
	end
	AddRevision(rev)
end

-- XPerl_NotifyConfig
-- Hands XPerlDB to every XPerl_RequestConfig callback again, e.g. after its frame sections were switched to
-- another Edit Mode layout. Changes no settings.
function XPerl_NotifyConfig()
	for k,v in pairs(ConfigRequesters) do
		v(XPerlDB)
	end
end

-- XPerl_IsValidConfig
-- Cheap structural check that a settings table has every top-level section.
function XPerl_IsValidConfig(set)
	return type(set) == "table" and set.player and set.pet and set.colour and set.target and set.targettarget and set.focus and set.party and set.partypet and set.raid and set.rangeFinder and set.highlight and set.buffs and set.bar and true
end
local QuickValidate = XPerl_IsValidConfig

-- XPerl_SavesPerCharacter
-- Whether this character uses its own settings slot instead of the shared (global) one. Each character has
-- its own choice (XPerlConfigNew.perCharacter[realm][character]); one that hasn't made it follows the
-- account-wide choice from before it was per character (XPerlConfigSavePerCharacter).
local function SavesPerCharacter()
	local list = XPerlConfigNew.perCharacter
	local mine = list and list[realmKey] and list[realmKey][playerName]
	if (mine == nil) then
		return XPerlConfigSavePerCharacter and true or false
	end
	return mine
end
XPerl_SavesPerCharacter = SavesPerCharacter

-- CurrentConfig()
-- The settings slot in use: this character's own or the shared one (SavesPerCharacter). A slot that doesn't
-- exist yet starts as a copy of the other one's settings (or defaults).
local function CurrentConfig()
	local realm = realmKey
	local mine = XPerlConfigNew[realm] and XPerlConfigNew[realm][playerName]
	local global = XPerlConfigNew.global

	if (SavesPerCharacter()) then
		if (not mine or not QuickValidate(mine)) then
			if (QuickValidate(global)) then
				mine = XPerl_CopyTable(global)
			else
				mine = {}
				XPerl_Options_Defaults(mine)
			end
			if (not XPerlConfigNew[realm]) then
				XPerlConfigNew[realm] = {}
			end
			XPerlConfigNew[realm][playerName] = mine
		end
		return mine
	end

	if (not global or not QuickValidate(global)) then
		if (QuickValidate(mine)) then
			global = XPerl_CopyTable(mine)
		else
			global = {}
			XPerl_Options_Defaults(global)
		end
		XPerlConfigNew.global = global
	end
	return global
end

-- GiveConfig
-- (Re)selects the settings slot, validates it and hands it to every module
local function GiveConfig()
	conf = CurrentConfig()
	XPerlDB = conf
	XPerl_EditMode_AttachConfig(conf)
	XPerl_pcall(XPerl_ValidateSettings)
	XPerl_NotifyConfig()
end

XPerl_GiveConfig = GiveConfig

-- Selects the settings slot again and applies it to the frames and the options window
local function ApplyConfig()
	GiveConfig()

	XPerl_OptionActions()

	if (XPerl_Options and XPerl_Options:IsShown()) then
		XPerl_Options:Hide()
		XPerl_Options:Show()
	end
end

-- XPerl_SetCurrentConfig
-- Replace the active settings (per-character or global, whichever is in use) with `new`, and push them to
-- every module.
function XPerl_SetCurrentConfig(new)
	if (SavesPerCharacter()) then
		XPerlConfigNew[realmKey] = XPerlConfigNew[realmKey] or {}
		XPerlConfigNew[realmKey][playerName] = new
	else
		XPerlConfigNew.global = new
	end

	ApplyConfig()
end

-- XPerl_SetSavePerCharacter(on)
-- This character's choice between its own settings slot and the shared one; other characters keep theirs.
-- Neither slot is overwritten, so switching back brings this character's own settings back.
function XPerl_SetSavePerCharacter(on)
	local list = XPerlConfigNew.perCharacter
	if (not list) then
		list = {}
		XPerlConfigNew.perCharacter = list
	end
	list[realmKey] = list[realmKey] or {}
	list[realmKey][playerName] = on and true or false

	ApplyConfig()
end

-- XPerl_ResetDefaults
function XPerl_ResetDefaults()
	local conf = {}
	XPerl_Options_Defaults(conf)
	XPerl_SetCurrentConfig(conf)
end

-- CopyTable
function XPerl_CopyTable(old)
	if (not old) then
		return
	end

	local new = XPerl_GetReusableTable()

	for k,v in pairs(old) do
		if (type(v) == "table") then
			new[k] = XPerl_CopyTable(v)
		else
			new[k] = v
		end
	end

	return new
end

-- ImportOldConfigs()
local function ImportOldConfigs()
	if (XPerlConfig_Global) then
		-- Convert old global configs
		XPerlConfigNew = {}

		for realm,realmList in pairs(XPerlConfig_Global) do
			XPerlConfigNew[realm] = {}
			for player,settings in pairs(realmList) do
				XPerlConfigNew[realm][player] = XPerl_Options_ImportOldConfig(settings)
			end
		end

		XPerlConfig_Global = nil
	end
	if (XPerlConfig) then
		-- Convert old config
		if (not XPerlConfigNew) then
			XPerlConfigNew = {}
		end

		if (XPerlConfig) then
			XPerlConfigNew.global = XPerl_Options_ImportOldConfig(XPerlConfig)
			XPerlConfig = nil
		end
	end
end

--[[
-- XPerl_GuildStatusUpdate()
function XPerl_GuildRoster_Update()
	if (conf.colour.class and conf.colour.guildList) then
		local col = _G.GuildRosterColumnButton4
		if (_G.GuildFrame.selectedTab ~= 2 or not col or col.sortType ~= "zone") then
			return
		end

		local myZone = GetRealZoneText()

		local scrollFrame = GuildRosterContainer
		local offset = HybridScrollFrame_GetOffset(scrollFrame)
		local buttons = scrollFrame.buttons
		local numButtons = #buttons
		local button, index, class
		local totalMembers, onlineMembers = GetNumGuildMembers()
		local selectedGuildMember = GetGuildRosterSelection()

		for i = 1, numButtons do
			button = buttons[i]
			index = offset + i
			local name, rank, rankIndex, level, class, zone, note, officernote, online, status, classFileName, achievementPoints, achievementRank, isMobile = GetGuildRosterInfo(index)

			local color = GetQuestDifficultyColor(level)
			if (online) then
				_G["GuildRosterContainerButton"..i.."String1"]:SetTextColor(color.r, color.g, color.b)
			else
				_G["GuildRosterContainerButton"..i.."String1"]:SetTextColor(color.r / 2, color.g / 2, color.b / 2)
			end

			if (zone == myZone) then
				if (online) then
					_G["GuildRosterContainerButton"..i.."String3"]:SetTextColor(0, 1, 0)
				else
					_G["GuildRosterContainerButton"..i.."String3"]:SetTextColor(0, 0.5, 0)
				end
			end

		end
	end
end

if (_G.GuildRoster_Update) then
	hooksecurefunc("GuildRoster_Update", XPerl_GuildRoster_Update)
end ]]

-- onEventPostSetup
local function onEventPostSetup(self, event, unit, ...)
	--print(event)
	--if (event == "PLAYER_REGEN_ENABLED") then
		--print("something useful")
		if (not XPerlDB) then
			return
		end
		--print("dsadasd")
		if (XPerl_OutOfCombatOptionSet) then
			XPerl_OutOfCombatOptionSet = nil
			XPerl_OptionActions()
		end
		for func,arg in pairs(XPerl_OutOfCombatQueue) do
			assert(type(func) == "function")
			func(arg or nil)
			--print("out of combat magiczzz:" .. tostring(arg))
			--if (type(v) == "function") then
			--	v()
			--elseif (type(v) == "table") then
			--	v[1](v[2])
			--elseif (type(v) == "string") then
			--	RunScript(v)
			--end
			XPerl_OutOfCombatQueue[func] = nil
		end
	--end
end

-- XPerl_RegisterLDB
local function XPerl_RegisterLDB()
	local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
	if (LDB) then
		local ldbSource = LDB:NewDataObject("X-Perl UnitFrames", {
			type = "launcher",
			text = XPerl_ShortProductName,
			icon = XPerl_ModMenuIcon,
		})

		if (ldbSource) then
			function ldbSource:Update()
				self.text = XPerl_Version
			end
			ldbSource.OnClick = XPerl_MinimapButton_OnClick
			ldbSource.OnTooltipShow = function(tooltip) XPerl_MinimapButton_Details(tooltip, true) end
		end
	end
	XPerl_RegisterLDB = nil
end


-- WoW: Forever settings from before the ruleset keys (XPerlAPI.SettingsOwner) sit under the server name and the
-- first name. This character's move to its own keys when it logs in, unless it has data there already.
local function MoveServerKeyedSettings()
	local oldRealm, oldName = GetRealmName(), UnitName("player")
	local list = XPerlConfigNew[oldRealm]
	if (type(list) == "table" and not XPerl_ConfigReservedKeys[oldRealm] and list[oldName] ~= nil) then
		XPerlConfigNew[realmKey] = XPerlConfigNew[realmKey] or {}
		if (XPerlConfigNew[realmKey][playerName] == nil) then
			XPerlConfigNew[realmKey][playerName] = list[oldName]
			list[oldName] = nil
			if (next(list) == nil) then
				XPerlConfigNew[oldRealm] = nil
			end
		end
	end
	XPerl_EditMode_MoveCharacter(oldRealm, oldName, realmKey, playerName)
end

local function settingspart1(self,event)
	realmKey, playerName = XPerlAPI.SettingsOwner()
	self:UnregisterEvent(event)

	if (not XPerlConfigNew) then
		if (XPerlConfig_Global or XPerlConfig) then
			XPerl_pcall(ImportOldConfigs)
		else
			XPerlConfigNew = {}
		end
	end

	if (XPerlAPI.isForever) then
		MoveServerKeyedSettings()
	end

	-- Variable checking only occurs for new install and version number change. Runs on the stored slots,
	-- before XPerl_EditMode_AttachConfig moves the old position data into the Edit Mode store.
	if (not XPerlConfigNew.ConfigVersion or XPerlConfigNew.ConfigVersion ~= XPerl_VersionNumber) then
		XPerl_pcall(XPerl_Options_UpgradeSettings)
		XPerlConfigNew.ConfigVersion = XPerl_VersionNumber
	end

	-- One-shot setup code; nothing calls these after the settings are in place
	ImportOldConfigs = nil
	XPerl_Options_ImportOldConfig = nil
	XPerl_Options_UpgradeSettings = nil

	-- Also validates the settings (XPerl_ValidateSettings)
	GiveConfig()
end
	


local function startupCheckSettings(self,event)


	XPerl_Init()
	XPerl_EditMode_OnLogin()
	XPerl_pcall(XPerl_SettingsPanel_OnLogin)
	XPerl_BlizzFrameDisable = nil
	XPerl_RegisterLDB()
end

-- XPerl_Globals_OnEvent
function XPerl_Globals_OnEvent(self, event, arg1, ...)

	--if (event == "VARIABLES_LOADED") then
	if (event == "ADDON_LOADED" and arg1 == addonName) then
		self:UnregisterEvent(event)
		settingspart1(self,event)
		-- Tell DHUD to hide Blizzard default Player and Target frames
		if (type(DHUD_Config) == "table") then
			if (XPerl_Player) then
				DHUD_Config["bplayer"] = 0
			end
			if (XPerl_Target) then
				DHUD_Config["btarget"] = 0
			end
		end

--	elseif (event == "ADDON_LOADED") then
--		if (arg1 == "Blizzard_GuildUI") then
--			hooksecurefunc("GuildRoster_Update", XPerl_GuildRoster_Update)
--		end

	elseif (event == "PLAYER_LOGIN") then
		self:UnregisterEvent(event)
		startupCheckSettings(self,event)
		XPerl_MinimapButton_Init(XPerl_MinimapButton_Frame)

	elseif (event == "PLAYER_ENTERING_WORLD") then
		self:UnregisterEvent(event)
		self:UnregisterAllEvents();
		self:RegisterEvent("PLAYER_REGEN_ENABLED");
		self:SetScript("OnEvent", onEventPostSetup)
		XPerl_Globals_OnEvent = nil
	end
end

-- SplitAuraRows(key, set, legacy)
-- The buff row and the debuff row of a frame have their own settings each. They used to share the buff row's
-- placement and limits, and some frames one switch or filter; a section from before gives its debuff row the
-- values it showed with. Runs once per section, after its missing values got their defaults.
-- legacy: the settings are from before "off" was stored (XPerl_Options_CompleteSettings).
local function SplitAuraRows(key, set, legacy)
	local buffs, debuffs = set.buffs, set.debuffs
	if (key == "raid") then
		-- One row at a time, buffs before debuffs, unless "until debuffed" showed both; one filter switch and
		-- one place for both
		if (buffs.enable) then
			debuffs.enable = buffs.untilDebuffed and 1 or false
		end
		buffs.untilDebuffed = nil
		debuffs.curable = buffs.castable
		debuffs.right = buffs.right or false
		debuffs.inside = buffs.inside or false
	elseif (key == "partypet") then
		-- The buffs switch covered both rows
		if (not buffs.enable) then
			debuffs.enable = false
		end
	elseif (key == "party") then
		-- Debuffs sat below the buffs, wrapping and limited like them, or (below off) beside the frame, where
		-- "Wrap Lots" (halfSize) wrapped them without a row limit. Both were on by default: a missing one was
		-- on, or off in legacy settings.
		local below, wrapLots = debuffs.below, debuffs.halfSize
		if (below == nil) then
			below = not legacy
		end
		if (wrapLots == nil) then
			wrapLots = not legacy
		end
		if (below) then
			debuffs.beside = false
			debuffs.wrap = buffs.wrap or false
			debuffs.rows = buffs.rows
		else
			debuffs.beside = 1
			debuffs.wrap = wrapLots and 1 or false
			debuffs.rows = 10
		end
		debuffs.below, debuffs.halfSize = nil, nil
	else
		debuffs.above = buffs.above or false
		debuffs.wrap = buffs.wrap or false
		debuffs.rows = buffs.rows
		if (key == "player") then
			-- The buffs switch covered both rows, as did its cooldown switch and hiding Blizzard's frames; only
			-- the buff row had an icon limit
			if (not buffs.enable) then
				debuffs.enable = false
			end
			debuffs.cooldown = buffs.cooldown or false
			debuffs.hideBlizzard = buffs.hideBlizzard or false
		end
	end
end

-- XPerl_ValidateSettings()
-- Runs whenever a settings slot is selected (GiveConfig) and after the one-time move of frame settings out of
-- the Edit Mode layouts (XPerl_EditMode.lua), before the XPerl_RequestConfig callbacks.
function XPerl_ValidateSettings()

	local function validate(set)
		if (set) then
			if (not set.buffs) then
				set.buffs = {enable = 1, size = 20, maxrows = 2}
			else
				if (not set.buffs.size) then
					set.buffs.size = 20
				end
				if (not set.buffs.maxrows) then
					set.buffs.maxrows = 2
				end
			end
			if (not set.debuffs) then
				set.debuffs = {enable = 1, size = 20}
			elseif (not set.debuffs.size) then
				set.debuffs.size = set.buffs.size
			end

			if (not set.healerMode) then
				set.healerMode = {type = 1}
			end
			if (not set.size) then
				set.size = {width = 0}
			end
		end
	end

	-- Boss and arena sections from before those frames existed hold no more than their enable flag; they get
	-- every missing default (a section with its size table is complete: the options keep "off" flags as nil)
	for _, key in ipairs({"boss", "arena"}) do
		local set = conf[key]
		if (not set or not set.size) then
			set = set or {}
			for k, v in pairs(XPerl_Options_FrameDefaults(key)) do
				if (set[k] == nil) then
					set[k] = v
				end
			end
			conf[key] = set
		end
	end

	local list = {"player", "pet", "party", "partypet", "target", "focus", "targettarget", "targettargettarget", "focustarget", "pettarget", "raid", "boss", "arena"}

	for k,v in pairs(list) do
		validate(conf[v])
	end

	if (not conf.pet) then
		conf.pet = {enable = 1}
	end
	if (not conf.pet.castBar) then
		conf.pet.castBar = {enable = 1}
	end

	-- Frame enable flags that older settings don't have yet; a disabled type stores false, so only a
	-- missing flag becomes 1 (the other types' flags already existed, with nil meaning off)
	for _, key in ipairs({"player", "pet", "party", "boss", "arena"}) do
		if (not conf[key]) then
			conf[key] = {}
		end
		if (conf[key].enable == nil) then
			conf[key].enable = 1
		end
	end

	-- Settings from before heal prediction get it switched on; switching it off stores false
	for _, key in ipairs({"player", "pet", "pettarget", "target", "targettarget", "targettargettarget", "focus", "focustarget", "party", "partypet", "raid", "raidpet", "boss", "arena"}) do
		local set = conf[key]
		if (set and set.healPrediction == nil) then
			set.healPrediction = 1
		end
	end

	-- The player frame's targeting counter came back on by default; switching it off stores false
	if (conf.player) then
		if (conf.player.targetCounter == nil) then
			conf.player.targetCounter = 1
		end
		if (conf.player.targetCounterHealers == nil) then
			conf.player.targetCounterHealers = 1
		end
		-- The aggro warning came back on by default; its table marks settings that have it, so switching it
		-- off (enable = nil) stays off
		if (type(conf.player.aggroWarning) ~= "table") then
			conf.player.aggroWarning = {enable = 1}
		end
		-- Totem placement; settings from elsewhere can hold a plain flag here instead of the table (0 or false
		-- for off)
		local totems = conf.player.totems
		if (type(totems) ~= "table") then
			conf.player.totems = {enable = totems ~= 0 and totems ~= false, offsetX = 0, offsetY = 0}
		end
	end

	-- The target frame's assist counter came back on by default; switching it off stores false
	if (conf.target and conf.target.assistCounter == nil) then
		conf.target.assistCounter = 1
	end

	-- The target's combo points got a switch of their own, on for settings from before it; switching it off
	-- stores false
	if (conf.target and conf.target.combo and conf.target.combo.show == nil) then
		conf.target.combo.show = 1
	end

	-- The debuff status highlight came back, on by default with "Only Curable"; switching either off stores false.
	-- Its style (border, background or both) came after it, with the border as its default until 4.10.3; it is
	-- both now. Settings from before hold the border (or no style, from before the style) and follow once; the
	-- mark keeps a later choice.
	local highlight = conf.highlight
	if (highlight) then
		if (highlight.DEBUFF == nil) then
			highlight.DEBUFF = 1
		end
		if (highlight.curable == nil) then
			highlight.curable = 1
		end
		if (not highlight.debuffStyleBoth) then
			highlight.debuffStyleBoth = 1
			if (highlight.debuffStyle ~= "background") then
				highlight.debuffStyle = "both"
			end
		end
	end

	-- Status icon spots that older settings don't have come from the defaults; the alternate raid icon
	-- placement they replace goes
	local function completeIcons(set, section)
		if (type(set.icons) ~= "table") then
			set.icons = {}
		end
		for key, spot in pairs(XPerl_DefaultStatusIcons(section)) do
			if (set.icons[key] == nil) then
				set.icons[key] = spot
			end
		end
	end
	for _, key in ipairs(XPerl_StatusIconSections) do
		local set = conf[key]
		if (set) then
			completeIcons(set, key)
			set.raidIconAlternate = nil
		end
	end
	if (conf.party and type(conf.party.target) == "table") then
		completeIcons(conf.party.target, "partytarget")
	end

	-- The party frames' raid target icon sits on the portrait's top left (its top left spot there) by default.
	-- It was on the right end of the name bar before (settings with the raidTargetMoved mark), and on the top
	-- left before that. Settings holding the right end default follow once; the mark keeps a later choice.
	local party = conf.party
	if (party and not party.raidTargetOnPortrait) then
		party.raidTargetOnPortrait = 1
		if (party.raidTargetMoved and party.icons.raidTarget == "RIGHT") then
			party.icons.raidTarget = "TOPLEFT"
		end
		party.raidTargetMoved = nil
	end

	-- The raid frames' group icons moved from the left side to the top left and the combat icon to the top right
	-- corner, leaving the side to the raid target. Settings from before hold the old defaults (the combat icon
	-- on the right side, or the top left of the first top-edge layout) and follow once; the mark keeps a later
	-- choice.
	local raid = conf.raid
	if (raid and not raid.iconsTopRight) then
		raid.iconsTopRight = 1
		local icons = raid.icons
		for _, key in ipairs({"leader", "assistant", "masterLooter", "mainAssist", "mainTank"}) do
			if (icons[key] == "LEFT") then
				icons[key] = "TOPLEFT"
			end
		end
		if (icons.combat == "RIGHT" or icons.combat == "TOPLEFT") then
			icons.combat = "TOPRIGHT"
		end
	end

	-- The group icons and the role icon line up from the left end of the name bar by default, where they were
	-- centred on the top edge (the raid frames' group icons were on the top left already). Settings from before
	-- hold the old default and follow once; the mark keeps a later choice.
	if (not conf.groupIconsLeft) then
		conf.groupIconsLeft = 1
		for _, section in ipairs(XPerl_StatusIconSections) do
			local set = conf[section]
			if (set and section ~= "raid") then
				local defaults = XPerl_DefaultStatusIcons(section)
				for _, key in ipairs({"leader", "assistant", "masterLooter", "mainAssist", "mainTank", "role"}) do
					if (set.icons[key] == "TOP" and defaults[key] == "TOPLEFT") then
						set.icons[key] = "TOPLEFT"
					end
				end
			end
		end
	end

	-- Raid role sorting is off by default. It used to be on for everybody (stored as 0, which Lua counts as on,
	-- then 1 from 3.7.1), showing slices of five sorted by role under the group titles. Settings from before
	-- switch it off once; the mark keeps a later choice.
	if (raid and not raid.roleSortOff) then
		raid.roleSortOff = 1
		raid.sortByRole = false
	end

	if (conf.colour and not conf.colour.gradient) then
		conf.colour.gradient = {
			enable	= 1,
			s	= {r = 0.25, g = 0.25, b = 0.25, a = 1},
			e	= {r = 0.1, g = 0.1, b = 0.1, a = 0}
		}
	end

	-- Bar colours missing from the settings (the runic power colour) come from the defaults; the options'
	-- colour swatches and the power bars index them directly
	if (conf.colour) then
		local bar = conf.colour.bar
		if (type(bar) ~= "table") then
			bar = {}
			conf.colour.bar = bar
		end
		for key, colour in pairs(XPerl_DefaultBarColours()) do
			if (bar[key] == nil) then
				bar[key] = colour
			end
		end
	end

	conf.custom = nil		-- settings of the removed custom highlight module
	conf.highlightDebuffs = nil	-- the old debuff highlighting's settings (now conf.highlight.DEBUFF)
	conf.buffHelper = nil		-- removed tooltip buff helper

	-- Settings from before the buff and the debuff rows had their own settings each: the sections without the
	-- mark, and the aura timers of every frame while there is one set of them (no conf.debuffs). The defaults
	-- bring both, so they are looked for first. A section that isn't there yet gets its defaults whole.
	local unsplit
	for _, key in ipairs(list) do
		if (conf[key] and not conf[key].aurasSplit) then
			unsplit = unsplit or {}
			unsplit[#unsplit + 1] = key
		end
	end
	local sharedTimers = type(conf.debuffs) ~= "table"
	local legacy = not conf.explicitOff

	-- Whatever the settings still lack takes its default. The checks above know what a missing value meant in
	-- older settings.
	XPerl_Options_CompleteSettings(conf)

	-- Last, with every value in place: the debuff rows take over what they shared with the buff rows
	if (unsplit) then
		for _, key in ipairs(unsplit) do
			SplitAuraRows(key, conf[key], legacy)
		end
	end
	if (sharedTimers) then
		local buffs, debuffs = conf.buffs, conf.debuffs
		for _, field in ipairs({"cooldown", "cooldownAny", "countdown", "countdownAny", "countdownExternal"}) do
			debuffs[field] = buffs[field] or false
		end
		debuffs.countdownStart = buffs.countdownStart
		-- Only ever a debuff filter
		debuffs.ignoreSeasonal = buffs.ignoreSeasonal or false
		buffs.ignoreSeasonal = nil
	end
end
