-- Offline test: loads Farmhand with a stubbed WoW API and plays through a farming session.
-- Run from the repo root:  lua5.1 tools/test_addon.lua
local failures = 0
local function check(cond, msg)
    if not cond then
        failures = failures + 1
        io.stderr:write("FAIL: " .. msg .. "\n")
    end
end

-- ------------------------------------------------------------ mock widgets
local Mock, methods, allObjects = {}, {}, {}
Mock.__index = function(t, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:match("^[A-Z]") then return function() return nil end end
    return nil
end
local function newObj(kind, name)
    local o = setmetatable({ __kind = kind, scripts = {}, events = {}, shown = true, w = 0, h = 0, text = "" }, Mock)
    allObjects[#allObjects + 1] = o
    if name then _G[name] = o end
    return o
end
function methods:SetSize(w, h) self.w, self.h = w, h end
function methods:SetWidth(w) self.w = w end
function methods:SetHeight(h) self.h = h end
function methods:GetWidth() return self.w end
function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() self.shown = false end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:CreateFontString() return newObj("FontString") end
function methods:CreateTexture() return newObj("Texture") end
function methods:GetFontString() local fs = rawget(self, "fs") or newObj("FontString"); rawset(self, "fs", fs); return fs end
function methods:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function methods:SetPoint(...) self.pointArgs = { ... } end
function methods:GetPointArgs()
    local a = self.pointArgs or {}
    -- normalise SetPoint(point, relTo, relPoint, x, y) and SetPoint(point, x, y)
    if type(a[2]) == "number" then return a[1], nil, a[1], a[2], a[3] end
    return a[1], a[2], a[3], a[4], a[5]
end
function methods:ClearAllPoints() self.pointArgs = nil end
function methods:SetTexture(t) self.texture = t end
function methods:SetNormalTexture(t) self.normal = t end
function methods:RegisterEvent(e)
    if e == "COMBAT_LOG_EVENT_UNFILTERED" then error("restricted") end
    self.events[e] = true
end
function methods:AddLine(t) self.lines = self.lines or {}; table.insert(self.lines, t) end
function methods:AddDoubleLine(a, b) self.lines = self.lines or {}; table.insert(self.lines, tostring(a) .. " || " .. tostring(b)) end
function methods:SetOwner() self.lines = {} end
function methods:SetHyperlink(l) self.lines = { l } end
function methods:SetValue(v) self.value = v; if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end end
function methods:GetValue() return self.value end
function methods:GetFrameLevel() return 1 end
function methods:GetHeight() return self.h end
function methods:SetBackdropColor(r, g, b, a) self.bgAlpha = a end
function methods:StartSizing() self.sizing = true end
function methods:StopMovingOrSizing() self.sizing = false end

function CreateFrame(kind, name, parent, template)
    local o = newObj(kind, name)
    if template == "BasicFrameTemplateWithInset" then o.TitleText = newObj("FontString") end
    return o
end
local function fire(event, ...)
    for _, o in ipairs(allObjects) do
        if o.events[event] and o.scripts.OnEvent then o.scripts.OnEvent(o, event, ...) end
    end
end

-- ------------------------------------------------------------ mock API
UIParent, Minimap, GameTooltip = newObj("Frame"), newObj("Frame"), newObj("GameTooltip")
Minimap.w = 140
UISpecialFrames, StaticPopupDialogs = {}, {}
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
local now = 1000
function GetTime() return now end
local clock = 1765900000
function time() return clock end
date = os.date
local tickers = {}
C_Timer = { After = function(_, fn) fn() end, NewTicker = function(_, fn) table.insert(tickers, fn) end }
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [3] = { r = 0, g = 0.44, b = 0.87 } }
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local zone = "Eastern Plaguelands"
function GetInstanceInfo() return zone, "none" end
function GetRealZoneText() return zone end
-- units: token -> { name, guid, dead, tapDenied, player, friendly, ctype }
local units = {}
local lootGUID = "Creature-0-1-2-3-4-100"
local function setTarget(name, guid)
    if not name then units.target = nil return end
    units.target = { name = name, guid = guid, dead = true }
    lootGUID = guid
end
function UnitExists(u) return units[u] ~= nil end
function UnitIsDead(u) return units[u] and units[u].dead end
function UnitName(u) return units[u] and units[u].name end
function UnitGUID(u) return units[u] and units[u].guid end
function UnitIsPlayer(u) return units[u] and units[u].player or false end
function UnitPlayerControlled(u) return units[u] and units[u].player or false end
function UnitCanAttack(_, u) return units[u] and not units[u].friendly end
function UnitIsTapDenied(u) return units[u] and units[u].tapDenied or false end
function UnitCreatureType(u) return units[u] and units[u].ctype or "Undead" end
local afk = false
function UnitIsAFK() return afk end
local money = 50000
function GetMoney() return money end
local lootSlots = {}
function GetNumLootItems() return #lootSlots end
function GetLootSlotLink(i) return lootSlots[i] and lootSlots[i].link end
function GetLootSlotInfo(i) return "tex", "name", lootSlots[i] and lootSlots[i].count end
function GetLootSourceInfo() return lootGUID end
-- a newer client: registering the combat log is refused
CombatLogGetCurrentEventInfo = function() return 0, "PARTY_KILL" end
function IsModifiedClick() return false end
local secret = {}
function issecretvalue(v) return secret[v] == true end
local popups = {}
function StaticPopup_Show(which, a, b, data)
    local d = StaticPopupDialogs[which]
    local dlg = { data = data, EditBox = newObj("EditBox") }
    if d.OnShow then d.OnShow(dlg, data) end
    popups[which] = dlg
    return dlg
end
local function acceptPopup(which) local d = popups[which]; StaticPopupDialogs[which].OnAccept(d, d.data) end

-- items: id -> name, quality, icon, sell price
local ITEMS = {
    [14047] = { "Runecloth", 1, "Interface\\Icons\\cloth", 25 },
    [13446] = { "Major Healing Potion", 1, "Interface\\Icons\\potion", 0 },
    [12811] = { "Righteous Orb", 2, "Interface\\Icons\\orb", 2000 },
    [18000] = { "Uncached Thing", nil, nil, nil },
}
local function link(id) return ("|cffffffff|Hitem:%d::::::::60:::::|h[%s]|h|r"):format(id, ITEMS[id][1]) end
C_Item = {
    GetItemInfo = function(x)
        local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
        local v = ITEMS[id]
        if not v or not v[4] then return nil end
        return v[1], link(id), v[2], 60, 0, "", "", 20, "", v[3], v[4]
    end,
    GetItemIconByID = function(id) return ITEMS[id] and ITEMS[id][3] end,
}
local printed = {}
local print_orig = print
function print(...) table.insert(printed, table.concat({ ... }, " ")) end
SlashCmdList = {}
local function tick(sec) now = now + sec; for _, fn in ipairs(tickers) do fn() end end

-- ------------------------------------------------------------ load
local function loadAddon()
    allObjects = {}
    tickers = {}
    local ns = {}
    local toc = io.open("Farmhand/Farmhand.toc"):read("*a")
    for file in toc:gmatch("\n([%w_]+%.lua)") do
        assert(loadfile("Farmhand/" .. file))("Farmhand", ns)
    end
    fire("PLAYER_LOGIN")
    return ns
end

local ns = loadAddon()
check(ns.char.current == nil, "no session before any loot")

-- loot a mob: open window, gold, two items
setTarget("Scourge Warrior", "Creature-0-1-2-3-4-101")
lootSlots = { { link = link(14047), count = 3 }, { link = link(12811), count = 1 } }
fire("LOOT_OPENED")
money = money + 1234; fire("PLAYER_MONEY")
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(14047) .. "x3.")
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(12811) .. ".")
fire("LOOT_CLOSED")
setTarget(nil)
local s = ns.char.current
check(s ~= nil, "session starts with first loot")
check(s.gold == 1234, "gold looted recorded: " .. tostring(s and s.gold))
check(s.items[14047] and s.items[14047].count == 3, "stack of 3 runecloth")
check(s.items[14047].where["Eastern Plaguelands|Scourge Warrior"] == 3, "where = zone + mob")
check(s.items[12811].count == 1, "righteous orb")

