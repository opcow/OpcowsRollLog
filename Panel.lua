-- The roll log's panel: a tab on a screen edge that opens and closes it, and one item per page with
-- arrows to flip through them. Dropped within SNAP pixels of a screen edge the tab docks there;
-- anywhere else it stays put and opens the way it did on the edge it was last docked to.

local ORL = OpcowsRollLog
local WIDTH = 230
local ROW = 16
-- the list's length is db.lines, dragged with the grip; the settings view needs MIN_LINES
local MIN_LINES = 7
-- the panel around the list: item, state line, gaps, arrows
local CHROME = 8 + 26 + 16 + 4 + 4 + 26
local BAR = 8
local TAB_LONG, TAB_SHORT = 56, 24
-- dropped this close to a screen edge (screen pixels), the tab docks to it
local SNAP = 20
local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local CHOICE = {
    need = { "Interface\\Buttons\\UI-GroupLoot-Dice-Up", "Need", 1 },
    greed = { "Interface\\Buttons\\UI-GroupLoot-Coin-Up", "Greed", 2 },
    de = { "Interface\\Buttons\\UI-GroupLoot-DE-Up", "Disenchant", 3 },
    pass = { "Interface\\Buttons\\UI-GroupLoot-Pass-Up", "Pass", 4 },
    waiting = { "Interface\\Icons\\INV_Misc_PocketWatch_01", "Waiting", 5 },
}

