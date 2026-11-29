local _, ns = ...

--- SavedVariables: SeshDB (account-wide settings and window positions) and SeshCharDB
--- (this character's sessions and levels). Data written by a newer Sesh is never
--- modified: the addon runs read-only and warns instead. SeshCharDB also remembers which
--- character it belongs to (see Database.ClaimCharacter).
---@class SeshDatabase
local Database = ns.Database
local Events = ns.Events
local L = ns.L

--- Default values for every setting. Keys here are the only settings Sesh knows about.
Database.DEFAULTS = {
	windowScale = 1,
	openOnLogin = false,
	excludeAfk = true,
	resumeMinutes = 5,
	minSessionMinutes = 5,
	weekStart = 1, -- date("*t").wday numbering: 1 = Sunday, 2 = Monday
	heatmapMetric = "gold", -- "gold" | "xp" | "time"
	brokerMetric = "goldPerHour",
	historyRange = "today",
	listKind = "items",
	levelChartMetric = "time", -- "time" | "xpPerHour" | "gold" | "kills" | "quests" | "deaths"
	announceLevels = true,
	miniMode = true,
	miniScale = 1,
	miniOpacity = 0, -- background and border, in percent: see-through, only the numbers show
	-- One switch per number the mini window can show (MiniWindow.METRICS).
	miniFields = {
		duration = true,
		goldEarned = true,
		goldPerHour = true,
		rawGold = false,
		itemValue = false,
		xp = false,
		xpPerHour = true,
		levelUpIn = true,
		levelProgress = false,
		kills = false,
		quests = false,
		dungeons = false,
		deaths = false,
	},
	shareFields = {
		duration = true,
		goldEarned = true,
		goldPerHour = true,
		xp = true,
		xpPerHour = true,
		kills = true,
	},
	levelShareFields = {
		duration = true,
		xpPerHour = true,
		goldEarned = true,
		kills = true,
		quests = true,
		dungeons = true,
		deaths = true,
	},
}

-- Numbered migrations: MIGRATIONS[n] upgrades data from schema n - 1 to n.
local ACCOUNT_MIGRATIONS = {}
local CHARACTER_MIGRATIONS = {}

local VALID_POINTS = {
	TOPLEFT = true,
	TOP = true,
	TOPRIGHT = true,
	LEFT = true,
	CENTER = true,
	RIGHT = true,
	BOTTOMLEFT = true,
	BOTTOM = true,
	BOTTOMRIGHT = true,
}

local account ---@type table
local character ---@type table?
local accountReadOnly = false
local characterReadOnly = false

local function CopyDefault(value)
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, inner in pairs(value) do
		copy[key] = CopyDefault(inner)
	end
	return copy
end

-- Settings that are a table of on/off switches, each bound to its own option: switches
-- added by a later version get their default.
local SWITCH_TABLES = { "miniFields" }

local function FillDefaults(settings)
	for key, default in pairs(Database.DEFAULTS) do
		if type(settings[key]) ~= type(default) then
			settings[key] = CopyDefault(default)
		end
	end
	for _, key in ipairs(SWITCH_TABLES) do
		local switches = settings[key]
		for switch, default in pairs(Database.DEFAULTS[key]) do
			if type(switches[switch]) ~= "boolean" then
				switches[switch] = default
			end
		end
	end
end

--- Upgrades data in place. Returns false when the data is unusable or newer than this
--- version of Sesh understands.
local function Upgrade(data, migrations)
	if type(data) ~= "table" then
		return false
	end
	local schema = data.schema
	if type(schema) ~= "number" or schema > ns.SCHEMA then
		return false
	end
	for version = schema + 1, ns.SCHEMA do
		if migrations[version] then
			migrations[version](data)
		end
		data.schema = version
	end
	return true
end

local function InitAccount()
	if SeshDB == nil then
		SeshDB = { schema = ns.SCHEMA }
	end
	if Upgrade(SeshDB, ACCOUNT_MIGRATIONS) then
		account = SeshDB
	else
		accountReadOnly = true
		account = { schema = ns.SCHEMA }
	end
	if type(account.settings) ~= "table" then
		account.settings = {}
	end
	if type(account.windows) ~= "table" then
		account.windows = {}
	end
	FillDefaults(account.settings)
	-- Left over from before 0.2.0, when other players could open what a player shared.
	account.settings.allowLinkRequests = nil
	-- The game's calendar setting decides the first weekday until the user picks one.
	if account.settings.weekStartChosen ~= true and type(CALENDAR_FIRST_WEEKDAY) == "number" then
		account.settings.weekStart = CALENDAR_FIRST_WEEKDAY
	end
end

local function InitCharacter()
	if SeshCharDB == nil then
		SeshCharDB = { schema = ns.SCHEMA }
	end
	if not Upgrade(SeshCharDB, CHARACTER_MIGRATIONS) then
		characterReadOnly = true
		character = nil
		return
	end
	character = SeshCharDB
	if type(character.sessions) ~= "table" then
		character.sessions = {}
	end
	if type(character.levels) ~= "table" then
		character.levels = {}
	end
	-- Left over from before 0.2.0, when other players could open what a player shared.
	character.shared, character.sharedLevels = nil, nil
	if type(character.nextId) ~= "number" then
		local last = character.sessions[#character.sessions]
		character.nextId = (last and last.id or 0) + 1
	end
end

--- Loads both saved-variable tables. Called once, at ADDON_LOADED.
function Database.Init()
	InitAccount()
	InitCharacter()
	if accountReadOnly or characterReadOnly then
		ns.Print(L.DATA_FROM_NEWER_VERSION)
	end
end

-- The highest level the character's data has seen.
local function HighestLevel(data)
	local highest = 0
	local function See(level)
		if type(level) == "number" and level > highest then
			highest = level
		end
	end
	for _, record in ipairs(data.sessions) do
		if type(record) == "table" then
			See(record.endLevel)
		end
	end
	if type(data.active) == "table" then
		See(data.active.endLevel)
	end
	for level in pairs(data.levels) do
		See(level)
	end
	return highest
end

--- Makes sure this character's data is its own. A character created with the name of a
--- deleted one gets the deleted character's saved variables, so the data remembers whose
--- it is and starts over for another character. Data saved before Sesh remembered that
--- stays, unless it has seen a higher level than this character has. Called at
--- PLAYER_LOGIN, before anything reads the character's data.
function Database.ClaimCharacter()
	local guid = ns.Str(UnitGUID("player"))
	if not (character and guid and guid ~= "") then
		return
	end
	local owner = ns.Str(character.guid)
	local replaced
	if owner then
		replaced = owner ~= guid
	else
		local level = ns.Num(UnitLevel("player"))
		replaced = level ~= nil and HighestLevel(character) > level
	end
	if replaced then
		SeshCharDB = { schema = ns.SCHEMA }
		InitCharacter()
		ns.Print(L.CHARACTER_REPLACED)
	end
	character.guid = guid
end

--- This character's data, or nil while it is read-only (saved by a newer Sesh).
---@return table?
function Database.Char()
	return character
end

---@return boolean
function Database.IsReadOnly()
	return characterReadOnly
end

--- The live settings table (also handed to the Blizzard Settings panel).
---@return table
function Database.Settings()
	return account.settings
end

function Database.Get(key)
	return account.settings[key]
end

--- Stores a setting and notifies listeners with SESH_SETTINGS_CHANGED(key, value).
function Database.Set(key, value)
	account.settings[key] = value
	if key == "weekStart" then
		account.settings.weekStartChosen = true
	end
	Events.Fire("SESH_SETTINGS_CHANGED", key, value)
end

--- Remembers where a window was dragged to.
---@param key string
---@param frame table
function Database.SavePosition(key, frame)
	local point, _, relativePoint, x, y = frame:GetPoint(1)
	if not point then
		return
	end
	account.windows[key] = { point = point, relativePoint = relativePoint, x = x, y = y }
end

--- Moves a window back to its saved position. Returns false (leaving the frame
--- untouched) when nothing valid was saved.
---@param key string
---@param frame table
---@return boolean
function Database.RestorePosition(key, frame)
	local saved = account.windows[key]
	if type(saved) ~= "table" then
		return false
	end
	local x, y = ns.Num(saved.x), ns.Num(saved.y)
	if not (VALID_POINTS[saved.point] and VALID_POINTS[saved.relativePoint] and x and y) then
		return false
	end
	frame:ClearAllPoints()
	frame:SetPoint(saved.point, UIParent, saved.relativePoint, x, y)
	return true
end