check(s.killCount == 1 and s.kills["Scourge Warrior"].n == 1, "looted corpse counts as a kill")
check(s.goldBySource["Scourge Warrior"] == 1234, "gold credited to the mob")

-- kills seen as they happen: target, nameplates; dedupe with loot; exclusions
check(ns.combatLog == false, "combat log refused on a newer client, unit watching used")
units.nameplate3 = { name = "Scourge Warrior", guid = "Creature-0-1-2-3-4-201", dead = false }
fire("UNIT_HEALTH", "nameplate3")
check(s.killCount == 1, "alive mob not counted")
units.nameplate3.dead = true
fire("UNIT_HEALTH", "nameplate3")
fire("UNIT_HEALTH", "nameplate3")
fire("NAME_PLATE_UNIT_REMOVED", "nameplate3")
check(s.kills["Scourge Warrior"].n == 2 and s.killCount == 2, "nameplate death counted once")
units.nameplate4 = { name = "Plaguebat", guid = "Creature-0-1-2-3-4-202", dead = true, tapDenied = true }
fire("UNIT_HEALTH", "nameplate4")
check(not s.kills["Plaguebat"], "mob tagged by someone else not counted")
units.nameplate5 = { name = "Rat", guid = "Creature-0-1-2-3-4-203", dead = true, ctype = "Critter" }
units.nameplate6 = { name = "Enemy Player", guid = "Player-1-2", dead = true, player = true }
units.nameplate7 = { name = "Secret Mob", guid = "Creature-0-1-2-3-4-204", dead = "SECRET-DEAD" }
secret["SECRET-DEAD"] = true
units.party1 = { name = "Scourge Warrior", guid = "Creature-0-1-2-3-4-205", dead = true }
for _, u in ipairs({ "nameplate5", "nameplate6", "nameplate7", "party1" }) do fire("UNIT_HEALTH", u) end
check(s.killCount == 2, "critters, players, secret states and unwatched units not counted")
units.mouseover = { name = "Scourge Warrior", guid = "Creature-0-1-2-3-4-206", dead = true }
fire("UNIT_HEALTH", "mouseover")
check(s.killCount == 3, "mouseover death counted")
-- looting a corpse we already counted doesn't count again, and names the loot
units.mouseover = nil
lootGUID = "Creature-0-1-2-3-4-201"
lootSlots = { { link = link(14047), count = 2 } }
fire("LOOT_OPENED")
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(14047) .. "x2.")
fire("LOOT_CLOSED")
check(s.killCount == 3, "loot from a counted kill doesn't double count")
check(s.items[14047].where["Eastern Plaguelands|Scourge Warrior"] == 5, "loot named after the mob that died")
now = now + 10

