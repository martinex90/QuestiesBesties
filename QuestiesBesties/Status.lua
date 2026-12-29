-- QuestiesBesties: partner quest status
-- 1) Tooltips: under each quest title Questie adds to a mob/object/item tooltip (and its map pins),
--    one line per status: "Done: Brannoc, Tovak" / "In log: Grukk 3/8". Nothing if no partner started it.
-- 2) Quest log and the NPC quest window: under the quest title, the chips of the Catch-up tab for you and each partner.
local ADDON, S = ...

local C_DONE, C_READY, C_LOG, C_NONE, C_NAME = "|cff7ee2a2", "|cffb5f0cf", "|cfff3c56b", "|cff8a93a8", "|cffd6dbe8"

local MARK = "|cff7ee2a3"
local SPACER = "Interface\\Minimap\\UI-bonusobjectiveblob-inside.blp"   -- Questie's blank indent texture   -- unique tag so a tooltip line is never decorated twice

local function short(n) return n and (n:match("^([^%-]+)") or n) or "?" end

-- Your nickname for them, else the name they chose, else their character's first name.
local function display(name)
    if S.PartnerLabel then return S.PartnerLabel(name) end

    local n = short(name)

    return n:match("^(%S+)") or n
end

-- Is this person in your group?
local function inMyGroup(name)
    local n = short(name)

    return (UnitInParty and UnitInParty(n)) or (UnitInRaid and UnitInRaid(n)) and true or false
end

