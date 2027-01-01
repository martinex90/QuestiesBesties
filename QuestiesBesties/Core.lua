-- QuestiesBesties: quest state, live sync, and the path engine.
-- Based on Sterling Quest Sync by Sterling (MIT license, see LICENSE).
local ADDON, S = ...

QuestiesBesties = S
S.PREFIX = "QuestiesBesties"   -- on every sync message; the game allows 16 characters
S.VERSION = 1          -- sync protocol; both sides must match or nothing is exchanged

local function msg(text) DEFAULT_CHAT_FRAME:AddMessage("|cff8ab8ffQuestiesBesties:|r " .. tostring(text)) end

S.msg = msg

-- Is this a "secret" value? In battlegrounds, arenas and some fights the game hides chat text, names and
-- spell ids from add-ons; reading or matching one throws an error, so anything that might be secret is skipped.
function S.IsSecret(...)
    if not issecretvalue then return false end

    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end

    return false
end

-- Chat detail per area (Options > Chat detail): 0 quiet (failures only), 1 simple, 2 advanced, 3 full.
-- Areas: sync, tooltip. Old debug_<area> toggles count as full.
S.CHAT_LEVELS = { [0] = "Quiet", [1] = "Simple", [2] = "Advanced", [3] = "Full" }

-- How much chat an area (sync, tooltip) is set to show: 0 quiet to 3 everything
function S.ChatLevel(area)
    local o = QuestiesBestiesDB and QuestiesBestiesDB.opts

    if not o then return 0 end

    local v = o["chat_" .. area]

    if v == nil then return o["debug_" .. area] and 3 or 0 end

    return v
end

-- say(area, level, text): printed when the area's chat detail is at least `level`. Level 0 always prints.
local function say(area, level, text)
    if S.ChatLevel(area) < (level or 0) then return false end
    if level and level >= 3 then DEFAULT_CHAT_FRAME:AddMessage("|cff8a93a8[QB " .. area .. " " .. date("%H:%M:%S") .. "]|r " .. tostring(text))
    else msg(text) end
    return true
end

S.Say = say

local function dbg(area, text) say(area, 3, text) end

S.Debug = dbg

-- One readable line for a sync message: chunk parts as "SNAP 3/20 (#id)", others by their first words.
-- One line describing a message for the Sync traffic list
local function describe(text)
    local kind, id, i, n, chunk = text:match("^(%u+)\t(%d+)\t(%d+)\t(%d+)\t(.*)$")

    if kind then return kind .. " part " .. i .. "/" .. n .. " (#" .. id .. ", " .. #chunk .. " bytes)", tonumber(i), tonumber(n) end

    return (text:gsub("\t", " "):sub(1, 60))
end

S.DescribeSync = describe

-- Run fn safely. One bad frame of drawing must never take the whole addon down.
local errCount, lastErr = 0, 0

-- Runs fn and reports an error in chat instead of breaking whatever called it
function S.Safe(what, fn, ...)
    local ok, err = pcall(fn, ...)

    if ok then return true end

    errCount = errCount + 1

    if GetTime() - lastErr > 30 then
        lastErr = GetTime()

        msg("|cffff6060Hit a snag in " .. what .. ":|r " .. tostring(err):sub(1, 160))

        if errCount > 5 then msg("If this keeps happening, /reload. If it still happens, report the message above on the QuestiesBesties page on GitHub.") end
    end

    return false
end

function S.Opt(key, default) local v = QuestiesBestiesDB and QuestiesBestiesDB.opts and QuestiesBestiesDB.opts[key]; if v == nil then return default end return v end
function S.InCombat() return InCombatLockdown and InCombatLockdown() end

---------------------------------------------------------------------------
-- Quest log state
---------------------------------------------------------------------------
local function tryCall(fn, ...)
    if type(fn) ~= "function" then return nil end

    local ok, a = pcall(fn, ...)

    if ok then return a end
end

-- Your quest log: every quest with its title, objectives and whether it's complete
function S.ReadLog()
    local log = {}
    local n = (GetNumQuestLogEntries and GetNumQuestLogEntries())
           or (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()) or 0
    for i = 1, n do
        local title, isHeader, isComplete, questID

        if GetQuestLogTitle then
            title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
        elseif C_QuestLog and C_QuestLog.GetInfo then
            local info = C_QuestLog.GetInfo(i)

            if info then title, isHeader, questID, isComplete = info.title, info.isHeader, info.questID, info.isComplete end
        end

        if not isHeader and questID and questID > 0 then
            local done = (isComplete == 1 or isComplete == true)

            if not done and C_QuestLog and C_QuestLog.IsComplete then
                local ok, v = pcall(C_QuestLog.IsComplete, questID); if ok and v then done = true end
            end

            log[questID] = { title = title or ("Quest " .. questID), complete = done, index = i }
        end
    end

    return log
end

-- Every quest the game says you've turned in
function S.ReadCompleted()
    local set = {}
    local list = tryCall(C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs)

    if type(list) == "table" then for _, id in ipairs(list) do set[id] = true end return set end

    local t = tryCall(GetQuestsCompleted)

    if type(t) == "table" then for id in pairs(t) do set[id] = true end end

    return set
end

-- Has this quest been turned in (by the game's list, or flagged completed)?
function S.IsFlaggedDone(qid)
    if not qid then return false end
    if S.completed[qid] then return true end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, qid); if ok and v then return true end
    end

    if IsQuestFlaggedCompleted then
        local ok, v = pcall(IsQuestFlaggedCompleted, qid); if ok and v then return true end
    end

    return false
end

S.log, S.completed, S.names = {}, {}, {}

-- Reads the quest log and the finished list again
function S.Refresh()
    S.log = S.ReadLog()
    S.completed = S.ReadCompleted()

    for qid, quest in pairs(S.log) do S.names[qid] = quest.title; S.LearnName(qid, quest.title) end
end

-- A quest's name from Questie, for quests the game has no name for here
local function questieName(qid)
    if type(QuestieLoader) ~= "table" or not QuestieLoader.ImportModule then return nil end

    local ok, db = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")

    if not ok or not db or not db.QueryQuestSingle then return nil end

    local ok2, name = pcall(db.QueryQuestSingle, qid, "name")

    if ok2 and type(name) == "string" and name ~= "" then return name end
end

-- Remember a quest name for good (SavedVariables), from any quest log we see.
function S.LearnName(qid, name)
    if not qid or not name or name == "" or name:find("^Quest #") then return end

    QuestiesBestiesDB.names = QuestiesBestiesDB.names or {}

    if QuestiesBestiesDB.names[qid] ~= name then QuestiesBestiesDB.names[qid] = name end
end

-- The best name we have for a quest: saved, partner logs, the game, then Questie
function S.QuestName(qid)
    if S.names[qid] then return S.names[qid] end

    for _, snap in pairs(S.snaps or {}) do if snap.log[qid] and snap.log[qid].title and snap.log[qid].title ~= "" then return snap.log[qid].title end end

    if QuestiesBestiesDB and QuestiesBestiesDB.names and QuestiesBestiesDB.names[qid] then return QuestiesBestiesDB.names[qid] end

    local qn = questieName(qid); if qn then S.LearnName(qid, qn); return qn end

    if C_QuestLog and C_QuestLog.GetQuestInfo then
        local ok, t = pcall(C_QuestLog.GetQuestInfo, qid); if ok and t and t ~= "" then return t end
    end

    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, t = pcall(C_QuestLog.GetTitleForQuestID, qid); if ok and t and t ~= "" then return t end
    end

    return "Quest #" .. qid
end

---------------------------------------------------------------------------
-- Profile: how you appear on the map (display name, race face, color). Shared with partners.
---------------------------------------------------------------------------
S.COLORS =
{
    { key = "gold",   name = "Gold",   rgb = { 1, .8, .1 } },
    { key = "red",    name = "Red",    rgb = { .95, .25, .25 } },
    { key = "blue",   name = "Blue",   rgb = { .35, .55, 1 } },
    { key = "green",  name = "Green",  rgb = { .35, .85, .45 } },
    { key = "purple", name = "Purple", rgb = { .72, .5, 1 } },
    { key = "orange", name = "Orange", rgb = { 1, .55, .15 } },
    { key = "pink",   name = "Pink",   rgb = { 1, .5, .8 } },
    { key = "teal",   name = "Teal",   rgb = { .25, .85, .85 } },
    { key = "white",  name = "White",  rgb = { 1, 1, 1 } },
}

S.RACES = { "Human", "Dwarf", "NightElf", "Gnome", "Orc", "Scourge", "Tauren", "Troll", "SkyborneElf" }
S.RACE_NAME = { Human = "Human", Dwarf = "Dwarf", NightElf = "Night Elf", Gnome = "Gnome", Orc = "Orc", Scourge = "Undead", Tauren = "Tauren", Troll = "Troll", SkyborneElf = "Skyborne" }

local ATLAS = { Human = "raceicon-human-male", Dwarf = "raceicon-dwarf-male", NightElf = "raceicon-nightelf-male", Gnome = "raceicon-gnome-male",
                Orc = "raceicon-orc-male", Scourge = "raceicon-undead-male", Tauren = "raceicon-tauren-male", Troll = "raceicon-troll-male",
                SkyborneElf = "raceicon-bloodelf-male" }   -- Skyborne Elves share the Blood Elf look
-- whatever the client calls them (SkyborneElf, Skyborne, Skyelf...), treat it as one race
local function normRace(tok)
    if not tok then return nil end
    if tok:lower():find("sky") then return "SkyborneElf" end

    return tok
end

S.NormRace = normRace

-- the player's own race token is always accepted, even one this list doesn't know yet
local function knownRace(tok) for _, r in ipairs(S.RACES) do if r == tok then return true end end return false end

local SHEET = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races"
local COORDS = { Human = { 0, .25, 0, .25 }, Dwarf = { .25, .5, 0, .25 }, Gnome = { .5, .75, 0, .25 }, NightElf = { .75, 1, 0, .25 },
                 Tauren = { 0, .25, .25, .5 }, Scourge = { .25, .5, .25, .5 }, Troll = { .5, .75, .25, .5 }, Orc = { .75, 1, .25, .5 } }

-- The r, g, b of one of the profile colours
function S.ColorRGB(key)
    for _, c in ipairs(S.COLORS) do if c.key == key then return c.rgb[1], c.rgb[2], c.rgb[3] end end

    return 1, .8, .1
end

-- Put a race face on a texture. Tries the client's atlas, then the classic sprite sheet, then a plain tile.
-- female = true picks the female portrait (falling back to the male one if the client has none).
function S.SetFace(texture, race, female)
    race = race or "Troll"
    race = normRace(race)

    local a, b = female and "female" or "male", female and "male" or "female"
    local base = (ATLAS[race] or ("raceicon-" .. race:lower() .. "-male")):gsub("%-male$", "")
    local tries = { base .. "-" .. a, "raceicon128-" .. race:lower() .. "-" .. a, base .. "-" .. b }

    if race == "SkyborneElf" then
        -- the client's own Skyborne portrait first, the Blood Elf one as a stand-in
        tries = { "raceicon-skyborne-" .. a, "raceicon128-skyborne-" .. a, "raceicon-skyborneelf-" .. a,
                  "raceicon-bloodelf-" .. a, "raceicon128-bloodelf-" .. a, "raceicon-skyborne-" .. b, "raceicon-bloodelf-" .. b }
    end

    if texture.SetAtlas then
        for _, name in ipairs(tries) do
            local ok = pcall(texture.SetAtlas, texture, name)

            if ok and (not texture.GetAtlas or texture:GetAtlas()) then texture:SetTexCoord(0, 1, 0, 1) return "atlas" end
        end
    end

    if COORDS[race] then
        local ok = texture:SetTexture(SHEET)

        -- the classic sheet has the male faces in its top half and the female faces in the bottom half
        local dv = female and .5 or 0

        if ok ~= false then local c = COORDS[race]; texture:SetTexCoord(c[1], c[2], c[3] + dv, c[4] + dv) return "sheet" end
    end

    -- unknown race or no art: a plain tile (tinted by the caller) with nothing else
    texture:SetTexture(nil); texture:SetColorTexture(.6, .6, .65, 1); return "plain"
end

S.FaceSource = function(race) local texture = UIParent:CreateTexture(); local how = S.SetFace(texture, race); texture:Hide(); return how end

-- Your profile (display name, colour, race face), created on first use
function S.Profile()
    QuestiesBestiesDB.profile = QuestiesBestiesDB.profile or {}

    local profile = QuestiesBestiesDB.profile

    if not profile.name or profile.name == "" then profile.name = S.MyName() end
    if profile.race then profile.race = normRace(profile.race) end

    local _, token = UnitRace("player"); token = normRace(token)

    if not profile.race then
        profile.race = token or "Troll"

        if token and not knownRace(token) then table.insert(S.RACES, token); S.RACE_NAME[token] = (UnitRace("player")) end
    end

    if not profile.color then profile.color = "gold" end

    -- a woman's picture for a woman, until you pick one yourself
    if not profile.picked and profile.race == token and UnitSex("player") == 3 then profile.female = true end

    return profile
end

-- A partner's own race (the game's word for it) and whether they're female, by their character id. nil until the game knows them.
function S.PartnerLooks(partner)
    if not partner then return nil end

    if not partner.looks and partner.guid and type(GetPlayerInfoByGUID) == "function" then
        local ok, _, _, _, race, sex = pcall(GetPlayerInfoByGUID, partner.guid)

        if ok and race and race ~= "" then partner.looks = { race = normRace(race), female = sex == 3 } end
    end

    if partner.looks then return partner.looks.race, partner.looks.female end
end

-- Did this partner pick a picture themselves? Copies up to 1.0.0 don't say so: there it's one that isn't their own character's
-- (theirs all started out male).
local function pickedPicture(name)
    local profile = S.profiles and S.profiles[name]

    if not profile or profile.picked then return profile ~= nil end

    local race, female = S.PartnerLooks(S.FindPartner(name))

    return race ~= nil and (profile.race ~= race or profile.female and not female) or false
end

-- Which drawn picture a partner gets: race, and true for a female one. The one they picked, else their own character's.
function S.PartnerFace(name)
    local profile = S.profiles and S.profiles[name]
    local race, female = S.PartnerLooks(S.FindPartner(name))

    if race and not pickedPicture(name) then return race, female end

    return profile and profile.race or "Troll", profile and profile.female
end

---------------------------------------------------------------------------
-- The game's own picture of a character, as on the unit frames: their face, their hair and what's on their head
---------------------------------------------------------------------------
-- The game draws one of a character it can see: you, your group, who you target or point at. An add-on can't save or send it,
-- so a partner's is taken when they come by, and lasts until the next /reload.
local pictures = {}     -- textures by character id
local album = CreateFrame("Frame")
local myLook = 0        -- counts up when you look different

album:Hide()

-- Lets the game draw a unit's picture on a texture. true: square, not cut to a circle.
local function takePicture(texture, unit)
    if type(SetPortraitTexture) ~= "function" or not pcall(SetPortraitTexture, texture, unit, true) then return false end

    texture:SetTexCoord(0, 1, 0, 1)

    return true
end

-- Takes a new picture of a unit when it's you or a partner
local function look(unit)
    if S.IsSecret(unit) then return end

    local ok, id = pcall(UnitGUID, unit)

    if not ok or S.IsSecret(id) or not id then return end
    if id == S.MyGUID() then myLook = myLook + 1; S.UI_Update() return end
    if not S.PartnerByGUID(id) then return end

    local texture = pictures[id] or album:CreateTexture(nil, "ARTWORK")

    if not takePicture(texture, unit) or pictures[id] then return end

    pictures[id] = texture; S.UI_Update()
end

-- You and everybody in your group
local function lookAround()
    look("player")

    local unit = IsInRaid() and "raid" or "party"

    for i = 1, GetNumGroupMembers() or 0 do look(unit .. i) end
end