-- money not from looting (e.g. quest reward / vendor) is ignored
now = now + 10
money = money + 50000; fire("PLAYER_MONEY")
check(s.gold == 1234, "non-loot money ignored")

-- other players' loot messages are ignored
fire("CHAT_MSG_LOOT", "Bob receives loot: " .. link(14047) .. ".")
check(s.items[14047].count == 5, "other players' loot ignored")

-- loot during a boss encounter: chat message is secret, use the loot window slot
zone = "Stratholme"
setTarget("Baron Rivendare", "Creature-0-1-2-3-4-102")
lootSlots = { { link = link(12811), count = 2 } }
fire("LOOT_OPENED")
fire("LOOT_SLOT_CLEARED", 1)
local secretMsg = "SECRET-MESSAGE"
secret[secretMsg] = true
fire("CHAT_MSG_LOOT", secretMsg)
fire("LOOT_CLOSED")
check(s.items[12811].count == 3, "secret chat falls back to looted slot: " .. s.items[12811].count)
check(s.items[12811].where["Stratholme|Baron Rivendare"] == 2, "secret loot keeps its source")

-- uncached item: counted, value unknown
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(18000) .. ".")
check(s.items[18000] and s.items[18000].count == 1, "uncached item recorded")

-- time: 2 hours played, 10 minutes AFK not counted, pause stops time and loot
tick(1)
local base = s.played
for _ = 1, 7200 do tick(1) end
check(math.abs(s.played - base - 7200) < 0.01, "played time counts while logged in: " .. s.played)
afk = true; for _ = 1, 600 do tick(1) end; afk = false
check(math.abs(s.played - base - 7200) < 0.01, "AFK time not counted")
ns.TogglePause()
for _ = 1, 100 do tick(1) end
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(14047) .. ".")
check(s.items[14047].count == 5 and math.abs(s.played - base - 7200) < 0.01, "pause stops loot and time")
ns.TogglePause()

-- totals: gold 1234 + runecloth 5*25 + orb 3*2000 = 7359; per hour over ~2h
local gold, value, total, per = ns.Totals(s)
check(gold == 1234 and value == 6125 and total == 7359, ("totals %d %d %d"):format(gold, value, total))
check(per > 3600 and per < 3700, "gold per hour about 3650: " .. per)
check(ns.SessionName(s) == "Stratholme farm", "auto name from best zone: " .. ns.SessionName(s))

-- log off and back on: the session survives
local saved = FarmhandCharDB
ns = loadAddon()
check(ns.char == saved and ns.char.current == s, "session survives relog")
check(s.logins == 2, "login counted: " .. tostring(s.logins))

