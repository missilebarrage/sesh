local _, ns = ...

--- The Dungeons tab: every dungeon the character has run, with how many runs, bosses and
--- time inside, over all of its history and the session in progress.
---@class SeshDungeonsView
local DungeonsView = ns.DungeonsView
local History = ns.History
local Session = ns.Session
local Format = ns.Format
local Theme = ns.Theme
local Widgets = ns.Widgets
local L = ns.L

local GAP = 10
local SECTION_GAP = 16
local ROW_HEIGHT = 22

local function AddLine(left, right)
	GameTooltip:AddDoubleLine(left, right, 0.75, 0.75, 0.75, 1, 1, 1)
end

local function AddNote(text)
	GameTooltip:AddLine(text, 0.6, 0.6, 0.6, true)
end

---@param dungeon SeshDungeonTotal
local function FillTooltip(dungeon)
	GameTooltip:SetText(dungeon.name, 1, 1, 1)
	AddLine(L.CARD_RUNS, Format.Integer(dungeon.runs))
	AddLine(L.BOSSES_KILLED, Format.Integer(dungeon.bosses))
	AddLine(L.CARD_TIME_INSIDE, Format.Duration(dungeon.seconds))
	AddLine(L.AVERAGE_RUN, Format.Duration(dungeon.seconds / dungeon.runs))
	AddLine(L.LAST_RUN, Format.DateLong(dungeon.lastAt))
	if dungeon.live then
		AddNote(L.DUNGEON_RUN_HERE_NOTE)
	end
	AddNote(L.DUNGEONS_NOTE)
end

local function BuildRow(row)
	Widgets.PrepareRow(row)
	row.icon = Widgets.Icon(row, 16)
	row.icon:SetPoint("LEFT", 4, 0)
	row.icon:SetTexture(Theme.ZoneIcon(Session.ZONE_DUNGEON))
	row.value = Widgets.Text(row, "body")
	row.value:SetPoint("RIGHT", -6, 0)
	row.value:SetJustifyH("RIGHT")
	row.value:SetWidth(90)
	row.detail = Widgets.Text(row, "small", "dim")
	row.detail:SetPoint("RIGHT", row.value, "LEFT", -10, 0)
	row.detail:SetJustifyH("RIGHT")
	row.detail:SetWidth(220)
	row.name = Widgets.Text(row, "body")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
	row.name:SetPoint("RIGHT", row.detail, "LEFT", -8, 0)
	row:SetScript("OnEnter", function(self)
		self.highlight:Show()
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		FillTooltip(self.dungeon)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function(self)
		self.highlight:Hide()
		GameTooltip:Hide()
	end)
end

local function BindRow(row, entry)
	local dungeon = entry.dungeon
	row.dungeon = dungeon
	Widgets.StripeRow(row, entry.index)
	row.name:SetText(dungeon.name)
	Theme.Tone(row.name, "primary")
	-- The dungeon of the run in progress stands out.
	if dungeon.live then
		Theme.PaintAccent(row.name, 1, "text")
	else
		Theme.ForgetAccent(row.name)
	end
	row.detail:SetText(Format.Count(dungeon.bosses, L.COUNT_BOSSES) .. "  ·  " .. Format.Duration(dungeon.seconds))
	row.value:SetText(Format.Count(dungeon.runs, L.COUNT_RUNS))
end

local DungeonsViewMixin = {}

function DungeonsViewMixin:Build()
	local width = self:GetWidth()
	local cardsFrame = CreateFrame("Frame", nil, self)
	cardsFrame:SetPoint("TOPLEFT")
	cardsFrame:SetSize(width, Widgets.CARD_HEIGHT)
	self.cards = {}
	for index = 1, 3 do
		self.cards[index] = Widgets.StatCard(cardsFrame)
	end
	Widgets.LayoutGrid(cardsFrame, self.cards, 3, 0, GAP)
	local y = Widgets.CARD_HEIGHT + SECTION_GAP

	local header = Widgets.SectionHeader(self, L.SECTION_RUNS_PER_DUNGEON)
	header:SetPoint("TOPLEFT", 0, -y)
	header:SetWidth(width)
	y = y + 28
	self.list = Widgets.ScrollList(self, ROW_HEIGHT, BuildRow, BindRow)
	self.list:SetPoint("TOPLEFT", 0, -y)
	self.list:SetPoint("BOTTOMRIGHT")
	self.list:SetEmptyText(L.EMPTY_DUNGEONS)
end

function DungeonsViewMixin:Refresh(now)
	local dungeons = History.Dungeons(now)
	local runs, bosses, seconds = 0, 0, 0
	local entries = {}
	for index, dungeon in ipairs(dungeons) do
		runs = runs + dungeon.runs
		bosses = bosses + dungeon.bosses
		seconds = seconds + dungeon.seconds
		entries[index] = { index = index, dungeon = dungeon }
	end
	local average = runs > 0 and L.PER_RUN:format(Format.Duration(seconds / runs)) or nil
	self.cards[1]:SetContent(
		Theme.Icon("zoneDungeon"),
		L.CARD_RUNS,
		Format.Integer(runs),
		Format.Count(#dungeons, L.COUNT_DUNGEONS)
	)
	self.cards[2]:SetContent(Theme.Icon("kills"), L.BOSSES_KILLED, Format.Integer(bosses))
	self.cards[3]:SetContent(Theme.Icon("duration"), L.CARD_TIME_INSIDE, Format.Duration(seconds), average)
	self.list:SetRows(entries, true)
end

-- Run times change with the session's data, which refreshes the view.
function DungeonsViewMixin:Tick() end

---@return table
function DungeonsView.New(parent)
	local frame = Mixin(CreateFrame("Frame", nil, parent), DungeonsViewMixin)
	frame:SetSize(parent:GetWidth(), parent:GetHeight())
	frame:SetPoint("TOPLEFT")
	frame:Build()
	return frame
end