local tab, panel
-- what refreshes the settings' shown values
local loads = {}
-- the id of the page shown; nil follows the newest (an id, so trimming the oldest doesn't move it)
local page

-- where the shown page is in the log
local function Shown()
    local entries = ORL.DB().entries
    if page then
        for i, e in ipairs(entries) do
            if e.id == page then
                return i, #entries
            end
        end
    end
    page = nil
    return #entries, #entries
end

local function Framed(kind, parent)
    local f = CreateFrame(kind, nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if f.SetBackdrop then
        f:SetBackdrop(BACKDROP)
        f:SetBackdropColor(0, 0, 0, 0.85)
        f:SetBackdropBorderColor(0.6, 0.6, 0.6)
    end
    return f
end

-- placing ---------------------------------------------------------------------------------------------

-- the most lines that fit on screen at this scale
local function MaxLines()
    return math.max(MIN_LINES, math.floor((UIParent:GetHeight() / ORL.DB().scale - CHROME - TAB_LONG) / ROW))
end

local function Length()
    local db = ORL.DB()
    return math.max(MIN_LINES, math.min(MaxLines(), db.lines or 10))
end

-- the panel's side that stays put when it changes length: its middle when it opens sideways, else
-- the side on the screen edge (docked) or on the tab (placed freely)
local function FixedSide()
    local db = ORL.DB()
    if db.edge == "LEFT" or db.edge == "RIGHT" then
        return "CENTER"
    elseif db.free then
        return db.edge == "TOP" and "BOTTOM" or "TOP"
    end
    return db.edge
end

local function Place()
    local db = ORL.DB()
    local edge = db.edge
    local horiz = edge == "LEFT" or edge == "RIGHT"
    -- the tab's points are in its own (scaled) units; db.offset is in UIParent's
    local s = db.scale
    tab:SetScale(s)
    tab:SetSize(horiz and TAB_SHORT or TAB_LONG, horiz and TAB_LONG or TAB_SHORT)
    panel:SetHeight(CHROME + Length() * ROW)
    -- the length grip goes on the side that moves
    local grip = panel.grip
    grip:ClearAllPoints()
    local side = FixedSide() == "BOTTOM" and "TOP" or "BOTTOM"
    grip:SetPoint(side .. "LEFT", 6, 0)
    grip:SetPoint(side .. "RIGHT", -6, 0)
    local open = db.expanded
    panel:SetShown(open)
    local depth = open and (horiz and WIDTH or panel:GetHeight()) or 0
    -- keep the panel on screen along the edge
    local along = (horiz and UIParent:GetHeight() or UIParent:GetWidth()) / s
    local size = open and (horiz and panel:GetHeight() or WIDTH) or (TAB_LONG)
    local room = math.max(0, (along - size) / 2)
    local offset = math.max(-room, math.min(room, db.offset / s))
    tab:ClearAllPoints()
    panel:ClearAllPoints()
    if db.free then
        -- dropped away from the edges: the tab stays put, the panel opens the docked way
        tab:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.free.x / s, db.free.y / s)
        if edge == "LEFT" then
            panel:SetPoint("RIGHT", tab, "LEFT", 2, 0)
        elseif edge == "RIGHT" then
            panel:SetPoint("LEFT", tab, "RIGHT", -2, 0)
        elseif edge == "TOP" then
            panel:SetPoint("BOTTOM", tab, "TOP", 0, -2)
        else
            panel:SetPoint("TOP", tab, "BOTTOM", 0, 2)
        end
    elseif edge == "LEFT" then
        tab:SetPoint("LEFT", UIParent, "LEFT", depth, offset)
        panel:SetPoint("RIGHT", tab, "LEFT", 2, 0)
    elseif edge == "RIGHT" then
        tab:SetPoint("RIGHT", UIParent, "RIGHT", -depth, offset)
        panel:SetPoint("LEFT", tab, "RIGHT", -2, 0)
    elseif edge == "TOP" then
        tab:SetPoint("TOP", UIParent, "TOP", offset, -depth)
        panel:SetPoint("BOTTOM", tab, "TOP", 0, -2)
    else
        tab:SetPoint("BOTTOM", UIParent, "BOTTOM", offset, depth)
        panel:SetPoint("TOP", tab, "BOTTOM", 0, 2)
    end
end

-- where the tab was dropped: within SNAP of a screen edge it docks there, else it stays put
local function Dock()
    local db = ORL.DB()
    local s = db.scale
    local x, y = tab:GetCenter()
    -- the outside of the tab, and of the panel when it's open (dragging an open, docked panel
    -- along its edge keeps it docked), in screen units
    local l, r, b, t = tab:GetLeft(), tab:GetRight(), tab:GetBottom(), tab:GetTop()
    if panel:IsShown() then
        l, r = math.min(l, panel:GetLeft()), math.max(r, panel:GetRight())
        b, t = math.min(b, panel:GetBottom()), math.max(t, panel:GetTop())
    end
    x, y, l, r, b, t = x * s, y * s, l * s, r * s, b * s, t * s
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local dist = { LEFT = l, RIGHT = w - r, BOTTOM = b, TOP = h - t }
    local best
    for edge, d in pairs(dist) do
        if not best or d < dist[best] then
            best = edge
        end
    end
    if dist[best] <= SNAP then
        db.edge, db.free = best, nil
        -- offset is the tab's middle along the edge, which is the panel's too
        db.offset = (best == "LEFT" or best == "RIGHT") and (y - h / 2) or (x - w / 2)
    else
        db.free = { x = x, y = y }
    end
    Place()
end

-- the page --------------------------------------------------------------------------------------------

-- the list's lines (as many as its length); a bigger group scrolls (wheel or the bar)
local rows = {}
-- how far the list is scrolled, in lines
local scroll = 0

local function Row(i)
    local r = rows[i]
    if r then
        return r
    end
    r = CreateFrame("Frame", nil, panel.list)
    r:SetSize(WIDTH - 16 - BAR - 2, ROW)
    r:SetPoint("TOPLEFT", panel.list, "TOPLEFT", 0, -(i - 1) * ROW)
    r.hl = r:CreateTexture(nil, "BACKGROUND")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 0.82, 0, 0.18)
    -- a heading's icon and its underline
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(14, 14)
    r.icon:SetPoint("LEFT", 0, 0)
    r.line = r:CreateTexture(nil, "ARTWORK")
    r.line:SetHeight(1)
    r.line:SetPoint("BOTTOMLEFT", 0, 1)
    r.line:SetPoint("BOTTOMRIGHT", 0, 1)
    r.line:SetColorTexture(1, 0.82, 0, 0.3)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("RIGHT", -34, 0)
    r.name:SetJustifyH("LEFT")
    r.roll = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.roll:SetPoint("RIGHT", -4, 0)
    r.roll:SetJustifyH("RIGHT")
    rows[i] = r
    return r
