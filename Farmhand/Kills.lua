-- Farmhand: counting the mobs you and your group kill.
--
-- The combat log is the classic way to do this, but newer clients block addons from it.
-- So we try it, and also watch units we can see (target, focus, mouseover, nameplates):
-- when one dies and it was tagged by you or your group, it's your kill. Corpses you loot
-- count too. Each mob (GUID) is only counted once, whichever route sees it first.
local _, ns = ...

local recent = {}        -- guid -> { name = ..., t = GetTime() }
local RECENT_KEEP = 900  -- seconds to remember a kill, for dedupe and naming loot

local function plain(v)
    return v ~= nil and not ns.IsSecret(v)
end

local function isMobGUID(guid)
    if not plain(guid) or type(guid) ~= "string" then return false end
    local kind = guid:match("^(%a+)")
    return kind == "Creature" or kind == "Vehicle"
end

local function purge()
    local now = GetTime()
    for guid, k in pairs(recent) do
        if now - k.t > RECENT_KEEP then recent[guid] = nil end
    end
end

-- Name of a mob we recently saw die, for labelling its loot.
function ns.KillName(guid)
    local k = plain(guid) and recent[guid]
    return k and k.name or nil
end

function ns.RecordKill(guid, name)
    if not isMobGUID(guid) or not plain(name) or name == "" then return false end
    if recent[guid] then return false end
    recent[guid] = { name = name, t = GetTime() }
    local s = ns.Current(true)
    if s.paused then return false end
    s.kills = s.kills or {}
    local k = s.kills[name]
    if not k then
        k = { n = 0, zones = {} }
        s.kills[name] = k
    end
    k.n = k.n + 1
    local zone = ns.ZoneName()
    k.zones[zone] = (k.zones[zone] or 0) + 1
    s.killCount = (s.killCount or 0) + 1
    if ns.RequestRefresh then ns.RequestRefresh() end
    return true
end

-- A unit we can see: count it if it's a dead enemy mob tagged by you or your group.
local function checkUnit(unit)
    if not unit or not UnitExists(unit) then return end
    local dead = UnitIsDead(unit)
    if not plain(dead) or not dead then return end
    if UnitIsPlayer(unit) or UnitPlayerControlled and UnitPlayerControlled(unit) then return end
    local attackable = UnitCanAttack("player", unit)
    if plain(attackable) and not attackable then return end
    if UnitIsTapDenied then
        local denied = UnitIsTapDenied(unit)
        if not plain(denied) or denied then return end
    end
    if UnitCreatureType and UnitCreatureType(unit) == "Critter" then return end
    ns.RecordKill(UnitGUID(unit), UnitName(unit))
end
ns.CheckUnitForKill = checkUnit

local WATCHED = { target = true, focus = true, mouseover = true }
local function watched(unit)
    return unit and (WATCHED[unit] or unit:match("^nameplate%d+$")) and true or false
end

-- Count mobs whose corpses you loot, in case we didn't see them die.
function ns.KillsFromLoot()
    if not GetLootSourceInfo then return nil end
    local firstName
    for slot = 1, (GetNumLootItems() or 0) do
        local ok, guid = pcall(GetLootSourceInfo, slot)
        if ok and isMobGUID(guid) then
            local name = ns.KillName(guid)
            if not name then
                -- name it from whichever dead unit we're pointing at
                for _, u in ipairs({ "target", "mouseover" }) do
                    if UnitExists(u) and plain(UnitGUID(u)) and UnitGUID(u) == guid then
                        name = UnitName(u)
                    end
                end
                if plain(name) then ns.RecordKill(guid, name) end
            end
            firstName = firstName or (plain(name) and name or nil)
        end
    end
    return firstName
end

function ns.StartKillTracking()
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "UNIT_HEALTH", "UNIT_FLAGS", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    -- Older clients still let addons read the combat log; newer ones refuse to register it.
    ns.combatLog = pcall(ev.RegisterEvent, ev, "COMBAT_LOG_EVENT_UNFILTERED") and CombatLogGetCurrentEventInfo ~= nil
    ev:SetScript("OnEvent", function(_, event, unit)
        if event == "COMBAT_LOG_EVENT_UNFILTERED" then
            local ok, _, sub, _, _, _, _, _, destGUID, destName = pcall(CombatLogGetCurrentEventInfo)
            if ok and plain(sub) and sub == "PARTY_KILL" then ns.RecordKill(destGUID, destName) end
        elseif event == "PLAYER_TARGET_CHANGED" then
            checkUnit("target")
        elseif watched(unit) then
            checkUnit(unit)
        end
    end)
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, purge) end
end

-- ------------------------------------------------------------------ stats

-- Everything a session got from one mob type: kills, gold, item value and drops.
function ns.MobStats(s, name)
    local k = s.kills and s.kills[name]
    local kills = k and k.n or 0
    local gold = s.goldBySource and s.goldBySource[name] or 0
    local value, drops = 0, {}
    for _, item in pairs(s.items) do
        local n = 0
        for key, c in pairs(item.where) do
            if key:match("|(.*)$") == name then n = n + c end
        end
        if n > 0 then
            value = value + (ns.UnitPrice(item) or 0) * n
            drops[#drops + 1] = { item = item, count = n }
        end
    end
    table.sort(drops, function(a, b) return a.count > b.count end)
    return kills, gold, value, drops
end
