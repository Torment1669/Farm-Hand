-- Farmhand: main window with the current session, history and session details.
local _, ns = ...

local W, H = 560, 560
local ROW_H = 30
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local view = { tab = "current", detail = nil } -- detail: index into history

-- ------------------------------------------------------------------ popups

StaticPopupDialogs["FARMHAND_END_SESSION"] = {
    text = "End this session and save it to History?\nA new one starts when you click Start session or loot something.",
    button1 = "End and save",
    button2 = "Keep going",
    OnAccept = function() ns.EndSession() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["FARMHAND_RENAME"] = {
    text = "Name this session:",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    maxLetters = 40,
    OnShow = function(self, data)
        local eb = self.EditBox or self.editBox
        if eb and data then eb:SetText(ns.SessionName(data)); eb:HighlightText() end
    end,
    OnAccept = function(self, data)
        local eb = self.EditBox or self.editBox
        if eb and data then
            local t = (eb:GetText() or ""):match("^%s*(.-)%s*$")
            data.name = t ~= "" and t or nil
            ns.RefreshUI()
        end
    end,
    EditBoxOnEnterPressed = function(self)
        local parent = self:GetParent()
        StaticPopupDialogs["FARMHAND_RENAME"].OnAccept(parent, parent.data)
        parent:Hide()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["FARMHAND_DELETE"] = {
    text = "Delete \"%s\" from History? This can't be undone.",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, index)
        if index and ns.char.history[index] then
            table.remove(ns.char.history, index)
            view.detail = nil
            ns.RefreshUI()
        end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- ------------------------------------------------------------------ helpers

local function button(parent, w, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    function b:SetSelected(on)
        if on then self:LockHighlight() else self:UnlockHighlight() end
        local fs = self:GetFontString()
        if fs then fs:SetTextColor(on and 1 or 1, on and 0.82 or 1, on and 0 or 1) end
    end
    return b
end

local function qualityColor(q)
    if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
        local c = ITEM_QUALITY_COLORS[q]
        return c.r, c.g, c.b
    end
    return 1, 1, 1
end

local function metric(parent, label, x, w)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetSize(w, 40)
    box:SetPoint("TOPLEFT", x, -64)
    box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    box:SetBackdropColor(1, 1, 1, 0.05)
    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.label:SetPoint("TOPLEFT", 6, -5)
    box.label:SetText(label)
    box.value = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.value:SetPoint("BOTTOMLEFT", 6, 6)
    -- keep both lines inside the tile; anything too long ends in "..."
    for _, fs in ipairs({ box.label, box.value }) do
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
    end
    return box
end

-- ------------------------------------------------------------------ list rows

local function CreateRow(content)
    local r = CreateFrame("Button", nil, content)
    r:SetHeight(ROW_H)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(24, 24)
    r.icon:SetPoint("LEFT", 4, 0)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -1)
    r.name:SetPoint("RIGHT", r, "RIGHT", -120, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -120, 0)
    r.sub:SetJustifyH("LEFT")
    r.sub:SetWordWrap(false)
    r.count = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.count:SetPoint("RIGHT", r, "RIGHT", -78, 0)
    r.value = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.value:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.value:SetJustifyH("RIGHT")
    r.header = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.header:SetPoint("LEFT", 6, 0)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(1, 1, 1, 0.06)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r:SetScript("OnEnter", function(self)
        if self.kill then ns.KillTooltip(self, self.kill, self.killSession) return end
        if not self.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.item.link then GameTooltip:SetHyperlink(self.item.link) else GameTooltip:SetText(self.item.name) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Looted this session", 1, 0.82, 0)
        for key, n in pairs(self.item.where) do
            local zone, src = key:match("^(.-)|(.*)$")
            GameTooltip:AddDoubleLine((src or key) .. " - " .. (zone or ""), "x" .. n, 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self, mouse)
        if self.onClick then self.onClick(self, mouse) return end
        if self.item and self.item.link and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            ChatEdit_InsertLink(self.item.link)
        end
    end)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return r
end

local function ListBuilder(list)
    local content, rows, n = list.content, list.rows, 0
    local b = {}
    function b.next()
        n = n + 1
        local r = rows[n] or CreateRow(content)
        rows[n] = r
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(n - 1) * (ROW_H + 1))
        r:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        r.item, r.onClick, r.kill, r.killSession = nil, nil, nil, nil
        r.header:SetText("")
        r.name:SetText(""); r.sub:SetText(""); r.count:SetText(""); r.value:SetText("")
        r.icon:Show(); r.bg:Hide()
        r:Show()
        return r
    end
    function b.finish()
        for i = n + 1, #rows do rows[i]:Hide() end
        content:SetHeight(math.max(1, n * (ROW_H + 1)))
        return n
    end
    return b
end

local function ItemRow(b, item, count, sub)
    local r = b.next()
    r.item = item
    r.icon:SetTexture(item.icon or DEFAULT_ICON)
    r.name:SetText(item.name)
    r.name:SetTextColor(qualityColor(item.quality))
    r.sub:SetText(sub or "")
    r.count:SetText("x" .. count)
    local price = ns.UnitPrice(item)
    r.value:SetText(price and price > 0 and ns.Money(price * count) or "|cff888888-|r")
end

local function HeaderRow(b, text)
    local r = b.next()
    r.icon:Hide()
    r.bg:Show()
    r.header:SetText(text)
end

local function whereSummary(item)
    local best, n = nil, 0
    local places = 0
    for key, c in pairs(item.where) do
        places = places + 1
        if c > n then best, n = key, c end
    end
    if not best then return "" end
    local zone, src = best:match("^(.-)|(.*)$")
    local s = (zone or best) .. (src and src ~= "Other" and (" - " .. src) or "")
    if places > 1 then s = s .. (" (+%d more)"):format(places - 1) end
    return s
end

local function sortedItems(s, minQ)
    local out = {}
    for _, item in pairs(s.items) do
        if (item.quality or 1) >= minQ then out[#out + 1] = item end
    end
    table.sort(out, function(a, c)
        local va, vc = ns.ItemValue(a), ns.ItemValue(c)
        if va ~= vc then return va > vc end
        return a.name < c.name
    end)
    return out
end

local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"

local function pct(count, kills)
    if kills <= 0 then return "" end
    local r = count / kills
    if r > 1 then return ("%.1f per kill"):format(r) end
    return ("%.1f%%"):format(r * 100)
end

function ns.KillTooltip(owner, name, s)
    local kills, gold, value, drops = ns.MobStats(s, name)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(name, 1, 1, 1)
    GameTooltip:AddDoubleLine("Killed", tostring(kills), 0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:AddDoubleLine("Gold looted", ns.Money(gold), 0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:AddDoubleLine("Item vendor value", ns.Money(value), 0.7, 0.7, 0.7, 1, 1, 1)
    if kills > 0 then
        GameTooltip:AddDoubleLine("Per kill", ns.Money((gold + value) / kills), 0.7, 0.7, 0.7, 1, 0.82, 0)
    end
    local k = s.kills and s.kills[name]
    if k then
        for zone, n in pairs(k.zones) do GameTooltip:AddDoubleLine("  " .. zone, "x" .. n, 0.6, 0.6, 0.6, 0.6, 0.6, 0.6) end
    end
    if #drops > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Drops", 1, 0.82, 0)
        for i, d in ipairs(drops) do
            if i > 15 then
                GameTooltip:AddLine(("  +%d more"):format(#drops - 15), 0.6, 0.6, 0.6)
                break
            end
            local r, g, b = qualityColor(d.item.quality)
            GameTooltip:AddDoubleLine(d.item.name, ("x%d  %s"):format(d.count, pct(d.count, kills)), r, g, b, 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

local function FillKillsList(b, s)
    local names = {}
    for name in pairs(s.kills or {}) do names[#names + 1] = name end
    table.sort(names, function(a, c)
        local na, nc = s.kills[a].n, s.kills[c].n
        if na ~= nc then return na > nc end
        return a < c
    end)
    for _, name in ipairs(names) do
        local kills, gold, value = ns.MobStats(s, name)
        local r = b.next()
        r.kill, r.killSession = name, s
        r.icon:SetTexture(SKULL)
        r.name:SetText(name)
        r.name:SetTextColor(1, 0.82, 0.6)
        local zone, best = nil, 0
        for z, n in pairs(s.kills[name].zones) do if n > best then zone, best = z, n end end
        r.sub:SetText((zone or "") .. (kills > 0 and ("  -  " .. ns.Money((gold + value) / kills) .. " per kill") or ""))
        r.count:SetText("x" .. kills)
        r.value:SetText(ns.Money(gold + value))
    end
end

local function FillSessionList(list, s)
    local b = ListBuilder(list)
    local minQ = ns.char.minQuality or 0
    local items = sortedItems(s, minQ)
    if ns.char.groupBy == "kills" then
        FillKillsList(b, s)
    elseif ns.char.groupBy == "where" then
        local zones, order = {}, {}
        for _, item in ipairs(items) do
            for key, c in pairs(item.where) do
                local zone, src = key:match("^(.-)|(.*)$")
                zone = zone or key
                if not zones[zone] then zones[zone] = {}; order[#order + 1] = zone end
                table.insert(zones[zone], { item = item, count = c, src = src })
            end
        end
        table.sort(order)
        for _, zone in ipairs(order) do
            HeaderRow(b, zone)
            for _, e in ipairs(zones[zone]) do ItemRow(b, e.item, e.count, e.src) end
        end
    else
        for _, item in ipairs(items) do ItemRow(b, item, item.count, whereSummary(item)) end
    end
    return b.finish()
end

function ns.InfoLine(s)
    local line = ("Started %s  -  %s played"):format(ns.Date(s.started), ns.Duration(s.played))
    local kills = s.killCount or 0
    if kills > 0 then
        local _, _, total = ns.Totals(s)
        line = line .. ("  -  %d kill%s, %s per kill"):format(kills, kills == 1 and "" or "s", ns.Money(total / kills))
    else
        line = line .. (" over %d login%s"):format(s.logins or 1, (s.logins or 1) == 1 and "" or "s")
    end
    return line
end

local function FillHistoryList(list)
    local b = ListBuilder(list)
    for i, s in ipairs(ns.char.history) do
        local r = b.next()
        local _, _, total, per = ns.Totals(s)
        r.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
        r.name:SetText(ns.SessionName(s))
        r.name:SetTextColor(1, 1, 1)
        r.sub:SetText(ns.Date(s.started) .. "  -  " .. ns.Duration(s.played))
        r.count:SetText(ns.Money(per) .. "/h")
        r.value:SetText(ns.Money(total))
        r.onClick = function(_, mouse)
            if mouse == "RightButton" then
                StaticPopup_Show("FARMHAND_DELETE", ns.SessionName(s), nil, i)
            else
                view.detail = i
                ns.RefreshUI()
            end
        end
    end
    return b.finish()
end

-- ------------------------------------------------------------------ window

local MIN_W, MIN_H, MAX_W, MAX_H = 380, 360, 1100, 1100
local DEFAULT_OPACITY = 0.75

function ns.ApplyOpacity()
    local f = ns.frame
    if not f then return end
    local a = ns.db.opacity or DEFAULT_OPACITY
    f:SetBackdropColor(0.04, 0.04, 0.06, a)
    f:SetBackdropBorderColor(0.55, 0.55, 0.6, math.min(1, a + 0.25))
    f.titleBg:SetColorTexture(1, 1, 1, 0.04 + a * 0.06)
    if f.opSlider and math.abs((f.opSlider:GetValue() or 0) - a) > 0.001 then f.opSlider:SetValue(a) end
    if f.opText then f.opText:SetText(("Background opacity: %d%%"):format(math.floor(a * 100 + 0.5))) end
end

local function savePosition(self)
    local p, _, rp, x, y = self:GetPoint()
    ns.db.point = { p, rp, x, y }
end

local WIDE = 560    -- below this the totals go 2 x 2
local NARROW = 470  -- below this the controls use short labels

local function qualityLabel()
    for _, q in ipairs(ns.QUALITY_FILTERS) do
        if q.value == (ns.char.minQuality or 0) then
            return (ns.frame and ns.frame.narrow) and q.short or q.text
        end
    end
    return ""
end

-- Re-fit everything that depends on the window's width.
local function Layout(f)
    local w = f:GetWidth() or W
    local cols = w >= WIDE and 4 or 2
    local rows = 4 / cols
    local mw = (w - 24 - (cols - 1) * 6) / cols
    for i, m in ipairs({ f.mGold, f.mItems, f.mTotal, f.mHour }) do
        local r, c = math.floor((i - 1) / cols), (i - 1) % cols
        m:ClearAllPoints()
        m:SetPoint("TOPLEFT", f.hdr, "TOPLEFT", c * (mw + 6), -40 - r * 46)
        m:SetWidth(mw)
        m.label:SetWidth(mw - 12)
        m.value:SetWidth(mw - 12)
    end
    local controlsY = -40 - rows * 46 + 4
    f.groupLabel:ClearAllPoints()
    f.groupLabel:SetPoint("TOPLEFT", f.hdr, "TOPLEFT", 2, controlsY - 5)
    f.qBtn:ClearAllPoints()
    f.qBtn:SetPoint("TOPRIGHT", f.hdr, "TOPRIGHT", 0, controlsY)
    f.hdrHeight = -controlsY + 26
    f.hdr:SetHeight(f.hdrHeight)

    f.narrow = w < NARROW
    f.gWhere:SetText(f.narrow and "Where" or "Where it dropped")
    f.gWhere:SetWidth(f.narrow and 64 or 120)
    f.gItem:SetWidth(f.narrow and 48 or 60)
    f.gKills:SetWidth(f.narrow and 48 or 60)
    f.qBtn:SetWidth(f.narrow and 96 or 130)
    f.qBtn:SetText(qualityLabel())
    f.pauseBtn:SetWidth(f.narrow and 84 or 100)
    f.endBtn:SetWidth(f.narrow and 100 or 120)
    if f.session and f.hdr:IsShown() then
        f.scroll:ClearAllPoints()
        f.scroll:SetPoint("TOPLEFT", 14, -52 - f.hdrHeight)
        f.scroll:SetPoint("BOTTOMRIGHT", -32, 44)
    end
    f.list.content:SetWidth(math.max(100, w - 56))
    f.empty:SetWidth(math.max(100, w - 80))
    f.nameBtn:SetWidth(math.max(120, w - 24 - 110))
end

local function CreateSettings(f)
    local p = CreateFrame("Frame", nil, f, "BackdropTemplate")
    p:SetSize(210, 62)
    p:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -26)
    p:SetFrameLevel(f:GetFrameLevel() + 20)
    p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    p:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
    p:EnableMouse(true)
    f.opText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.opText:SetPoint("TOPLEFT", 12, -10)
    local sl = CreateFrame("Slider", nil, p, "BackdropTemplate")
    sl:SetOrientation("HORIZONTAL")
    sl:SetSize(180, 16)
    sl:SetPoint("TOPLEFT", 14, -30)
    sl:SetBackdrop({ bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", tile = true, tileSize = 8, edgeSize = 8,
        insets = { left = 3, right = 3, top = 6, bottom = 6 } })
    sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    sl:SetMinMaxValues(0.1, 1)
    sl:SetValueStep(0.05)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    sl:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v * 20 + 0.5) / 20
        if ns.db.opacity ~= v then
            ns.db.opacity = v
            ns.ApplyOpacity()
        end
    end)
    f.opSlider = sl
    p:Hide()
    return p
end

local function Build()
    local f = CreateFrame("Frame", "FarmhandFrame", UIParent, "BackdropTemplate")
    local size = ns.db.size
    f:SetSize(size and size[1] or W, size and size[2] or H)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif f.SetMinResize then
        f:SetMinResize(MIN_W, MIN_H)
        f:SetMaxResize(MAX_W, MAX_H)
    end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition(self)
    end)
    if ns.db.point then
        local p = ns.db.point
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint("CENTER")
    end
    -- deliberately not in UISpecialFrames: Escape doesn't close this window

    -- title bar
    f.titleBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.titleBg:SetPoint("TOPLEFT", 4, -4)
    f.titleBg:SetPoint("TOPRIGHT", -4, -4)
    f.titleBg:SetHeight(20)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -8)
    title:SetText("Farmhand")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() f:Hide() end)
    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(16, 16)
    gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
    gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-OptionsButton", "ADD")
    gear:SetScript("OnClick", function() f.settings:SetShown(not f.settings:IsShown()) end)
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Window settings")
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.settings = CreateSettings(f)

    -- resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(f:GetFrameLevel() + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        ns.db.size = { math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5) }
        savePosition(f)
    end)
    f.grip = grip

    f.tabCur = button(f, 130, "Current session", function() view.tab = "current"; view.detail = nil; ns.RefreshUI() end)
    f.tabCur:SetPoint("TOPLEFT", 12, -28)
    f.tabHis = button(f, 90, "History", function() view.tab = "history"; view.detail = nil; ns.RefreshUI() end)
    f.tabHis:SetPoint("LEFT", f.tabCur, "RIGHT", 4, 0)

    -- session header (current session or a history entry)
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", 12, -52)
    hdr:SetPoint("TOPRIGHT", -12, -52)
    hdr:SetHeight(116)
    f.hdr = hdr
    f.nameBtn = CreateFrame("Button", nil, hdr)
    f.nameBtn:SetPoint("TOPLEFT", 2, -2)
    f.nameBtn:SetSize(260, 18)
    f.nameText = f.nameBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.nameText:SetPoint("LEFT")
    f.nameText:SetJustifyH("LEFT")
    f.nameBtn:SetScript("OnClick", function()
        local s = f.session
        if s then StaticPopup_Show("FARMHAND_RENAME", nil, nil, s) end
    end)
    f.nameBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Click to rename")
        GameTooltip:Show()
    end)
    f.nameBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.state = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.state:SetPoint("TOPRIGHT", -2, -4)
    f.info = hdr:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.info:SetPoint("TOPLEFT", 2, -22)
    f.info:SetPoint("RIGHT", hdr, "RIGHT", -2, 0)
    f.info:SetJustifyH("LEFT")

    local mw = (W - 24 - 3 * 6) / 4
    f.mGold = metric(hdr, "Gold looted", 0, mw)
    f.mItems = metric(hdr, "Item vendor value", mw + 6, mw)
    f.mTotal = metric(hdr, "Total", 2 * (mw + 6), mw)
    f.mHour = metric(hdr, "Gold per hour", 3 * (mw + 6), mw)

    local gl = hdr:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    gl:SetText("Group by")
    f.groupLabel = gl
    f.gItem = button(hdr, 60, "Item", function() ns.char.groupBy = "item"; ns.RefreshUI() end)
    f.gItem:SetPoint("LEFT", gl, "RIGHT", 6, 0)
    f.gWhere = button(hdr, 120, "Where it dropped", function() ns.char.groupBy = "where"; ns.RefreshUI() end)
    f.gWhere:SetPoint("LEFT", f.gItem, "RIGHT", 2, 0)
    f.gKills = button(hdr, 60, "Kills", function() ns.char.groupBy = "kills"; ns.RefreshUI() end)
    f.gKills:SetPoint("LEFT", f.gWhere, "RIGHT", 2, 0)
    f.qBtn = button(hdr, 130, "", function()
        local list, cur, idx = ns.QUALITY_FILTERS, ns.char.minQuality or 0, 1
        for i, q in ipairs(list) do if q.value == cur then idx = i end end
        ns.char.minQuality = list[idx % #list + 1].value
        ns.RefreshUI()
    end)

    -- scrolling list, shared by session items and history
    local scroll = CreateFrame("ScrollFrame", "FarmhandScroll", f, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W - 56, 1)
    scroll:SetScrollChild(content)
    f.scroll, f.list = scroll, { content = content, rows = {} }

    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("CENTER", scroll, "CENTER")
    f.empty:SetWidth(W - 80)

    -- footer actions
    f.pauseBtn = button(f, 100, "Pause", function() ns.TogglePause() end)
    f.pauseBtn:SetPoint("BOTTOMLEFT", 14, 12)
    f.endBtn = button(f, 120, "End session", function() StaticPopup_Show("FARMHAND_END_SESSION") end)
    f.endBtn:SetPoint("BOTTOMRIGHT", -24, 12)
    f.startBtn = button(f, 140, "Start session", function() ns.StartSession() end)
    f.startBtn:SetPoint("BOTTOM", f, "BOTTOM", 0, 12)
    f.backBtn = button(f, 100, "Back", function() view.detail = nil; ns.RefreshUI() end)
    f.backBtn:SetPoint("BOTTOMLEFT", 14, 12)
    f.delBtn = button(f, 120, "Delete", function()
        local s = ns.char.history[view.detail]
        if s then StaticPopup_Show("FARMHAND_DELETE", ns.SessionName(s), nil, view.detail) end
    end)
    f.delBtn:SetPoint("BOTTOMRIGHT", -24, 12)

    f:SetScript("OnSizeChanged", function(self) Layout(self) end)
    f:SetScript("OnShow", function() ns.RefreshUI() end)
    f:SetScript("OnHide", function() f.settings:Hide() end)
    -- keep the played time ticking on screen
    f.elapsed = 0
    f:SetScript("OnUpdate", function(self, dt)
        self.elapsed = self.elapsed + dt
        if self.elapsed > 1 then
            self.elapsed = 0
            if view.tab == "current" and ns.char.current then ns.RefreshUI(true) end
        end
    end)
    ns.frame = f
    Layout(f)
    ns.ApplyOpacity()
    return f
end

function ns.ResetWindow()
    ns.db.point, ns.db.size = nil, nil
    local f = ns.frame
    if f then
        f:ClearAllPoints()
        f:SetPoint("CENTER")
        f:SetSize(W, H)
        Layout(f)
    end
end

local function placeScroll(f, top)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", 14, top)
    f.scroll:SetPoint("BOTTOMRIGHT", -32, 44)
end

local function ShowSession(f, s, readonly)
    f.session = s
    f.hdr:Show()
    local _, _, total, per = ns.Totals(s)
    local gold, value = ns.Totals(s)
    f.nameText:SetText(ns.SessionName(s))
    if readonly then
        f.state:SetText("|cff888888Ended " .. ns.Date(s.ended or s.started) .. "|r")
    elseif s.paused then
        f.state:SetText("|cffaaaaaaPaused|r")
    else
        f.state:SetText("|cff33ff33Recording|r")
    end
    f.info:SetText(ns.InfoLine(s))
    f.mGold.value:SetText(ns.Money(gold))
    f.mItems.value:SetText(ns.Money(value))
    f.mTotal.value:SetText(ns.Money(total))
    f.mHour.value:SetText(ns.Money(per))
    f.gItem:SetSelected(ns.char.groupBy ~= "where" and ns.char.groupBy ~= "kills")
    f.gWhere:SetSelected(ns.char.groupBy == "where")
    f.gKills:SetSelected(ns.char.groupBy == "kills")
    f.qBtn:SetShown(ns.char.groupBy ~= "kills")
    f.qBtn:SetText(qualityLabel())
    placeScroll(f, -52 - (f.hdrHeight or 116))
    local n = FillSessionList(f.list, s)
    local none = ns.char.groupBy == "kills" and "No kills counted yet." or "Nothing looted yet."
    f.empty:SetText(n == 0 and none or "")
end

function ns.RefreshUI(timeOnly)
    local f = ns.frame
    if not f or not f:IsShown() then return end
    if timeOnly and f.session == ns.char.current and f.session then
        local s = f.session
        local _, _, _, per = ns.Totals(s)
        f.info:SetText(ns.InfoLine(s))
        f.mHour.value:SetText(ns.Money(per))
        return
    end
    f.tabCur:SetSelected(view.tab == "current")
    f.tabHis:SetSelected(view.tab == "history")
    for _, b in ipairs({ f.pauseBtn, f.endBtn, f.backBtn, f.delBtn, f.startBtn }) do b:Hide() end
    f.session = nil

    if view.tab == "current" then
        local s = ns.char.current
        if s then
            ShowSession(f, s, false)
            f.pauseBtn:SetText(s.paused and "Resume" or "Pause")
            f.pauseBtn:Show()
            f.endBtn:Show()
        else
            f.hdr:Hide()
            placeScroll(f, -56)
            ListBuilder(f.list).finish()
            f.empty:SetText("No session running.\n\nClick Start session to start the clock now,\nor one starts with your next loot.")
            f.startBtn:Show()
        end
    elseif view.detail and ns.char.history[view.detail] then
        ShowSession(f, ns.char.history[view.detail], true)
        f.backBtn:Show()
        f.delBtn:Show()
    else
        f.hdr:Hide()
        placeScroll(f, -56)
        local n = FillHistoryList(f.list)
        f.empty:SetText(n == 0 and "No past sessions yet.\n\nEnding a session saves it here." or "")
    end
end

local pending = false
function ns.RequestRefresh()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        ns.RefreshUI()
    end)
end

function ns.Toggle()
    if not ns.db then return end
    if not ns.frame then ns.frame = Build(); ns.frame:Hide() end
    ns.frame:SetShown(not ns.frame:IsShown())
end
