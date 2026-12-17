-- Farmhand: recording loot, gold and played time into the current session.
local _, ns = ...

local LOOT_PATTERNS = {}
local lootOpen, lootClosedAt, lastMoney = false, 0, nil
local currentSource = nil            -- where the open loot window's loot came from
local slotItems = {}                 -- loot window slot -> { link, count } snapshot
local clearedQueue = {}              -- recently looted slots, for when chat is locked down

-- Turn a global format string like "You receive loot: %s." into a Lua pattern.
local function toPattern(fmt)
    fmt = fmt:gsub("%%%d%$", "%%")                       -- positional "%1$s" -> "%s"
    local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local function buildPatterns()
    -- multiple versions first so "x3" isn't swallowed by the plain pattern
    for _, key in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF" }) do
        local fmt = _G[key]
        if type(fmt) == "string" then table.insert(LOOT_PATTERNS, toPattern(fmt)) end
    end
    if #LOOT_PATTERNS == 0 then
        LOOT_PATTERNS = { "^You receive loot: (.+)x(%d+)%.$", "^You receive loot: (.+)%.$" }
    end
end

local function zoneName()
    local inst, kind = GetInstanceInfo()
    if kind and kind ~= "none" and inst and inst ~= "" then return inst end
    return GetRealZoneText() or GetZoneText() or "Unknown"
end
ns.ZoneName = zoneName

local function safeName(unit)
    if not UnitExists(unit) then return nil end
    local name = UnitName(unit)
    if not name or ns.IsSecret(name) then return nil end
    return name
end

-- Work out what the open loot window came from.
local function lootSource()
    -- corpses: count any we didn't see die, and name the loot after the mob
    if ns.KillsFromLoot then
        local name = ns.KillsFromLoot()
        if name then return name end
    end
    if UnitExists("target") and UnitIsDead("target") then
        local n = safeName("target")
        if n then return n end
    end
    if UnitExists("mouseover") and UnitIsDead("mouseover") then
        local n = safeName("mouseover")
        if n then return n end
    end
    if GetLootSourceInfo and (GetNumLootItems() or 0) > 0 then
        local ok, guid = pcall(GetLootSourceInfo, 1)
        if ok and type(guid) == "string" and not ns.IsSecret(guid) then
            local kind = guid:match("^(%a+)")
            if kind == "GameObject" then return "Chest or node" end
            if kind == "Item" then return "Opened or disenchanted item" end
            if kind == "Creature" or kind == "Vehicle" then return "Mob" end
        end
    end
    if IsFishingLoot and IsFishingLoot() then return "Fishing" end
    return "Other"
end

local function recentSource()
    if lootOpen or (GetTime() - lootClosedAt) < 3 then return currentSource or "Other" end
    return "Other"
end

-- Add an item to the current session.
function ns.RecordItem(link, count, source)
    local s = ns.Current(true)
    if s.paused then return end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    local name = link:match("%[(.-)%]") or ("item:" .. id)
    local item = s.items[id]
    if not item then
        local GetItemInfo = ns.ItemAPI("GetItemInfo")
        local quality, icon
        if GetItemInfo then
            local ok, _, _, q, _, _, _, _, _, _, tex = pcall(GetItemInfo, link)
            if ok then quality, icon = q, tex end
        end
        if not icon then
            local GetIcon = ns.ItemAPI("GetItemIconByID")
            if GetIcon then
                local ok, tex = pcall(GetIcon, id)
                if ok then icon = tex end
            end
        end
        item = { id = id, link = link, name = name, quality = quality, icon = icon, count = 0, where = {} }
        s.items[id] = item
    end
    item.count = item.count + count
    local zone = zoneName()
    local key = zone .. "|" .. (source or "Other")
    item.where[key] = (item.where[key] or 0) + count
    if ns.RequestRefresh then ns.RequestRefresh() end
end

function ns.RecordGold(copper)
    local s = ns.Current(true)
    if s.paused or copper <= 0 then return end
    s.gold = s.gold + copper
    local zone = zoneName()
    s.zoneGold[zone] = (s.zoneGold[zone] or 0) + copper
    local src = recentSource()
    s.goldBySource = s.goldBySource or {}
    s.goldBySource[src] = (s.goldBySource[src] or 0) + copper
    if ns.RequestRefresh then ns.RequestRefresh() end
end

local function onLootMessage(msg)
    if ns.IsSecret(msg) then
        -- chat is locked down (boss encounter / Mythic+): use the slot we saw being looted
        local now = GetTime()
        while clearedQueue[1] and now - clearedQueue[1].t > 5 do table.remove(clearedQueue, 1) end
        local q = table.remove(clearedQueue, 1)
        if q then ns.RecordItem(q.link, q.count, q.source) end
        return
    end
    for _, pat in ipairs(LOOT_PATTERNS) do
        local link, count = msg:match(pat)
        if link then
            ns.RecordItem(link, tonumber(count) or 1, recentSource())
            return
        end
    end
end

local function snapshotLoot()
    wipe(slotItems)
    for slot = 1, (GetNumLootItems() or 0) do
        local link = GetLootSlotLink(slot)
        if link and not ns.IsSecret(link) then
            local _, _, quantity = GetLootSlotInfo(slot)
            slotItems[slot] = { link = link, count = tonumber(quantity) or 1 }
        end
    end
end

-- ------------------------------------------------------------------ time

local lastTick
local function tick()
    local now = GetTime()
    local dt = lastTick and (now - lastTick) or 0
    lastTick = now
    local s = ns.char and ns.char.current
    if not s or s.paused or dt <= 0 or dt > 10 then return end
    if UnitIsAFK and UnitIsAFK("player") then return end
    s.played = (s.played or 0) + dt
end

-- ------------------------------------------------------------------ events

function ns.StartTracking()
    buildPatterns()
    lastMoney = GetMoney()
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "CHAT_MSG_LOOT", "LOOT_OPENED", "LOOT_READY", "LOOT_SLOT_CLEARED", "LOOT_CLOSED",
        "PLAYER_MONEY", "GET_ITEM_INFO_RECEIVED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_LOOT" then
            onLootMessage(...)
        elseif event == "LOOT_OPENED" or event == "LOOT_READY" then
            if not lootOpen then currentSource = lootSource() end
            lootOpen = true
            snapshotLoot()
        elseif event == "LOOT_SLOT_CLEARED" then
            local slot = ...
            local it = slotItems[slot]
            if it then
                table.insert(clearedQueue, { link = it.link, count = it.count, source = currentSource, t = GetTime() })
                slotItems[slot] = nil
            end
        elseif event == "LOOT_CLOSED" then
            lootOpen = false
            lootClosedAt = GetTime()
        elseif event == "PLAYER_MONEY" then
            local now = GetMoney()
            local delta = now - (lastMoney or now)
            lastMoney = now
            if delta > 0 and (lootOpen or GetTime() - lootClosedAt < 1) then ns.RecordGold(delta) end
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            if ns.RequestRefresh then ns.RequestRefresh() end
        end
    end)
    if ns.StartKillTracking then ns.StartKillTracking() end
    lastTick = GetTime()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, tick) end
    ns._tick = tick -- for tests
end
