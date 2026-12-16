-- Farmhand: main window with the current session, history and session details.
local _, ns = ...

local W, H = 470, 540
local ROW_H = 30
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local view = { tab = "current", detail = nil } -- detail: index into history

-- ------------------------------------------------------------------ popups

StaticPopupDialogs["FARMHAND_END_SESSION"] = {
    text = "End this session and save it to History?\nA new session starts with your next loot.",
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
    local l = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    l:SetPoint("TOPLEFT", 6, -5)
    l:SetText(label)
    box.value = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.value:SetPoint("BOTTOMLEFT", 6, 6)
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
        r.item, r.onClick = nil, nil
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

local function FillSessionList(list, s)
    local b = ListBuilder(list)
    local minQ = ns.char.minQuality or 0
    local items = sortedItems(s, minQ)
    if ns.char.groupBy == "where" then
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

local function Build()
    local f = CreateFrame("Frame", "FarmhandFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(W, H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.point = { p, rp, x, y }
    end)
    if ns.db.point then
        local p = ns.db.point
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint("CENTER")
    end
    tinsert(UISpecialFrames, "FarmhandFrame")
    local title = f.TitleText or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not f.TitleText then title:SetPoint("TOP", 0, -5) end
    title:SetText("Farmhand")

    f.tabCur = button(f, 130, "Current session", function() view.tab = "current"; view.detail = nil; ns.RefreshUI() end)
    f.tabCur:SetPoint("TOPLEFT", 12, -28)
    f.tabHis = button(f, 90, "History", function() view.tab = "history"; view.detail = nil; ns.RefreshUI() end)
    f.tabHis:SetPoint("LEFT", f.tabCur, "RIGHT", 4, 0)

    -- session header (current session or a history entry)
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", 12, -52)
    hdr:SetSize(W - 24, H - 52 - 10)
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
    for _, m in ipairs({ f.mGold, f.mItems, f.mTotal, f.mHour }) do m:ClearAllPoints() end
    f.mGold:SetPoint("TOPLEFT", 0, -40)
    f.mItems:SetPoint("LEFT", f.mGold, "RIGHT", 6, 0)
    f.mTotal:SetPoint("LEFT", f.mItems, "RIGHT", 6, 0)
    f.mHour:SetPoint("LEFT", f.mTotal, "RIGHT", 6, 0)

    local gl = hdr:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    gl:SetPoint("TOPLEFT", 2, -94)
    gl:SetText("Group by")
    f.gItem = button(hdr, 60, "Item", function() ns.char.groupBy = "item"; ns.RefreshUI() end)
    f.gItem:SetPoint("LEFT", gl, "RIGHT", 6, 0)
    f.gWhere = button(hdr, 120, "Where it dropped", function() ns.char.groupBy = "where"; ns.RefreshUI() end)
    f.gWhere:SetPoint("LEFT", f.gItem, "RIGHT", 2, 0)
    f.qBtn = button(hdr, 130, "", function()
        local list, cur, idx = ns.QUALITY_FILTERS, ns.char.minQuality or 0, 1
        for i, q in ipairs(list) do if q.value == cur then idx = i end end
        ns.char.minQuality = list[idx % #list + 1].value
        ns.RefreshUI()
    end)
    f.qBtn:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", 0, -89)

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
    f.endBtn:SetPoint("BOTTOMRIGHT", -14, 12)
    f.backBtn = button(f, 100, "Back", function() view.detail = nil; ns.RefreshUI() end)
    f.backBtn:SetPoint("BOTTOMLEFT", 14, 12)
    f.delBtn = button(f, 120, "Delete", function()
        local s = ns.char.history[view.detail]
        if s then StaticPopup_Show("FARMHAND_DELETE", ns.SessionName(s), nil, view.detail) end
    end)
    f.delBtn:SetPoint("BOTTOMRIGHT", -14, 12)

    f:SetScript("OnShow", function() ns.RefreshUI() end)
    -- keep the played time ticking on screen
    f.elapsed = 0
    f:SetScript("OnUpdate", function(self, dt)
        self.elapsed = self.elapsed + dt
        if self.elapsed > 1 then
            self.elapsed = 0
            if view.tab == "current" and ns.char.current then ns.RefreshUI(true) end
        end
    end)
    return f
end

local function placeScroll(f, top)
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", 14, top)
    f.scroll:SetPoint("BOTTOMRIGHT", -32, 42)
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
    f.info:SetText(("Started %s  -  %s played over %d login%s"):format(ns.Date(s.started), ns.Duration(s.played),
        s.logins or 1, (s.logins or 1) == 1 and "" or "s"))
    f.mGold.value:SetText(ns.Money(gold))
    f.mItems.value:SetText(ns.Money(value))
    f.mTotal.value:SetText(ns.Money(total))
    f.mHour.value:SetText(ns.Money(per))
    f.gItem:SetSelected(ns.char.groupBy ~= "where")
    f.gWhere:SetSelected(ns.char.groupBy == "where")
    for _, q in ipairs(ns.QUALITY_FILTERS) do
        if q.value == (ns.char.minQuality or 0) then f.qBtn:SetText(q.text) end
    end
    placeScroll(f, -52 - 116)
    local n = FillSessionList(f.list, s)
    f.empty:SetText(n == 0 and "Nothing looted yet." or "")
end

function ns.RefreshUI(timeOnly)
    local f = ns.frame
    if not f or not f:IsShown() then return end
    if timeOnly and f.session == ns.char.current and f.session then
        local s = f.session
        local _, _, _, per = ns.Totals(s)
        f.info:SetText(("Started %s  -  %s played over %d login%s"):format(ns.Date(s.started), ns.Duration(s.played),
            s.logins or 1, (s.logins or 1) == 1 and "" or "s"))
        f.mHour.value:SetText(ns.Money(per))
        return
    end
    f.tabCur:SetSelected(view.tab == "current")
    f.tabHis:SetSelected(view.tab == "history")
    for _, b in ipairs({ f.pauseBtn, f.endBtn, f.backBtn, f.delBtn }) do b:Hide() end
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
            f.empty:SetText("No session running.\n\nA new session starts with your next loot.")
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
