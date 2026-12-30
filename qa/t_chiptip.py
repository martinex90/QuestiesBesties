# Hovering a chip: one sentence about that one character, with what they still need for the quest.
import re, sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
SETUP = '''
local names, classes = { "Brannoc Ashvale", "Tovak Stoneroot", "Mirelle Duskwhisper", "Ysolde Fenwick" }, { "HUNTER", "MAGE", "PRIEST", "WARRIOR" }
QuestiesBestiesDB.partners = {}
for i, n in ipairs(names) do QuestiesBestiesDB.partners[i] = { name = n, on = true, k1 = "a" .. i, k2 = "b" .. i, class = classes[i] } end
local function snap(name, level, log, done) S.snaps[name] = { log = log, completed = done, rank = {}, seq = 3, at = time(), level = level, source = "live", name = name } end
snap("Brannoc Ashvale", 40, { [306] = { title = "Three Things", complete = true, objs = { "Star: 1/1" } } }, { [305] = true })
snap("Tovak Stoneroot", 40, { [305] = { title = "In My Log", complete = false, objs = { "0/30 Undead Ravager slain" } }, [306] = { title = "Three Things", complete = false, objs = { "Star: 1/1", "Hand: 0/1", "Heart: 0/2" } },
    [307] = { title = "Offered", complete = false, objs = {} } }, {})
snap("Mirelle Duskwhisper", 20, {}, {})
snap("Ysolde Fenwick", 40, {}, {})
PANEL = CreateFrame("Frame", "QBTestPage", UIParent); PANEL:SetPoint("TOPLEFT", 100, -100); PANEL:SetSize(300, 300)
local h = PANEL:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); h:SetPoint("TOPLEFT", PANEL, "TOPLEFT", 10, -10); h:SetWidth(285); h:SetText("A Quest")
QuestInfoTitleHeader = h
C_QuestLog = C_QuestLog or {}; C_QuestLog.GetSelectedQuest = function() return QUEST end
C_QuestLog.GetQuestObjectives = function() return { { text = "1/30 Undead Ravager slain", finished = false }, { text = "Bring the note", finished = true } } end'''
def make(questie):
    P = sim.Player("Kaelith Emberfall", [(305, "In My Log")], [], level=38, account=ACC, questie=questie, tomtom=True)
    do = lambda code: P.L.eval("function(S) " + code + " end")(P.S)
    if questie: do('''for id, q in pairs({ [305] = { "In My Log", 30 }, [306] = { "Three Things", 30 }, [307] = { "Offered", 30 }, [308] = { "The Wreck", 30, { 307 } }, [309] = { "For Druids", 30, nil, 1024 }, [310] = { "Later", 60 } }) do
        QUESTIE_Q[id] = { name = q[1], zoneOrSort = 500, requiredLevel = q[2], questLevel = 34, preQuestSingle = q[3], requiredClasses = q[4], startedBy = { { 12 } }, finishedBy = { { 12 } } } end''')
    do(SETUP); sim.pump(3)
    return P, do
clean = lambda t: re.sub(r"\|c\x20*[0-9a-fA-F]{8}|\|r", "", str(t)).strip()
def hover(do, qid, who):
    do("QUEST = %d; S.UpdateQuestLogStatus()" % qid)
    return [clean(t) for t in do('''GameTooltip._lines = {}
        for _, b in pairs(S.QuestLogBlocks) do for _, c in ipairs(b.chips or {}) do if c:IsShown() and c.name:GetText() == "%s" then c:GetScript("OnEnter")(c) end end end
        return GameTooltip._lines''' % who).values()]

P, do = make(True)
do('''local DB = QuestieLoader:ImportModule("QuestieDB"); local base, verbose = DB.IsDoable, DB.IsDoableVerbose
    local WHY = { [308] = "Unavailable: Incomplete pre-quest", [309] = "Unavailable: Class requirement", [311] = "Unavailable: Event inactive" }
    QUESTIE_Q[311] = { name = "Feast", zoneOrSort = 500, requiredLevel = 1, questLevel = 34, startedBy = { { 12 } }, finishedBy = { { 12 } } }
    DB.IsDoable = function(id, ...) if WHY[id] then return false end return base(id, ...) end
    DB.IsDoableVerbose = function(id, ...) if WHY[id] then return WHY[id], true, 1 end return verbose(id, ...) end''')