end

-- the page's lines: a heading for need, greed (disenchant if anyone chose it) and pass, each followed
-- by its players, highest roll first
local function Lines(e)
    local groups = { need = {}, greed = {}, de = {}, pass = {} }
    for _, r in ipairs(e.rolls) do
        local g = groups[r.choice] or groups.pass
        g[#g + 1] = r
    end
    local lines = {}
    for _, choice in ipairs({ "need", "greed", "de", "pass" }) do
        local g = groups[choice]
        if choice ~= "de" or #g > 0 then
            table.sort(g, function(a, b)
                if (a.roll or -1) ~= (b.roll or -1) then
                    return (a.roll or -1) > (b.roll or -1)
                end
                return a.name < b.name
            end)
            lines[#lines + 1] = { heading = choice, n = #g }
            for _, r in ipairs(g) do
                lines[#lines + 1] = { roll = r }
            end
        end
    end
    -- group members with no choice seen yet, while the item is being rolled on
    if not e.done and e.group then
        local seen, waiting = {}, {}
        for _, r in ipairs(e.rolls) do
            seen[ORL.Key(r.name)] = true
        end
        for _, m in ipairs(e.group) do
            if not seen[ORL.Key(m.name)] then
                waiting[#waiting + 1] = m
            end
        end
        if #waiting > 0 then
            lines[#lines + 1] = { heading = "waiting", n = #waiting }
            for _, m in ipairs(waiting) do
                lines[#lines + 1] = { roll = { name = m.name, class = m.class, choice = "waiting" } }
            end
        end
    end
    return lines
end

local function Ago(t)
    local s = time() - t
    if s < 60 then
        return "just now"
    elseif s < 3600 then
        return math.floor(s / 60) .. " min ago"
    end
    return date("%H:%M", t)
end

local function Fill()
    local db = ORL.DB()
    local entries = db.entries
    local i, n = Shown()
    local e = entries[i]
    panel.empty:SetShown(not e)
    panel.item:SetShown(e and true or false)
    panel.state:SetShown(e and true or false)
    panel.count:SetText(n > 0 and (i .. " / " .. n) or "")
    panel.prev:SetEnabled(i > 1)
    panel.next:SetEnabled(i < n)
    local lines = e and Lines(e) or {}
    local LINES = Length()
    panel.list:SetHeight(LINES * ROW)
    local over = #lines - LINES
    scroll = math.max(0, math.min(scroll, over))
    panel.more:SetText(#lines - scroll > LINES and ("+" .. (#lines - scroll - LINES) .. " more") or "")
    -- the scroll bar, when there's more than fits
    panel.bar:SetShown(over > 0)
    panel.bar.over = over
    if over > 0 then
        local thumbH = math.max(12, LINES * ROW * LINES / #lines)
        panel.bar.thumb:SetHeight(thumbH)
        panel.bar.thumb:ClearAllPoints()
        panel.bar.thumb:SetPoint("TOP", panel.bar, "TOP", 0, -(LINES * ROW - thumbH) * scroll / over)
    end
    for k = LINES + 1, #rows do
        rows[k]:Hide()
    end
    if e then
        local tex = GetItemIcon and GetItemIcon(e.item)
            or (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(e.item))
        panel.item.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
        panel.item.text:SetText(e.item)
        panel.item.link = e.item
        local state
        if e.winner then
            state = "Won by |cffffd100" .. e.winner .. "|r"
        elseif e.done then
            state = "Everyone passed"
        else
            state = "Rolling ..."
        end
        panel.state:SetText(state .. "  |cff888888" .. Ago(e.time) .. "|r")
    end
    for k = 1, LINES do
        local row = Row(k)
        local line = lines[scroll + k]
        row:SetShown(line and true or false)
        if line and line.heading then
            local c = CHOICE[line.heading]
            row.icon:SetTexture(c[1])
            row.icon:Show()
            row.line:Show()
            row.hl:Hide()
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
            row.name:SetText(c[2] .. (line.n > 0 and ("  |cff888888" .. line.n .. "|r") or ""))
            row.name:SetTextColor(1, 0.82, 0)
            row.roll:SetText("")
        elseif line then
            local r = line.roll
            row.icon:Hide()
            row.line:Hide()
            row.hl:SetShown(e.winner ~= nil and ORL.Key(r.name) == ORL.Key(e.winner))
            row.name:SetPoint("LEFT", 18, 0)
            row.name:SetText(r.name)
            if not r.class then
                -- pages saved before names with surnames matched: the page's group list knows
                -- the class, else whoever's in the group now
                for _, m in ipairs(e.group or {}) do
                    if m.class and ORL.Key(m.name) == ORL.Key(r.name) then
                        r.class = m.class
                    end
                end
                r.class = r.class or ORL.ClassOf(r.name)
            end
            local color = r.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[r.class]
            if color then
                row.name:SetTextColor(color.r, color.g, color.b)
            else
                row.name:SetTextColor(0.85, 0.85, 0.85)
            end
            -- passes have no number; "..." only while a roll is still to come
            local roll = ""
            if r.roll then
                roll = r.roll
            elseif r.choice ~= "pass" and r.choice ~= "waiting" and not e.done then
                roll = "..."
            end
            row.roll:SetText(roll)
        end
    end
end

-- the tab's "new" count: pages added since the log was last open
local function Unseen()
    local db = ORL.DB()
    local n = 0
    for _, e in ipairs(db.entries) do
        if e.id > db.seenID then
            n = n + 1
        end
    end
    return n
end

function ORL.Refresh(added)
    if not tab then
        return
    end
    local db = ORL.DB()
    if db.expanded then
        local newest = db.entries[#db.entries]
        db.seenID = newest and newest.id or db.seenID
    end
    local unseen = Unseen()
    tab.count:SetText(unseen > 0 and unseen or "")
    local settings = panel.showSettings and true or false
    panel.page:SetShown(not settings)
    if panel.settings then
        panel.settings:SetShown(settings)
    end
    for _, load in ipairs(loads) do
        load()
    end
    Fill()
    Place()
end

function ORL.Toggle()
    local db = ORL.DB()
    db.expanded = not db.expanded
    page = nil
    scroll = 0
    if panel then
        panel.showSettings = false
    end
    ORL.Refresh()
end

-- building -------------------------------------------------------------------------------------------

local function Arrow(name, onClick)
    local b = CreateFrame("Button", nil, panel.page)
    b:SetSize(24, 24)
    b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-Up")
    b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-Down")
    b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "Page-Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", onClick)
    return b
end

-- settings ---------------------------------------------------------------------------------------------

local function Tip(widget, title, text)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        if text then
            GameTooltip:AddLine(text, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- a label with - value + buttons: key in db, min, max, step, and how the value is shown
local function Stepper(parent, y, label, key, min, max, step, show, after)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 12, y)
    text:SetText(label)
    local value = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local function Button(sign, x)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(22, 20)
        b:SetText(sign > 0 and "+" or "-")
        b:SetPoint("TOPRIGHT", x, y + 4)
        b:SetScript("OnClick", function()
            local db = ORL.DB()
            local v = db[key] + sign * step
            -- whole steps, so 0.1s don't drift
            v = math.floor(v / step + 0.5) * step
            db[key] = math.max(min, math.min(max, v))
            if after then
                after()
            end
            ORL.Refresh()
        end)
        return b
    end
    Button(1, -12)
    local minus = Button(-1, -12 - 22 - 44)
    value:SetPoint("LEFT", minus, "RIGHT", 0, 0)
    value:SetWidth(44)
    value:SetJustifyH("CENTER")
    return function()
        value:SetText(show(ORL.DB()[key]))
    end
end

local function BuildSettings()
    local s = CreateFrame("Frame", nil, panel)
    s:SetAllPoints()
    s:Hide()
    panel.settings = s
    local title = s:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -12)
    title:SetText("Roll Log settings")

    loads[#loads + 1] = Stepper(s, -44, "Scale", "scale", 0.5, 2, 0.1,
        function(v) return math.floor(v * 100 + 0.5) .. "%" end)
    loads[#loads + 1] = Stepper(s, -72, "Items kept", "max", 5, 50, 5, tostring, ORL.Trim)

    local lock = CreateFrame("CheckButton", nil, s, "UICheckButtonTemplate")
    lock:SetSize(24, 24)
    lock:SetPoint("TOPLEFT", 8, -96)
    local label = lock:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", lock, "RIGHT", 0, 1)
    label:SetText("Lock the tab in place")
    lock:SetHitRectInsets(0, -120, 0, 0)
    lock:SetScript("OnClick", function(self)
        ORL.DB().locked = self:GetChecked() and true or false
    end)
    Tip(lock, "Lock the tab", "Stops the tab being dragged and the log's length being changed. Shift-click the tab does the same.")
    loads[#loads + 1] = function() lock:SetChecked(ORL.DB().locked) end

    -- clearing can't be undone: the first click asks, a second within 3 seconds clears
    local clear = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
    clear:SetSize(150, 22)
    clear:SetPoint("TOPLEFT", 12, -130)
    clear:SetText("Clear the log")
    clear:SetScript("OnClick", function(self)
        if self.armed then
            self.armed = nil
            self:SetText("Clear the log")
            wipe(ORL.DB().entries)
            ORL.Print("log cleared.")
            ORL.Refresh()
        else
            self.armed = true
            self:SetText("Click again to clear")
            C_Timer.After(3, function()
                if self.armed then
                    self.armed = nil
                    self:SetText("Clear the log")
                end
            end)
        end
    end)
    Tip(clear, "Clear the log", "Deletes every page. Click twice.")

    local back = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
    back:SetSize(80, 22)
    back:SetPoint("BOTTOM", 0, 10)
    back:SetText("Back")
    back:SetScript("OnClick", function()
        panel.showSettings = false
        ORL.Refresh()
    end)

    -- the gear: page <-> settings
    local gear = CreateFrame("Button", nil, panel)
    gear:SetSize(18, 18)
    gear:SetPoint("TOPRIGHT", -8, -10)
    gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear:SetScript("OnClick", function()
        panel.showSettings = not panel.showSettings
        ORL.Refresh()
    end)
    Tip(gear, "Settings")
end

local function TabTip(self)
    local db = ORL.DB()
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    GameTooltip:SetText("Roll Log")
    GameTooltip:AddLine("Click: " .. (db.expanded and "close" or "open"), 1, 1, 1)
    GameTooltip:AddLine(db.locked and "Shift-click: unlock to move"
        or "Drag: move it (near a screen edge it snaps there). Shift-click: lock", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

function ORL.Setup()
    tab = Framed("Button", UIParent)
    tab:SetFrameStrata("MEDIUM")
    tab:SetMovable(true)
    tab:SetClampedToScreen(true)
    tab:RegisterForDrag("LeftButton")
    tab:RegisterForClicks("LeftButtonUp")
    local dice = tab:CreateTexture(nil, "ARTWORK")
    dice:SetSize(18, 18)
    dice:SetPoint("CENTER", 0, 4)
    dice:SetTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Up")
    tab.count = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tab.count:SetPoint("TOP", dice, "BOTTOM", 0, -1)
    tab:SetScript("OnClick", function(self)
        local db = ORL.DB()
        if IsShiftKeyDown() then
            db.locked = not db.locked
            ORL.Print(db.locked and "locked." or "unlocked: drag the tab to move it.")
            ORL.Refresh()
        else
            ORL.Toggle()
        end
        TabTip(self)
    end)
    tab:SetScript("OnDragStart", function(self)
        if not ORL.DB().locked then
            GameTooltip:Hide()
            self:StartMoving()
        end
    end)
    tab:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Dock()
    end)
    tab:SetScript("OnEnter", TabTip)
    tab:SetScript("OnLeave", function() GameTooltip:Hide() end)

    panel = Framed("Frame", tab)
    panel:SetSize(WIDTH, CHROME + 10 * ROW)
    panel:EnableMouse(true)
    -- placed freely near an edge, the panel could open off screen
    panel:SetClampedToScreen(true)
    -- the page and the settings take turns in the panel
    panel.page = CreateFrame("Frame", nil, panel)
    panel.page:SetAllPoints()

    -- the item: hover for its tooltip, Shift-click to link it in chat
    local item = CreateFrame("Button", nil, panel.page)
    item:SetPoint("TOPLEFT", 8, -8)
    item:SetPoint("TOPRIGHT", -30, -8)
    item:SetHeight(26)
    item.icon = item:CreateTexture(nil, "ARTWORK")
    item.icon:SetSize(24, 24)
    item.icon:SetPoint("LEFT")
    item.text = item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    item.text:SetPoint("LEFT", item.icon, "RIGHT", 6, 0)
    item.text:SetPoint("RIGHT")
    item.text:SetJustifyH("LEFT")
    item.text:SetWordWrap(false)
    item:SetScript("OnEnter", function(self)
        if self.link then
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end
    end)
    item:SetScript("OnLeave", function() GameTooltip:Hide() end)
    item:SetScript("OnClick", function(self)
        if self.link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
            ChatEdit_InsertLink(self.link)
        end
    end)
    panel.item = item

    panel.state = panel.page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.state:SetPoint("TOPLEFT", item, "BOTTOMLEFT", 0, -2)
    panel.state:SetJustifyH("LEFT")

    panel.list = CreateFrame("Frame", nil, panel.page)
    panel.list:SetPoint("TOPLEFT", 8, -8 - 26 - 16 - 4)
    panel.list:SetSize(WIDTH - 16, 10 * ROW)
    local function Wheel(_, delta)
        scroll = scroll - delta
        ORL.Refresh()
    end
    panel.list:EnableMouseWheel(true)
    panel.list:SetScript("OnMouseWheel", Wheel)
    -- the scroll bar down the list's right side, shown when the list is longer than fits. Its own
    -- drag (not a Slider): clicking the track jumps the thumb there, then it follows the cursor
    local bar = CreateFrame("Frame", nil, panel.list)
    bar:SetWidth(BAR)
    bar:SetPoint("TOPRIGHT")
    bar:SetPoint("BOTTOMRIGHT")
    bar:EnableMouse(true)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.08)
    bar.thumb = bar:CreateTexture(nil, "OVERLAY")
    bar.thumb:SetColorTexture(1, 0.82, 0, 0.5)
    bar.thumb:SetSize(BAR, 12)
    bar.thumb:SetPoint("TOP")
    -- the scroll for the cursor's height, with the thumb held at grab below its top
    function bar.At(y, grab)
        local room = bar:GetHeight() - bar.thumb:GetHeight()
        if room <= 0 or bar.over <= 0 then
            return 0
        end
        local v = (bar:GetTop() - y - grab) / room * bar.over
        return math.max(0, math.min(bar.over, math.floor(v + 0.5)))
    end
    bar:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then
            return
        end
        local function CursorY()
            local _, y = GetCursorPosition()
            return y / self:GetEffectiveScale()
        end
        local y = CursorY()
        local top = self.thumb:GetTop()
        local grab
        if y <= top and y >= self.thumb:GetBottom() then
            grab = top - y
        else
            -- on the track: the thumb's middle jumps to the cursor
            grab = self.thumb:GetHeight() / 2
        end
        local function Follow()
            local v = self.At(CursorY(), grab)
            if v ~= scroll then
                scroll = v
                ORL.Refresh()
            end
        end
        Follow()
        self:SetScript("OnUpdate", Follow)
    end)
    bar:SetScript("OnMouseUp", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    bar:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", Wheel)
    bar:Hide()
    panel.bar = bar

    -- the length grip: drag the panel's loose side to make the list longer or shorter
    local grip = CreateFrame("Frame", nil, panel)
    grip:SetHeight(6)
    grip:SetFrameLevel(panel:GetFrameLevel() + 10)
    grip:EnableMouse(true)
    grip.line = grip:CreateTexture(nil, "OVERLAY")
    grip.line:SetHeight(2)
    grip.line:SetPoint("LEFT", 2, 0)
    grip.line:SetPoint("RIGHT", -2, 0)
    grip.line:SetColorTexture(1, 0.82, 0, 0.7)
    grip.line:Hide()
    grip:SetScript("OnEnter", function(self)
        self.line:Show()
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText("Drag to make the log longer or shorter")
        if ORL.DB().locked then
            GameTooltip:AddLine("Locked: Shift-click the tab to unlock.", 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function(self)
        if not self.sizing then
            self.line:Hide()
        end
        GameTooltip:Hide()
    end)
    grip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or ORL.DB().locked then
            return
        end
        GameTooltip:Hide()
        -- the fixed side's place, in the panel's units, taken once so the panel moving as it
        -- grows doesn't feed back into the drag
        local fixed = FixedSide()
        local ref
        if fixed == "CENTER" then
            ref = select(2, panel:GetCenter())
        elseif fixed == "TOP" then
            ref = panel:GetTop()
        else
            ref = panel:GetBottom()
        end
        self.sizing = true
        self:SetScript("OnUpdate", function()
            local _, y = GetCursorPosition()
            y = y / panel:GetEffectiveScale()
            local h
            if fixed == "CENTER" then
                h = 2 * math.abs(y - ref)
            elseif fixed == "TOP" then
                h = ref - y
            else
                h = y - ref
            end
            local db = ORL.DB()
            local n = math.max(MIN_LINES, math.min(MaxLines(), math.floor((h - CHROME) / ROW + 0.5)))
            if n ~= db.lines then
                db.lines = n
                ORL.Refresh()
            end
        end)
    end)
    grip:SetScript("OnMouseUp", function(self)
        self.sizing = nil
        self:SetScript("OnUpdate", nil)
        if not self:IsMouseOver() then
            self.line:Hide()
        end
    end)
    panel.grip = grip
    panel.more = panel.page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.more:SetPoint("TOPRIGHT", panel.list, "BOTTOMRIGHT", -4, -1)

    panel.empty = panel.page:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.empty:SetPoint("TOP", 0, -24)
    panel.empty:SetText("No rolls yet.")

    panel.prev = Arrow("Prev", function()
        local i = Shown()
        local e = ORL.DB().entries[i - 1]
        if e then
            page = e.id
        end
        scroll = 0
        ORL.Refresh()
    end)
    panel.prev:SetPoint("BOTTOMLEFT", 6, 4)
    panel.next = Arrow("Next", function()
        local i, n = Shown()
        local e = ORL.DB().entries[i + 1]
        page = e and i + 1 < n and e.id or nil
        scroll = 0
        ORL.Refresh()
    end)
    panel.next:SetPoint("BOTTOMRIGHT", -6, 4)
    panel.count = panel.page:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.count:SetPoint("BOTTOM", 0, 10)

    BuildSettings()
    ORL.Built = true
    ORL.Refresh()
end
