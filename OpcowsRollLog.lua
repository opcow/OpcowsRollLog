-- Opcow's Roll Log: logs group loot rolls from the loot lines in chat: who chose need, greed,
-- disenchant or pass on each item, what they rolled and who won. Keeps the last db.max items.
-- The panel (Panel.lua) docks to a screen edge and shows one item per page.
--
-- The chat lines are matched with patterns built from the game's own strings (LOOT_ROLL_NEED ...),
-- so they follow the client's wording. Not yet tried in Forever: whether the loot lines can be read
-- in instances (they may be secret there, see /orl debug).

local ORL = {}
_G.OpcowsRollLog = ORL

local PREFIX = "|cff66ccffRoll Log:|r "
-- an item's page stays open for new choices and rolls this long
local OPEN_FOR = 300

local DEFAULTS = {
    edge = "LEFT", offset = 0, expanded = false, locked = false, max = 20, scale = 1,
    nextID = 1, seenID = 0,
    -- the list's length in lines: five players plus all five headings fit
    lines = 10,
}

local db
local issecret = issecretvalue or function() return false end
local debug = false

function ORL.DB()
    return db
end

function ORL.Print(msg)
    print(PREFIX .. msg)
end

-- patterns -----------------------------------------------------------------------------------------

-- a Lua pattern from a format string ("%s won: %s"), and the argument number of each capture
-- (formats in some languages number their arguments: "%2$s")
local function Pattern(fmt)
    local out, order, i, n = { "^" }, {}, 1, 0
    while i <= #fmt do
        local c = fmt:sub(i, i)
        if c == "%" then
            local pos, kind, j = fmt:match("^(%d)%$([sd])()", i + 1)
            if not pos then
                kind, j = fmt:match("^([sd])()", i + 1)
            end
            if kind then
                n = n + 1
                order[n] = tonumber(pos) or n
                out[#out + 1] = kind == "d" and "(%d+)" or "(.+)"
                i = j
            else
                out[#out + 1] = "%%"
                i = i + (fmt:sub(i + 1, i + 1) == "%" and 2 or 1)
            end
        else
            out[#out + 1] = c:find("[%^%$%(%)%.%[%]%*%+%-%?]") and "%" .. c or c
            i = i + 1
        end
    end
    out[#out + 1] = "$"
    return table.concat(out), order
end

-- what each loot line means: the game string's name, what happened, and what its arguments are
local LINES = {
    { "LOOT_ROLL_NEED", "choice", "need", { "player", "item" } },
    { "LOOT_ROLL_GREED", "choice", "greed", { "player", "item" } },
    { "LOOT_ROLL_DISENCHANT", "choice", "de", { "player", "item" } },
    { "LOOT_ROLL_PASSED", "choice", "pass", { "player", "item" } },
    { "LOOT_ROLL_PASSED_AUTO", "choice", "pass", { "player", "item" } },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE", "choice", "pass", { "player", "item" } },
    { "LOOT_ROLL_NEED_SELF", "choice", "need", { "item" } },
    { "LOOT_ROLL_GREED_SELF", "choice", "greed", { "item" } },
    { "LOOT_ROLL_DISENCHANT_SELF", "choice", "de", { "item" } },
    { "LOOT_ROLL_PASSED_SELF", "choice", "pass", { "item" } },
    { "LOOT_ROLL_PASSED_SELF_AUTO", "choice", "pass", { "item" } },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "roll", "need", { "roll", "item", "player" } },
    { "LOOT_ROLL_ROLLED_NEED", "roll", "need", { "roll", "item", "player" } },
    { "LOOT_ROLL_ROLLED_GREED", "roll", "greed", { "roll", "item", "player" } },
    { "LOOT_ROLL_ROLLED_DE", "roll", "de", { "roll", "item", "player" } },
    { "LOOT_ROLL_WON", "won", nil, { "player", "item" } },
    { "LOOT_ROLL_YOU_WON", "won", nil, { "item" } },
    { "LOOT_ROLL_ALL_PASSED", "passed", nil, { "item" } },
}

local patterns
-- each game string's pattern by name, for making fake lines
local byName = {}

local function BuildPatterns()
    patterns = {}
    for _, line in ipairs(LINES) do
        local fmt = _G[line[1]]
        if type(fmt) == "string" then
            local pat, order = Pattern(fmt)
            local text = #fmt:gsub("%%%d?%$?[sd]", "")
            -- newer clients start each line with a "[Loot]" history link that takes a number
            -- ("|HlootHistory:%d|h[Loot]|h: %s won: %s"): extra leading arguments
            local args = line[4]
            local extra = #order - #args
            if extra > 0 then
                args = {}
                for k = 1, extra do args[k] = "history" end
                for _, a in ipairs(line[4]) do args[#args + 1] = a end
            end
            if extra >= 0 then
                local p = { pat = pat, order = order, text = text, what = line[2], choice = line[3],
                    args = args, extra = extra, fmt = fmt }
                patterns[#patterns + 1] = p
                byName[line[1]] = p
            end
        end
    end
    -- the most fixed text first, so "X automatically passed on: ... because" isn't read as a plain
    -- pass, nor "You won: ..." as a player called You
    table.sort(patterns, function(a, b) return a.text > b.text end)
end

-- what a loot line says: { what, choice, player, item, roll }, or nil
local function Parse(msg)
    for _, p in ipairs(patterns) do
        local caps = { msg:match(p.pat) }
        if caps[1] then
            local got = { what = p.what, choice = p.choice }
            for k, v in ipairs(caps) do
                got[p.args[p.order[k]] or "?"] = v
            end
            got.player = got.player or UnitName("player")
            got.roll = tonumber(got.roll)
            got.history = tonumber(got.history)
            return got
        end
    end
end
ORL.Parse = Parse

-- a loot line as the game would print it, from the string's name and its own arguments (the
-- history number, where the client has one, is filled in)
local function Format(name, ...)
    local p = byName[name]
    if not p then
        return nil
    end
    local fill = {}
    for k = 1, p.extra do fill[k] = 1 end
    local n = p.extra
    for k = 1, select("#", ...) do fill[n + k] = (select(k, ...)) end
    return p.fmt:format(unpack(fill, 1, n + select("#", ...)))
end
ORL.Format = Format

-- the log --------------------------------------------------------------------------------------------

local function GroupUnits()
    local units = { "player" }
    if IsInRaid and IsInRaid() then
        units = {}
        for i = 1, 40 do units[#units + 1] = "raid" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    return units
end

-- who's in the group: { {name, class} }, for the players who haven't chosen yet
local function Roster()
    local list = {}
    for _, u in ipairs(GroupUnits()) do
        if UnitExists(u) then
            local n = UnitName(u)
            local _, class = UnitClass(u)
            if n and not issecret(n) then
                list[#list + 1] = { name = n, class = not issecret(class) and class or nil }
            end
        end
    end
    return list
end

-- a player's name without the surname: chat lines say "Onoko Cliffstrider" where UnitName and
-- the "You ..." lines give "Onoko", so names are matched by their first word
local function Key(name)
    return name and name:match("^%S+") or name
end
ORL.Key = Key

-- class of a group member by name, for the name's colour
local function ClassOf(name)
    local units = GroupUnits()
    for _, u in ipairs(units) do
        if UnitExists(u) then
            local n, realm = UnitName(u)
            if not issecret(n) and n then
                local full = realm and realm ~= "" and (n .. "-" .. realm) or n
                if Key(n) == Key(name) or full == name then
                    local _, class = UnitClass(u)
                    if not issecret(class) then
                        return class
                    end
                end
            end
        end
    end
end

-- the oldest page for item that's still open and passes test(entry) if given (copies of one item
-- are rolled on together and settled in order)
-- history: the line's "[Loot]" link number, where the client has one; lines with different numbers
-- are different drops
-- (settled pages too when orSettled: every roll is printed, greed under a winning need too, and
-- maybe after the winner)
local function FindOpen(item, history, test, orSettled)
    local now, found = time(), nil
    for i = #db.entries, 1, -1 do
        local e = db.entries[i]
        if now - e.time > OPEN_FOR then
            break
        end
        if e.item == item and (orSettled or not e.done)
            and (not history or not e.history or e.history == history)
            and (not test or test(e)) then
            found = e
        end
    end
    return found
end

local function NewEntry(item, history)
    local e = { id = db.nextID, item = item, history = history, time = time(), rolls = {},
        group = Roster() }
    db.nextID = db.nextID + 1
    db.entries[#db.entries + 1] = e
    ORL.Trim()
    return e
end

-- drop the oldest pages past db.max
function ORL.Trim()
    while #db.entries > db.max do
        table.remove(db.entries, 1)
    end
end

-- this player's line on the page; the longer form of the name (with the surname) is kept
local function RollOf(e, player)
    local key = Key(player)
    for _, r in ipairs(e.rolls) do
        if Key(r.name) == key then
            if #player > #r.name then
                r.name = player
            end
            return r
        end
    end
end

ORL.ClassOf = ClassOf

local function AddRoll(e, player, choice)
    local r = { name = player, choice = choice, class = ClassOf(player) }
    e.rolls[#e.rolls + 1] = r
    return r
end

function ORL.Handle(msg)
    if issecret(msg) then
        if debug then
            ORL.Print("a loot line was secret.")
        end
        return
    end
    local got = Parse(msg)
    if not got then
        if debug and (msg:find("[Rr]oll") or msg:find("passed") or msg:find("won")) then
            ORL.Print("not matched: " .. msg:gsub("|", "||"))
        end
        return
    end
    local item, player, h = got.item, got.player, got.history
    if got.what == "choice" then
        -- a second choice from the same player: another copy of the item
        local e = FindOpen(item, h, function(x) return not RollOf(x, player) end) or NewEntry(item, h)
        AddRoll(e, player, got.choice)
    elseif got.what == "roll" then
        -- the oldest open page where this player chose but hasn't rolled, else a settled one,
        -- else any open one
        local e = FindOpen(item, h, function(x)
            local r = RollOf(x, player)
            return r and not r.roll and r.choice ~= "pass"
        end, true) or FindOpen(item, h, function(x) return not RollOf(x, player) end)
            or NewEntry(item, h)
        local r = RollOf(e, player) or AddRoll(e, player, got.choice)
        r.choice, r.roll = got.choice, got.roll
    elseif got.what == "won" or got.what == "passed" then
        local e = FindOpen(item, h) or NewEntry(item, h)
        e.done = true
        e.winner = nil
        if got.what == "won" then
            local r = RollOf(e, player)
            e.winner = r and r.name or player
        end
    end
    if ORL.Refresh then
        ORL.Refresh(true)
    end
end

-- events ----------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("CHAT_MSG_LOOT")
frame:SetScript("OnEvent", function(self, event, arg)
    if event == "ADDON_LOADED" then
        if arg ~= "OpcowsRollLog" then
            return
        end
        OpcowsRollLogDB = OpcowsRollLogDB or {}
        db = OpcowsRollLogDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then
                db[k] = v
            end
        end
        db.entries = db.entries or {}
        BuildPatterns()
        self:UnregisterEvent("ADDON_LOADED")
        if ORL.Setup then
            local ok, err = pcall(ORL.Setup)
            if not ok then
                ORL.Print("|cffff4040couldn't build the panel:|r " .. tostring(err))
            end
        end
    elseif event == "CHAT_MSG_LOOT" and db then
        ORL.Handle(arg)
    end
end)

-- slash command ---------------------------------------------------------------------------------------

-- fake loot lines made from the game's strings, to try the panel without a group
local function Test()
    local item = "|cff0070dd|Hitem:2244::::::::1:::::::|h[Krol Blade]|h|r"
    local f = Format
    local lines = {
        f("LOOT_ROLL_NEED", "Thrall", item),
        f("LOOT_ROLL_GREED_SELF", item),
        f("LOOT_ROLL_GREED", "Jaina", item),
        f("LOOT_ROLL_PASSED", "Rexxar", item),
        f("LOOT_ROLL_ROLLED_NEED", 87, item, "Thrall"),
        f("LOOT_ROLL_ROLLED_GREED", 42, item, UnitName("player")),
        f("LOOT_ROLL_ROLLED_GREED", 61, item, "Jaina"),
        f("LOOT_ROLL_WON", "Thrall", item),
    }
    for _, line in ipairs(lines) do
        ORL.Handle(line)
    end
end

-- five made-up items with different endings, to see the pages. The made-up players get classes
-- so their names are coloured.
local SIM_CLASS = { Thrall = "SHAMAN", Jaina = "MAGE", Rexxar = "HUNTER", Tyrande = "PRIEST" }
local function Sim()
    local me = UnitName("player")
    local function link(id, name, color)
        return "|cff" .. color .. "|Hitem:" .. id .. "::::::::1:::::::|h[" .. name .. "]|h|r"
    end
    local f = Format
    local items = {
        -- need beats need; the greed roll still shows (printed after the winner here)
        function()
            local it = link(6469, "Venomstrike", "0070dd")
            return { f("LOOT_ROLL_NEED", "Thrall", it), f("LOOT_ROLL_NEED", "Jaina", it),
                f("LOOT_ROLL_GREED_SELF", it), f("LOOT_ROLL_PASSED", "Rexxar", it),
                f("LOOT_ROLL_PASSED", "Tyrande", it),
                f("LOOT_ROLL_ROLLED_NEED", 87, it, "Thrall"), f("LOOT_ROLL_ROLLED_NEED", 61, it, "Jaina"),
                f("LOOT_ROLL_WON", "Thrall", it), f("LOOT_ROLL_ROLLED_GREED", 94, it, me) }
        end,
        -- you win on need
        function()
            local it = link(6473, "Armor of the Fang", "0070dd")
            return { f("LOOT_ROLL_NEED_SELF", it), f("LOOT_ROLL_NEED", "Rexxar", it),
                f("LOOT_ROLL_GREED", "Thrall", it), f("LOOT_ROLL_PASSED", "Jaina", it),
                f("LOOT_ROLL_PASSED", "Tyrande", it),
                f("LOOT_ROLL_ROLLED_NEED", 93, it, me), f("LOOT_ROLL_ROLLED_NEED", 12, it, "Rexxar"),
                f("LOOT_ROLL_ROLLED_GREED", 77, it, "Thrall"), f("LOOT_ROLL_YOU_WON", it) }
        end,
        -- everyone passes
        function()
            local it = link(6460, "Cobrahn's Grasp", "1eff00")
            return { f("LOOT_ROLL_PASSED_SELF", it), f("LOOT_ROLL_PASSED", "Thrall", it),
                f("LOOT_ROLL_PASSED", "Jaina", it), f("LOOT_ROLL_PASSED", "Rexxar", it),
                f("LOOT_ROLL_PASSED", "Tyrande", it), f("LOOT_ROLL_ALL_PASSED", it) }
        end,
        -- all greed
        function()
            local it = link(6631, "Living Root", "1eff00")
            return { f("LOOT_ROLL_GREED_SELF", it), f("LOOT_ROLL_GREED", "Thrall", it),
                f("LOOT_ROLL_GREED", "Jaina", it), f("LOOT_ROLL_GREED", "Rexxar", it),
                f("LOOT_ROLL_GREED", "Tyrande", it),
                f("LOOT_ROLL_ROLLED_GREED", 30, it, me), f("LOOT_ROLL_ROLLED_GREED", 55, it, "Thrall"),
                f("LOOT_ROLL_ROLLED_GREED", 75, it, "Jaina"), f("LOOT_ROLL_ROLLED_GREED", 8, it, "Rexxar"),
                f("LOOT_ROLL_ROLLED_GREED", 41, it, "Tyrande"), f("LOOT_ROLL_WON", "Jaina", it) }
        end,
        -- still rolling: some choices in, no numbers yet (the game prints them together)
        function()
            local it = link(10410, "Leggings of the Fang", "0070dd")
            return { f("LOOT_ROLL_NEED", "Rexxar", it), f("LOOT_ROLL_NEED", "Thrall", it),
                f("LOOT_ROLL_GREED_SELF", it) }
        end,
    }
    for _, make in ipairs(items) do
        for _, line in ipairs(make()) do
            if line then
                ORL.Handle(line)
            end
        end
        local e = db.entries[#db.entries]
        for _, r in ipairs(e and e.rolls or {}) do
            r.class = r.class or SIM_CLASS[r.name]
        end
        -- the made-up group, so the still-rolling page has players waiting
        if e then
            e.group = { { name = me, class = select(2, UnitClass("player")) } }
            for _, n in ipairs({ "Thrall", "Jaina", "Rexxar", "Tyrande" }) do
                e.group[#e.group + 1] = { name = n, class = SIM_CLASS[n] }
            end
        end
    end
    if ORL.Refresh then
        ORL.Refresh(true)
    end
end

local function Command(msg)
    local cmd = strtrim(msg or ""):lower()
    if cmd == "" then
        ORL.Toggle()
    elseif cmd == "lock" or cmd == "unlock" then
        db.locked = cmd == "lock"
        ORL.Print(db.locked and "locked." or "unlocked: drag the tab to move it.")
        ORL.Refresh()
    elseif cmd == "test" then
        Test()
        ORL.Print("added a test roll.")
    elseif cmd == "sim" then
        Sim()
        ORL.Print("added 5 made-up items: flip through them with the arrows.")
    elseif cmd == "debug" then
        debug = not debug
        ORL.Print(debug and "debug on: loot lines that aren't read are printed (until a reload)."
            or "debug off.")
    elseif cmd == "clear" then
        wipe(db.entries)
        ORL.Refresh()
        ORL.Print("log cleared.")
    elseif cmd == "reset" then
        db.edge, db.offset, db.free, db.lines = DEFAULTS.edge, DEFAULTS.offset, nil, DEFAULTS.lines
        ORL.Refresh()
        ORL.Print("tab back in the middle of the left edge, log back to its first length.")
    else
        ORL.Print("/orl opens or closes the log. /orl lock | unlock | test | sim | debug | clear | reset")
    end
end

SLASH_OPCOWSROLLLOG1 = "/orl"
SlashCmdList.OPCOWSROLLLOG = function(msg)
    -- errors go to chat: with Lua errors hidden, a failing command just leaves the text in the box
    local ok, err = pcall(Command, msg)
    if not ok then
        ORL.Print("|cffff4040error:|r " .. tostring(err))
        ORL.Print("loaded: " .. tostring(db ~= nil) .. ", panel: " .. tostring(ORL.Built == true)
            .. ", loot strings: " .. tostring(_G.LOOT_ROLL_WON ~= nil))
    end
end