def says(name, qid, who, *lines): got = hover(do, qid, who); check(name, got == list(lines), got)
says("turned in, with the full name", 305, "Brannoc", "Brannoc Ashvale has turned in and completed this quest.")
says("you, with only what's left to do", 305, "You", "You are on this quest and require the following objective:", "1/30 Undead Ravager slain")
says("a partner's own objective", 305, "Tovak", "Tovak Stoneroot is on this quest and requires the following objective:", "0/30 Undead Ravager slain")
says("several objectives, without the finished one", 306, "Tovak", "Tovak Stoneroot is on this quest and requires the following objectives:", "Hand: 0/1", "Heart: 0/2")
says("ready", 306, "Brannoc", "Brannoc Ashvale is on this quest and ready to turn it in.")
says("in the log without objectives", 307, "Tovak", "Tovak Stoneroot is on this quest.")
says("can pick it up", 305, "Ysolde", "Ysolde Fenwick can pick up this quest.")
says("you can too", 307, "You", "You can pick up this quest.")
says("the level", 305, "Mirelle", "Mirelle Duskwhisper requires level 30 to pick up this quest.")
says("an earlier quest", 308, "Ysolde", "Ysolde Fenwick requires the following quest before picking up this one:", "Offered")
says("never", 309, "Ysolde", "This quest isn't available to Ysolde Fenwick: Druid only.")
do('''QUESTIE_Q[312] = { name = "Moonglow Vest", zoneOrSort = 500, requiredLevel = 13, questLevel = 34, requiredSkill = { 165, 90 }, startedBy = { { 12 } }, finishedBy = { { 12 } } }
    local import = QuestieLoader.ImportModule
    QuestieLoader.ImportModule = function(self, n) if n == "QuestieProfessions" then return { GetProfessionName = function(_, id) return ({ [165] = "Leatherworking" })[id] end } end return import(self, n) end''')
says("a quest for a profession: theirs isn't synced, so what it takes", 312, "Ysolde", "Ysolde Fenwick requires Leatherworking 90 to pick up this quest.")
do('S.snaps["Ysolde Fenwick"].log[312] = { title = "Moonglow Vest", complete = false, objs = {} }')
says("unless they've got the quest", 312, "Ysolde", "Ysolde Fenwick is on this quest."); do('S.snaps["Ysolde Fenwick"].log[312] = nil')
do('local p = S.FindPartner("Ysolde Fenwick"); S.SetNickname("Ysolde Fenwick", "Yo")'); says("a nickname on the chip: the full name in the sentence", 305, "Yo", "Ysolde Fenwick can pick up this quest."); do('S.SetNickname("Ysolde Fenwick", "")')

# --- you, where the chip doesn't stand for an offer: the details window
mine = lambda qid: [clean(t) for t in do('S.UI_QuestDetails(%d); GameTooltip._lines = {}; local c = QuestiesBestiesDetails.chips[1]; c:GetScript("OnEnter")(c); return GameTooltip._lines' % qid).values()]
check("you: the level", mine(310) == ["You require level 60 to pick up this quest."], mine(310))
check("you: an earlier quest", mine(308)[0] == "You require the following quest before picking up this one:" and mine(308)[1].startswith("Offered"), mine(308))
check("you: never", mine(309) == ["This quest isn't available to you: Druid only."], mine(309))
check("you: a holiday quest", mine(311) == ["This quest isn't available to you: holiday quest, not active now."], mine(311))
do("QuestiesBestiesDetails:Hide()")

# --- the row a chip is on: lit while you're on the chip, and it still gets the click
r = do('''local row = CreateFrame("Button", nil, UIParent); local log = {}; row.LockHighlight = function() log[#log + 1] = "lit" end; row.UnlockHighlight = function() log[#log + 1] = "off" end
    row:SetScript("OnEnter", function() log[#log + 1] = "enter"; GameTooltip:SetOwner(row); GameTooltip:AddLine("the quest") end); row:SetScript("OnLeave", function() log[#log + 1] = "leave" end)
    local names = { "Brannoc Ashvale" }
    S.UI_RowChips(row, { names = names, heads = { "Brannoc" }, at = { 0, 60 }, widths = { 50, 80 }, per = 2 }, { qid = 305, state = "inlog" }, 0, 0)
    local chip = row.chips[2]; chip:GetScript("OnEnter")(chip); local tip = GameTooltip._lines; chip:GetScript("OnLeave")(chip)
    return { log = table.concat(log, " "), tip = tip, clicks = tostring(chip._clicks) }''')
check("the row is lit, and the tooltip is the chip's", r["log"] == "enter lit off leave" and [clean(t) for t in r["tip"].values()] == ["Brannoc Ashvale has turned in and completed this quest."], (r["log"], list(r["tip"].values())))
check("a click goes through the chip", r["clicks"] == "false", r["clicks"])
done = do('return S.ObjectiveDone("1/1 Hand of Dagun"), S.ObjectiveDone("The Legacy Heart: 0/1"), S.ObjectiveDone("Bring the note (Complete)")')
check("done / not done / (Complete) read right", tuple(done) == (True, False, True), done)

# --- without Questie nobody knows who can pick it up
P2, do2 = make(False)
check("without Questie: hasn't started", hover(do2, 305, "Ysolde") == ["Ysolde Fenwick hasn't started this quest."], hover(do2, 305, "Ysolde"))
check("and what you're offered you can take", hover(do2, 307, "You") == ["You can pick up this quest."], hover(do2, 307, "You"))
check("no errors", P.errors() == 0 and P2.errors() == 0 and not [c for c in P.chat() + P2.chat() if "snag" in str(c)], (P.chat(), P2.chat()))
print("ALL OK" if ok else "SOME FAILED")