for _, event in ipairs({ "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "PORTRAITS_UPDATED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
    pcall(album.RegisterEvent, album, event)
end

album:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_PORTRAIT_UPDATE" or event == "UNIT_MODEL_CHANGED" then look(unit)
    elseif event == "PLAYER_TARGET_CHANGED" then look("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then look("mouseover")
    else
        -- the game lost what it drew (other graphics settings): only who's here now can be drawn again
        if event == "PORTRAITS_UPDATED" then for id, texture in pairs(pictures) do texture:Hide(); pictures[id] = nil end end

        C_Timer.After(1, lookAround)
    end
end)

-- Puts your picture on a texture: your character as they look now, or the drawn one you picked. true for the real one, which
-- shouldn't be tinted.
function S.MyFace(texture)
    local profile = S.Profile()

    if not profile.picked and (texture.look == myLook or takePicture(texture, "player")) then texture.look = myLook; return true end

    texture.look = nil

    S.SetFace(texture, profile.race, profile.female)

    return false
end

-- The game's picture of a partner, a texture of their own. nil when they haven't come by yet, or picked a drawn one.
function S.PartnerPicture(name)
    local partner = S.FindPartner(name)

    if not (partner and partner.guid) or pickedPicture(name) then return nil end

    return pictures[partner.guid]
end

-- Where you are: map id and x, y on it
function S.PlayerPos()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end

    local map = C_Map.GetBestMapForUnit("player")

    if not map then return nil end

    local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")

    if not ok or not pos then return nil end

    local x, y = pos:GetXY()

    if not x or (x == 0 and y == 0) then return nil end

    return map, x * 100, y * 100
end

-- A map's name, or "Map <id>" when the game doesn't know it
function S.MapName(map)
    if C_Map and C_Map.GetMapInfo and map then
        local ok, info = pcall(C_Map.GetMapInfo, map)

        if ok and info and info.name then return info.name end
    end

    return "Unknown zone"
end

---------------------------------------------------------------------------
-- Your quest log as text: what a sync sends, and Export and Import
---------------------------------------------------------------------------
local function clean(s) return (tostring(s or ""):gsub("[|;,~%^:]", " ")) end

S.Clean = clean

-- Current log as qid -> encoded entry, plus the set of completed quest ids.
function S.SnapshotPieces()
    S.Refresh()

    local entries = {}

    for qid, quest in pairs(S.log) do
        local objs = {}

        if S.ObjectiveList then for _, o in ipairs(S.ObjectiveList(qid, quest.index)) do objs[#objs + 1] = clean(o.text):gsub("%s+", " ") end end

        entries[qid] = qid .. "." .. (quest.complete and "c" or "a") .. "." .. clean(quest.title) .. "." .. table.concat(objs, "~")
    end

    return entries, S.completed
end

-- The order this character finished its quests, from Questie's journey (every accept and turn-in,
-- timestamped, kept since Questie was installed). qid -> position; nil without it.
local rankCache, rankKey

-- When each quest was finished, from Questie's journey
function S.DoneTimes()
    local q = rawget(_G, "Questie")
    local j = type(q) == "table" and q.db and q.db.char and q.db.char.journey

    if type(j) ~= "table" then return nil end

    local t = {}

    for i, e in ipairs(j) do
        local qid = type(e) == "table" and e.Event == "Quest" and e.SubType == "Complete" and tonumber(e.Quest)

        if qid and not t[qid] then t[qid] = tonumber(e.Timestamp) or i end
    end

    return t
end

-- Each finished quest's place in the order you did them (cached until something changes)
function S.CompletedRank()
    local q = rawget(_G, "Questie")
    local j = type(q) == "table" and q.db and q.db.char and q.db.char.journey
    local key = type(j) == "table" and #j or -1

    if rankCache and rankKey == key then return rankCache end

    local t = S.DoneTimes()

    if not t then return nil end

    local list = {}

    for qid in pairs(t) do list[#list + 1] = qid end

    table.sort(list, function(a, b) if t[a] ~= t[b] then return t[a] < t[b] end return a < b end)

    local r = {}

    for i, qid in ipairs(list) do r[qid] = i end

    rankCache, rankKey = r, key

    return r
end

-- Finished quests in the order they were done: anything Questie never saw first (by id), then by date.
local function orderDone(list)
    local r = S.CompletedRank()

    if not r then table.sort(list) return end

    table.sort(list, function(a, b)
        local ra, rb = r[a], r[b]

        if ra and rb then return ra < rb end
        if ra then return false end
        if rb then return true end

        return a < b
    end)
end

-- Your quest log and finished quests packed into one string to send
function S.MakeSnapshot(seq)
    local entries, completed = S.SnapshotPieces()
    local parts = {}

    for _, entry in pairs(entries) do parts[#parts + 1] = entry end

    table.sort(parts)

    local done = {}

    for qid in pairs(completed) do done[#done + 1] = qid end

    orderDone(done)

    return table.concat({ "QBQ1", clean(S.MyName()), clean(GetRealmName()), UnitLevel("player") or 0,
                          table.concat(parts, ";"), table.concat(done, ","), time(), "=", seq or 0 }, "^")
end

-- Snapshot table back to a string (used to persist a partner snapshot after applying deltas).
function S.SnapshotToString(snap)
    local parts = {}

    for qid, quest in pairs(snap.log) do parts[#parts + 1] = qid .. "." .. (quest.complete and "c" or "a") .. "." .. clean(quest.title) .. "." .. table.concat(quest.objs or {}, "~") end

    table.sort(parts)

    local done = {}

    for qid in pairs(snap.completed) do done[#done + 1] = qid end

    local rk = snap.rank or {}

    table.sort(done, function(a, b) local ra, rb = rk[a] or 0, rk[b] or 0; if ra ~= rb then return ra < rb end; return a < b end)

    return table.concat({ "QBQ1", clean(snap.name), clean(snap.realm), snap.level or 0, table.concat(parts, ";"), table.concat(done, ","), snap.at or time(), "=", snap.seq or 0, snap.label or "", snap.ordered and "o" or "" }, "^")
end

-- Reads a quest-log string back into a table, or returns why it couldn't
function S.ParseSnapshot(str)
    if type(str) ~= "string" then return nil, "empty" end

    str = str:gsub("^%s+", ""):gsub("%s+$", ""):gsub("||", "|"):gsub("[\r\n]", "")

    local f = {}

    for piece in (str .. "^"):gmatch("(.-)%^") do f[#f + 1] = piece end

    -- STR3: what 1.0.0 saved of a partner
    if not (f[1] == "QBQ1" or f[1] == "STR3") then return nil, "not a quest log string" end

    local snap = { name = f[2], realm = f[3], level = tonumber(f[4]) or 0, log = {}, completed = {}, at = tonumber(f[7]) or 0, seq = tonumber(f[9]) or 0, label = f[10] }

    for item in (f[5] or ""):gmatch("[^;]+") do
        local qid, st, title, objs = item:match("^(%d+)%.(%a)%.([^%.]*)%.?(.*)$")

        if qid then
            local o = {}

            for t in (objs or ""):gmatch("[^~]+") do o[#o + 1] = t end

            snap.log[tonumber(qid)] = { title = title, complete = (st == "c"), objs = o }
        end
    end

    -- finished quests arrive in the order they were done when field 11 says so ("o")
    snap.rank, snap.rankMax, snap.ordered = {}, 0, f[11] == "o"

    for qid in (f[6] or ""):gmatch("%d+") do
        qid = tonumber(qid)

        if not snap.completed[qid] then snap.completed[qid] = true; snap.rankMax = snap.rankMax + 1; snap.rank[qid] = snap.rankMax end
    end

    return snap
end

-- Import a quest-log string. An offline sync string opens its own window.
function S.ImportString(str)
    str = (str or ""):gsub("^%s+", ""):gsub("%s+$", "")

    if str:sub(1, 5) == "QBO1:" then
        -- an offline sync string: it has its own window (parts, signature, who it's from)
        if S.UI_Offline then S.UI_Offline(nil, str) else msg("That's an offline sync string. Open a partner's right-click menu > Offline sync.") end

        return
    end

    local snap, err = S.ParseSnapshot(str)

    if not snap then msg("Couldn't read that: " .. err) return end

    snap.source = "import"

    if not S.AddPartner(snap.name, true) then return end

    S.StoreSnap(snap.name, snap, str)
    msg("Imported " .. snap.name .. "'s quest log (level " .. snap.level .. ").")
    S.UI_Update()
end

---------------------------------------------------------------------------
-- Live sync
---------------------------------------------------------------------------
-- One addon message carries at most 255 bytes. A part is "KIND<tab>id<tab>i<tab>n<tab>" (up to 20 bytes) plus
-- this much of the text, so every message stays inside the limit and ChatThrottleLib accepts it.
local CHUNK = 232
local inbox, queue, draining = {}, {}, false
local heard, pinged = {}, {}          -- per partner name

S.snaps = {}                           -- name -> snapshot table (live / saved / import)
S.profiles = {}                        -- name -> { name=, race=, color= } learned from partners

-- Names compared without realm, case, spaces (including the no-break space the game uses in names
-- like "Kaelith Emberfall" in some messages) or hyphens, so one character always matches itself.
local function squash(n)
    n = tostring(n or ""):gsub("\194\160", ""):gsub("[%s%-_%.']", "")

    return n:lower()
end

S.SquashName = squash

-- A character name without its realm
local function stripRealm(n)
    n = tostring(n or "")

    for _, fn in ipairs({ "GetNormalizedRealmName", "GetRealmName" }) do
        local f = _G[fn]

        if type(f) == "function" then
            local ok, r = pcall(f)

            if ok and type(r) == "string" and r ~= "" then
                local suf = "-" .. r:gsub("%s", "")

                if #n > #suf and n:sub(-#suf):lower() == suf:lower() then return n:sub(1, -#suf - 1) end
            end
        end
    end

    return (n:gsub("%-[^%-]+$", function(rest) return rest:find(" ") and rest or "" end))
end

-- Is this me? Works on raw senders ("Kaelith Emberfall-Realm"), short names and look-alikes.
-- Every spelling of my own name the game will give us. On this client UnitName("player") can return
-- only the first word of a name with a space ("Kaelith" for "Kaelith Emberfall"), while other players' messages
-- carry the full name, so we also ask the other name APIs and remember the full name once we see it.
do
    local seed = (time and time() or 0) + math.floor(((GetTime and GetTime()) or 0) * 1000) + math.floor(((type(debugprofilestop) == "function" and debugprofilestop()) or 0) * 1000)

    S.SESSION_TOKEN = tostring(math.random(100000, 999999)) .. tostring(seed % 1000000)
end

-- Every way your own name can appear (full name, first word, profile name), squashed for matching
function S.MyNames()
    local set = {}

    local function add(n) if type(n) == "string" and n ~= "" and n ~= UNKNOWNOBJECT then set[squash(stripRealm(n))] = true end end
    local function try(fn, ...) if type(fn) == "function" then local ok, a = pcall(fn, ...); if ok then add(a) end end end

    try(UnitName, "player")
    try(UnitFullName, "player")
    try(GetUnitName, "player", true)

    if type(GetPlayerInfoByGUID) == "function" and type(UnitGUID) == "function" then
        local okG, guid = pcall(UnitGUID, "player")

        if okG and guid then local ok, _, _, _, _, _, n = pcall(GetPlayerInfoByGUID, guid); if ok then add(n) end end
    end

    if QuestiesBestiesDB and QuestiesBestiesDB.myFullName then add(QuestiesBestiesDB.myFullName) end

    set[""] = nil

    return set
end

-- Is this name you?
function S.IsMe(name)
    if not name or name == "" then return false end

    local set = S.MyNames()

    return set[squash(stripRealm(name))] or set[squash(name)] or false
end

-- Our own message came back with our session token: whatever name it carries is us.
function S.LearnMyName(n)
    if not n or n == "" or not QuestiesBestiesDB then return end
    if QuestiesBestiesDB.myFullName ~= n then QuestiesBestiesDB.myFullName = n; S.Debug("sync", "learned your full name: " .. n) end
end

-- My character's full name: the one learned from our own echoed messages, else the longest the game gives.
function S.MyName()
    if QuestiesBestiesDB and QuestiesBestiesDB.myFullName then return QuestiesBestiesDB.myFullName end

    local best = (pcall(UnitName, "player") and UnitName("player")) or "?"

    local function try(fn, ...) if type(fn) == "function" then local ok, a = pcall(fn, ...); if ok and type(a) == "string" and #a > #best then best = a end end end

    try(UnitFullName, "player"); try(GetUnitName, "player", false)

    if type(GetPlayerInfoByGUID) == "function" and type(UnitGUID) == "function" then
        local okG, guid = pcall(UnitGUID, "player")

        if okG and guid then local ok, _, _, _, _, _, n = pcall(GetPlayerInfoByGUID, guid); if ok and type(n) == "string" and #n > #best then best = n end end
    end

    return (best:gsub("%-.*$", ""))
end

-- A partner whose character name starts with my name and whose profile is exactly mine is me.
function S.LooksLikeMe(name)
    if S.IsMe(name) then return true end

    local okM, me = pcall(UnitName, "player")

    if not okM or not me or me == "" then return false end

    local first = tostring(name or ""):match("^(%S+)")

    if not first or squash(first) ~= squash(me) or squash(name) == squash(me) then return false end

    local mine, theirs = S.Profile and S.Profile(), S.profiles and S.profiles[name]

    return mine and theirs and theirs.name == mine.name and theirs.race == mine.race and theirs.color == mine.color or false
end

-- Do two character names match, ignoring spaces, case and realm?
local function sameName(a, b)
    if not a or not b then return false end
    if squash(a) == squash(b) then return true end

    a, b = a:lower():gsub("%-.*$", ""), b:lower():gsub("%-.*$", "")

    return squash(a) == squash(b)
end

S.SameName = sameName

S.sync = { sent = 0, recv = 0, bytesOut = 0, bytesIn = 0, snapsIn = 0, snapsOut = 0, per = {} }

-- Per-partner counters (persisted). bump("Brannoc", "sent", 1); for a group key every enabled partner in the group is credited.
local function perStat(name)
    QuestiesBestiesDB.syncStats = QuestiesBestiesDB.syncStats or {}
    QuestiesBestiesDB.syncStats[name] = QuestiesBestiesDB.syncStats[name] or { sent = 0, recv = 0, bytesOut = 0, bytesIn = 0, snapsOut = 0, deltasOut = 0, snapsIn = 0, deltasIn = 0, acks = 0, replays = 0, resyncs = 0 }

    return QuestiesBestiesDB.syncStats[name]
end

S.PerStat = perStat

-- Which partners a sync state key covers (a whisper key is one person, GROUP is everyone in the group)
local function namesForKey(key)
    if key:sub(1, 2) == "W:" then return { key:sub(3) } end

    local out = {}

    for _, partner in ipairs(QuestiesBestiesDB.partners or {}) do
        if partner.on and IsInGroup and IsInGroup() then
            local unit = IsInRaid() and "raid" or "party"

            for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do if sameName(UnitName(unit .. i), partner.name) then out[#out + 1] = partner.name end end
        end
    end

    return out
end

-- Same counters since login or /reload (not saved): S.SessionStat(name)
function S.SessionStat(name)
    S.sync.per[name] = S.sync.per[name] or { sent = 0, recv = 0, bytesOut = 0, bytesIn = 0, snapsOut = 0, deltasOut = 0, snapsIn = 0, deltasIn = 0, acks = 0, replays = 0, resyncs = 0 }

    return S.sync.per[name]
end

-- Adds to a per-partner counter in the This session stats
local function bump(keyOrName, field, n, stamp)
    local names = keyOrName:find("^W:") and namesForKey(keyOrName) or (keyOrName == "GROUP" and namesForKey("GROUP") or { keyOrName })

    for _, name in ipairs(names) do
        local st = perStat(name); st[field] = (st[field] or 0) + (n or 1); if stamp then st[stamp] = time() end
        local ss = S.SessionStat(name); ss[field] = (ss[field] or 0) + (n or 1); if stamp then ss[stamp] = time() end
    end
end

-- The most recent sync event, for the Sync page: { text=, at= }
function S.SyncEvent(text) S.sync.lastEvent = { text = text, at = time() }; if S.UI_Update then S.UI_Update() end end

---------------------------------------------------------------------------
-- Partners: any number, each with its own on/off switch and its own snapshot.
---------------------------------------------------------------------------
local function shortName(n) return n and (n:match("^([^%-]+)") or n) or nil end

function S.Partners() QuestiesBestiesDB.partners = QuestiesBestiesDB.partners or {}; return QuestiesBestiesDB.partners end

-- A partner by name, and their place in the list
function S.FindPartner(name)
    for i, partner in ipairs(S.Partners()) do if sameName(partner.name, name) then return partner, i end end
end

-- Ten partners at most: every partner is a full quest history kept in your saved data and a share
-- of the game's addon message budget, and ten is plenty for a levelling group.
S.MAX_PARTNERS = 10

function S.PartnersFull() return #S.Partners() >= S.MAX_PARTNERS end

local fullSaid = 0

-- A random half of the secret that signs offline sync strings (the other half is the partner's).
local function newKey()
    local t = {}

    for i = 1, 4 do t[i] = ("%04x"):format(math.random(0, 65535)) end

    return table.concat(t)
end

-- Adds someone to the Sync list (up to the partner limit), or switches them back on
function S.AddPartner(name, enabled)
    name = shortName(name); if not name or name == "" then return end

    if sameName(name, UnitName("player")) or S.IsMe(name) then return end

    local partner = S.FindPartner(name)

    if partner then if enabled ~= nil then partner.on = enabled end; partner.k1 = partner.k1 or newKey(); return partner end
    if S.PartnersFull() then
        if GetTime() - fullSaid > 5 then fullSaid = GetTime(); msg("|cffff9b92Your Sync list is full|r (" .. S.MAX_PARTNERS .. " partners). Remove someone on the Sync tab before adding " .. name .. ".") end

        return nil
    end

    partner = { name = name, on = (enabled ~= false), k1 = newKey() }

    table.insert(S.Partners(), partner); S.FreshCount(name); S.AllowAgain(name)

    return partner
end

-- Takes someone off the Sync list and forgets their quest log. "byYou": you did it yourself, so their add-on, which
-- still has you on its list, can't ask you to add them back.
function S.RemovePartner(name, byYou)
    local partner, i = S.FindPartner(name)

    if partner and S.IsFav and S.IsFav(partner) then S.SetFav(partner, false) end   -- a removed partner is no longer a favourite
    if partner then
        table.remove(S.Partners(), i); S.snaps[partner.name] = nil

        if byYou then QuestiesBestiesDB.removed = QuestiesBestiesDB.removed or {}; QuestiesBestiesDB.removed[partner.name] = true end

        if QuestiesBestiesDB.snaps then QuestiesBestiesDB.snaps[partner.name] = nil end
        if QuestiesBestiesDB.offline then QuestiesBestiesDB.offline[partner.name] = nil end
    end

    -- an open invite goes too, or their answer to it would put them back
    local key = S.FindInvite(name); if key then S.Invites()[key] = nil end

    S.FreshCount(name)

end

-- Keeps a partner's quest log after a sync, and tells the windows to update
function S.StoreSnap(name, snap, str)
    name = shortName(name)

    if sameName(name, UnitName("player")) then return end

    S.snaps[name] = snap

    if snap.label and snap.label ~= "" and snap.seq then
        QuestiesBestiesDB.recvLabels = QuestiesBestiesDB.recvLabels or {}
        QuestiesBestiesDB.recvLabels[name] = QuestiesBestiesDB.recvLabels[name] or {}
        QuestiesBestiesDB.recvLabels[name][snap.label] = snap.seq
    end

    for qid, quest in pairs(snap.log) do S.LearnName(qid, quest.title) end

    QuestiesBestiesDB.snaps = QuestiesBestiesDB.snaps or {}
    QuestiesBestiesDB.snaps[name] = str
end

-- Is this person in your party or raid?
local function inGroup(name)
    if not (IsInGroup and IsInGroup()) then return false end

    local unit = IsInRaid() and "raid" or "party"

    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
        if sameName(UnitName(unit .. i), name) then return true, UnitIsConnected(unit .. i) and true or false end
    end

    return false
end

-- The partners in your group right now: name -> true
local function partnersInGroup()
    local here = {}

    for _, partner in ipairs(S.Partners()) do if partner.on and inGroup(partner.name) then here[partner.name] = true end end

    return here
end

local bnetAt, bnetNames = -100, {}

-- The characters your Battle.net friends are playing right now, as far as a whisper can reach them: this version of
-- the game, your faction, and your realm unless names are one of a kind. Read again after 10 seconds at the earliest.
local function battleNetFriends()
    if GetTime() - bnetAt < 10 then return bnetNames end

    bnetAt, bnetNames = GetTime(), {}

    if type(C_BattleNet) ~= "table" or type(BNGetNumFriends) ~= "function" then return bnetNames end

    pcall(function()
        local faction = UnitFactionGroup("player")
        local anyRealm = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()

        for i = 1, (BNGetNumFriends() or 0) do
            for j = 1, (C_BattleNet.GetFriendNumGameAccounts(i) or 0) do
                local info = C_BattleNet.GetFriendGameAccountInfo(i, j)

                if info and info.clientProgram == "WoW" and info.isOnline and info.wowProjectID == WOW_PROJECT_ID and info.factionName == faction
                    and (anyRealm or info.realmID == GetRealmID()) and info.characterName and not S.IsMe(info.characterName) then
                    bnetNames[#bnetNames + 1] = info.characterName
                end
            end
        end
    end)

    return bnetNames
end

-- Is this the character a Battle.net friend is playing right now?
local function battleNetOnline(name)
    for _, who in ipairs(battleNetFriends()) do if sameName(who, name) then return true end end

    return false
end

-- Returns online(bool), how("addon"/"group"/"friend"/"guild"/nil) for one partner name.
function S.PartnerStatus(name)
    name = name or (S.Partners()[1] and S.Partners()[1].name)

    if not name or name == "" then return false, nil end
    if heard[name] and GetTime() - heard[name] < 120 then return true, "addon" end

    local inG, conn = inGroup(name)

    if inG then return conn, "group" end
    if type(C_FriendList) == "table" and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        for i = 1, (C_FriendList.GetNumFriends() or 0) do
            local ok, info = pcall(C_FriendList.GetFriendInfoByIndex, i)

            if ok and info and sameName(info.name, name) then return info.connected and true or false, "friend" end
        end
    end

    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, (GetNumGuildMembers() or 0) do
            local gname, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)

            if sameName(gname, name) then return online and true or false, "guild" end
        end
    end

    if battleNetOnline(name) then return true, "friend" end   -- not there: they may be on another character, so can't tell

    return false, nil
end

-- What to call a partner: your nickname for them, else the name they chose, else their character's first name.
function S.Nickname(name) return QuestiesBestiesDB.nicknames and QuestiesBestiesDB.nicknames[shortName(name) or ""] end

-- Sets or clears your nickname for a partner
function S.SetNickname(name, nick)
    name = shortName(name); if not name then return end
    QuestiesBestiesDB.nicknames = QuestiesBestiesDB.nicknames or {}
    nick = nick and nick:gsub("[|^:;,~]", ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
    QuestiesBestiesDB.nicknames[name] = (nick ~= "" and nick:sub(1, 16)) or nil
end

-- Switches a partner on or off (the tick on the Sync tab). On: you sync, and they count for Catch-up and show in tooltips and
-- the quest log. Off: none of that; their quests are kept, and switching them on again catches up.
function S.SwitchPartner(name, on)
    local partner = S.FindPartner(name); if not partner then return end

    partner.on = on and true or false

    if on and S.PartnerOnline(partner.name) then S.RequestPartner(partner.name); S.ScheduleBroadcast() end
    if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end
    if S.UI_Switched then S.UI_Switched() end
end

-- The partners that are switched on and whose quests we have (never yourself), sorted by name: { { name =, sn = their quests } }
function S.ShownPartners()
    local out, me = {}, UnitName("player")

    for _, partner in ipairs(S.Partners()) do
        local snap = S.snaps[partner.name]

        if type(snap) == "table" and type(snap.log) == "table" and partner.name ~= me and not S.IsMe(partner.name) and partner.on then out[#out + 1] = { name = partner.name, sn = snap } end
    end

    table.sort(out, function(a, b) return a.name < b.name end)

    return out
end

-- Class token for a partner (group, friends list or guild roster), for a colour before they've sent a profile.
function S.PartnerClass(name)
    if IsInGroup and IsInGroup() then
        local unit = IsInRaid() and "raid" or "party"

        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            if sameName(UnitName(unit .. i), name) then local _, classToken = UnitClass(unit .. i); return classToken end
        end
    end

    if type(C_FriendList) == "table" and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        for i = 1, (C_FriendList.GetNumFriends() or 0) do
            local ok, info = pcall(C_FriendList.GetFriendInfoByIndex, i)

            if ok and info and sameName(info.name, name) and info.className then
                for tok, loc in pairs(LOCALIZED_CLASS_NAMES_MALE or {}) do if loc == info.className then return tok end end
                for tok, loc in pairs(LOCALIZED_CLASS_NAMES_FEMALE or {}) do if loc == info.className then return tok end end
            end
        end
    end

    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, (GetNumGuildMembers() or 0) do
            local gname, _, _, _, _, _, _, _, _, _, classToken = GetGuildRosterInfo(i)

            if sameName(gname, name) then return classToken end
        end
    end
end

-- When we last got quest data from them (their snapshot's time), or nil.
function S.LastSynced(name) local snap = S.snaps[shortName(name) or ""]; return snap and snap.at or nil end

-- How a partner is shown: your nickname, else their profile name, else their first name
function S.PartnerLabel(name)
    local n = shortName(name) or "?"
    local nick = S.Nickname(n)

    if nick then return nick end

    local prof = S.profiles and S.profiles[n]

    if prof and prof.name and prof.name ~= "" and prof.name ~= n then return prof.name end

    return n:match("^(%S+)") or n
end

S.ADDON_VER = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")) or "?"

-- Build number: one number that only ever goes up, used for every "older / newer" check so the
-- visible version can be anything. It is worked out from the version text, so nothing extra travels.
-- Released versions have three parts; internal builds add a fourth (1.0.0.01, 1.0.0.02 ...), which sorts after the release it
-- started from and before the next one: 1.0.0 = 10000000 < 1.0.0.03 = 10000003 < 1.0.1 = 10001000.
-- The toc carries the same number as X-Build so the two can be checked against each other.
function S.BuildOf(ver)
    if not ver then return nil end

    local p = {}

    for n in tostring(ver):gmatch("%d+") do p[#p + 1] = tonumber(n) end

    if #p == 0 then return nil end

    return (p[1] * 10000 + (p[2] or 0) * 100 + (p[3] or 0)) * 1000 + (p[4] or 0)
end

do
    local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local ok, b = pcall(function() return meta and meta(ADDON, "X-Build") end)

    S.BUILD = (ok and tonumber(b)) or S.BuildOf(S.ADDON_VER) or 0
end

-- -1 if a is older than b, 1 if newer, 0 if the same or unknown.
function S.CompareVer(a, b)
    local x, y = S.BuildOf(a), S.BuildOf(b)

    if not x or not y then return 0 end
    if x < y then return -1 elseif x > y then return 1 end

    return 0
end

local OWN_SYNC = 10100000   -- 1.1.0, the first with a sync of its own

-- Where a partner stands against this copy:
--   "nosync"  their sync protocol differs, or they're still on a version from before this add-on had a sync of its own: nothing is
--             exchanged until someone updates (red)
--   "older"   theirs is older but still syncs (amber)
--   "newer"   theirs is newer: yours is the outdated one (amber)
--   "same" / nil when it matches or isn't known yet
-- Second value: who should update ("they" or "you").
function S.VersionState(name)
    local proto = S.sync and S.sync.vers and S.sync.vers[name]
    local partner = S.FindPartner(name)
    local ver = (S.addonVers and S.addonVers[name]) or (partner and partner.ver)

    if proto and proto ~= S.VERSION then return "nosync", proto < S.VERSION and "they" or "you", ver end
    if not ver then return nil, nil, nil end
    if not proto and (S.BuildOf(ver) or OWN_SYNC) < OWN_SYNC then return "nosync", "they", ver end

    local cmp = S.CompareVer(ver, S.ADDON_VER)

    if cmp < 0 then return "older", "they", ver elseif cmp > 0 then return "newer", "you", ver end

    return "same", nil, ver
end

function S.PartnerOnline(name) local online = S.PartnerStatus(name); return online end
function S.MarkHeard(name) heard[name] = GetTime() end

-- Seconds since we last heard from someone (or from anyone, without a name)
function S.LastHeard(name)
    if name then return heard[name] and (GetTime() - heard[name]) or nil end

    local best

    for _, t in pairs(heard) do if not best or t > best then best = t end end

    return best and (GetTime() - best) or nil
end

-- Everyone a message should go to right now: each enabled partner who is online, whispered. Each target has a key for delta bookkeeping.
function S.Targets()
    local list = {}

    for _, partner in ipairs(S.Partners()) do
        local theirProto = S.sync and S.sync.vers and S.sync.vers[partner.name]
        local okVer = (theirProto == nil) or (theirProto == S.VERSION)

        if partner.on and okVer and S.PartnerOnline(partner.name) then list[#list + 1] = { chan = "WHISPER", target = partner.name, key = "W:" .. partner.name } end
    end

    return list
end

-- Messages waiting to go out (ours plus anything handed to ChatThrottleLib and not yet sent).
local waiting, handed = 0, 0   -- handed: every message ever queued this session (for "sending N messages" lines)

local function queued() return #queue + waiting end

S.QueuedMessages = queued

-- Bookkeeping once a message has really left: chat detail, progress for the Sync tab, counters.
local function afterSend(item)
    do
        local d, i, n = describe(item.text)

        if not i or i == 1 or i == n then dbg("sync", "out to " .. (item.target or item.chan) .. ": " .. d .. ((i and n > 2 and i == 1) and "  ..." or "") .. "  |cff8a93a8(" .. queued() .. " queued)|r") end

        -- live progress for the Sync tab (only for logs big enough to take a moment)
        if i and n and n > 2 then S.sync.prog = { who = item.target and (item.target:match("^([^%-]+)") or item.target) or "group", dir = "out", got = i, n = n, t = GetTime() } end
    end

    S.sync.trace = S.sync.trace or {}

    table.insert(S.sync.trace, 1, date("%H:%M:%S") .. " out " .. (item.target or item.chan) .. ": " .. item.text:sub(1, 48):gsub("\t", " "))

    if #S.sync.trace > 30 then S.sync.trace[31] = nil end

    S.sync.sent = S.sync.sent + 1; S.sync.bytesOut = S.sync.bytesOut + #item.text; S.sync.lastOut = time(); S.sync.lastChan = item.target or item.chan

    local k = item.target and ("W:" .. item.target) or "GROUP"

    bump(k, "sent", 1, "lastOut"); bump(k, "bytesOut", #item.text)

    return true
end

-- Fallback sender, used only if ChatThrottleLib is somehow missing: straight to the game.
local function rawSend(item)
    if S.testMode then return true end

    local f = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage

    if not f then return false end

    local ok, res

    if item.target then ok, res = pcall(f, S.PREFIX, item.text, item.chan, item.target) else ok, res = pcall(f, S.PREFIX, item.text, item.chan) end

    -- Newer clients return a result code (0 = sent); older ones return true/false. Anything else means
    -- the message was throttled or refused: report it so the queue can retry instead of losing it.
    if ok and (res == false or (type(res) == "number" and res ~= 0)) then
        S.sync.throttled = (S.sync.throttled or 0) + 1

        dbg("sync", "|cffff9b92refused by the game|r (code " .. tostring(res) .. "), will retry: to " .. (item.target or item.chan) .. " " .. describe(item.text))

        return false
    end

    if not ok then dbg("sync", "|cffff9b92send error|r: " .. tostring(res)) end

    return afterSend(item)
end

-- ChatThrottleLib (bundled in Libs) is the game-wide standard for pacing addon messages: every addon
-- that uses it shares one budget, so QuestiesBesties can't get anyone disconnected for chatting too fast and
-- never starves other addons. It retries throttled messages itself; we only retry real failures.
local function ctl() local c = rawget(_G, "ChatThrottleLib"); return type(c) == "table" and type(c.SendAddonMessage) == "function" and c or nil end

local viaCTL

-- ChatThrottleLib reports a message went out or was refused; refused ones are put back in the queue
local function sentCallback(item, ok, res)
    waiting = math.max(0, waiting - 1)

    -- (a much older ChatThrottleLib calls back with no result at all: that means it went out)
    if ok or (ok == nil and res == nil) then afterSend(item) return end

    S.sync.throttled = (S.sync.throttled or 0) + 1
    item.tries = (item.tries or 0) + 1

    dbg("sync", "|cffff9b92refused by the game|r (code " .. tostring(res) .. ")" .. (item.tries <= 6 and ", will retry" or ", giving up") .. ": to " .. (item.target or item.chan) .. " " .. describe(item.text))

    if item.tries <= 6 then C_Timer.After(1.5, function() viaCTL(item) end) end
end

-- Sends one message through ChatThrottleLib, falling back to our own slow queue without it
viaCTL = function(item)
    if S.testMode then return true end

    local throttle = ctl()

    if not throttle then return false end

    waiting = waiting + 1

    -- parts of a log are bulk; everything else (confirmations, version, invites, pings) is a short control
    -- message that shouldn't wait behind a long log going to someone else
    local prio = item.text:find("^%u+\t%d+\t%d+\t%d+\t") and "NORMAL" or "ALERT"
    local ok, err = pcall(throttle.SendAddonMessage, throttle, prio, S.PREFIX, item.text, item.chan, item.target, nil, sentCallback, item)

    if not ok then waiting = math.max(0, waiting - 1); dbg("sync", "|cffff9b92send error|r: " .. tostring(err)); return false end

    return true
end

-- Two messages per second, steady. A refused message goes back to the front and we wait a bit longer.
local function drain()
    if #queue == 0 then draining = false return end

    draining = true

    local wait = 0.5
    local t = table.remove(queue, 1)

    if t and rawSend(t) == false then
        t.tries = (t.tries or 0) + 1

        if t.tries <= 6 then table.insert(queue, 1, t) end

        wait = 1.5
    end

    C_Timer.After(wait, drain)
end

-- send to one target, or to every current target when tgt is nil
local function send(text, tgt)
    if S.testMode then return false end   -- screenshot mode: nothing goes out

    local targets = tgt and { tgt } or S.Targets()

    if #targets == 0 then return false end

    for _, t in ipairs(targets) do
        local item = { text = text, chan = t.chan, target = t.target }

        handed = handed + 1

        if not viaCTL(item) then queue[#queue + 1] = item end
    end

    if #queue > 0 and not draining then drain() end

    return true
end

local outbox, chunkN = {}, 0

-- Sends a long string in numbered parts that the other side puts back together
local function sendChunked(kind, str, target)
    local n = math.ceil(#str / CHUNK)

    chunkN = (chunkN + 1) % 10

    local id = tostring(time() % 100000) .. chunkN       -- unique even for two sends in the same second

    outbox[kind .. id] = { str = str, n = n, at = time() }

    for k, o in pairs(outbox) do if time() - o.at > 300 then outbox[k] = nil end end
    for i = 1, n do send(table.concat({ kind, id, i, n, str:sub((i - 1) * CHUNK + 1, i * CHUNK) }, "\t"), target) end
end

-- They told us which parts never arrived: send just those again.
local function resendParts(kind, id, list, target)
    local o = outbox[kind .. id]

    if not o then return false end

    for i in list:gmatch("%d+") do
        i = tonumber(i)

        if i >= 1 and i <= o.n then send(table.concat({ kind, id, i, o.n, o.str:sub((i - 1) * CHUNK + 1, i * CHUNK) }, "\t"), target) end
    end

    return true
end

-- Sync: the first send to a peer is the full snapshot (log + every completed quest). After that only
-- changes go out: log entries added/changed/removed, newly completed quests, level. The receiver
-- checks the sequence number and asks for a full copy if it missed anything.
-- Send state and journal live in SavedVariables so a /reload doesn't force a full copy:
--   QuestiesBestiesDB.syncState[key] = { seq, entries = {qid=entry}, done = {qid=true}, level }
--   QuestiesBestiesDB.journal[key]   = { {seq, base, at, kind, body, acked}, ... }  (newest last, 100 kept)
local JOURNAL_MAX = 100

local function syncState() QuestiesBestiesDB.syncState = QuestiesBestiesDB.syncState or {}; return QuestiesBestiesDB.syncState end
local function journal(key) QuestiesBestiesDB.journal = QuestiesBestiesDB.journal or {}; QuestiesBestiesDB.journal[key] = QuestiesBestiesDB.journal[key] or {}; return QuestiesBestiesDB.journal[key] end

-- Copy numbers. Partly the game server's clock, so they keep rising when one character plays on two
-- PCs: a counter saved per PC alone made the other PC's small updates look "old" to partners, who
-- dropped them. The server clock is the same on every PC; the counter keeps two copies in one second apart.
-- This character's id. Names are display only.
S.GUID_PAT = "^Player%-%d%d?%d?%d?%d?%-%x%x%x%x%x%x%x%x$"

function S.ValidGUID(g) return type(g) == "string" and g:match(S.GUID_PAT) ~= nil and g:upper():sub(8) == g:sub(8) end
function S.MyGUID() local g = UnitGUID and UnitGUID("player"); return S.ValidGUID(g) and g or nil end

-- A partner by their character id
function S.PartnerByGUID(g)
    if not g then return nil end

    for _, partner in ipairs(S.Partners()) do if partner.guid == g then return partner end end
end

-- The next copy number: always higher than the last, even across two PCs
local function nextSeq()
    local now = (GetServerTime and GetServerTime()) or 0
    local n = math.max((QuestiesBestiesDB.syncSeq or 0) + 1, now)

    QuestiesBestiesDB.syncSeq = n

    return n
end

-- Human label for a sync: MM.DD.YY-HH.MM.n (24h clock, n counts syncs within the same minute)
local function nextLabel()
    local minute = date("%m.%d.%y-%H.%M")

    if QuestiesBestiesDB.labelMinute == minute then QuestiesBestiesDB.labelN = (QuestiesBestiesDB.labelN or 1) + 1 else QuestiesBestiesDB.labelMinute, QuestiesBestiesDB.labelN = minute, 1 end

    return minute .. "." .. QuestiesBestiesDB.labelN
end

S.NextSyncLabel = nextLabel

-- Remembers what was sent, so a later confirmation can be matched to it
local function logEntry(key, e)
    local j = journal(key)

    j[#j + 1] = e

    while #j > JOURNAL_MAX do table.remove(j, 1) end
end

-- Sends your quest log to one partner or the group: the whole log, or only what changed since they last confirmed
local function sendTo(target, force, full, entries, completed, level)
    local state = syncState()[target.key]

    if full or not state then
        local seq = nextSeq()
        local label = nextLabel()
        local body = S.MakeSnapshot(seq) .. "^" .. label .. "^o"   -- "o": finished quests are in the order they were done

        sendChunked("SNAP", body, target)

        local e2, doneCopy = {}, {}

        for q, entry in pairs(entries) do e2[q] = entry end
        for qid in pairs(completed) do doneCopy[qid] = true end

        syncState()[target.key] = { seq = seq, entries = e2, done = doneCopy, level = level, fullAt = time() }

        logEntry(target.key, { seq = seq, label = label, at = time(), kind = "full", n = #body })

        S.sync.snapsOut = S.sync.snapsOut + 1; S.sync.lastSnapOut = time(); S.sync.lastMode = "full"
        bump(target.key, "snapsOut", 1, "lastSnapOut"); for _, nm in ipairs(namesForKey(target.key)) do perStat(nm).lastMode = "full"; perStat(nm).lastLabel = label end

        return true
    end

    local changed, removed, newDone = {}, {}, {}

    for qid, entry in pairs(entries) do if state.entries[qid] ~= entry then changed[#changed + 1] = entry end end
    for qid in pairs(state.entries) do if not entries[qid] then removed[#removed + 1] = qid end end
    for qid in pairs(completed) do if not state.done[qid] then newDone[#newDone + 1] = qid end end

    if #changed == 0 and #removed == 0 and #newDone == 0 and level == state.level then return false end

    table.sort(changed); table.sort(removed); orderDone(newDone)

    local seq = nextSeq()
    local label = nextLabel()
    local body = table.concat({ state.seq, seq, level, table.concat(changed, ";"), table.concat(removed, ","), table.concat(newDone, ","), label }, "^")

    sendChunked("DELT", body, target)
    logEntry(target.key, { seq = seq, label = label, base = state.seq, at = time(), kind = "delta", body = body, n = #body })

    state.seq = seq; state.level = level
    state.entries = {}; for q, entry in pairs(entries) do state.entries[q] = entry end

    for _, q in ipairs(newDone) do state.done[q] = true end

    S.sync.deltasOut = (S.sync.deltasOut or 0) + 1; S.sync.lastSnapOut = time(); S.sync.lastMode = "delta"
    bump(target.key, "deltasOut", 1, "lastSnapOut"); for _, nm in ipairs(namesForKey(target.key)) do perStat(nm).lastMode = "delta"; perStat(nm).lastLabel = label end

    return true
end

-- Replay everything after `since` to one target from the journal; full copy if the journal can't reach back.
local function replay(target, since)
    local j = journal(target.key)
    local state = syncState()[target.key]
    local entries, completed = S.SnapshotPieces()
    local level = UnitLevel("player") or 0

    if state and state.seq == since then
        -- they have everything we've sent, but our log may have changed since: send that now
        return sendTo(target, true, false, entries, completed, level)
    end

    local chain, base = {}, since

    for _, e in ipairs(j) do
        if e.kind == "delta" and e.base == base then chain[#chain + 1] = e; base = e.seq end
    end

    if #chain > 0 and state and base == state.seq then
        for _, delta in ipairs(chain) do sendChunked("DELT", delta.body, target) end

        S.sync.replays = (S.sync.replays or 0) + 1; bump(target.key, "replays")

        sendTo(target, true, false, entries, completed, level)

        return true
    end

    return sendTo(target, true, true, entries, completed, level)
end

---------------------------------------------------------------------------
-- Syncs with "started" and "complete" lines in chat.
-- mode: full (Sync now and new partners: fresh copies both ways) or quick (auto sync: my changes, then ask for theirs)
---------------------------------------------------------------------------
S.pending = S.pending or {}

-- "got 3 of 8 parts" for a sync that's still coming in
local function partsFor(name)
    for k, box in pairs(inbox) do
        if k:sub(1, #name + 1) == name .. ":" then return "got " .. box.got .. " of " .. box.n .. " parts of their log" end
    end
end

-- True while a sync's copies are still on their way: ours in the queue, or theirs coming in
local function stillGoing(name)
    if S.QueuedMessages() > 0 then return true end

    for k, box in pairs(inbox) do
        if k:sub(1, #name + 1) == name .. ":" and box.last and GetTime() - box.last < 15 then return true end
    end

    return false
end

-- Ends a sync that was waiting, with a chat line saying how it went
local function finish(name, text, failed)
    local pending = S.pending[name]

    S.pending[name] = nil

    -- short form for the Sync page's "Last" line
    local who = S.PartnerLabel(name)
    local kind = (pending and pending.auto) and "Auto sync" or "Sync"
    local short

    if text:find("complete") then short = kind .. " with " .. who .. " complete"
    elseif text:find("up to date") then short = who .. " already up to date"
    elseif text:find("didn't finish") then short = kind .. " with " .. who .. " didn't finish"
    elseif text:find("switched off") then short = who .. " has sync off"
    elseif text:find("hasn't added you") then short = who .. " hasn't added you yet"
    elseif text:find("offline") or text:find("online") then short = who .. " went offline"
    else short = (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):sub(1, 40) end
    S.SyncEvent(short)

    -- user-started syncs talk at Simple; auto syncs at Advanced; failures of user-started syncs always
    local level = (pending and pending.auto) and 2 or ((failed and 0) or 1)

    say("sync", level, text)
end

-- Updates a waiting sync when something comes back from that partner
function S.SyncHeard(name, what, detail)
    local pending = S.pending[name]

    if not pending then return end

    local who = S.PartnerLabel(name)

    if what == "off" then finish(name, who .. " has sync with you switched off on their side, so nothing came back.", true) return end
    if what == "notp" then
        finish(name, who .. " hasn't added you yet. " .. (S.FindInvite(name) and "They have an invite from you: once they accept it, you two sync." or "Ask them to type your name in the Sync tab's + Add box, then sync again."), true)

        return
    end

    if what == "confirmed" then pending.confirmed = true
    else pending.got = detail or "already up to date"; if what == "current" then pending.got = "already up to date" end end
    if pending.mode == "full" then
        if pending.got and pending.confirmed then finish(name, "|cff7ee2a2Sync complete|r with " .. who .. ": got theirs (" .. pending.got .. "), they confirmed yours.") end
    elseif pending.got then
        finish(name, "|cff7ee2a2Sync complete|r with " .. who .. ": " .. pending.got .. ".")
    end
end

-- Where to send something for one person: always a whisper
local function direct(name)
    return { chan = "WHISPER", target = name, key = "W:" .. name }
end

-- Asks for any message parts that seem to have gone missing
local function askForMissing()
    local now = GetTime()

    for key, box in pairs(inbox) do
        if box.last and now - box.last > 3 then
            if box.asks >= 5 then inbox[key] = nil; dbg("sync", "|cffff9b92gave up|r on " .. box.kind .. " #" .. box.id .. " from " .. box.from .. " (" .. box.got .. "/" .. box.n .. " parts)")
            else
                local miss = {}

                for i = 1, box.n do if not box.parts[i] then miss[#miss + 1] = i; if #miss >= 30 then break end end end

                if #miss > 0 then
                    box.asks = box.asks + 1; box.last = now

                    send("NEED\t" .. box.kind .. "\t" .. box.id .. "\t" .. table.concat(miss, ","), direct(box.from))
                    dbg("sync", "|cfff3c56bmissing parts|r of " .. box.kind .. " #" .. box.id .. " from " .. box.from .. ": have " .. box.got .. "/" .. box.n .. ", asking for " .. #miss .. " (try " .. box.asks .. " of 5)")
                end
            end
        end
    end
end

S.AskForMissing = askForMissing

if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(2, function() pcall(askForMissing) end) end

-- Refresh button: fresh online info from the game, and a ping to every partner so their answer
-- updates the online dot, last received and version. Old copies just won't answer the ping.
function S.RefreshPartners()
    if type(C_FriendList) == "table" and C_FriendList.ShowFriends then pcall(C_FriendList.ShowFriends) end
    if type(C_GuildInfo) == "table" and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif type(GuildRoster) == "function" then pcall(GuildRoster) end

    local n = 0

    for _, partner in ipairs(S.Partners()) do
        if partner.on then send("PING", direct(partner.name)); n = n + 1 end
    end

    dbg("sync", "refresh: pinged " .. n .. " partner" .. (n == 1 and "" or "s"))

    S.lastRefresh = time()

    if S.UI_Update then S.UI_Update() end

    C_Timer.After(2.5, function() if S.UI_Update then S.UI_Update() end end)
end

-- Turns one of the game's system message formats into a pattern that picks out the name
local function sysPattern(fmt)
    if type(fmt) ~= "string" then return nil end

    local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)")

    return "^" .. p .. "$"
end

-- Watches system messages for "player not online" so a waiting sync stops early
function S.SyncSystemMessage(text)
    if type(text) ~= "string" or S.IsSecret(text) then return end

    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")

    for _, key in ipairs({ "ERR_FRIEND_OFFLINE_S", "ERR_CHAT_PLAYER_NOT_FOUND_S" }) do
        local pat = sysPattern(_G[key]); local who = pat and text:match(pat)

        if who then
            who = who:gsub("^%[", ""):gsub("%]$", ""):gsub("^'", ""):gsub("'$", "")

            if S.FindPartner(who) then dbg("sync", "|cffff9b92game says|r: " .. text) end

            S.InviteAway(who)
        end
    end

    if not next(S.pending) then return end

    for _, key in ipairs({ "ERR_FRIEND_OFFLINE_S", "ERR_CHAT_PLAYER_NOT_FOUND_S" }) do
        local pat = sysPattern(_G[key])
        local who = pat and text:match(pat)

        if who then
            who = who:gsub("^%[", ""):gsub("%]$", ""):gsub("^'", ""):gsub("'$", "")

            for name in pairs(S.pending) do
                if sameName(name, who) then
                    dbg("sync", "system says " .. who .. (key == "ERR_FRIEND_OFFLINE_S" and " went offline" or " isn't online"))
                    finish(name, "|cffff9b92Sync with " .. S.PartnerLabel(name) .. " stopped|r: " .. (key == "ERR_FRIEND_OFFLINE_S" and "they went offline." or "the game says they aren't online.") .. " Try again when they're back.", true)
                end
            end
        end
    end
end

-- Everything about sync in one print (Options > Debugging > Print sync state).
function S.PrintSyncState()
    local P = function(t) DEFAULT_CHAT_FRAME:AddMessage("|cff8a93a8[QB state]|r " .. t) end

    P("me: v" .. tostring(S.ADDON_VER) .. ", protocol " .. S.VERSION .. ", live sync " .. (QuestiesBestiesDB.sync and "on" or "off") .. ", queue " .. queued() .. ((draining or waiting > 0) and " (sending)" or "") .. ", refused so far " .. tostring(S.sync.throttled or 0) .. ", resend requests answered " .. tostring(S.sync.partsResent or 0))

    for _, partner in ipairs(S.Partners()) do
        local online, how = S.PartnerStatus(partner.name)
        local state = syncState()["W:" .. partner.name]
        local snap = S.snaps[partner.name]
        local lh = heard[partner.name] and math.floor(GetTime() - heard[partner.name]) or nil

        P(partner.name .. (partner.on and "" or " (unchecked)") .. ": " .. (online and ("online via " .. tostring(how)) or "offline") .. ", heard " .. (lh and (lh .. "s ago") or "never this session") ..
            ", v" .. tostring((S.addonVers and S.addonVers[partner.name]) or partner.ver or "?") .. ", protocol " .. tostring(S.sync.vers and S.sync.vers[partner.name] or "?"))
        P("   ours to them: #" .. tostring(state and state.seq or "none") .. "   theirs here: #" .. tostring(snap and snap.seq or "none") .. (snap and snap.at and (" from " .. date("%m/%d %H:%M", snap.at)) or "") .. (S.pending[partner.name] and ("   waiting: " .. S.pending[partner.name].mode .. " sync") or ""))
    end

    local n = 0

    for key, box in pairs(inbox) do n = n + 1; P("incoming " .. key .. ": " .. box.got .. "/" .. box.n .. " parts, asked " .. (box.asks or 0) .. "x, last part " .. (box.last and (math.floor(GetTime() - box.last) .. "s ago") or "?")) end

    if n == 0 then P("no unfinished incoming copies") end

    local o = 0; for _ in pairs(outbox) do o = o + 1 end

    P(o .. " sent copies kept for resends")
end

-- who = a name or a list of names. auto = started by QuestiesBesties itself (login, partner came online, joined a group): quieter in chat.
function S.SyncWith(who, mode, auto)
    if S.testMode then return end   -- screenshot mode: no syncs start, so nothing shows "Syncing..."

    local names = type(who) == "table" and who or { who }
    local entries, completed = S.SnapshotPieces()
    local level = UnitLevel("player") or 0
    local lvl = auto and 2 or 1

    for _, name in ipairs(names) do
        local who2 = S.PartnerLabel(name)
        local target = direct(name)

        if not S.PartnerOnline(name) and not auto then msg("Sync with " .. who2 .. ": they look offline. Trying anyway.") end

        local token = {}

        S.pending[name] = { mode = mode, at = GetTime(), token = token, auto = auto }

        local pre = auto and "Auto sync" or "Sync"

        if mode == "full" then
            S.ResetSync(target.key)

            if S.snaps[name] then S.snaps[name].seq = 0 end

            send("REQ\t" .. S.VERSION, target)
            sendTo(target, true, true, entries, completed, level)
            say("sync", lvl, "|cfff3c56bSync started|r with " .. who2 .. ": asked for their log, sending yours.")
            S.SyncEvent("Sync with " .. who2 .. " started")
        elseif mode == "send" then
            if not sendTo(target, true, false, entries, completed, level) then finish(name, pre .. " with " .. who2 .. ": nothing new to send, they're up to date.") end
            if S.pending[name] then say("sync", lvl, pre .. " started with " .. who2 .. ": sent your changes."); S.SyncEvent(pre .. " with " .. who2 .. " started") end
        else
            sendTo(target, true, false, entries, completed, level)
            S.RequestPartner(name)
            say("sync", lvl, pre .. " started with " .. who2 .. ": sent your changes, asked for theirs.")
            S.SyncEvent(pre .. " with " .. who2 .. " started")
        end

        local function check()
            local pending = S.pending[name]

            if not (pending and pending.token == token) then return end
            if S.NotLinked(name) then S.SyncHeard(name, "notp") return end   -- they told us why earlier (they only say it once a minute)

            -- long quest histories, or several partners at once: not a failure while copies are still moving (5 minutes at most)
            if pending.mode == "full" and GetTime() - pending.at < 300 and stillGoing(name) then C_Timer.After(10, check) return end

            local missing = {}

            if pending.mode == "full" then
                if not pending.got then missing[#missing + 1] = "their log never arrived" .. (partsFor(name) and (" (" .. partsFor(name) .. ")") or "") end
                if not pending.confirmed then missing[#missing + 1] = "they didn't confirm yours" end
            else missing[1] = "no reply" .. (partsFor(name) and (" (" .. partsFor(name) .. ")") or "") end
            local state, _, theirVer = S.VersionState(name)
            local why = "They may be offline, or not have the newest QuestiesBesties yet."

            if theirVer and state ~= "nosync" then why = "They may have zoned, logged out, or not gotten your messages. Hit Refresh, then try again." end

            finish(name, "|cffff9b92" .. (pending.auto and "Auto sync" or "Sync") .. " with " .. who2 .. " didn't finish|r after " .. math.floor(GetTime() - pending.at + .5) .. " seconds: " .. table.concat(missing, ", ") .. ". " .. why, true)
        end

        C_Timer.After(mode == "full" and 60 or 30, check)
    end
end

-- Sync now: fresh copies both ways with one partner, or with everyone online. One that's still running isn't started again.
function S.SyncNow(who)
    local names, busy = {}, nil

    -- Adds a name, unless its sync is still running
    local function add(name)
        local pending = S.pending[name]

        if pending and not pending.auto then busy = name else names[#names + 1] = name end
    end

    if who then add(who)
    else for _, partner in ipairs(S.Partners()) do if partner.on and S.PartnerOnline(partner.name) then add(partner.name) end end end

    if #names > 0 then S.SyncWith(names, "full")
    elseif busy then msg("Already syncing with " .. S.PartnerLabel(busy) .. ".")
    else msg("Sync: nobody online to sync with.") end
end

---------------------------------------------------------------------------
-- Auto sync: a quick sync (send my changes, ask for theirs) when I log in, when a partner comes
-- online, and when a partner joins my group. Every 5 minutes, a check that nothing was missed.
---------------------------------------------------------------------------
S.offSince = {}       -- name -> GetTime() when they first looked offline (cleared when seen online)

local autoDone = {}   -- name -> GetTime() of the last auto sync, so one trigger doesn't fire twice

-- Starts a quiet sync with a partner, unless /qb sync paused it
function S.AutoSync(name, why)
    if S.testMode then return end   -- screenshot mode: no syncs start, so nothing shows "Syncing..."
    if not QuestiesBestiesDB.sync then return end

    local partner = S.FindPartner(name)

    if not (partner and partner.on) then return end
    if S.pending[partner.name] then return end
    if autoDone[partner.name] and GetTime() - autoDone[partner.name] < 20 then return end

    autoDone[partner.name] = GetTime()

    dbg("sync", "auto sync with " .. partner.name .. ": " .. tostring(why))
    S.SyncWith(partner.name, "quick", true)
end

-- Auto sync with every partner who's online
function S.AutoSyncAll(why)
    for _, partner in ipairs(S.Partners()) do if partner.on and S.PartnerOnline(partner.name) then S.AutoSync(partner.name, why) end end
end

-- The periodic check: ask each online partner for anything after the copy we hold, and send ours.
local function autoCheck()
    if S.testMode then return end   -- screenshot mode: no syncs start, so nothing shows "Syncing..."
    if not QuestiesBestiesDB.sync then return end

    local n = 0

    for _, partner in ipairs(S.Partners()) do
        if partner.on and S.PartnerOnline(partner.name) and not S.pending[partner.name] then S.RequestPartner(partner.name); n = n + 1 end
    end

    if n > 0 then S.ScheduleBroadcast(); dbg("sync", "auto check: asked " .. n .. " partner" .. (n == 1 and "" or "s") .. " for anything new") end
end

if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(300, function() pcall(autoCheck) end) end

---------------------------------------------------------------------------
-- Quest sharing between grouped partners: ASK asks them to share a quest with you.
---------------------------------------------------------------------------
-- Share one of your quests with the group (the game decides if it can be shared).
function S.ShareQuest(qid)
    local ok = false

    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local idx = C_QuestLog.GetLogIndexForQuestID(qid)

        if idx then
            if C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, qid) end
            if QuestLogPushQuest then ok = pcall(QuestLogPushQuest, idx) end
        end
    elseif GetQuestLogIndexByID and QuestLogPushQuest then
        local idx = GetQuestLogIndexByID(qid)

        if idx and idx > 0 then ok = pcall(QuestLogPushQuest, idx) end
    end

    if ok then msg("Sharing " .. S.QuestName(qid) .. " with the group.") else msg("Couldn't share " .. S.QuestName(qid) .. ".") end

    return ok
end

-- Can this quest in my log be shared at all? (nil = the game can't say)
function S.CanShare(qid)
    if C_QuestLog and C_QuestLog.IsPushableQuest then local ok, v = pcall(C_QuestLog.IsPushableQuest, qid); if ok then return v and true or false end end

    return nil
end

-- Asks a partner to share a quest with you
function S.AskShare(name, qid)
    send("ASK\t" .. qid .. "\t" .. clean(S.QuestName(qid)), direct(name))
    msg("Asked " .. S.PartnerLabel(name) .. " to share " .. S.QuestName(qid) .. ".")
end

-- The last copy of yours that a partner confirmed: number, time and label
function S.Confirmed(key)
    local best, at, label

    for _, e in ipairs(journal(key)) do if e.acked then best, at, label = e.seq, e.ackAt, e.label end end

    return best, at, label
end

function S.Journal(key) return journal(key) end
function S.ResetSync(key) if key then syncState()[key] = nil else QuestiesBestiesDB.syncState = {} end end

-- Send the quest log to everyone who should have it. Full copy the first time a target is seen
-- (or when asked), changes only after that. `only` limits it to one target key.
function S.Broadcast(force, full, only)
    if not QuestiesBestiesDB.sync and not force then return end

    local targets = S.Targets()

    if #targets == 0 then return end

    local entries, completed = S.SnapshotPieces()
    local level = UnitLevel("player") or 0

    for _, target in ipairs(targets) do
        if not only or target.key == only then sendTo(target, force, full, entries, completed, level) end
    end
end

S.warned = {}

-- Warns once in chat when a partner's version can't sync with yours
function S.VersionMismatch(name, ver)
    if S.warned[name] == ver then return end

    S.warned[name] = ver

    if ver < S.VERSION then msg("|cffff9b92Can't sync with " .. name .. ": update needed.|r Their version is too old to talk to yours. They need to update QuestiesBesties.")
    else msg("|cffff9b92Can't sync with " .. name .. ": update needed.|r Their version is newer than yours. Update QuestiesBesties.") end
end

-- Partners known to be on a different version: { {name=, ver=}, ... }
function S.Mismatches()
    local out = {}

    for name, v in pairs((S.sync and S.sync.vers) or {}) do if v ~= S.VERSION then out[#out + 1] = { name = name, ver = v } end end

    table.sort(out, function(a, b) return a.name < b.name end)

    return out
end

-- Ask for a copy. If we already hold a numbered copy from that person, ask only for what came after it.
function S.SendProfile(target)
    local profile = S.Profile()

    send("PROF\t" .. (profile.race or "Troll") .. "\t" .. (profile.color or "gold") .. "\t" .. (profile.name or ""), target)
    send("FACE\t" .. (profile.female and "f" or "m"), target)   -- female or male portrait, right after PROF

    if profile.picked then send("FACE\t" .. (profile.female and "f" or "m") .. "\tpicked", target) end   -- they chose it, so don't go by their character

    send("AVER\t" .. tostring(S.ADDON_VER), target)   -- addon version, shown on hover in the Sync list
    send("ME\t" .. S.SESSION_TOKEN, target)            -- if this comes back to us, its sender name is ours

    local g = S.MyGUID()

    if g then send("GID\t" .. g, target) end          -- character id: favourites are kept by it

    -- level, class token and race, for the partner list
    do
        local _, classToken = UnitClass("player")

        send("CHAR\t" .. tostring(UnitLevel("player") or 0) .. "\t" .. tostring(classToken or "") .. "\t" .. tostring((UnitRace("player")) or ""):gsub("[\t|]", ""), target)
    end
end

-- Asks a partner for their quest log: only the changes if we have an earlier copy, else all of it
function S.RequestPartner(name)
    if S.testMode then return end

    -- Sends the request to one channel
    local function ask(target, who)
        local snap = who and S.snaps[who]

        if snap and snap.seq and snap.seq > 0 then send("SINCE\t" .. S.VERSION .. "\t" .. snap.seq, target) else send("REQ\t" .. S.VERSION, target) end
    end

    if name then ask({ chan = "WHISPER", target = name, key = "W:" .. name }, name); S.SendKey(name)
    else for _, t in ipairs(S.Targets()) do ask(t, t.target); if t.target then S.SendKey(t.target) end end end
end

local pending = false

-- Sends your changes to partners shortly, so several quick changes go out as one
function S.ScheduleBroadcast()
    if not QuestiesBestiesDB.sync or pending then return end

    pending = true

    C_Timer.After(4, function() pending = false; S.Broadcast() end)
end

---------------------------------------------------------------------------
-- Finding others who can sync (party, guild, online friends) and invites.
-- Nobody is ever added without both players clicking: an invite carries a one-time code that
-- only the inviter's own copy accepts, within 5 minutes, and only from the person it was sent to.
---------------------------------------------------------------------------
-- Store a partner's full copy (from a live sync or an offline string). Returns the snapshot and
-- whether it is the first live copy from them; nil when it turned out to be our own log.
function S.ApplyFull(short, whole, sender, source)
    local snap = S.ParseSnapshot(whole)

    if not snap then return nil end
    if S.IsMe(snap.name) then
        -- a copy of our own log under another spelling of our name: never a partner
        if S.FindPartner(short) then S.RemovePartner(short) end

        dbg("sync", "ignored a copy of your own log from " .. tostring(sender or short))

        return nil
    end

    snap.source = source or "live"; snap.at = time(); snap.name = short

    local prev = S.snaps[short]
    local first = (prev == nil) or prev.source ~= "live"

    if not S.AddPartner(short) then return nil end

    S.StoreSnap(short, snap, whole)

    return snap, first
end

-- Apply a partner's changes on top of the copy we hold. Returns:
--   "old"                       already applied
--   "step", base, have          it builds on a copy we don't hold
--   "ok", changes, seq          applied
function S.ApplyDelta(short, whole)
    local f = {}

    for piece in (whole .. "^"):gmatch("(.-)%^") do f[#f + 1] = piece end

    local base, seq, level = tonumber(f[1]), tonumber(f[2]), tonumber(f[3])
    local snap = S.snaps[short]

    if snap and snap.seq and seq and seq <= snap.seq then return "old" end
    if not (seq and snap and (snap.source == "live" or snap.source == "saved" or snap.source == "offline") and snap.seq == base) then return "step", base, snap and snap.seq end

    for item in (f[4] or ""):gmatch("[^;]+") do
        local qid, st, title, objs = item:match("^(%d+)%.(%a)%.([^%.]*)%.?(.*)$")

        if qid then
            local o = {}

            for t in (objs or ""):gmatch("[^~]+") do o[#o + 1] = t end

            snap.log[tonumber(qid)] = { title = title, complete = (st == "c"), objs = o }
        end
    end

    for qid in (f[5] or ""):gmatch("%d+") do snap.log[tonumber(qid)] = nil end

    snap.rank = snap.rank or {}

    for qid in (f[6] or ""):gmatch("%d+") do
        qid = tonumber(qid)

        if not snap.completed[qid] then snap.completed[qid] = true; snap.rankMax = (snap.rankMax or 0) + 1; snap.rank[qid] = snap.rankMax end
    end

    snap.level = level or snap.level; snap.seq = seq; snap.at = time(); snap.label = f[7] ~= "" and f[7] or snap.label

    S.StoreSnap(short, snap, S.SnapshotToString(snap))

    local nc = 0

    for _ in (f[4] or ""):gmatch("[^;]+") do nc = nc + 1 end
    for _ in (f[5] or ""):gmatch("%d+") do nc = nc + 1 end
    for _ in (f[6] or ""):gmatch("%d+") do nc = nc + 1 end

    return "ok", nc, seq
end

---------------------------------------------------------------------------
-- Offline sync: the same data as a live sync, as a string you can paste anywhere (Discord, a text).
--   QBO1:<part>/<parts>:<id>:<data>      data = EncodeForPrint(Deflate(signature \n checksum \n header \n body))
--   header = O1^protocol^from^to^F|D^ack^key half^addon version
--   body   = a full copy (same as SNAP) or changes since the last copy they confirmed (same as DELT)
-- Only between two who have synced live before (S.HasSynced).
-- Signing: each side of a partnership makes a random key half. The halves are swapped by whisper at a live sync (KEY).
-- Strings holding only changes must be signed; a full copy may arrive unsigned, when one side lost its key, and then the
-- player is asked first. It carries the key half along.
---------------------------------------------------------------------------
local function LD()
    local ls = rawget(_G, "LibStub")

    if type(ls) ~= "table" then return nil end

    local ok, lib = pcall(ls.GetLibrary, ls, "LibDeflate", true)

    return ok and type(lib) == "table" and lib or nil
end

S.LibDeflate = LD

local function hex32(h) return ("%04x%04x"):format(math.floor(h / 65536), h % 65536) end

-- Keyed checksum (two running hashes over key + text + key). Not bank-grade, but nobody without the
-- key can make a string that passes, which is all it has to do.
local function sign(key, text)
    local h1, h2 = 5381, 40503
    local src = key .. "\n" .. text .. "\n" .. key

    for i = 1, #src do
        local c = src:byte(i)

        h1 = (h1 * 33 + c) % 4294967296
        h2 = (h2 * 65599 + c * 131 + 7) % 4294967296
    end

    return hex32(h1) .. hex32(h2)
end

S.Sign = sign

-- The key both partners share for signing offline strings (their two halves, sorted)
local function sharedKey(partner)
    if not (partner and partner.k1 and partner.k2) then return nil end

    return partner.k1 < partner.k2 and (partner.k1 .. partner.k2) or (partner.k2 .. partner.k1)
end

-- "signed": both halves known. "half": ours only (needs a live sync, or a full string each way).
function S.KeyState(name)
    local partner = S.FindPartner(name)

    if not partner then return "none" end

    return sharedKey(partner) and "signed" or "half"
end

local keySent = {}

-- Sends your half of the shared key to a partner (once a session, unless forced)
function S.SendKey(name, force)
    local partner = S.FindPartner(name)

    if not partner then return end
    if keySent[partner.name] and not force then return end

    partner.k1 = partner.k1 or newKey()
    keySent[partner.name] = true

    send("KEY\t" .. partner.k1, { chan = "WHISPER", target = partner.name, key = "W:" .. partner.name })   -- whisper only, never a group channel
end

-- What the partner is known to hold from us (set when they confirm a live sync or their string says so),
-- and what the last offline string gave them if they imported it.
local function offState(name)
    QuestiesBestiesDB.offline = QuestiesBestiesDB.offline or {}
    QuestiesBestiesDB.offline[name] = QuestiesBestiesDB.offline[name] or {}

    return QuestiesBestiesDB.offline[name]
end

-- Have you two synced live? They've confirmed a copy of your quests since. Before that nothing goes or comes offline.
function S.HasSynced(name)
    local partner = S.FindPartner(name)
    local o = partner and QuestiesBestiesDB.offline and QuestiesBestiesDB.offline[partner.name]

    return o ~= nil and o.base ~= nil
end

local function syncFirst(name) return "You and " .. S.PartnerLabel(name) .. " haven't synced yet. Do that once while you're both online; offline sync works after that." end

-- A copy of what was sent, kept to work out the next set of changes
local function copyState(seq, entries, done, level)
    local e2, d2 = {}, {}

    for q, entry in pairs(entries) do e2[q] = entry end
    for qid in pairs(done) do d2[qid] = true end

    return { seq = seq, entries = e2, done = d2, level = level, at = time() }
end

-- A live ACK for the newest thing we sent: that is now their confirmed copy.
function S.NoteConfirmed(name, seq)
    local state = syncState()["W:" .. name]

    if state and state.seq == seq and S.FindPartner(name) then
        local o = offState(name)

        o.base = copyState(state.seq, state.entries, state.done, state.level); o.pend = nil
    end
end

S.OFFLINE_PART = 1880   -- Discord cuts messages at 2000 characters

-- What's different in your quests since a copy you sent: changed, removed and newly finished ones
local function changesSince(state, entries, completed)
    local changed, removed, newDone = {}, {}, {}

    for qid, entry in pairs(entries) do if state.entries[qid] ~= entry then changed[#changed + 1] = entry end end
    for qid in pairs(state.entries) do if not entries[qid] then removed[#removed + 1] = qid end end
    for qid in pairs(completed) do if not state.done[qid] then newDone[#newDone + 1] = qid end end

    return changed, removed, newDone
end

-- How many changes a partner lacks that aren't in the mail to them either, and how many of those are quests you handed in;
-- nil when they never got a copy
function S.OfflineMissing(name)
    local o = offState(name)
    local state = o.pend and o.mailed == o.pend.seq and o.pend or o.base

    if not state then return nil end

    local changed, removed, newDone = changesSince(state, S.SnapshotPieces())

    return #changed + #removed + #newDone, #newDone
end

-- The string made last for a partner is in the mail to them
function S.OfflineMailed(name) local o = offState(name); o.mailed = o.pend and o.pend.seq end

-- Make the string for one partner. Returns a list of parts and an info table, or nil and a reason.
-- size: how long a part may be. dry: only to see how many parts it'd be, so nothing is noted as sent.
function S.OfflineExport(name, forceFull, size, dry)
    local partner = S.FindPartner(name)

    if not partner then return nil, "They're not on your Sync list." end
    if not S.HasSynced(name) then return nil, syncFirst(partner.name) end

    local lib = LD()

    if not lib then return nil, "LibDeflate didn't load (it ships inside the add-on's Libs folder). Reinstall QuestiesBesties." end

    partner.k1 = partner.k1 or newKey()

    local o = offState(partner.name)
    local key = sharedKey(partner)
    local entries, completed = S.SnapshotPieces()
    local level = UnitLevel("player") or 0

    -- changes only when they hold a confirmed copy AND the string can be signed
    local base = (not forceFull and key) and o.base or nil
    local seq, label

    if dry then seq, label = GetServerTime(), date("%m.%d.%y-%H.%M.1") else seq, label = nextSeq(), nextLabel() end

    local kind, body, changes = "F", nil, 0

    if base then
        local changed, removed, newDone = changesSince(base, entries, completed)

        table.sort(changed); table.sort(removed); orderDone(newDone)

        changes = #changed + #removed + #newDone
        kind = "D"
        body = table.concat({ base.seq, seq, level, table.concat(changed, ";"), table.concat(removed, ","), table.concat(newDone, ","), label }, "^")
    else
        body = S.MakeSnapshot(seq) .. "^" .. label .. "^o"
    end

    if not dry then
        o.pend = copyState(seq, entries, completed, level)

        -- if they import it, live sync carries on from this copy; if they don't, the next live sync sorts it out
        syncState()["W:" .. partner.name] = copyState(seq, entries, completed, level)

        logEntry("W:" .. partner.name, { seq = seq, label = label, base = base and base.seq or nil, at = time(), kind = base and "delta" or "full", body = base and body or nil, n = #body, offline = true })
    end

    local ack = (S.snaps[partner.name] and S.snaps[partner.name].seq) or 0
    local carry = (kind == "F" and not partner.kok) and partner.k1 or ""
    local header = table.concat({ "O1", S.VERSION, clean(S.MyName()), clean(partner.name), kind, ack, carry, tostring(S.ADDON_VER) }, "^")
    local sig = key and sign(key, header .. "\n" .. body) or ""

    -- the checksum catches a string that lost or gained characters on the way, signed or not
    local raw = sig .. "\n" .. sign("QB", header .. "\n" .. body) .. "\n" .. header .. "\n" .. body
    local packed = lib:EncodeForPrint(lib:CompressDeflate(raw, { level = 9 }))

    if type(packed) ~= "string" or packed == "" then return nil, "Couldn't pack the string." end

    local id = ("%04x"):format(math.random(0, 65535))

    size = size or S.OFFLINE_PART

    local n = math.max(1, math.ceil(#packed / size))
    local parts = {}

    for i = 1, n do parts[i] = ("QBO1:%d/%d:%s:%s"):format(i, n, id, packed:sub((i - 1) * size + 1, i * size)) end

    if not dry then S.sync.offOut = (S.sync.offOut or 0) + 1 end

    return parts, { kind = kind, signed = key ~= nil, seq = seq, base = base and base.seq or nil, baseAt = base and base.at or nil, label = label, changes = changes, raw = #raw, chars = #packed, to = partner.name }
end

-- Pull the parts out of whatever was pasted (any order, several at once, junk around them).
-- Returns the packed text when one string is complete, else nil plus how many parts are here and needed.
function S.OfflineCollect(text)
    text = tostring(text or "")

    local heads = {}
    local at = 1

    while true do
        local a, b, i, n, id = text:find("QBO1:(%d+)/(%d+):(%x+):", at)

        if not a then break end

        heads[#heads + 1] = { a = a, b = b, i = tonumber(i), n = tonumber(n), id = id }
        at = b + 1
    end

    if #heads == 0 then return nil, 0, 0 end

    local sets = {}

    for k, head in ipairs(heads) do
        local stop = heads[k + 1] and (heads[k + 1].a - 1) or #text

        -- the data is one unbroken run of letters, digits and brackets; anything after the first gap is not part of it
        local chunk = text:sub(head.b + 1, stop):match("^[%w%(%)]+") or ""

        if head.n >= 1 and head.n <= 60 and head.i >= 1 and head.i <= head.n then
            local set = sets[head.id] or { n = head.n, parts = {}, got = 0, id = head.id }

            sets[head.id] = set

            if set.n == head.n and not set.parts[head.i] then set.parts[head.i] = chunk; set.got = set.got + 1 end
        end
    end

    local best

    for _, set in pairs(sets) do
        if set.got == set.n then return table.concat(set.parts), set.n, set.n end
        if not best or set.got > best.got then best = set end
    end

    return nil, best and best.got or 0, best and best.n or 0
end

-- Unpack a complete string into its fields. Returns a table, or nil and what is wrong with it.
function S.OfflineRead(packed)
    local lib = LD()

    if not lib then return nil, "LibDeflate didn't load. Reinstall QuestiesBesties." end

    local okD, bin = pcall(lib.DecodeForPrint, lib, packed)

    if not okD or not bin then return nil, "That string is damaged (it didn't decode). Copy it again, all of it." end

    local okZ, raw = pcall(lib.DecompressDeflate, lib, bin)

    if not okZ or type(raw) ~= "string" then return nil, "That string is damaged (it didn't unpack). Copy it again, all of it." end

    local sig, sum, header, body = raw:match("^(%x*)\n(%x+)\n([^\n]*)\n(.*)$")

    if not header then return nil, "That isn't an offline sync string." end
    if sum ~= sign("QB", header .. "\n" .. body) then return nil, "That string is damaged (part of it is missing or changed). Copy it again, all of it." end

    local f = {}

    for piece in (header .. "^"):gmatch("(.-)%^") do f[#f + 1] = piece end

    if f[1] ~= "O1" then return nil, "That offline string is in a format this version doesn't know. Update QuestiesBesties." end

    local d = { sig = sig, header = header, body = body, proto = tonumber(f[2]) or 0, from = f[3] or "", to = f[4] or "", kind = f[5], ack = tonumber(f[6]) or 0,
                carry = (f[7] or ""):match("^%x+$") and f[7]:sub(1, 32) or "", ver = (f[8] or ""):match("^[%d%.]+$") and f[8]:sub(1, 12) or nil }
    if d.kind ~= "F" and d.kind ~= "D" then return nil, "That offline string is damaged (unknown kind)." end

    d.from = d.from:gsub("[|\t]", ""):sub(1, 30)

    if d.kind == "D" then d.base, d.seq = tonumber(body:match("^(%d+)%^")), tonumber(body:match("^%d+%^(%d+)%^")) else d.seq = tonumber(body:match("%^=%^(%d+)%^")) end

    return d
end

-- Decide what to do with a string before touching anything:
--   "ok"                  signed by this partner: import straight away
--   "vouched"             not signed, but the game says it's from this partner (a letter): the same
--   "confirm", warning    a full copy that isn't signed: ask the player first
--   nil, reason           refuse
-- vouched: it came in a letter from the character it says it's from.
function S.OfflineCheck(d, vouched)
    if d.proto ~= S.VERSION then
        return nil, "|cffff9b92Can't sync: update needed.|r This string was made by " .. (d.proto < S.VERSION and "an older" or "a newer") .. " version" .. (d.ver and (" (v" .. d.ver .. ")") or "") .. ". " .. (d.proto < S.VERSION and (d.from .. " needs to update.") or "Update yours.")
    end

    if S.IsMe(d.from) then return nil, "That's your own string. Send it to " .. d.to .. ", and paste the one they send you here." end
    if not S.IsMe(d.to) then return nil, "That string was made for " .. d.to .. ", not for this character." end

    if not S.HasSynced(d.from) then return nil, syncFirst(d.from) end

    local partner = S.FindPartner(d.from)
    local key = sharedKey(partner)

    if key and d.sig ~= "" and d.sig == sign(key, d.header .. "\n" .. d.body) then return "ok" end
    if vouched then return "vouched" end
    if d.kind == "D" then
        if not key then return nil, "You and " .. S.PartnerLabel(partner.name) .. " have no shared key. Sync once while you're both online, or ask them for a full copy (their Offline sync window > Full copy)." end

        return nil, "The signature on this string doesn't match your shared key with " .. S.PartnerLabel(partner.name) .. ". It may be damaged, or one of you reinstalled. Ask them for a full copy."
    end

    if key and d.sig ~= "" then
        return "confirm", "The signature on this string doesn't match your shared key with " .. S.PartnerLabel(partner.name) .. " (one of you may have reinstalled).\n\nOnly import it if they gave it to you directly."
    end

    return "confirm", "This full copy isn't signed, so there's no proof of who made it.\n\nOnly import it if they gave it to you directly."
end

-- Do the import (after OfflineCheck said it's fine, or the player confirmed). Returns true and a line for
-- the window, or nil, what went wrong, and true when it's only that you have this or something newer already.
function S.OfflineApply(d, verdict)
    local partner = S.FindPartner(d.from)

    if not partner then return nil, syncFirst(d.from) end

    local who = S.PartnerLabel(partner.name)
    local held = S.snaps[partner.name]
    local o = offState(partner.name)
    local line

    if held and held.seq and d.seq and d.seq <= held.seq then return nil, "You already have this update from " .. who .. ". Nothing to do.", true end

    if d.kind == "F" then
        local snap = S.ApplyFull(partner.name, d.body, nil, "offline")

        if not snap then return nil, "Couldn't read the quest log in that string." end

        local nl, nd = 0, 0

        for _ in pairs(snap.log) do nl = nl + 1 end
        for _ in pairs(snap.completed) do nd = nd + 1 end

        line = "Imported " .. who .. "'s full copy: " .. nl .. " quests in log, " .. nd .. " done."
    else
        -- They count from the copy we last confirmed, and we confirm only when something goes back to them. So the copy a string
        -- builds on is kept: the next one may well start there again.
        local from = held and held.seq == d.base and S.SnapshotToString(held) or o.from
        local older = from and held and held.seq ~= d.base and S.ParseSnapshot(from)

        if older and older.seq == d.base then older.source, older.name, older.at = "offline", partner.name, held.at; S.snaps[partner.name] = older end

        local res, a1, a2 = S.ApplyDelta(partner.name, d.body)

        if res == "ok" then o.from = from else S.snaps[partner.name] = held end
        if res == "step" then
            return nil, "This string continues from " .. who .. "'s update #" .. tostring(a1) .. ", but you hold " .. (a2 and ("#" .. a2) or "nothing from them") .. ". Ask them for a full copy (their Offline sync window > Full copy)."
        end

        line = "Imported " .. a1 .. (a1 == 1 and " change" or " changes") .. " from " .. who .. "."
    end

    -- keys: a string that passed the signature proves they hold our half; an unsigned one may carry theirs
    if verdict == "ok" then partner.kok = true
    elseif d.carry ~= "" then partner.k2 = d.carry end
    if d.ver then partner.ver = d.ver; S.addonVers = S.addonVers or {}; S.addonVers[partner.name] = d.ver end

    -- their string says which of our updates they hold
    if o.pend and d.ack == o.pend.seq then
        o.base, o.pend = o.pend, nil

        for _, e in ipairs(journal("W:" .. partner.name)) do if e.seq == d.ack then e.acked = true; e.ackAt = time(); e.by = partner.name end end
    end

    S.sync.offIn = (S.sync.offIn or 0) + 1

    S.SyncEvent("Offline sync from " .. who .. " imported")

    if S.OnPartnerData then S.Safe("partner data", S.OnPartnerData, partner.name) end
    if S.UI_Update then S.UI_Update() end

    return true, line
end

---------------------------------------------------------------------------
-- Favourites, and one status word per partner
---------------------------------------------------------------------------
-- Favourite partners: up to 5 partner character ids, in order
S.MAX_FAVS = 5

-- The favourites list cleaned: valid ids, not you, no repeats, at most 5
local function cleanFavs(list)
    local out, seen, me = {}, {}, S.MyGUID()

    for _, g in ipairs(type(list) == "table" and list or {}) do
        if #out >= S.MAX_FAVS then break end
        if S.ValidGUID(g) and g ~= me and not seen[g] then out[#out + 1] = g; seen[g] = true end
    end

    return out
end

function S.Favs() QuestiesBestiesDB.favs = cleanFavs(QuestiesBestiesDB.favs); return QuestiesBestiesDB.favs end

-- A partner's place in the favourites list, or nil
function S.FavIndex(partner)
    if not (partner and partner.guid) then return nil end

    for i, g in ipairs(S.Favs()) do if g == partner.guid then return i end end
end

function S.IsFav(p) return S.FavIndex(p) ~= nil end

-- Star or unstar a partner. Returns true, or false plus "full" / "noid".
function S.SetFav(partner, on)
    if not partner then return false end
    if not S.ValidGUID(partner.guid) then return false, "noid" end

    local i = S.FavIndex(partner)
    local list = QuestiesBestiesDB.favs   -- the cleaned list S.FavIndex just stored

    if on and i then return true end
    if not on and not i then return true end
    if on then
        if #list >= S.MAX_FAVS then msg("You can favourite up to " .. S.MAX_FAVS .. " partners."); return false, "full" end

        list[#list + 1] = partner.guid
    else
        table.remove(list, i)
    end

    if S.UI_Update then S.UI_Update() end

    return true
end

function S.ToggleFav(p) return S.SetFav(p, not S.IsFav(p)) end

-- Partners in display order: favourites first (in favourite order), then the rest as listed.
function S.PartnersSorted()
    local out, used = {}, {}

    for _, g in ipairs(S.Favs()) do
        local partner = S.PartnerByGUID(g)

        if partner and not used[partner] then out[#out + 1] = partner; used[partner] = true end
    end

    for _, partner in ipairs(S.Partners()) do if not used[partner] then out[#out + 1] = partner end end

    return out
end

-- One status per partner: "Syncing..." only while a live sync with them is running. Returns key, text, r, g, b.
function S.PartnerSyncState(name)
    local partner = S.FindPartner(name)

    if not partner then return nil end
    if not partner.on then return "off", "Switched off", .55, .53, .48 end

    local progress = S.sync and S.sync.prog
    local live = (S.pending and S.pending[partner.name]) or (progress and progress.who == partner.name and progress.t and GetTime() - progress.t < 6 and progress.got < progress.n)

    if live then return "syncing", "Syncing...", .95, .77, .42 end
    if S.LastSynced(partner.name) then return "current", S.Mark("good") .. "Up to date", .49, .89, .64 end
    if partner.saidNo then return "no", "Said not now", .55, .53, .48 end
    if S.PendingInvite(partner.name) then return "invited", "Invited, no answer yet", .95, .77, .42 end

    return "never", "Not synced yet", .55, .53, .48
end

S.found = {}

-- Invites we sent, kept in saved data for a day: an accept that comes late (the other side was in a
-- fight, away, or reloaded) still works. Codes are random and only count from the person invited.
S.INVITE_TTL = 24 * 3600

-- Invites sent and not yet answered, dropping any older than a day
function S.Invites()
    if not QuestiesBestiesDB then return {} end

    local t = QuestiesBestiesDB.invites or {}; QuestiesBestiesDB.invites = t

    for n, v in pairs(t) do if type(v) ~= "table" or not v.at or time() - v.at > S.INVITE_TTL then t[n] = nil end end

    return t
end

-- Who wants to sync with you and has no answer yet, for a day: { [name] = { code = their invite's, if it came, at = } }
function S.Wants()
    if not QuestiesBestiesDB then return {} end

    local t = QuestiesBestiesDB.wants or {}; QuestiesBestiesDB.wants = t

    for n, want in pairs(t) do if time() - want.at > S.INVITE_TTL or S.IsBlocked(n) or S.FindPartner(n) then t[n] = nil end end

    return t
end

local function noteWant(name, code)
    local t = S.Wants()

    t[name] = { code = code or t[name] and t[name].code, at = time() }

    if S.UI_Update then S.UI_Update() end
end

-- The open invite to someone, however their name was typed: the name it's kept under and the invite
function S.FindInvite(name)
    for n, invite in pairs(S.Invites()) do if sameName(n, name) then return n, invite end end
end

function S.PendingInvite(name) return S.FindInvite(name) ~= nil end

S.INVITE_AGAIN = 60   -- seconds before the Add window offers to send an invite again
S.INVITE_RETRY = { 45, 180 }   -- seconds after which an unanswered invite goes out again by itself
S.INVITE_CLOSED = 300   -- a prompt closed without an answer isn't shown again for this long

-- Seconds since the open invite to someone was sent, nil without one
function S.InviteAge(name)
    local _, invite = S.FindInvite(name)

    return invite and (time() - invite.at) or nil
end

-- Partners whose add-on said we're not on their list (a new PC, or they removed us), until we hear otherwise
local notLinked = {}

function S.NotLinked(name) local partner = S.FindPartner(name); return partner ~= nil and notLinked[partner.name] == true end

local hiSent, declined, rate, muted, greeted, loginNoted = {}, {}, {}, {}, {}, {}
local loginAt = 0
local SRC_RANK = { party = 1, guild = 2, friend = 3, other = 4 }

local function clean(v, n) return (tostring(v or ""):gsub("[|\t]", "")):sub(1, n or 16) end

function S.IsBlocked(name) name = shortName(name); return name and QuestiesBestiesDB.blocked and QuestiesBestiesDB.blocked[name] and true or false end

-- Hides a player from discovery and invites
function S.Block(name)
    name = shortName(name); if not name then return end
    QuestiesBestiesDB.blocked = QuestiesBestiesDB.blocked or {}; QuestiesBestiesDB.blocked[name] = true
    S.found[name] = nil; S.Invites()[name] = nil

    if S.UI_Update then S.UI_Update() end
end

-- Did you take them off your Sync list yourself? Their invites aren't shown then.
function S.WasRemoved(name)
    for n in pairs(QuestiesBestiesDB.removed or {}) do if sameName(n, name) then return true end end

    return false
end

-- Everyone who can't invite you, by name: { name, hidden = hid with x in the Add window (else: removed) }
function S.KeptOut()
    local out = {}

    for n in pairs(QuestiesBestiesDB.blocked or {}) do out[#out + 1] = { name = n, hidden = true } end
    for n in pairs(QuestiesBestiesDB.removed or {}) do if not S.IsBlocked(n) then out[#out + 1] = { name = n } end end

    table.sort(out, function(a, b) return a.name < b.name end)

    return out
end

-- Lets someone you removed or hid invite you again
function S.AllowAgain(name)
    for _, list in ipairs({ QuestiesBestiesDB.blocked or {}, QuestiesBestiesDB.removed or {}, QuestiesBestiesDB.notNow or {}, declined }) do
        for n in pairs(list) do if sameName(n, name) then list[n] = nil end end
    end
end

-- Counts someone's messages from zero again, and hears them again if they were ignored. When they come on or go off
-- your list: what they sent as a partner isn't flooding, and somebody you add yourself is somebody you want to hear.
function S.FreshCount(name)
    for _, list in ipairs({ muted, rate }) do
        for n in pairs(list) do if sameName(n, name) then list[n] = nil end end
    end
end

-- Per person: partners get plenty of room (a full log is a few dozen parts), anyone else very little.
function S.Flooding(name)
    if muted[name] then return true end

    local now = GetTime()
    local r = rate[name]

    if not r or now - r.t > 10 then r = { t = now, n = 0 }; rate[name] = r end

    r.n = r.n + 1

    local cap = (S.FindPartner(name) or S.PendingInvite(name)) and 300 or 15

    if r.n > cap then
        muted[name] = true

        msg("Ignoring " .. name .. " for the rest of this session (far too many messages).")

        return true
    end

    return false
end

-- Your version, class and level, as sent in HELLO and HI
local function myInfo()
    local _, classToken = UnitClass("player")

    return table.concat({ tostring(S.ADDON_VER), classToken or "", tostring(UnitLevel("player") or 0) }, "\t")
end

-- Is this person on your friends list (the game's or Battle.net's) and online?
local function friendOnline(name)
    if battleNetOnline(name) then return true end
    if type(C_FriendList) ~= "table" or not C_FriendList.GetNumFriends then return false end

    for i = 1, (C_FriendList.GetNumFriends() or 0) do
        local ok, info = pcall(C_FriendList.GetFriendInfoByIndex, i)

        if ok and info and sameName(info.name, name) then return info.connected and true or false end
    end

    return false
end

-- Is this person in your guild?
local function inGuild(name)
    if not (IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return false end

    for i = 1, (GetNumGuildMembers() or 0) do if sameName((GetGuildRosterInfo(i)), name) then return true end end

    return false
end

-- Where we know someone from: party, guild, friends or other
local function srcOf(name, chan)
    if chan == "PARTY" or chan == "RAID" or chan == "INSTANCE_CHAT" or inGroup(name) then return "party" end
    if chan == "GUILD" or inGuild(name) then return "guild" end
    if friendOnline(name) then return "friend" end

    return "other"
end

function S.InviteLink(name) return "|Hgarrmission:besties:invite:" .. name .. "|h|cffffd100[Add " .. name .. "]|r|h" end

if hooksecurefunc and SetItemRef then
    hooksecurefunc("SetItemRef", function(link)
        local who = type(link) == "string" and link:match("^garrmission:besties:invite:(.+)$")

        if who and S.AddAndInvite then S.AddAndInvite(who) end
    end)
end

-- Remembers someone else we found with it, for the Add window
local function noteFound(name, ver, classToken, lvl, src)
    if S.IsBlocked(name) or S.IsMe(name) then return end

    local isNew = S.found[name] == nil
    local f = S.found[name] or {}

    f.ver = clean(ver, 12); f.class = clean(classToken, 16); f.level = tonumber(lvl); f.at = time()

    if not f.src or (SRC_RANK[src] or 9) < (SRC_RANK[f.src] or 9) then f.src = src end

    S.found[name] = f
    S.addonVers = S.addonVers or {}; S.addonVers[name] = f.ver

    local partner = S.FindPartner(name)

    if partner then
        partner.ver = f.ver

        if f.class and f.class:match("^%u+$") then partner.class = f.class end
        if f.level and f.level >= 1 and f.level <= 100 then partner.lvl = f.level end
    end

    heard[name] = GetTime()

    if isNew and f.src == "party" and not partner and S.Opt("partyNote", true) then
        msg(name .. " in your party can sync quests with you. " .. S.InviteLink(name))
    end

    if S.UI_Update then S.UI_Update() end
end

-- Found people not on your list (for the + Add badge and the Add window).
function S.FoundList()
    local out = {}

    for name, f in pairs(S.found) do
        if not S.IsBlocked(name) then out[#out + 1] = { name = name, ver = f.ver, class = f.class, level = f.level, src = f.src, partner = S.FindPartner(name) ~= nil } end
    end

    table.sort(out, function(a, b)
        local ra, rb = SRC_RANK[a.src] or 9, SRC_RANK[b.src] or 9

        if ra ~= rb then return ra < rb end

        return a.name < b.name
    end)

    return out
end

function S.FoundNewCount() local n = 0; for _, f in ipairs(S.FoundList()) do if not f.partner then n = n + 1 end end; return n end

local helloAt = {}   -- who got a whispered hello, and when

-- Tells a channel or person that you have it
function S.Hello(chan, target)
    if not S.Opt("discoverable", true) then return end
    if target then helloAt[target] = GetTime() end

    send("HELLO\t" .. myInfo(), { chan = chan, target = target })
end

local lastLook = 0

-- Is this the game saying that a hello of ours found nobody? Nobody typed that whisper, so nobody needs the answer.
function S.HelloMissed(text)
    for name, at in pairs(helloAt) do if GetTime() - at < 60 and text:find(name, 1, true) then return true end end

    return false
end

-- Looks for others with it in your guild, group and friends lists
function S.DiscoverNow(quiet)
    if GetTime() - lastLook < 30 then if not quiet then msg("Already looked in the last 30 seconds.") end return end

    lastLook = GetTime()

    if not S.Opt("discoverable", true) then if not quiet then msg("Finding others needs \"Let others see I have QuestiesBesties\" on (Options > Sync).") end return end
    if IsInGroup and IsInGroup() then S.Hello(IsInRaid() and "RAID" or "PARTY") end
    if IsInGuild and IsInGuild() then S.Hello("GUILD") end

    local n, told = 0, {}

    -- a friend can be on both lists
    local function whisper(name)
        if n >= 50 or told[squash(name)] then return end

        n = n + 1; told[squash(name)] = true

        S.Hello("WHISPER", name)
    end

    if type(C_FriendList) == "table" and C_FriendList.GetNumFriends then
        for i = 1, (C_FriendList.GetNumFriends() or 0) do
            local ok, info = pcall(C_FriendList.GetFriendInfoByIndex, i)

            if ok and info and info.connected and info.name then whisper(info.name) end
        end
    end

    for _, name in ipairs(battleNetFriends()) do whisper(name) end
end

-- The "X is online" chat line for partners, at most once per 10 minutes each
function S.PartnerLoginNote(name)
    if loginAt == 0 or GetTime() - loginAt < 30 then return end
    if S.ChatLevel("sync") < 1 then return end   -- Quiet chat detail: failures only
    if loginNoted[name] and GetTime() - loginNoted[name] < 600 then return end

    loginNoted[name] = GetTime()

    local v = (S.addonVers and S.addonVers[name]) or (S.FindPartner(name) or {}).ver

    msg((S.PartnerLabel and S.PartnerLabel(name) or name) .. " is online" .. (v and (" (v" .. v .. ")") or "") .. ".")
end

local invitedNow = {}   -- who got an invite this session

-- Sends an open invite again without a word: it, or their yes, may have been lost on a loading screen.
-- The same code, so it's still one invite, and a copy that already has us on its list says yes again.
local function inviteAgain(name, invite)
    if invite.away then return end   -- the game said they aren't online

    local online, src = S.PartnerStatus(name)

    if src and not online then return end

    dbg("sync", "no answer yet from " .. name .. ": sending the invite again")
    send("INV\t" .. invite.code, { chan = "WHISPER", target = name })
end

-- We were on a loading screen: a yes may have come in just then. Once per invite, and only for recent ones.
function S.InvitesAfterLoading()
    for name, invite in pairs(S.Invites()) do
        if not invite.loaded and time() - invite.at < 3600 then invite.loaded = true; inviteAgain(name, invite) end
    end
end

-- The game says someone isn't online: no more invites to them by themselves
function S.InviteAway(name) local _, invite = S.FindInvite(name); if invite then invite.away = true end end

-- Invites someone to sync: they get a prompt to accept. "auto": sent by QuestiesBesties itself (S.InviteBack)
function S.Invite(name, auto)
    name = shortName(name); if not name or name == "" or S.IsMe(name) then return end

    S.AllowAgain(name)   -- inviting someone undoes hiding or removing them

    -- sent again: the same code, so a prompt that's already on their screen still counts
    local key, open = S.FindInvite(name)
    local code = open and open.code or tostring(math.random(100000, 999999))
    local partner = S.FindPartner(name)

    if key then S.Invites()[key] = nil end
    if partner and not auto then partner.saidNo = nil end
    if not auto then S.FreshCount(name) end

    local invite = { code = code, at = time(), back = auto }

    S.Invites()[name] = invite
    invitedNow[name] = true

    send("INV\t" .. code, { chan = "WHISPER", target = name })

    -- only while this very invite is open: answered, or sent again by hand, and these stop
    for _, after in ipairs(S.INVITE_RETRY) do C_Timer.After(after, function() if S.Invites()[name] == invite then inviteAgain(name, invite) end end) end

    if auto then msg(S.PartnerLabel(name) .. "'s add-on doesn't have you on its Sync list, so it's been sent an invite. They get a prompt to accept, unless they removed you themselves.")
    else msg("Invite sent to " .. name .. ". They get a prompt to accept (none if you're already on their list, or if they removed you).") end

    if S.UI_Update then S.UI_Update() end
end

-- Puts someone on your list and invites them. When they want to sync themselves, that's a yes from both already.
function S.AddAndInvite(name)
    for n, want in pairs(S.Wants()) do if sameName(n, name) then S.AcceptInvite(n, want.code) return end end

    if S.AddPartner(name, true) then S.Invite(name) end
end

-- A partner's add-on doesn't know us (a new PC starts with an empty list): invite them, once a session.
-- Not when an invite went out in the last 10 minutes, nor after they said "Not now" to one.
function S.InviteBack(partner)
    local age = S.InviteAge(partner.name)

    if partner.on == false or partner.saidNo then return end

    -- the open one went out while they weren't there: it goes once more, now that they are
    local _, open = S.FindInvite(partner.name)

    if open and not open.back then open.back = true; open.away = nil; send("INV\t" .. open.code, { chan = "WHISPER", target = partner.name }) return end
    if invitedNow[partner.name] or (age and age < 600) then return end

    S.Invite(partner.name, true)
end

-- Both of you want to sync: adds them, closes the invite and starts a full sync. Nil when the list is full.
local function link(name, note)
    local key = S.FindInvite(name); if key then S.Invites()[key] = nil end
    local partner = S.AddPartner(name, true); if not partner then return nil end

    partner.saidNo = nil; notLinked[partner.name] = nil

    if S.UI_InviteDone then S.UI_InviteDone(name) end

    msg(note)
    S.SendKey(name, true)   -- again, even if it went out this session: a copy that didn't know us dropped it
    C_Timer.After(1.5, function() S.SyncWith(name, "full") end)

    return partner
end

-- Accepting an invite: adds them and tells them yes. No code: their invite never came, but they have you on their list (knock).
function S.AcceptInvite(name, code)
    if not S.AddPartner(name, true) then S.DeclineInvite(name, code) return end
    if code then send("INVOK\t" .. code, { chan = "WHISPER", target = name }) end

    link(name, "Added " .. name .. ". Syncing now.")

    if S.UI_Update then S.UI_Update() end
end

-- Saying no to an invite (and staying quiet about them for the session). It's remembered, so a sync they try later doesn't
-- ask again: "told" when they know, "tell" when that waits for an invite of theirs, for its code.
function S.DeclineInvite(name, code)
    declined[name] = true; S.Wants()[name] = nil

    if S.UI_InviteDone then S.UI_InviteDone(name) end

    QuestiesBestiesDB.notNow = QuestiesBestiesDB.notNow or {}; QuestiesBestiesDB.notNow[name] = code and "told" or "tell"

    if code then send("INVNO\t" .. code, { chan = "WHISPER", target = name }) end
end

-- Someone who isn't on your list wants to sync. They get a row on the Sync tab, and once a session it's said: with the same prompt
-- as for an invite, or a line in chat when you took them off or said no before.
local function knock(short, code)
    local refused = declined[short] or (QuestiesBestiesDB.notNow or {})[short]

    -- after a no their add-on may still try by itself: only a new invite counts
    if code or not refused then noteWant(short, code) end

    S.knocked = S.knocked or {}

    if S.knocked[short] then return end

    S.knocked[short] = true

    if S.UI_InvitePrompt and not S.WasRemoved(short) and not refused then S.UI_InvitePrompt(short) return end

    msg(short .. " wants to sync with you. " .. (S.Wants()[short] and "You can accept on the Sync tab." or "To accept, add them in the Sync tab (+ Add)."))
end

local acceptedAt = {}   -- name -> time() we last said an invite was accepted for you

-- An invite from someone already on your list (their copy lost you): yes, without asking you again
local function acceptForYou(short, code)
    send("INVOK\t" .. code, { chan = "WHISPER", target = short })

    if acceptedAt[short] and time() - acceptedAt[short] < 60 then return end

    acceptedAt[short] = time()

    S.SendKey(short, true)   -- their copy may be a new one, without our half of the key
    msg(S.PartnerLabel(short) .. " invited you to sync. They're already on your Sync list, so it's accepted for you.")
end

-- Handles HELLO / HI / INV / INVOK / INVNO. Returns true when the message was one of these.
function S.OnDiscovery(short, text, chan)
    local kind, rest = text:match("^(%u+)\t?(.*)$")

    if kind == "HELLO" or kind == "HI" then
        local ver, classToken, lvl = rest:match("^([%d%.]+)\t(%u*)\t(%d+)$")

        if not ver then return true end

        noteFound(short, ver, classToken, lvl, srcOf(short, chan))

        if S.FindPartner(short) and kind == "HELLO" and chan ~= "PARTY" and chan ~= "RAID" then
            -- a guild hello goes out every 15 minutes; only the first one after a real absence is news
            local lh = S.LastHeard(short)

            if not lh or lh > 1200 then S.PartnerLoginNote(short) end
        end

        if S.FindPartner(short) then S.MarkHeard(short) end
        if kind == "HELLO" and S.Opt("discoverable", true) and (not hiSent[short] or time() - hiSent[short] > 300) then
            hiSent[short] = time()

            C_Timer.After(math.random() * 3, function() send("HI\t" .. myInfo(), { chan = "WHISPER", target = short }) end)
        end

        return true
    end

    if kind == "INV" then
        local code = rest:match("^(%d+)$"); if not code then return true end

        if S.FindPartner(short) then acceptForYou(short, code) return true end
        if S.FindInvite(short) then S.AcceptInvite(short, code) return true end   -- you invited each other: that's a yes from both
        if (QuestiesBestiesDB.notNow or {})[short] == "tell" then S.DeclineInvite(short, code) return true end
        if declined[short] then noteWant(short, code) return true end
        if S.WasRemoved(short) then knock(short, code) return true end

        noteWant(short, code)

        if S.UI_InvitePrompt then S.UI_InvitePrompt(short, code) end

        return true
    end

    if kind == "INVOK" or kind == "INVNO" then
        local code = rest:match("^(%d+)$")
        local key, inv = S.FindInvite(short)

        if not (code and inv and inv.code == code) then dbg("sync", "ignored an invite answer from " .. short .. " (no matching invite)") return true end

        S.Invites()[key] = nil

        if kind == "INVOK" then link(short, short .. " accepted. Syncing now.")
        else
            local partner = S.FindPartner(short); if partner then partner.saidNo = true end   -- no more invites by themselves

            msg(short .. " said not now.")
        end

        if S.UI_Update then S.UI_Update() end

        return true
    end

    return false
end

-- Say hello: once at login (guild and online friends), and to the group whenever someone new joins.
local helloPending = false

-- Says hello to anyone new who joined your group
function S.GroupHello()
    if not (IsInGroup and IsInGroup()) or not S.Opt("discoverable", true) then return end

    local unit = IsInRaid() and "raid" or "party"
    local newOne = false

    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
        local n = UnitName(unit .. i)

        if n and not greeted[n] and not S.IsMe(n) then greeted[n] = true; newOne = true end
    end

    if newOne and not helloPending then
        helloPending = true

        C_Timer.After(2, function() helloPending = false; if IsInGroup() then S.Hello(IsInRaid() and "RAID" or "PARTY") end end)
    end
end

-- The hellos sent once after login: guild, online friends
function S.LoginHello()
    if loginAt ~= 0 then return end

    loginAt = GetTime()

    C_Timer.After(12, function() lastLook = 0; S.DiscoverNow(true) end)

    -- partners already online when we log in aren't "logging in": don't announce them
    C_Timer.After(28, function() for _, partner in ipairs(S.Partners()) do if S.PartnerOnline(partner.name) then loginNoted[partner.name] = GetTime() end end end)

    if C_Timer.NewTicker then C_Timer.NewTicker(900, function() if IsInGuild and IsInGuild() then S.Hello("GUILD") end end) end
end

-- A partner's character id (GID message) is only stored once the game itself says that id belongs to
-- the character who sent it (GetPlayerInfoByGUID). Not known yet = kept aside and tried again on
-- their next message; a different name = dropped. So nobody can claim someone else's id.
S.pendingGID = {}

-- Does this character id belong to this name? (nil when the game doesn't know the id yet)
function S.GIDMatches(short, gid)
    if type(GetPlayerInfoByGUID) ~= "function" then return nil end

    local ok, _, _, _, _, _, name = pcall(GetPlayerInfoByGUID, gid)

    if not ok or type(name) ~= "string" or name == "" then return nil end   -- not known yet

    return sameName(name, short)
end

-- Keeps a partner's character id once the game confirms it's really theirs
function S.TakeGID(short, gid)
    local partner = S.FindPartner(short)

    if not (partner and S.ValidGUID(gid) and gid ~= S.MyGUID()) then S.pendingGID[short] = nil; return false end

    local m = S.GIDMatches(short, gid)

    if m == nil then S.pendingGID[short] = gid; return false end

    S.pendingGID[short] = nil

    if not m then dbg("sync", "ignored a character id from " .. short .. ": the game says it belongs to someone else"); return false end
    if partner.guid ~= gid then
        -- the same id on another entry (a renamed character) moves here
        for _, otherPartner in ipairs(S.Partners()) do if otherPartner ~= partner and otherPartner.guid == gid then otherPartner.guid = nil end end

        partner.guid = gid
    end

    return true
end

-- Every sync message from another player comes in here
local function onAddonMessage(prefix, text, chan, sender)
    if prefix ~= S.PREFIX then return end
    if S.testMode then return end   -- screenshot mode: nothing is taken in either

    local short = sender and sender:match("^([^%-]+)") or sender

    if short ~= UnitName("player") then
        local d, i, n = describe(text)

        if not i or i == 1 or i == n then dbg("sync", "in from " .. tostring(short) .. " (" .. tostring(chan) .. "): " .. d) end
    end

    local meTok = text:match("^ME\t(%d+)$")

    if meTok then
        if meTok == S.SESSION_TOKEN then
            S.LearnMyName(short)

            if S.FindPartner(short) then S.RemovePartner(short); msg("Took yourself off the Sync list (" .. short .. ").") end
            if S.UI_Update then S.UI_Update() end
        end

        return
    end

    if short == UnitName("player") or S.IsMe(sender) or S.IsMe(short) then
        -- our own message coming back to us (the group echoes addon messages to the sender)
        if S.FindPartner(short) then S.RemovePartner(short); dbg("sync", "removed yourself from the Sync list (" .. tostring(sender) .. ")"); if S.UI_Update then S.UI_Update() end end

        return
    end

    -- blocked people are never heard
    if S.IsBlocked(short) then return end

    local listed = S.FindPartner(short)
    local kind0 = text:match("^(%u+)")
    local discovery = kind0 == "HELLO" or kind0 == "HI" or kind0 == "INV" or kind0 == "INVOK" or kind0 == "INVNO"

    -- the flood guard counts what we actually handle: everything from people on the list, and the
    -- discovery messages from anyone else (the rest from strangers is dropped below without work)
    if (listed or discovery) and S.Flooding(short) then return end

    -- finding others and invites: handled for anyone, they never touch quest data
    if S.OnDiscovery(short, text, chan) then return end

    -- The other side says we're not on their list: invite them, stop waiting and say so.
    if text == "NOTP" then
        local partner = S.FindPartner(short)

        if partner then notLinked[partner.name] = true; S.InviteBack(partner); S.SyncHeard(short, "notp") end

        return
    end

    local asks = text:find("^REQ") or text:find("^SINCE") or text:find("^SNAP") or text:find("^DELT")

    -- We invited them and their add-on whispers us its sync: we're on their list already, so both sides
    -- want this. Their answer to the invite may never come (one lost message used to leave it open for a day).
    if not listed and asks and chan == "WHISPER" and S.FindInvite(short) then listed = link(short, short .. " already has you on their Sync list. Syncing now.") end

    -- the same when they were on it already: the invite is answered
    local answered = listed and asks and chan == "WHISPER" and S.FindInvite(short)

    if answered then S.Invites()[answered] = nil; msg(short .. " accepted. Syncing now.") end

    -- Only people on your Sync list.
    if not listed then
        -- not on your Sync list: nothing is taken from them, but say once that they're trying,
        -- and tell their copy (at most once a minute) so it stops sending and explains
        if asks and chan == "WHISPER" then knock(short) end

        S.notpAt = S.notpAt or {}

        if asks and (not S.notpAt[short] or GetTime() - S.notpAt[short] > 60) then
            S.notpAt[short] = GetTime()

            send("NOTP", { chan = "WHISPER", target = short })
        end

        dbg("sync", "ignored " .. describe(text) .. " from " .. short .. ": not on your Sync list")

        return
    end

    -- a character id they told us earlier that the game couldn't confirm yet: try again now
    if S.pendingGID and S.pendingGID[short] and S.TakeGID then S.TakeGID(short, S.pendingGID[short]) end

    heard[short] = GetTime()

    do local partner = S.FindPartner(short); if partner then notLinked[partner.name] = nil end end   -- they only talk to people on their list

    S.sync.trace = S.sync.trace or {}

    table.insert(S.sync.trace, 1, date("%H:%M:%S") .. " in  " .. short .. ": " .. text:sub(1, 48):gsub("\t", " "))

    if #S.sync.trace > 30 then S.sync.trace[31] = nil end

    S.sync.recv = S.sync.recv + 1; S.sync.bytesIn = S.sync.bytesIn + #text; S.sync.lastIn = time(); S.sync.lastFrom = short

    bump(short, "recv", 1, "lastIn"); bump(short, "bytesIn", #text)

    S.sync.vers = S.sync.vers or {}

    -- Where to answer the sender
    local function tgtFor() return direct(short) end

    local nk, nid, nlist = text:match("^NEED\t(%u+)\t(%d+)\t([%d,]+)$")

    if nk then
        S.sync.partsResent = (S.sync.partsResent or 0) + 1

        dbg("sync", short .. " is missing parts of " .. nk .. " #" .. nid .. ": " .. nlist .. (outbox[nk .. nid] and ", resending them" or ", that copy is gone, sending a fresh one"))

        if not resendParts(nk, nid, nlist, tgtFor()) and nk == "SNAP" then
            -- that copy is gone: send a fresh one
            local entries, completed = S.SnapshotPieces()

            sendTo(tgtFor(), true, true, entries, completed, UnitLevel("player") or 0)
        end

        return
    end

    local askQ, askT = text:match("^ASK\t(%d+)\t(.*)$")

    if askQ then
        askQ = tonumber(askQ)
        askT = askT and askT:gsub("|", ""):sub(1, 80)

        if askT and askT ~= "" then S.LearnName(askQ, askT) end
        if S.Opt("groupHints", true) and S.UI_ShareAsk then S.UI_ShareAsk(short, askQ) end

        return
    end

    if text == "PING" then
        -- a partner hit Refresh: answer with who we are (cheap, no quest data)
        send("VER\t" .. S.VERSION, tgtFor()); send("AVER\t" .. tostring(S.ADDON_VER), tgtFor())

        return
    end

    if text == "CUR" then if S.SyncHeard then S.SyncHeard(short, "current") end return end
    if text == "OFF" then if S.SyncHeard then S.SyncHeard(short, "off") end return end

    local aver = text:match("^AVER\t([%d%.]+)$")

    if aver then
        aver = aver:sub(1, 12)
        S.addonVers = S.addonVers or {}; S.addonVers[short] = aver

        local partner = S.FindPartner(short); if partner then partner.ver = aver end

        S.UI_Update()

        return
    end

    local khalf = text:match("^KEY\t(%x+)$")

    if khalf then
        -- their half of the offline sync key; only ever taken from a whisper by someone on the Sync list
        if chan == "WHISPER" then
            local partner = S.FindPartner(short)

            if partner then
                partner.k2 = khalf:sub(1, 32); partner.kok = true

                S.SendKey(short)   -- once per session, so two copies can't ping-pong

                if S.UI_Update then S.UI_Update() end
            end
        end

        return
    end

    local clvl, ccls, crace = text:match("^CHAR\t(%d+)\t(%u*)\t([^\t|]*)$")

    if clvl then
        local partner = S.FindPartner(short)

        if partner then
            clvl = tonumber(clvl)

            if clvl and clvl >= 1 and clvl <= 100 then partner.lvl = clvl end
            if ccls ~= "" and #ccls <= 16 then partner.class = ccls end
            if crace ~= "" and #crace <= 24 then partner.race = crace end
        end

        return
    end

    local gid = text:match("^GID\t(%S+)$")

    if gid then S.TakeGID(short, gid); return end

    local face, picked = text:match("^FACE\t([mf])\t?(%a*)$")

    if face then
        local pr = S.profiles[short]

        if pr then
            pr.female, pr.picked = (face == "f") or nil, picked == "picked" or nil
            QuestiesBestiesDB.profiles = QuestiesBestiesDB.profiles or {}; QuestiesBestiesDB.profiles[short] = pr

            if S.UI_Update then S.UI_Update() end
        end

        return
    end

    local prace, pcolor, pname = text:match("^PROF\t(%w+)\t(%w+)\t(.*)$")

    if prace then
        pname = (pname or ""):gsub("[|\t]", ""):sub(1, 24)   -- no links or textures smuggled into our windows

        local was = S.profiles[short]

        S.profiles[short] = { name = (pname ~= "" and pname or short), race = normRace(prace), color = pcolor:sub(1, 12), female = was and was.female or nil, picked = was and was.picked or nil }

        if S.LooksLikeMe(short) then
            S.LearnMyName(short); S.profiles[short] = nil

            if S.FindPartner(short) then S.RemovePartner(short); msg("Took yourself off the Sync list (" .. short .. ").") end
            if S.UI_Update then S.UI_Update() end

            return
        end

        QuestiesBestiesDB.profiles = QuestiesBestiesDB.profiles or {}; QuestiesBestiesDB.profiles[short] = S.profiles[short]

        return
    end

    local ackSeq = text:match("^ACK\t(%d+)$")

    if ackSeq then
        ackSeq = tonumber(ackSeq)

        dbg("sync", short .. " confirmed our #" .. ackSeq)

        local key = "W:" .. short

        do local stA = syncState()[key]; if stA and stA.seq == ackSeq then stA.acked = true end end

        for _, e in ipairs(journal(key)) do
            if e.seq == ackSeq then
                e.acked = true; e.ackAt = time(); e.by = short

                S.NoteConfirmed(short, ackSeq)

                if S.SyncHeard then S.SyncHeard(short, "confirmed") end
            end
        end

        S.sync.acks = (S.sync.acks or 0) + 1; bump(short, "acks", 1, "lastAck")

        S.UI_Update()

        return
    end

    local sinceVer, sinceSeq = text:match("^SINCE\t(%d+)\t(%d+)$")
    local ver = text:match("^REQ\t?(%d*)$") or text:match("^VER\t(%d+)$") or sinceVer

    if ver then
        ver = tonumber(ver) or 0
        S.sync.theirVer = ver; S.sync.vers[short] = ver

        S.AddPartner(short)

        if ver ~= S.VERSION then
            S.VersionMismatch(short, ver)

            -- tell them ours so their side can show the same warning, then stop
            if text:sub(1, 3) == "REQ" or sinceVer then
                send("VER\t" .. S.VERSION, direct(short))
            end

            S.UI_Update()

            return
        end

        if not sinceSeq and text:sub(1, 3) ~= "REQ" then S.UI_Update() return end

        -- They asked us directly, so they always get an answer: our log, "nothing new", or "sync is off here".
        send("VER\t" .. S.VERSION, tgtFor())

        S.profAt = S.profAt or {}

        if not S.profAt[short] or GetTime() - S.profAt[short] > 1800 then S.profAt[short] = GetTime(); S.SendProfile(tgtFor()) end

        S.SendKey(short)

        local mine = S.FindPartner(short)

        if mine and mine.on == false then send("OFF", tgtFor()); dbg("sync", short .. " asked for our log, but sync with them is switched off here: told them so"); return end

        local before = handed

        if sinceSeq then
            if not replay(tgtFor(), tonumber(sinceSeq)) then send("CUR", tgtFor()); dbg("sync", short .. " asked for changes since #" .. sinceSeq .. ": nothing new, told them they're up to date")
            else dbg("sync", short .. " asked for changes since #" .. sinceSeq .. ": sending " .. (handed - before) .. " messages") end
        else
            local had = syncState()[tgtFor().key]

            if had and had.fullAt and not had.acked and time() - had.fullAt < 20 then
                -- our full copy went out seconds ago and is still on its way (their request crossed with it): one is enough.
                -- Once they've confirmed it, a new request is a deliberate one and gets a fresh copy.
                dbg("sync", short .. " asked for a full copy, but one left " .. (time() - had.fullAt) .. "s ago: not sending it twice")

                return
            end

            local entries, completed = S.SnapshotPieces()

            sendTo(tgtFor(), true, true, entries, completed, UnitLevel("player") or 0)
            dbg("sync", short .. " asked for a full copy: sending " .. (handed - before) .. " messages (queue now " .. queued() .. ")")
        end

        return
    end

    -- data from a sender whose version doesn't match ours is ignored; unknown versions get asked
    local theirProto = S.sync.vers[short]

    if theirProto == nil then dbg("sync", "ignored from " .. short .. ": don't know their version yet, asking"); S.RequestPartner(short); return end
    if theirProto ~= S.VERSION then dbg("sync", "|cffff9b92ignored|r from " .. short .. ": their sync protocol " .. tostring(theirProto) .. ", ours " .. S.VERSION); return end

    local kind, id, i, n, chunk = text:match("^(%u+)\t(%d+)\t(%d+)\t(%d+)\t(.*)$")

    if not kind then return end

    i, n = tonumber(i), tonumber(n)

    -- sanity caps: a real log is a few dozen parts; anything far bigger or out of range is dropped
    if not i or not n or n < 1 or n > 400 or i < 1 or i > n then dbg("sync", "|cffff9b92dropped|r a malformed part from " .. short); return end

    local open = 0

    for k, b in pairs(inbox) do if b.from == short then open = open + 1 end end

    if open > 6 and not inbox[short .. ":" .. kind .. ":" .. id] then dbg("sync", "|cffff9b92dropped|r: too many unfinished copies from " .. short); return end
    if n > 2 then S.sync.prog = { who = short, dir = "in", got = (inbox[short .. ":" .. kind .. ":" .. id] and inbox[short .. ":" .. kind .. ":" .. id].got or 0) + 1, n = n, t = GetTime() } end

    local key = short .. ":" .. kind .. ":" .. id

    inbox[key] = inbox[key] or { n = n, parts = {}, got = 0, from = short, kind = kind, id = id, asks = 0 }

    local box = inbox[key]

    box.last = GetTime()

    if not box.parts[i] then
        box.parts[i] = chunk; box.got = box.got + 1

        if box.got % 5 == 0 and box.got < n then dbg("sync", kind .. " #" .. id .. " from " .. short .. ": " .. box.got .. "/" .. n .. " parts so far") end
    else dbg("sync", "duplicate part " .. i .. "/" .. n .. " of " .. kind .. " #" .. id .. " from " .. short) end
    if box.got < n then return end

    dbg("sync", "|cff7ee2a2complete|r: all " .. n .. " parts of " .. kind .. " #" .. id .. " from " .. short .. (box.asks > 0 and (" (after " .. box.asks .. " ask" .. (box.asks == 1 and "" or "s") .. " for missing parts)") or ""))

    inbox[key] = nil

    local whole = table.concat(box.parts)

    if kind == "SNAP" then
        local snap, first = S.ApplyFull(short, whole, sender)

        if snap then
            S.sync.snapsIn = S.sync.snapsIn + 1; S.sync.lastSnapIn = time(); bump(short, "snapsIn", 1, "lastSnapIn")

            if snap.seq and snap.seq > 0 then send("ACK\t" .. snap.seq, tgtFor()); dbg("sync", "confirming " .. short .. "'s full copy #" .. snap.seq) end
            if first then say("sync", 1, "Live sync with " .. S.PartnerLabel(short) .. " is on.") end
            if S.OnPartnerData then S.OnPartnerData(short) end
            if S.SyncHeard then
                local nl, nd = 0, 0

                for _ in pairs(snap.log) do nl = nl + 1 end
                for _ in pairs(snap.completed) do nd = nd + 1 end

                S.SyncHeard(short, "full", nl .. " quests in log, " .. nd .. " done")
            end

            S.UI_Update()
        end
    elseif kind == "DELT" then
        local res, a1, a2 = S.ApplyDelta(short, whole)

        if res == "old" then return end                                   -- already applied (replay overlap)
        if res == "step" then
            -- out of step: ask that sender for the whole thing
            dbg("sync", "|cfff3c56bout of step|r: " .. short .. "'s change builds on #" .. tostring(a1) .. ", we have #" .. tostring(a2) .. ". Asking for a resend.")

            S.sync.resyncs = (S.sync.resyncs or 0) + 1; bump(short, "resyncs")

            S.RequestPartner(short)

            return
        end

        send("ACK\t" .. a2, tgtFor()); dbg("sync", "applied and confirming " .. short .. "'s change #" .. tostring(a2))

        if S.OnPartnerData then S.OnPartnerData(short) end

        S.sync.deltasIn = (S.sync.deltasIn or 0) + 1; S.sync.lastSnapIn = time(); bump(short, "deltasIn", 1, "lastSnapIn")

        if S.SyncHeard then S.SyncHeard(short, "delta", a1 .. (a1 == 1 and " change" or " changes")) end

        S.UI_Update()
    end
end

if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, text)
        if not (QuestiesBestiesDB and text and text:find("currently playing", 1, true)) then return end

        for _, partner in ipairs(QuestiesBestiesDB.partners or {}) do if text:find(partner.name, 1, true) then return true end end

        if S.HelloMissed(text) then return true end
    end)
end

---------------------------------------------------------------------------
-- Path engine: the steps of a Catch-up path
---------------------------------------------------------------------------
S.legs, S.steps = {}, {}

local lastIndex

-- Numbers every step of every leg, so steps can be found by index
local function indexSteps()
    S.steps = {}

    for _, leg in ipairs(S.legs) do
        for _, step in ipairs(leg.steps) do step.leg = leg; S.steps[#S.steps + 1] = step; step.index = #S.steps end
    end
end

-- Replaces the path with new legs and moves to the first open step
function S.SetLegs(legs)
    S.legs = legs or {}

    indexSteps()
    wipe(QuestiesBestiesDB.manual)

    lastIndex = nil

    S.Recalc(false)
end

-- Keeps the first `keep` legs, with their check-offs, and replaces the ones after them
function S.SetLegsAfter(keep, legs)
    local now = S.steps[S.CurrentIndex()]
    local all, kept = {}, 0

    for i = 1, math.min(keep, #S.legs) do all[i] = S.legs[i]; kept = kept + #all[i].steps end
    for _, leg in ipairs(legs) do all[#all + 1] = leg end

    S.legs = all
    S.lastJump = nil

    indexSteps()

    for i in pairs(QuestiesBestiesDB.manual) do if i > kept then QuestiesBestiesDB.manual[i] = nil end end

    local step = S.steps[S.CurrentIndex()]

    -- the arrow only moves when the step you're on is another one
    if not (now and step and now.kind == step.kind and now.qid == step.qid) then lastIndex = nil end

    S.Recalc(false)
end

-- A quest's objectives with their text and whether each is finished
function S.ObjectiveList(qid, logIndex)
    local objs

    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, o = pcall(C_QuestLog.GetQuestObjectives, qid); if ok and type(o) == "table" then objs = o end
    end

    if not objs and logIndex and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
        objs = {}

        for i = 1, (GetNumQuestLeaderBoards(logIndex) or 0) do
            local t, _, fin = GetQuestLogLeaderBoard(i, logIndex); objs[i] = { text = t, finished = fin }
        end
    end

    return objs or {}
end

local function inLog(qid) return S.log[qid] ~= nil end
local function logComplete(qid) local quest = S.log[qid]; return quest and quest.complete end

-- Is this step already done (quest picked up, objectives finished, turned in)?
function S.StepSatisfied(step)
    if S.IsFlaggedDone(step.qid) then return true end
    if step.kind == "pickup" then return inLog(step.qid)
    elseif step.kind == "do" then return logComplete(step.qid) end

    return false
end

-- The first step that isn't done yet
function S.CurrentIndex()
    for i, step in ipairs(S.steps) do
        if not QuestiesBestiesDB.manual[i] and not S.StepSatisfied(step) then return i end
    end

    return #S.steps + 1
end

-- Waypoints
local wpUID

-- Removes our TomTom arrow
function S.ClearWaypoint()
    if S.testMode then return end
    if wpUID and TomTom and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, wpUID) end

    wpUID = nil
end

-- Points the TomTom arrow at a step
function S.SetWaypoint(step)
    if S.testMode then return end   -- screenshot mode: TomTom keeps your real arrow

    S.ClearWaypoint()

    if not (step and step.x and step.y and step.map) then return end

    local title = S.StepLabel(step)

    -- pick up and turn in: the giver first, then (once it's in your log) the turn-in NPC
    if step.kind == "deliver" and step.tmap and inLog(step.qid) then step = { map = step.tmap, x = step.tx, y = step.ty } end

    -- something to do: the first objective that isn't finished
    local goal = step.kind == "do" and S.QuestGoal and S.QuestGoal(step.qid, step.map)

    if goal and goal.map and goal.x then step = goal end

    if TomTom and TomTom.AddWaypoint then
        local ok, uid = pcall(TomTom.AddWaypoint, TomTom, step.map, step.x / 100, step.y / 100,
            { title = title, persistent = false, minimap = true, world = true, crazy = true, from = "QuestiesBesties" })
        if ok and uid then wpUID = uid; return end
    end

    if C_Map and C_Map.SetUserWaypoint and UiMapPoint then
        local ok, pt = pcall(UiMapPoint.CreateFromCoordinates, step.map, step.x / 100, step.y / 100)

        if ok and pt then
            pcall(C_Map.SetUserWaypoint, pt)

            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
        end
    end
end

-- Takes the path away, and its arrow
function S.StopFollowing()
    S.CatchupClear(); S.SetLegs({}); S.ClearWaypoint()
end

S.KIND_LABEL = { turnin = "Turn in", pickup = "Pick up", deliver = "Pick up and turn in", ["do"] = "Do", none = "Path", done = "Done" }

-- The step's text for chat and the Path card
function S.StepLabel(step)
    if not step then return "all caught up" end

    return (S.KIND_LABEL[step.kind] or step.kind) .. " " .. (step.quest or "") .. (step.npc and (" (" .. step.npc .. ")") or "")
end

local lastPhase = 0

-- How far a step is that has more than one place: is the quest you deliver in your log, how many objectives are finished?
local function phaseOf(step)
    if step and step.kind == "deliver" then return inLog(step.qid) and 1 or 0 end
    if not (step and step.kind == "do" and inLog(step.qid)) then return 0 end

    local finished = 0

    for _, objective in ipairs(S.ObjectiveList(step.qid, S.log[step.qid].index)) do if objective.finished then finished = finished + 1 end end

    return finished
end

-- Reads the quest log again and moves the path on when steps got done
function S.Recalc(announce)
    if not S.Safe("quest log", S.Refresh) then return end

    local i = S.CurrentIndex()

    -- the arrow moves within a step too: from the giver to the turn-in NPC once you have the quest, and on to the next objective
    local cur = S.steps[i]
    local phase = phaseOf(cur)

    if i == lastIndex and phase ~= lastPhase and QuestiesBestiesDB.path then S.Safe("waypoint", S.SetWaypoint, cur) end

    lastPhase = phase

    if i ~= lastIndex then
        local step = S.steps[i]

        if QuestiesBestiesDB.path then S.Safe("waypoint", S.SetWaypoint, step) end
        if S.CatchupMoved then S.Safe("catch-up", S.CatchupMoved, step) end
        if announce and lastIndex and QuestiesBestiesDB.path then
            if S.Opt("sound", true) and PlaySound then pcall(PlaySound, 3175) end
            if S.Opt("chat", true) then
                local ok, after

                if not step and S.catchupLabel and S.CatchupNext then ok, after = pcall(S.CatchupNext) end

                -- at the end of a path through every zone the check for quests that opened up says what's next
                if step then msg("Next: " .. S.StepLabel(step) .. (S.TripText and S.TripText(step) or ""))
                elseif not (S.CatchupBusy and S.CatchupBusy()) then msg(ok and after and ("Path complete. " .. after) or "You're caught up. Path complete.") end
            end
        end

        lastIndex = i
    end

    if S.TripTo then S.Safe("the trip to the next zone", S.TripTo, cur) end

    S.Safe("window", S.UI_Update)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Addons QuestiesBesties works with. Everything still runs without them; this says what each one adds.
---------------------------------------------------------------------------
S.WORKS_WITH =
{
    { key = "Questie", name = "Questie", adds = "Catch-up, quest names, status on quest givers",
        chat = "Questie isn't installed. Quests still sync, but the Catch-up tab and status on quest givers need Questie." },
    { key = "TomTom", name = "TomTom", adds = "the arrow to your next step",
        chat = "TomTom isn't installed, so the next step is marked with the game's own map pin instead of an arrow." },
    { key = "ShortestPathForever", name = "Shortest Path Forever", adds = "the way to the next zone" },
}

-- Is another add-on QuestiesBesties works with (Questie, TomTom...) installed?
function S.HasAddon(key)
    if key == "Questie" then return type(rawget(_G, "QuestieLoader")) == "table" end
    if key == "TomTom" then return type(rawget(_G, "TomTom")) == "table" end

    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded

    if type(fn) == "function" then local ok, v = pcall(fn, key); return ok and v and true or false end

    return false
end

-- One chat line per missing addon, once per account (again only if it was there and then went away).
function S.WorksWithNote()
    local told = QuestiesBestiesAccountDB and QuestiesBestiesAccountDB.told

    if type(told) ~= "table" then return end

    for _, w in ipairs(S.WORKS_WITH) do
        if S.HasAddon(w.key) then told[w.key] = nil
        elseif w.chat and not told[w.key] then told[w.key] = true; msg(w.chat) end
    end
end

-- Back to how a fresh install behaves. Partners and quest data are never touched.
function S.ResetSettings()
    QuestiesBestiesDB.opts = {}
    QuestiesBestiesDB.pos = nil
    QuestiesBestiesDB.sync, QuestiesBestiesDB.path = true, true
    QuestiesBestiesDB.hideMinimap, QuestiesBestiesDB.minimapAngle = nil, nil

    if S.UI_Rebuild then S.UI_Rebuild() end
    if QuestiesBestiesMinimapButton then QuestiesBestiesMinimapButton:Show() end
    if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end

    msg("Settings are back to their defaults. Your partners and quest data are untouched.")
end

local frame = CreateFrame("Frame")

for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
    "QUEST_REMOVED", "PLAYER_LEVEL_UP", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_INDOORS",
    "CHAT_MSG_ADDON", "CHAT_MSG_SYSTEM", "GROUP_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE", "PLAYER_LOGOUT" }) do
    frame:RegisterEvent(ev)
end

local throttle

frame:SetScript("OnEvent", function(_, ev, a1, a2, a3, a4)
    if ev == "ADDON_LOADED" then
        if a1 ~= ADDON then return end

        QuestiesBestiesDB = QuestiesBestiesDB or {}
        QuestiesBestiesDB.manual = QuestiesBestiesDB.manual or {}
        QuestiesBestiesDB.opts = QuestiesBestiesDB.opts or {}

        -- account-wide: things you only need to see once whichever character you're on (welcome, tour, hints)
        if type(QuestiesBestiesAccountDB) ~= "table" then QuestiesBestiesAccountDB = {} end

        QuestiesBestiesAccountDB.hints = QuestiesBestiesAccountDB.hints or {}
        QuestiesBestiesAccountDB.told = QuestiesBestiesAccountDB.told or {}

        if QuestiesBestiesDB.sync == nil then QuestiesBestiesDB.sync = true end
        if QuestiesBestiesDB.path == nil then QuestiesBestiesDB.path = true end
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(S.PREFIX)
        elseif RegisterAddonMessagePrefix then RegisterAddonMessagePrefix(S.PREFIX) end

        QuestiesBestiesDB.partners = QuestiesBestiesDB.partners or {}
        QuestiesBestiesDB.snaps = QuestiesBestiesDB.snaps or {}

        for n, profile in pairs(QuestiesBestiesDB.profiles or {}) do S.profiles[n] = profile end
        for name in pairs(QuestiesBestiesDB.snaps) do
            local parsed = S.ParseSnapshot(QuestiesBestiesDB.snaps[name])

            if sameName(name, UnitName("player")) or S.IsMe(name) or (parsed and S.IsMe(parsed.name)) or not S.FindPartner(name) then
                QuestiesBestiesDB.snaps[name] = nil

                if parsed and S.IsMe(parsed.name) then local _, i = S.FindPartner(name); if i then table.remove(QuestiesBestiesDB.partners, i) end end
            end
        end

        for i = #QuestiesBestiesDB.partners, 1, -1 do
            QuestiesBestiesDB.partners[i].show = nil   -- up to 1.1.0 being shown was a switch of its own

            if sameName(QuestiesBestiesDB.partners[i].name, UnitName("player")) or S.IsMe(QuestiesBestiesDB.partners[i].name) then table.remove(QuestiesBestiesDB.partners, i) end
        end

        for name, str in pairs(QuestiesBestiesDB.snaps) do
            local snap = S.ParseSnapshot(str)

            if snap then snap.source = "saved"; snap.name = name; S.snaps[name] = snap end
        end

        S.Safe("window", S.UI_Init)

        return
    end

    if ev == "CHAT_MSG_ADDON" then if not S.IsSecret(a1, a2, a3, a4) then onAddonMessage(a1, a2, a3, a4) end return end
    if ev == "CHAT_MSG_SYSTEM" then if S.SyncSystemMessage and not S.IsSecret(a1) then pcall(S.SyncSystemMessage, a1) end return end
    if ev == "PLAYER_LOGOUT" then if S.testMode then S.TestModeOff(true) end return end

    if ev == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(3, function()
            -- who is already here, noted now: alone at login there may be no roster event until a partner joins
            S.inGroupWith = S.inGroupWith or partnersInGroup()

            -- your name is certain by now (it can be missing while the addon first loads): drop yourself if listed
            for i = #S.Partners(), 1, -1 do
                local partner = S.Partners()[i]

                if S.LooksLikeMe(partner.name) then
                    S.LearnMyName(partner.name)

                    S.snaps[partner.name] = nil; if QuestiesBestiesDB.snaps then QuestiesBestiesDB.snaps[partner.name] = nil end; table.remove(S.Partners(), i)

                    msg("Took yourself off the Sync list (" .. partner.name .. ").")
                end
            end

            S.Recalc(false); S.RequestPartner(); S.ScheduleBroadcast(); S.InvitesAfterLoading()

            if S.CatchupRestore then S.Safe("catch-up", S.CatchupRestore) end
        end)

        C_Timer.After(6, function() S.AutoSyncAll("logged in") end)

        if not S.loggedIn then
            S.loggedIn = true

            C_Timer.After(8, function() S.Safe("works with", S.WorksWithNote) end)
            C_Timer.After(5, function() S.Safe("welcome", S.GuideLogin) end)
        end

        S.LoginHello()

        return
    end

    if ev == "GROUP_ROSTER_UPDATE" then
        S.ScheduleBroadcast()
        S.GroupHello()

        -- a partner joined (or we joined them): sync, and offer quest sharing
        -- a roster event right after login just records who is already here (a /reload mid-group isn't a join)
        local before, now = S.inGroupWith, partnersInGroup()

        S.inGroupWith = now

        for name in pairs(now) do
            if before and not before[name] then
                S.AutoSync(name, "joined the group")

                if S.OnPartnerJoined then S.Safe("group hints", S.OnPartnerJoined, name) end
            end
        end

        if S.UI_ShareRefresh then S.UI_ShareRefresh() end

        return
    end

    if ev == "FRIENDLIST_UPDATE" or ev == "GUILD_ROSTER_UPDATE" then
        for _, partner in ipairs(S.Partners()) do
            if partner.on then
                -- The friends list and guild roster come back empty for a moment now and then. Treating every
                -- blip as "went offline, came back" used to throw away what we knew they hold and send the whole
                -- log again. Now: what they hold is kept (their own request sorts out anything they missed), and
                -- they only count as having come online after three minutes of looking offline.
                -- Only a list that actually shows them offline counts (not finding them at all is "can't tell"),
                -- and never while we've heard from them in the last 10 minutes.
                local online, src = S.PartnerStatus(partner.name)
                local lh = S.LastHeard(partner.name)

                if not online and (src == nil or (lh and lh < 600)) then
                    -- can't tell, or they were talking to us a moment ago: leave things as they are
                elseif online then
                    S.offSince[partner.name] = nil

                    if not pinged[partner.name] then pinged[partner.name] = true; S.RequestPartner(partner.name); S.ScheduleBroadcast(); S.AutoSync(partner.name, "came online"); S.PartnerLoginNote(partner.name) end
                else
                    S.offSince[partner.name] = S.offSince[partner.name] or GetTime()

                    if GetTime() - S.offSince[partner.name] > 180 then pinged[partner.name] = nil end
                end
            end
        end

        return
    end

    -- the Catch-up tab opens the stop for the zone you walk into (not while a flight path carries you through them)
    if ev == "ZONE_CHANGED_NEW_AREA" and S.UI_ZoneChanged and not (UnitOnTaxi and UnitOnTaxi("player")) then
        C_Timer.After(1, function() S.Safe("catch-up zone", S.UI_ZoneChanged) end)
    end

    if ev == "PLAYER_LEAVING_WORLD" then return end
    if throttle then return end

    throttle = true

    C_Timer.After(0.5, function() throttle = nil; S.Recalc(true); S.ScheduleBroadcast() end)
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_QUESTIESBESTIES1 = "/qb"
SLASH_QUESTIESBESTIES2 = "/besties"
SLASH_QUESTIESBESTIES3 = "/questiesbesties"

---------------------------------------------------------------------------
-- Screenshot mode (/qb testmode, hidden): made-up partners, quests and a "You" row for README
-- screenshots. Display only. The real saved data is swapped out for a throwaway copy, nothing is sent,
-- incoming messages are ignored. /qb testmode again, /reload or logout
-- puts the real data back before the game saves.
---------------------------------------------------------------------------
local function deepCopy(t, seen)
    if type(t) ~= "table" then return t end

    seen = seen or {}

    if seen[t] then return seen[t] end

    local c = {}; seen[t] = c

    for k, v in pairs(t) do c[deepCopy(k, seen)] = deepCopy(v, seen) end

    return c
end

local FAKE_ME = { name = "Kaelith", char = "Kaelith Emberfall", level = 43, race = "Troll", color = "teal" }
local FAKE =
{
    { name = "Brannoc Ashvale", nick = "Bran", level = 44, class = "WARRIOR", race = "Orc", color = "red", ver = "now", online = true, ago = 60, fav = 1,
        log = { { 196, "c", "Raptor Mastery", "Lashtail Raptor: 10/10" }, { 189, "i", "Bloodscalp Ears", "Bloodscalp Ear: 9/15" } },
        done = { 185, 186, 187, 190, 191, 192, 194, 195, 568, 569, 572, 581, 582, 583, 584, 585, 586, 587, 596 } },
    { name = "Mirelle Duskwhisper", level = 42, class = "MAGE", race = "Scourge", color = "purple", ver = "now", online = true, ago = 240,
        log = { { 191, "i", "Panther Mastery", "Panther: 4/10" } }, done = { 185, 186, 190, 194, 583, 568, 569 } },
    { name = "Tovak Stoneroot", nick = "Tovak", level = 40, class = "SHAMAN", race = "Tauren", color = "green", ver = "now", online = false, ago = 3 * 3600, fav = 2,
        log = { { 185, "i", "Tiger Mastery", "Young Stranglethorn Tiger: 6/10" } }, done = { 190, 191 } },
    { name = "Zil'ana Frostcall", level = 45, class = "PRIEST", race = "Troll", color = "blue", ver = "now", online = nil, ago = 26 * 3600,
        log = {}, done = { 185, 186, 187, 188, 190, 191, 192, 193, 194, 195, 196, 197, 568, 569, 572, 581, 582, 583, 584, 585, 586, 587, 596, 629 } },
}

-- Stranglethorn quests (Horde side and shared). Ones the client's Questie doesn't know are skipped.
local STV = { 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 568, 569, 572, 581, 582, 583, 584, 585, 586, 587, 596, 629 }
local FAKE_MYDONE = { 185, 190, 194, 583 }   -- "your" finished quests while it's on, so Catch-up has plenty to show

local real = nil

-- Test mode: a made-up partner's quest log in the same shape as a real one
local function fakeSnap(f, now)
    local entries = {}

    for _, quest in ipairs(f.log) do entries[#entries + 1] = quest[1] .. "." .. quest[2] .. "." .. quest[3] .. "." .. (quest[4] or "") end

    local str = table.concat({ "QBQ1", f.name, "", f.level, table.concat(entries, ";"), table.concat(f.done, ","), now - f.ago, "=", 1, "", "o" }, "^")
    local snap = S.ParseSnapshot(str)

    snap.source = "live"; snap.at = now - f.ago; snap.name = f.name

    return snap
end

-- Test mode on: swaps every saved table for a copy filled with made-up data
function S.TestModeOn()
    if S.testMode then return end

    local now = time()

    real = { db = QuestiesBestiesDB, snaps = S.snaps, profiles = S.profiles, addonVers = S.addonVers, sync = S.sync,
             PartnerStatus = S.PartnerStatus, MyName = S.MyName, IsFlaggedDone = S.IsFlaggedDone, ReadCompleted = S.ReadCompleted, ReadLog = S.ReadLog, pending = S.pending, QuestPartnerStatus = S.QuestPartnerStatus,
             legs = S.legs, catchupLabel = S.catchupLabel, manual = deepCopy(QuestiesBestiesDB.manual or {}) }
    local db = deepCopy(QuestiesBestiesDB)

    db.partners, db.snaps, db.profiles, db.nicknames, db.favs = {}, {}, {}, {}, {}
    db.path, db.manual, db.catchup = nil, {}, nil
    db.offline = {}
    db.profile = { name = FAKE_ME.name, race = FAKE_ME.race, color = FAKE_ME.color }
    db.myFullName = FAKE_ME.char
    QuestiesBestiesDB = db

    local snaps, profiles, vers = {}, {}, {}
    local favs = {}

    -- Catch-up: Bran has done every Stranglethorn quest Questie knows, plus a few in other zones
    local picks = S.TestQuestPicks and S.TestQuestPicks({ [33] = true, [400] = false, [405] = false, [45] = false, [15] = false,
                                                          [3] = false, [8] = false, [267] = false, [406] = false }, 6, 44) or {}
    for i, f0 in ipairs(FAKE) do
        local fake = f0

        if i == 1 then
            fake = {}

            for k, v in pairs(f0) do fake[k] = v end

            local done, seen = {}, {}

            for _, doneQid in ipairs(f0.done) do done[#done + 1] = doneQid; seen[doneQid] = true end
            for _, list in pairs(picks) do for _, q in ipairs(list) do if not seen[q] then done[#done + 1] = q; seen[q] = true end end end

            fake.done = done
        end

        local guid = ("Player-6800-%08X"):format(0x5E570000 + i)

        db.partners[#db.partners + 1] = { name = fake.name, on = true, show = true, guid = guid, lvl = fake.level, class = fake.class, race = fake.race,
                                          ver = fake.ver == "now" and tostring(S.ADDON_VER) or fake.ver }
        if fake.name ~= "Tovak Stoneroot" then db.offline[fake.name] = { base = { seq = 1, entries = {}, done = {}, at = now - 3600 } } end   -- synced before
        if fake.nick then db.nicknames[fake.name] = fake.nick end
        if fake.fav then favs[fake.fav] = guid end

        snaps[fake.name] = fakeSnap(fake, now)
        profiles[fake.name] = { name = fake.name:match("^(%S+)"), race = fake.race, color = fake.color }
        vers[fake.name] = fake.ver == "now" and tostring(S.ADDON_VER) or fake.ver
    end

    for i = 1, #FAKE do if favs[i] then db.favs[#db.favs + 1] = favs[i] end end

    S.snaps, S.profiles, S.addonVers = snaps, profiles, vers
    S.sync = deepCopy(S.sync or {})
    S.sync.snapsIn, S.sync.snapsOut, S.sync.deltasIn = 3, 2, 7
    S.sync.lastEvent = { text = "Auto sync with Bran: 3 changes", at = now - 120 }   -- a clean "Last" line, not your real one
    S.sync.prog = nil

    -- Made-up objective lines for a partner: your own objective names when the quest is in your log, with
    -- counts worked out from the quest id and the partner, so the hover is steady and varied
    local function fakeObjectives(qid, seed)
        local quest = S.log and S.log[qid]
        local own = quest and S.ObjectiveList and S.ObjectiveList(qid, quest.index) or {}
        local objs = {}

        for i, objective in ipairs(own) do
            local text = tostring(objective.text or "")
            local _, total = text:match("(%d+)%s*/%s*(%d+)")
            local name = text:gsub("%s*%(Complete%)", ""):gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub(":?%s*%d+%s*/%s*%d+%s*$", "")

            total = tonumber(total) or 1

            if name ~= "" then objs[#objs + 1] = ((seed * 3 + i * 7) % (total + 1)) .. "/" .. total .. " " .. name end
        end

        if #objs == 0 then
            local total = ({ 8, 10, 12, 15 })[seed % 4 + 1]

            objs[1] = ((seed * 3) % total) .. "/" .. total .. " Creatures slain"
        end

        return objs
    end

    -- Quest log and map/mob tooltips: a made-up mix for every quest, the same each time you hover it
    S.QuestPartnerStatus = function(qid)
        local list = {}
        local n = tonumber(qid) or 0

        for i, f in ipairs(FAKE) do
            local h = (n * 7919 + i * 104729 + math.floor(n / 7) * 31) % 100
            local st, extra = "none", nil

            local objs

            if h < 35 then st = "done" elseif h < 50 then st = "ready"
            elseif h < 78 then
                st = "log"
                objs = fakeObjectives(n, h)

                if S.Opt("statusProgress", true) and S.QuestProgress then extra = S.QuestProgress({ objs = objs }) end
            end

            list[#list + 1] = { name = S.PartnerLabel and S.PartnerLabel(f.name) or f.name, state = st, extra = extra, objs = objs }
        end

        return list
    end

    S.pending = {}

    local byName = {}

    for _, f in ipairs(FAKE) do byName[f.name] = f end

    -- Test mode: made-up partners are online or not as the cast says
    S.PartnerStatus = function(name)
        local f = byName[name]

        if not f then return false, nil end
        if f.online == nil then return false, nil end

        return f.online, "friend"
    end

    S.MyName = function() return FAKE_ME.char end

    local mydone = {}

    for _, q in ipairs(FAKE_MYDONE) do mydone[q] = true end

    S.IsFlaggedDone = function(qid) return qid ~= nil and mydone[qid] == true end
    S.ReadCompleted = function() local t = {}; for qid in pairs(mydone) do t[qid] = true end; return t end

    -- titles from your real log stay known (only in the copy), so tooltips on those quests still get status lines
    db.names = db.names or {}

    local okLog, realLog = pcall(real.ReadLog)

    for qid, quest in pairs(okLog and type(realLog) == "table" and realLog or {}) do if quest.title then db.names[qid] = db.names[qid] or quest.title end end

    -- your quest log while it's on: one ready to turn in, one still going
    S.ReadLog = function() return { [186] = { title = "Tiger Mastery", complete = true, index = 1 }, [189] = { title = "Bloodscalp Ears", complete = false, index = 2 } } end
    S.testMode = { level = FAKE_ME.level }

    S.Refresh()

    -- a path in Stranglethorn on the Path tab, to catch up to Bran
    S.StopFollowing()

    if S.HasQuestie and S.HasQuestie() then S.Safe("test mode path", S.CatchupStart, "Brannoc Ashvale", 33, true) end

    msg("|cfff3c56bTest mode on: nothing is saved or sent.|r /qb testmode again or /reload to leave it.")

    if S.UI_TestTag then S.UI_TestTag() end
    if S.UI_Update then S.UI_Update() end
end

-- quiet = at logout (no chat line, no redraw)
function S.TestModeOff(quiet)
    if not S.testMode or not real then S.testMode = nil return end

    QuestiesBestiesDB = real.db
    S.snaps, S.profiles, S.addonVers, S.sync = real.snaps, real.profiles, real.addonVers, real.sync
    S.PartnerStatus, S.MyName = real.PartnerStatus, real.MyName
    S.pending = real.pending or {}
    S.QuestPartnerStatus = real.QuestPartnerStatus
    S.IsFlaggedDone, S.ReadCompleted, S.ReadLog = real.IsFlaggedDone, real.ReadCompleted, real.ReadLog

    local r = real

    S.testMode, real = nil, nil

    -- your real path and check-offs back as they were
    S.Refresh()

    S.catchupLabel = r.catchupLabel

    S.Safe("test mode off", S.SetLegs, r.legs or {})

    QuestiesBestiesDB.manual = QuestiesBestiesDB.manual or {}

    for k, v in pairs(r.manual) do QuestiesBestiesDB.manual[k] = v end

    S.Recalc(false)

    if quiet then return end

    msg("Test mode off: your real data is back.")

    if S.UI_TestTag then S.UI_TestTag() end
    if S.UI_Update then S.UI_Update() end
end

function S.TestModeToggle() if S.testMode then S.TestModeOff() else S.TestModeOn() end end
function S.MyLevel() return (S.testMode and S.testMode.level) or UnitLevel("player") end

-- The /qb commands (also /besties and /questiesbesties)
SlashCmdList.QUESTIESBESTIES = function(input)
    local cmd, rest = (input or ""):match("^(%S*)%s*(.-)$")

    cmd = cmd:lower()

    if cmd == "" or cmd == "show" then S.UI_Toggle(true)
    elseif cmd == "hide" then S.UI_Toggle(false)
    elseif cmd == "export" then S.UI_ShowExport()
    elseif cmd == "import" then S.UI_ShowImport()
    elseif cmd == "map" then S.UI_PathMap()
    elseif cmd == "add" then if S.UI_AddPartner then S.UI_AddPartner() end
    elseif cmd == "invite" then if rest ~= "" then S.AddAndInvite(rest) else msg("Use /qb invite Name") end
    elseif cmd == "partner" or cmd == "partners" then
        local sub, who = rest:match("^(%a+)%s+(.+)$")

        if rest == "clear" or rest == "none" then for i = #S.Partners(), 1, -1 do S.RemovePartner(S.Partners()[i].name, true) end; msg("All partners removed.")
        elseif sub == "remove" or sub == "del" then S.RemovePartner(who, true); msg("Removed " .. who .. "."); S.UI_Update()
        elseif sub == "off" or sub == "on" then S.AddPartner(who, sub == "on"); S.SwitchPartner(who, sub == "on"); msg(who .. ": switched " .. sub .. ".")
        elseif rest ~= "" then
            if S.AddPartner(rest, true) then
                msg("Added partner " .. rest .. ". Your quests sync quietly whenever you're both online (add them as a friend so it can tell).")

                if S.PartnerOnline(rest) then S.RequestPartner(rest) end
            end

            S.UI_Update()
        else
            local list = {}

            for _, partner in ipairs(S.Partners()) do list[#list + 1] = partner.name .. (partner.on and "" or " (off)") .. (S.PartnerOnline(partner.name) and " online" or " offline") end

            msg("Partners: " .. (#list > 0 and table.concat(list, ", ") or "none") .. ".  /qb partner Name | remove Name | on/off Name | clear")
        end
    elseif cmd == "since" then
        local who, n = rest:match("^(%S+)%s+(%S+)$")

        if who then
            local seq = tonumber(n) or (QuestiesBestiesDB.recvLabels and QuestiesBestiesDB.recvLabels[who] and QuestiesBestiesDB.recvLabels[who][n])

            if not seq then msg("I don't have a sync from " .. who .. " labelled " .. n .. ". Their labels I know: " .. (function() local l = {} for k in pairs((QuestiesBestiesDB.recvLabels or {})[who] or {}) do l[#l + 1] = k end table.sort(l) return #l > 0 and table.concat(l, ", ") or "none" end)()) return end

            send("SINCE\t" .. S.VERSION .. "\t" .. seq, { chan = "WHISPER", target = who, key = "W:" .. who }); msg("Asked " .. who .. " for everything after " .. n .. ".")
        elseif rest ~= "" then S.RequestPartner(rest); msg("Asked " .. rest .. " for whatever I'm missing.")
        else msg("Use /qb since Name [number]") end
    elseif cmd == "trace" then
        msg("Last sync messages (newest first):")

        for i = 1, math.min(15, #(S.sync.trace or {})) do msg("  " .. S.sync.trace[i]) end

        local vs = {}

        for n, v in pairs(S.sync.vers or {}) do vs[#vs + 1] = n .. "=" .. v end

        msg("Known versions: " .. (#vs > 0 and table.concat(vs, ", ") or "none") .. "  (mine " .. S.VERSION .. ")")
    elseif cmd == "journal" then
        local who = rest ~= "" and rest or (S.Partners()[1] or {}).name or "nobody"
        local j = S.Journal("W:" .. who)

        msg("Sync journal for " .. who .. ": " .. #j .. " entries")

        for i = math.max(1, #j - 9), #j do local e = j[i]; msg(string.format("  %s  %s  %s%s", e.label or ("#" .. e.seq), e.kind, e.acked and "confirmed" or "unconfirmed", e.by and (" by " .. e.by) or "")) end
    elseif cmd == "sync" then QuestiesBestiesDB.sync = not QuestiesBestiesDB.sync; msg("Live sync " .. (QuestiesBestiesDB.sync and "on" or "off")); if QuestiesBestiesDB.sync then S.Broadcast(true) end
    elseif cmd == "path" then
        if rest == "clear" then S.StopFollowing(); msg("Path cleared.")
        else QuestiesBestiesDB.path = not QuestiesBestiesDB.path; msg("Guided arrow " .. (QuestiesBestiesDB.path and "on" or "off")); S.Recalc(false); if not QuestiesBestiesDB.path then S.ClearWaypoint() end end
    elseif cmd == "done" then QuestiesBestiesDB.manual[S.CurrentIndex()] = true; S.Recalc(false)
    elseif cmd == "undo" then
        if S.lastJump and #S.lastJump > 0 then
            for _, k in ipairs(S.lastJump) do QuestiesBestiesDB.manual[k] = nil end

            S.lastJump = nil; msg("Jump undone.")
        else
            local last; for i in pairs(QuestiesBestiesDB.manual) do if not last or i > last then last = i end end

            if last then QuestiesBestiesDB.manual[last] = nil end
        end

        S.Recalc(false)
    elseif cmd == "reset" then wipe(QuestiesBestiesDB.manual); S.Recalc(false); msg("Manual check-offs cleared.")
    elseif cmd == "send" then S.Broadcast(true, true); msg("Full quest snapshot sent.")
    elseif cmd == "scale" then
        local v = tonumber(rest)

        if v and v >= 0.5 and v <= 2 then S.UI_SetScale(v); msg("Scale " .. v) else msg("Usage: /qb scale 0.5 to 2") end
    elseif cmd == "lock" then QuestiesBestiesDB.opts.lock = not QuestiesBestiesDB.opts.lock; S.UI_ApplyOptions(); msg("Window " .. (QuestiesBestiesDB.opts.lock and "locked" or "unlocked"))
    elseif cmd == "options" or cmd == "opt" then S.UI_Options()
    elseif cmd == "help" or cmd == "?" then if S.UI_Help then S.UI_Help() end
    elseif cmd == "tour" then if S.TourStart then S.TourStart() end
    elseif cmd == "welcome" then if S.UI_Welcome then S.UI_Welcome() end
    elseif cmd == "offline" then if rest ~= "" and S.FindPartner(rest) then S.UI_Offline(rest) elseif S.UI_Offline then S.UI_Offline(nil) end
    elseif cmd == "testmode" then S.TestModeToggle()
    elseif cmd == "minimap" then
        QuestiesBestiesDB.hideMinimap = not QuestiesBestiesDB.hideMinimap

        if QuestiesBestiesMinimapButton then if QuestiesBestiesDB.hideMinimap then QuestiesBestiesMinimapButton:Hide() else QuestiesBestiesMinimapButton:Show() end end

        S.UI_Update()
    else
        msg("Commands: /qb | help | tour | export | import | map | add | partner Name | invite Name | offline Name | sync | path | path clear | done | undo | reset | send | scale | lock | options | minimap")
    end
end