-- UI
SlashCmdList.FARMHAND("")
local f = ns.frame
check(f and f:IsShown(), "window opens")
local escCloses = false
for _, n in ipairs(UISpecialFrames) do if n == "FarmhandFrame" then escCloses = true end end
check(not escCloses, "Escape doesn't close the window")
check(f.mTotal.value.text:find("73s"), "total metric shown: " .. f.mTotal.value.text)
check(f.state.text:find("Recording"), "recording state")
local visible = 0
for _, r in ipairs(f.list.rows) do if r.shown then visible = visible + 1 end end
if visible ~= 3 then for i, r in ipairs(f.list.rows) do io.stderr:write(i, " ", tostring(r.shown), " ", r.name.text, "\n") end end
check(visible == 3, "3 item rows, got " .. visible)
check(f.list.rows[1].name.text == "Righteous Orb", "sorted by value: " .. f.list.rows[1].name.text)
f.gWhere.scripts.OnClick(f.gWhere)
local headers = 0
for _, r in ipairs(f.list.rows) do if r.shown and r.header.text ~= "" then headers = headers + 1 end end
check(headers == 2, "two zone headers when grouped by where, got " .. headers)
f.qBtn.scripts.OnClick(f.qBtn) -- Uncommon and up
visible = 0
for _, r in ipairs(f.list.rows) do if r.shown and r.header.text == "" then visible = visible + 1 end end
check(visible == 2, "quality filter leaves the orb in two zones, got " .. visible)
ns.char.minQuality, ns.char.groupBy = 0, "item"
ns.RefreshUI()

-- window: semi-transparent by default, opacity slider and command, resizing
check(math.abs(f.bgAlpha - 0.75) < 0.001, "default background opacity 75%: " .. tostring(f.bgAlpha))
check(f.opText.text == "Background opacity: 75%", "opacity label")
f.opSlider:SetValue(0.4)
check(ns.db.opacity == 0.4 and math.abs(f.bgAlpha - 0.4) < 0.001, "slider changes opacity")
SlashCmdList.FARMHAND("opacity 90")
check(ns.db.opacity == 0.9 and math.abs(f.bgAlpha - 0.9) < 0.001 and f.opSlider.value == 0.9, "/farm opacity 90")
SlashCmdList.FARMHAND("opacity 3")
check(ns.db.opacity == 0.1, "opacity clamped to 10%")
f:SetSize(700, 620)
f.scripts.OnSizeChanged(f)
check(math.abs(f.mGold.w - (700 - 42) / 4) < 0.01 and f.list.content.w == 644, "layout follows new width")
-- narrow window: totals go 2 x 2, text is capped to the tile, controls use short labels
f:SetSize(380, 420)
f.scripts.OnSizeChanged(f)
local mw = (380 - 24 - 6) / 2
check(math.abs(f.mGold.w - mw) < 0.01 and math.abs(f.mItems.label.w - (mw - 12)) < 0.01, "2 x 2 tiles with capped text")
local _, _, _, x, y = f.mTotal:GetPointArgs()
check(x == 0 and y == -86, "Total tile on the second row: " .. tostring(x) .. "," .. tostring(y))
check(f.gWhere.text == "Where" and f.qBtn.text == "All", "short control labels when narrow")
check(f.hdrHeight == 154, "header grows for two rows: " .. tostring(f.hdrHeight))
f:SetSize(700, 620)
f.scripts.OnSizeChanged(f)
check(f.gWhere.text == "Where it dropped" and f.qBtn.text == "All qualities", "full labels when wide")
local _, _, _, x2, y2 = f.mHour:GetPointArgs()
check(y2 == -40 and x2 > 400, "4 tiles in one row when wide")
f.grip.scripts.OnMouseDown(f.grip)
check(f.sizing, "grip starts sizing")
f.grip.scripts.OnMouseUp(f.grip)
check(ns.db.size and ns.db.size[1] == 700 and ns.db.size[2] == 620, "size saved")
local gearBtn
for _, o in ipairs(allObjects) do if o.scripts.OnClick and o.normal == "Interface\\Buttons\\UI-OptionsButton" then gearBtn = o end end

-- kills view: one row per mob type, tooltip with per-kill value and drop rates
check(f.info.text:find("4 kills"), "info line shows kills: " .. f.info.text)
f.gKills.scripts.OnClick(f.gKills)
check(f.list.rows[1].shown and f.list.rows[1].name.text == "Scourge Warrior" and f.list.rows[1].count.text == "x3",
    "Scourge Warrior row with 3 kills")
