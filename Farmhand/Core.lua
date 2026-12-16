-- Farmhand: saved data, sessions, formatting and slash commands.
local ADDON, ns = ...
ns.name = ADDON

local HISTORY_MAX = 100
ns.QUALITY_FILTERS = {
    { value = 0, text = "All qualities", short = "All" },
    { value = 2, text = "Uncommon and up", short = "Uncommon+" },
    { value = 3, text = "Rare and up", short = "Rare+" },
    { value = 4, text = "Epic and up", short = "Epic+" },
}

local CHAR_DEFAULTS = { current = nil, history = {}, groupBy = "item", minQuality = 0, tab = "current" }
local ACCOUNT_DEFAULTS = { minimap = { angle = 220, hide = false }, point = nil, size = nil, opacity = 0.75 }

local function applyDefaults(t, d)
    for k, v in pairs(d) do
        if t[k] == nil and v ~= nil then
            if type(v) == "table" then
                t[k] = {}
                applyDefaults(t[k], v)
            else
                t[k] = v
            end
        elseif type(v) == "table" and type(t[k]) == "table" then
            applyDefaults(t[k], v)
        end
    end
end

function ns.Print(msg)
    print("|cffe0a030Farmhand|r: " .. tostring(msg))
end

local function ItemAPI(name)
    if C_Item and C_Item[name] then return C_Item[name] end
    return _G[name]
end
ns.ItemAPI = ItemAPI

-- issecretvalue only exists on clients with Midnight-style addon restrictions
function ns.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

-- ------------------------------------------------------------------ formatting

function ns.Money(copper)
    copper = math.floor(copper or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then return ("|cffffd100%dg|r %02ds"):format(g, s) end
    if s > 0 then return ("%ds %02dc"):format(s, c) end
    return ("%dc"):format(c)
end

function ns.Duration(sec)
    sec = math.floor(sec or 0)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    if h > 0 then return ("%dh %02dm"):format(h, m) end
    if m > 0 then return ("%dm"):format(m) end
    return ("%ds"):format(sec)
end

function ns.Date(t)
    return date("%a %d %b, %H:%M", t)
end

-- ------------------------------------------------------------------ sessions

function ns.NewSession()
    local s = {
        started = time(), played = 0, paused = false, logins = 1,
        gold = 0, items = {}, zoneGold = {}, name = nil,
    }
    ns.char.current = s
    return s
end

function ns.Current(create)
    if not ns.char.current and create then ns.NewSession() end
    return ns.char.current
end

-- vendor price per unit, filled in lazily when the client has the item cached
function ns.UnitPrice(item)
    if item.price then return item.price end
    local GetItemInfo = ItemAPI("GetItemInfo")
    if GetItemInfo then
        local ok, _, _, _, _, _, _, _, _, _, _, price = pcall(GetItemInfo, item.link or item.id)
        if ok and type(price) == "number" then
            item.price = price
            return price
        end
    end
    return nil
end

function ns.ItemValue(item)
    local p = ns.UnitPrice(item)
    return p and p * item.count or 0
end

-- totals: gold, itemValue, total, perHour
function ns.Totals(s)
    local value = 0
    for _, item in pairs(s.items) do value = value + ns.ItemValue(item) end
    local total = s.gold + value
    local per = (s.played or 0) >= 60 and (total / s.played * 3600) or 0
    return s.gold, value, total, per
end

-- Session name: the user's own, or the zone where it earned the most.
function ns.SessionName(s)
    if s.name and s.name ~= "" then return s.name end
    local byZone = {}
    for zone, g in pairs(s.zoneGold or {}) do byZone[zone] = g end
    for _, item in pairs(s.items) do
        local price = ns.UnitPrice(item) or 0
        for key, n in pairs(item.where) do
            local zone = key:match("^(.-)|") or key
            byZone[zone] = (byZone[zone] or 0) + price * n + 1  -- +1: any loot counts, even unpriced
        end
    end
    local best, bestV = nil, -1
    for zone, v in pairs(byZone) do
        if v > bestV then best, bestV = zone, v end
    end
    return best and (best .. " farm") or "Farming session"
end

function ns.EndSession()
    local s = ns.char.current
    if not s then return end
    -- freeze vendor values into the record so history totals never change
    for _, item in pairs(s.items) do ns.UnitPrice(item) end
    local gold, value, total = ns.Totals(s)
    s.ended = time()
    s.name = ns.SessionName(s)
    s.paused = nil
    table.insert(ns.char.history, 1, s)
    while #ns.char.history > HISTORY_MAX do table.remove(ns.char.history) end
    ns.char.current = nil
    ns.Print(("Session \"%s\" saved: %s in %s (%s gold, %s items)."):format(
        s.name, ns.Money(total), ns.Duration(s.played), ns.Money(gold), ns.Money(value)))
    if ns.RefreshUI then ns.RefreshUI() end
end

-- Start a session by hand so time (and gold per hour) counts before the first loot.
function ns.StartSession()
    if ns.char.current then
        ns.Print(("session \"%s\" is already running."):format(ns.SessionName(ns.char.current)))
        return
    end
    local s = ns.NewSession()
    s.manual = true
    ns.Print("session started. Time is counting.")
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.TogglePause()
    local s = ns.Current(true)
    s.paused = not s.paused
    ns.Print(s.paused and "paused: loot and time are not being recorded." or "recording again.")
    if ns.RefreshUI then ns.RefreshUI() end
end

-- ------------------------------------------------------------------ init

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    FarmhandDB = FarmhandDB or {}
    FarmhandCharDB = FarmhandCharDB or {}
    applyDefaults(FarmhandDB, ACCOUNT_DEFAULTS)
    applyDefaults(FarmhandCharDB, CHAR_DEFAULTS)
    ns.db, ns.char = FarmhandDB, FarmhandCharDB
    if ns.char.current then
        ns.char.current.logins = (ns.char.current.logins or 1) + 1
        ns.Print(("session \"%s\" continues: %s so far."):format(ns.SessionName(ns.char.current),
            ns.Money(select(3, ns.Totals(ns.char.current)))))
    end
    if ns.StartTracking then ns.StartTracking() end
    if ns.InitMinimap then ns.InitMinimap() end
end)