-- People in the Sync list with the eye on whose quest log we have (never yourself), sorted by name.
local function knownSnaps()
    local out = {}
    local groupOnly = S.Opt("statusGroupOnly", false)
    local me = UnitName("player")

    for _, partner in ipairs(S.Partners and S.Partners() or {}) do
        local snap = S.snaps and S.snaps[partner.name]

        if type(snap) == "table" and type(snap.log) == "table" and partner.name ~= me and not (S.IsMe and S.IsMe(partner.name)) and partner.show ~= false and (not groupOnly or inMyGroup(partner.name)) then
            out[#out + 1] = { name = partner.name, sn = snap }
        end
    end

    table.sort(out, function(a, b) return a.name < b.name end)

    return out
end

-- "3/8" progress for a partner's quest, from its objectives
local function progress(quest)
    local done, total, a1, b1 = 0, 0, nil, nil

    for _, objective in ipairs(quest.objs or {}) do
        local a, b = tostring(objective):match("(%d+)%s*/%s*(%d+)")

        if a then
            a, b = tonumber(a), tonumber(b)
            total = total + 1

            if a >= b then done = done + 1 end

            a1, b1 = a1 or a, b1 or b
        end
    end

    if total == 1 then return a1 .. "/" .. b1 end
    if total > 1 then return done .. " of " .. total .. " done" end

    return nil
end

S.QuestProgress = progress

-- state: done (turned in), ready (complete, not turned in), log (working on it), none (not started)
function S.QuestPartnerStatus(qid)
    local list = {}

    for _, p in ipairs(knownSnaps()) do
        local snap, st, extra = p.sn, "none", nil

        if snap.completed and snap.completed[qid] then st = "done"
        elseif snap.log[qid] then
            if snap.log[qid].complete then st = "ready" else st = "log"; if S.Opt("statusProgress", true) then extra = progress(snap.log[qid]) end end
        end

        local objs = (st == "log" or st == "ready") and snap.log[qid].objs or nil

        list[#list + 1] = { who = p.name, name = display(p.name), state = st, extra = extra, objs = objs }
    end

    return list
end

---------------------------------------------------------------------------
-- Quest title lookup (tooltip lines carry titles, not ids)
---------------------------------------------------------------------------
local function norm(s)
    s = tostring(s or ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")   -- icons and Questie's spacer textures
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("^%s+", "")
    s = s:gsub("^%s*%[[^%]]*%]%s*", "")        -- Questie's "[37] " level prefix
    s = s:gsub("%s*%([^%)]*%)%s*$", "")         -- trailing "(Complete)" and similar
    s = s:gsub("[|;,~%^:]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")

    return s:lower()
end

-- Partners send only IDs for quests they finished. Look up names for any
-- we don't know (Questie DB first, then the game), a batch at a time, once each.
local tried = {}

-- Names for quests partners finished, a few at a time so tooltips stay fast
local function resolvePartnerNames(budget)
    local saved = QuestiesBestiesDB and QuestiesBestiesDB.names or {}

    for _, snap in pairs(S.snaps or {}) do
        if type(snap) == "table" then
            for _, set in ipairs({ snap.completed or {}, snap.log or {} }) do
                for qid in pairs(set) do
                    if not tried[qid] then
                        tried[qid] = true

                        if not S.names[qid] and not saved[qid] then
                            local n = S.QuestName(qid)

                            if n and not n:find("^Quest #") then S.LearnName(qid, n) end

                            budget = budget - 1

                            if budget <= 0 then return false end
                        end
                    end
                end
            end
        end
    end

    return true
end

S.ResolvePartnerNames = resolvePartnerNames

local index, indexAt = {}, -100

-- Which quest a line of tooltip text is (by its title)
local function lookup(text)
    local now = GetTime()

    if now - indexAt > 3 then
        index, indexAt = {}, now

        resolvePartnerNames(400)

        for qid, title in pairs(QuestiesBestiesDB and QuestiesBestiesDB.names or {}) do index[norm(title)] = qid end
        for qid, title in pairs(S.names or {}) do index[norm(title)] = qid end
        for qid, quest in pairs(S.log or {}) do if quest.title then index[norm(quest.title)] = qid end end
        for _, snap in pairs(S.snaps or {}) do
            if type(snap) == "table" and snap.log then for qid, quest in pairs(snap.log) do if quest.title and quest.title ~= "" then index[norm(quest.title)] = index[norm(quest.title)] or qid end end end
        end
    end

    local k = norm(text)

    if k == "" then return nil end

    return index[k]
end

---------------------------------------------------------------------------
-- Status lines for tooltips: one per state
---------------------------------------------------------------------------
local ORDER = { "done", "ready", "log" }
local LABEL = { done = "Done", ready = "Ready", log = "In log" }
local COLOR = { done = C_DONE, ready = C_READY, log = C_LOG, none = C_NONE }

-- The lines for a list from S.QuestPartnerStatus; compact drops the labels
local function lines(list, compact)
    local g = { done = {}, ready = {}, log = {} }

    for _, s in ipairs(list) do
        local grp = g[s.state]

        if grp then grp[#grp + 1] = s.name .. ((s.state == "log" and s.extra) and (" " .. s.extra) or "") end
    end

    local out = {}

    for _, st in ipairs(ORDER) do
        if #g[st] > 0 then
            -- colour-blind mode always keeps the label: "names only" tells the states apart by colour alone
            out[#out + 1] = COLOR[st] .. ((compact and not S.ColorBlind()) and "" or (LABEL[st] .. ": ")) .. table.concat(g[st], ", ") .. "|r"
        end
    end

    return out
end

local function tipLines(qid) return lines(S.QuestPartnerStatus(qid), S.Opt("tipStyle", "labels") == "compact") end

-- Sample lines for the Options page, using the current settings.
function S.StatusPreview()
    local p = S.Opt("statusProgress", true)
    local l = lines({ { name = "Bran", state = "done" }, { name = "Tovak", state = "done" },
                      { name = "Grukk", state = "log", extra = p and "3/8" or nil }, { name = "Zal", state = "ready" } },
                    S.Opt("tipStyle", "labels") == "compact")
    return table.concat(l, "\n")
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local busy = false

-- What is this tooltip about?  npc (friendly unit: quest givers and turn-ins), mob (attackable unit),
-- player, map (a pin on the world map or minimap), other (objects, items, anything else).
local function tooltipKind(tt)
    local ok, _, unit = pcall(tt.GetUnit, tt)

    if ok and type(unit) == "string" and not (issecretvalue and issecretvalue(unit)) then
        local okP, isPlayer = pcall(UnitIsPlayer, unit); if okP and isPlayer then return "player", unit end
        local okA, hostile = pcall(UnitCanAttack, "player", unit)

        if okA and hostile then return "mob", unit end

        return "npc", unit
    end

    local okO, f = pcall(tt.GetOwner, tt)
    local hops = 0

    while okO and type(f) == "table" and hops < 15 do
        if f == WorldMapFrame then return "map" end
        if f == Minimap then return "map" end

        local okG, parent = pcall(f.GetParent, f)

        if not okG then break end

        f = parent; hops = hops + 1
    end

    return "other"
end

-- Quests a friendly NPC starts or ends (Questie's database), from the unit's GUID.
local function npcQuests(unit)
    local okG, guid = pcall(UnitGUID, unit)

    if not okG or type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end

    local kind, _, _, _, _, id = strsplit("-", guid)

    if kind ~= "Creature" then return nil end

    id = tonumber(id)

    if not id or not S.QuestieNPC then return nil end

    local out, seen = {}, {}

    for _, key in ipairs({ "questStarts", "questEnds" }) do
        local list = S.QuestieNPC(id, key)

        if type(list) == "table" then
            for _, qid in ipairs(list) do if not seen[qid] then seen[qid] = true; out[#out + 1] = qid end end
        end
    end

    return out
end

-- Is this tooltip line one of Questie's progress lines under a quest title ("0/15 Beast Entrails")?
local function isProgress(text)
    local plain = text:gsub("|T.-|t", " "):gsub("|A.-|a", " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")

    if plain:match("^%s*$") then return false end

    return plain:match("^%s") ~= nil or plain:match("%d+%s*/%s*%d+") ~= nil or plain:match("^%s*%-") ~= nil
end

-- The text and font string of one tooltip line
local function textOf(name, i)
    local label = _G[name .. "TextLeft" .. i]

    if not label then return nil, nil end

    local ok, t = pcall(label.GetText, label)

    if not ok or type(t) ~= "string" or (issecretvalue and issecretvalue(t)) then return nil, label end

    return t, label
end

-- Adds partner status under each quest title in a tooltip
local function decorate(tt)
    if busy or not tt or not S.Opt("tipStatus", true) then return end
    if not next(S.snaps or {}) or not tt.IsShown or not tt:IsShown() then return end

    local name = tt.GetName and tt:GetName()

    if not name then return end

    local n = tt:NumLines() or 0

    -- already done for this showing?
    for i = 1, n do local t = textOf(name, i); if t and t:find(MARK, 1, true) then return end end

    busy = true

    local changed = false
    local kind, unit = tooltipKind(tt)
    local compact = S.Opt("tipStyle", "labels") == "compact"

    if kind == "npc" then
        -- quest givers and turn-ins: list each of their quests that a partner has started or finished
        local qs = npcQuests(unit) or {}
        local first = true

        for _, qid in ipairs(qs) do
            local ls = lines(S.QuestPartnerStatus(qid), { compact = compact })

            if #ls > 0 then
                if first then tt:AddLine(" "); first = false end

                tt:AddLine(MARK .. "|r" .. S.ACCENT_HEX .. S.QuestName(qid) .. "|r")

                for _, l in ipairs(ls) do tt:AddLine("   " .. l) end

                changed = true
            end
        end
    elseif kind == "map" or ((kind == "mob" or kind == "other") and S.Opt("tipMobs", false)) then
        -- Questie's quest lines: our status goes under the quest's progress lines, not under the title
        local i = 2

        while i <= n do
            local text, fs = textOf(name, i)
            local qid = text and lookup(text)

            if text and qid then
                local ls = lines(S.QuestPartnerStatus(qid), { compact = compact })

                -- the last progress line under this title
                local j = i

                for k = i + 1, n do
                    local t2 = textOf(name, k)

                    if not t2 or lookup(t2) or not isProgress(t2) then break end

                    j = k
                end

                if #ls > 0 then
                    -- line up with the title: reuse its leading spaces and spacer textures
                    local lead = text:match("^([%s]*)") or ""
                    local rest = text:sub(#lead + 1)

                    while true do
                        local tex = rest:match("^(|T.-|t%s*)")

                        if not tex then break end

                        rest = rest:sub(#tex + 1)

                        if tex:find(SPACER, 1, true) then lead = lead .. tex
                        else
                            local h, w = tex:match("^|T[^:|]*:(%d+):?(%d*)")

                            w = tonumber(w) or tonumber(h) or 14
                            lead = lead .. "|T" .. SPACER .. ":1:" .. w .. "|t" .. (tex:match("(%s*)$") or "")
                        end
                    end

                    local add = {}

                    for k, l in ipairs(ls) do add[k] = lead .. (k == 1 and (MARK .. "  |r") or "  ") .. l end

                    local tj, fsj = textOf(name, j)

                    if fsj and tj then fsj:SetText(tj .. "\n" .. table.concat(add, "\n")); changed = true end
                end

                i = j + 1
            else
                i = i + 1
            end
        end
    end

    if changed then pcall(tt.Show, tt) end

    busy = false
end

-- Tooltips fire constantly, in and out of combat. Whatever goes wrong in there must never leave the
-- "busy" flag stuck (that would switch the status lines off until a reload) or throw into the game's
-- own tooltip code.
local decorateRaw = decorate

-- Same, but an error can never leave the tooltip hook broken
decorate = function(tt)
    if busy then return end

    local ok, err = pcall(decorateRaw, tt)

    if not ok then busy = false; if S.Debug then S.Debug("sync", "skipped a tooltip: " .. tostring(err)) end end
end

S.DecorateTooltip = decorate

-- Hooks every tooltip that can show quests (mobs, Questie pins, items)
local function hookTooltips()
    if not GameTooltip then return end

    -- Hook Show on every game-style tooltip (mob tooltips, Questie's world map and minimap pins, items).
    local mt = getmetatable(GameTooltip)
    local proto = mt and type(mt.__index) == "table" and mt.__index

    if proto and type(proto.Show) == "function" then hooksecurefunc(proto, "Show", decorate)
    else hooksecurefunc(GameTooltip, "Show", decorate) end
    -- some clients give GameTooltip its own Show; hook that too so it can't slip past
    if rawget(GameTooltip, "Show") and proto and rawget(GameTooltip, "Show") ~= proto.Show then hooksecurefunc(GameTooltip, "Show", decorate) end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        for _, kind in ipairs({ "Unit", "Object", "Item" }) do
            local t = Enum.TooltipDataType[kind]

            if t then
                pcall(TooltipDataProcessor.AddTooltipPostCall, t, function(tt)
                    if tt ~= GameTooltip then return end

                    -- Questie may add its lines after us; look again on the next frame too.
                    C_Timer.After(0, function() decorate(GameTooltip) end)
                end)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Quest log details and the NPC quest window
---------------------------------------------------------------------------
local blocks = {}; S.QuestLogBlocks = blocks   -- the details panel moves between windows; one status block per parent, only one shown

-- The quest shown in the NPC quest window or the quest log, if any
local function selectedQuest()
    -- the NPC quest window (accept / progress / turn in) shows one quest; GetQuestID names it
    if type(QuestFrame) == "table" and QuestFrame.IsShown and QuestFrame:IsShown() and type(GetQuestID) == "function" then
        local ok, q = pcall(GetQuestID); if ok and q and q > 0 then return q end
    end

    if C_QuestLog and C_QuestLog.GetSelectedQuest then
        local ok, q = pcall(C_QuestLog.GetSelectedQuest); if ok and q and q > 0 then return q end
    end

    if GetQuestLogSelection then
        local i = GetQuestLogSelection()

        if i and i > 0 then
            if GetQuestLogTitle then local id = select(8, GetQuestLogTitle(i)); if id and id > 0 then return id end end
            if C_QuestLog and C_QuestLog.GetInfo then local info = C_QuestLog.GetInfo(i); if info and info.questID then return info.questID end end
        end
    end

    return nil
end

-- Is one objective line finished? "1/1 Hand of Dagun", "Hand of Dagun: 1/1" or "... (Complete)"
local function objectiveDone(text)
    local a, b = tostring(text):match("(%d+)%s*/%s*(%d+)")

    if a then return tonumber(a) >= tonumber(b) end

    return tostring(text):find("%(Complete%)") ~= nil
end

S.ObjectiveDone = objectiveDone

local TIP_STATE = { done = "Done", ready = "Ready to turn in", none = "Not started" }

-- Hovering the status block: every partner, with each objective line for quests they're working on
function S.QuestStatusTooltip(owner, qid)
    local list = qid and S.QuestPartnerStatus(qid) or {}

    if #list == 0 then return false end

    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Party progress", 1, .82, 0)

    for _, st in ipairs(list) do
        local color = COLOR[st.state] or C_NONE
        local right = TIP_STATE[st.state] or st.extra or "In log"

        if st.state == "none" and S.HasQuestie() then
            local can, why = S.CatchupCan(st.who, qid)

            right = can and "Can pick it up" or "Can't pick it up" .. (why and ": " .. why or "")
        end

        GameTooltip:AddDoubleLine(C_NAME .. st.name .. "|r", color .. right .. "|r")

        if st.state == "log" then
            for _, objective in ipairs(st.objs or {}) do
                local text = tostring(objective)

                if objectiveDone(text) then GameTooltip:AddLine("    " .. text, .49, .89, .64) else GameTooltip:AddLine("    " .. text, .75, .77, .82) end
            end
        end
    end

    GameTooltip:Show()

    return true
end

-- Every title a quest's details can sit under: the quest log / map panel, the NPC accept and
-- reward panels (all QuestInfoTitleHeader), and the NPC progress panel.
local function titleHeader()
    for _, n in ipairs({ "QuestInfoTitleHeader", "QuestLogQuestTitle", "QuestProgressTitleText" }) do
        local h = _G[n]

        if type(h) == "table" and h.IsVisible and h:IsVisible() then return h end
    end

    return nil
end

-- Put back anything we moved last time, so nothing stays anchored to a block that's gone.
-- Only if it is still hanging off our block: if the game re-laid the panel out since, its anchors are fresh.
local function stillOnBlock(r, block)
    local ok, n = pcall(r.GetNumPoints, r)

    if not ok or not n then return false end

    for i = 1, n do local _, rel = r:GetPoint(i); if rel == block then return true end end

    return false
end

-- Puts back the quest log pieces we moved to make room
local function restoreMoved(block)
    for _, m in ipairs(block.moved or {}) do
        if stillOnBlock(m.r, block) then
            pcall(m.r.SetPoint, m.r, m.p, m.rel, m.rp, m.x, m.y)
        end
    end

    block.moved = {}
end

-- Shows or updates the chips under a quest's title in the quest log and the NPC quest window
function S.UpdateQuestLogStatus()
    local header = titleHeader()

    if not header then
        for _, block in pairs(blocks) do restoreMoved(block); block:Hide() end

        return
    end

    local parent = header:GetParent()
    local block = blocks[parent]

    if not block then
        block = CreateFrame("Frame", nil, parent)

        block.moved = {}
        blocks[parent] = block

        -- hover for each partner's objective lines
        block:EnableMouse(true)
        block:SetScript("OnEnter", function(self) S.QuestStatusTooltip(self, self.qid) end)
        block:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    for p, other in pairs(blocks) do if p ~= parent then restoreMoved(other); other:Hide() end end

    restoreMoved(block)

    local qid = S.Opt("logStatus", true) and selectedQuest() or nil
    local list = {}

    for _, st in ipairs(qid and S.QuestPartnerStatus(qid) or {}) do if st.state ~= "none" or S.Opt("logNone", true) then list[#list + 1] = st end end

    block.qid = qid

    block:SetShown(#list > 0)

    if #list == 0 then return end

    local high, wide = S.UI_LogChips(block, list, qid, math.max(200, header:GetWidth() or 260))

    block:SetSize(wide, high)
    block:ClearAllPoints(); block:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -6)

    -- whatever sat right under the title now sits under the chips (remembered, so it can be put back)
    local function fix(row)
        if row == block or not row.GetNumPoints then return end

        for i = 1, row:GetNumPoints() do
            local p, rel, rp, x, y = row:GetPoint(i)

            if rel == header and p == "TOPLEFT" and rp == "BOTTOMLEFT" then
                block.moved[#block.moved + 1] = { r = row, p = p, rel = rel, rp = rp, x = x, y = y }

                row:SetPoint(p, block, rp, x, (y or 0) - 4)
            end
        end
    end

    for _, r in ipairs({ parent:GetRegions() }) do pcall(fix, r) end
    for _, c in ipairs({ parent:GetChildren() }) do pcall(fix, c) end
end

local function later() C_Timer.After(0, function() pcall(S.UpdateQuestLogStatus) end) end

-- Hooks the quest log and quest windows so the block follows them
local function hookQuestLog()
    for _, fn in ipairs({ "QuestInfo_Display", "QuestLog_UpdateQuestDetails", "QuestLog_Update", "SelectQuestLogEntry", "QuestMapFrame_ShowQuestDetails", "QuestFrameProgressPanel_OnShow", "QuestFrameDetailPanel_OnShow", "QuestFrameRewardPanel_OnShow" }) do
        if type(_G[fn]) == "function" then hooksecurefunc(fn, later) end
    end
end

local frame = CreateFrame("Frame")

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("QUEST_LOG_UPDATE")

for _, ev in ipairs({ "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_GREETING" }) do pcall(frame.RegisterEvent, frame, ev) end

frame:SetScript("OnEvent", function(_, ev)
    if ev == "PLAYER_LOGIN" then
        pcall(hookTooltips); pcall(hookQuestLog)
    elseif ev == "QUEST_LOG_UPDATE" then
        indexAt = -100; later()
    else
        later(); C_Timer.After(0.2, function() pcall(S.UpdateQuestLogStatus) end)
    end
end)