check(f.list.rows[2].shown and f.list.rows[2].name.text == "Baron Rivendare", "Baron row")
check(not f.list.rows[3] or not f.list.rows[3].shown, "only mob types that died")
check(not f.qBtn.shown, "quality filter hidden in kills view")
f.list.rows[1].scripts.OnEnter(f.list.rows[1])
local kt = table.concat(GameTooltip.lines, "\n")
check(kt:find("Killed || 3", 1, true) and kt:find("Runecloth || x5  1.7 per kill", 1, true) and kt:find("Righteous Orb || x1  33.3%", 1, true),
    "kill tooltip with drop rates:\n" .. kt)
local kills, kgold, kval = ns.MobStats(s, "Scourge Warrior")
check(kills == 3 and kgold == 1234 and kval == 5 * 25 + 2000, "mob stats")
f.gItem.scripts.OnClick(f.gItem)

-- tooltip on a row lists where it dropped
local row = f.list.rows[1]
row.scripts.OnEnter(row)
check(table.concat(GameTooltip.lines, "\n"):find("Baron Rivendare %- Stratholme"), "row tooltip shows sources")

-- rename
local dlg = StaticPopup_Show("FARMHAND_RENAME", nil, nil, s)
dlg.EditBox.text = "Strat with Bob"
acceptPopup("FARMHAND_RENAME")
check(ns.SessionName(s) == "Strat with Bob", "rename")

-- end session
SlashCmdList.FARMHAND("end")
acceptPopup("FARMHAND_END_SESSION")
check(ns.char.current == nil and #ns.char.history == 1, "session archived")
check(ns.char.history[1].name == "Strat with Bob" and ns.char.history[1].ended, "history keeps name and end time")
check(f.empty.text:find("No session running"), "current tab empty after ending")

-- history tab, detail, delete
f.tabHis.scripts.OnClick(f.tabHis)
check(f.list.rows[1].shown and f.list.rows[1].name.text == "Strat with Bob", "history row")
f.list.rows[1].scripts.OnClick(f.list.rows[1], "LeftButton")
check(f.backBtn.shown and f.nameText.text == "Strat with Bob" and f.state.text:find("Ended"), "history detail view")
f.backBtn.scripts.OnClick(f.backBtn)
f.list.rows[1].scripts.OnClick(f.list.rows[1], "RightButton")
acceptPopup("FARMHAND_DELETE")
check(#ns.char.history == 0, "history entry deleted")

-- size and opacity survive a relog; reset restores the default size
ns = loadAddon()
SlashCmdList.FARMHAND("")
f = ns.frame
check(f.w == 700 and f.h == 620, "saved size restored after relog")
check(math.abs(f.bgAlpha - 0.1) < 0.001, "saved opacity restored after relog")
check(gearBtn ~= nil, "gear button exists")
SlashCmdList.FARMHAND("reset")
check(f.w == 560 and f.h == 560 and ns.db.size == nil, "reset restores default size")

-- manual start: the clock runs before any loot, and loot joins that session
check(f.startBtn.shown and f.empty.text:find("Start session"), "Start session button when no session")
f.tabCur.scripts.OnClick(f.tabCur)
f.startBtn.scripts.OnClick(f.startBtn)
local m = ns.char.current
check(m and m.manual and next(m.items) == nil and m.gold == 0, "manual session starts empty")
check(not f.startBtn.shown and f.endBtn.shown and f.empty.text == "Nothing looted yet.", "session view after manual start")
tick(1); for _ = 1, 600 do tick(1) end
check(math.abs(m.played - 600) < 1.01, "time counts before first loot: " .. m.played)
SlashCmdList.FARMHAND("start")
check(ns.char.current == m, "/farm start doesn't replace a running session")
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(12811) .. ".")
check(m.items[12811] and m.items[12811].count == 1, "first loot joins the manual session")
local _, _, tot, ph = ns.Totals(m)
check(tot == 2000 and math.abs(ph - 12000) < 25, "gold per hour includes the time before first loot: " .. ph)
SlashCmdList.FARMHAND("end"); acceptPopup("FARMHAND_END_SESSION")
check(f.startBtn.shown, "Start session button back after ending")

-- next loot starts a fresh session
fire("LOOT_OPENED")
fire("CHAT_MSG_LOOT", "You receive loot: " .. link(14047) .. ".")
check(ns.char.current and ns.char.current ~= s and ns.char.current.items[14047].count == 1, "new session on next loot")

SlashCmdList.FARMHAND("help")
SlashCmdList.FARMHAND("minimap")
Farmhand_OnAddonCompartmentEnter(nil, Minimap)

print_orig(failures == 0 and "all checks passed" or (failures .. " check(s) failed"))
os.exit(failures == 0 and 0 or 1)