-- ------------------------------------------------------------------ slash

SLASH_FARMHAND1 = "/farm"
SLASH_FARMHAND2 = "/farmhand"
SlashCmdList.FARMHAND = function(msg)
    msg = ((msg or ""):match("^%s*(.-)%s*$")):lower()
    if msg == "" then
        ns.Toggle()
    elseif msg == "start" then
        ns.StartSession()
    elseif msg == "end" then
        if ns.char.current then StaticPopup_Show("FARMHAND_END_SESSION") else ns.Print("no session running.") end
    elseif msg == "pause" or msg == "resume" then
        ns.TogglePause()
    elseif msg == "minimap" then
        ns.db.minimap.hide = not ns.db.minimap.hide
        if ns.UpdateMinimap then ns.UpdateMinimap() end
    elseif msg == "reset" then
        ns.ResetWindow()
        ns.Print("window size and position reset.")
    elseif msg:match("^opacity") then
        local n = tonumber(msg:match("(%d+)"))
        if n then
            ns.db.opacity = math.max(10, math.min(100, n)) / 100
            if ns.ApplyOpacity then ns.ApplyOpacity() end
        end
        ns.Print(("background opacity %d%%"):format(math.floor((ns.db.opacity or 0.75) * 100 + 0.5)))
    else
        ns.Print("/farm - open or close the window")
        ns.Print("/farm start - start a session now, before your first loot")
        ns.Print("/farm end - end the session and save it to history")
        ns.Print("/farm pause - pause or resume recording")
        ns.Print("/farm minimap - show or hide the minimap button")
        ns.Print("/farm opacity 10-100 - background opacity (also in the window's gear menu)")
        ns.Print("/farm reset - reset the window's size and position")
    end
end

function Farmhand_OnAddonCompartmentClick() ns.Toggle() end
function Farmhand_OnAddonCompartmentEnter(_, button)
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:SetText("Farmhand")
    local s = ns.char and ns.char.current
    if s then
        local _, _, total, per = ns.Totals(s)
        GameTooltip:AddLine(ns.SessionName(s), 1, 1, 1)
        GameTooltip:AddDoubleLine("Total", ns.Money(total), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Per hour", ns.Money(per), 0.7, 0.7, 0.7, 1, 1, 1)
    else
        GameTooltip:AddLine("No session running. /farm start to begin.", 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end
function Farmhand_OnAddonCompartmentLeave() GameTooltip:Hide() end
