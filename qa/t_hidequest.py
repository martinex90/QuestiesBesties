# Hiding a quest from Catch-up: a right-click or a button in its details. It leaves the list, the path and the numbers, with the quests that need
# it first, and waits on a closed line at the bottom, where a click brings it back. So does picking it up.
import sim, re, catchlist
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t)).strip()
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
BRAN = "Brannoc Ashvale"
P = sim.Player("Kaelith Emberfall", [], [], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('''
local Q = QUESTIE_Q
for id in pairs(Q) do Q[id] = nil end
local function quest(id, name, more)
    local q = { name = name, zoneOrSort = 500, requiredLevel = 30, questLevel = 36, startedBy = { { 10 } }, finishedBy = { { 11 } } }
    for k, v in pairs(more or {}) do q[k] = v end
    Q[id] = q
end
quest(1, "Learning to Ride"); quest(2, "Boar Trouble"); quest(3, "Far Errand", { zoneOrSort = 600, startedBy = { { 12 } }, finishedBy = { { 12 } } })
quest(10, "Step One"); quest(12, "Step Two", { preQuestSingle = { 10 } }); quest(11, "Step Three", { preQuestSingle = { 12 } })
quest(20, "This Door"); quest(21, "That Door"); quest(22, "Past the Doors", { preQuestSingle = { 20, 21 } })
quest(30, "One of Two"); quest(31, "Two of Two"); quest(32, "Needs Both", { preQuestGroup = { 30, 31 } })
local DB = QuestieLoader:ImportModule("QuestieDB")
local function why(id)
    local q = Q[id]
    if q.requiredClasses then return "Unavailable: Class requirement" end
    for _, p in ipairs(q.preQuestGroup or {}) do if not S.IsFlaggedDone(p) then return "Unavailable: Incomplete pre-quest group" end end
    local any = not q.preQuestSingle
    for _, p in ipairs(q.preQuestSingle or {}) do any = any or S.IsFlaggedDone(p) end
    if not any then return "Unavailable: Incomplete pre-quest" end
end
DB.IsDoable = function(id) return Q[id] ~= nil and why(id) == nil end
DB.IsDoableVerbose = function(id) return why(id) or "Available", true, 1 end
LOG, MINE = {}, {}
S.ReadCompleted = function() return MINE end
QuestiesBestiesDB.partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb", class = "WARRIOR" } }
local all = {}; for id in pairs(Q) do all[id] = true end
S.snaps["%s"] = { log = {}, completed = all, rank = {}, seq = 3, at = time() - 100, level = 40, source = "live", name = "%s" }''' % (BRAN, BRAN, BRAN))
def rows(): do("S.UI_Update()"); sim.pump(2); return [(clean(r["text"]), r["fold"], r["qid"]) for r in catchlist.rows(do)]
def names(): return [r[0] for r in rows()]
def total(): return clean(do('return S.UI_Page("catchup").summary:GetText()'))
ROW = 'for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.text:GetText():find("%s", 1, true) then '
def right(text): do(ROW % text + 'r:GetScript("OnClick")(r, "RightButton") return end end'); return [str(x) for x in do('local out = {}; for _, m in ipairs(S.menus or {}) do if m:IsShown() then for _, i in ipairs(m.items or {}) do out[#out + 1] = i.text end end end return out').values()]
def left(text): do(ROW % text + 'r:GetScript("OnClick")(r, "LeftButton") return end end')
def link(text): return do(ROW % text + 'if r.link:IsShown() then local t = r.link.label:GetText(); r.link:GetScript("OnClick")(r.link, "LeftButton") return t end end end')
def hide(qid): do("S.HideQuest(%d, true)" % qid)
do('QuestiesBestiesDB.opts.size = { 760, 760 }'); do('MENU = nil; local real = S.ShowMenu; S.ShowMenu = function(items, ...) MENU = items; return real(items, ...) end')
menu = lambda: [(str(i["text"]), bool(i["disabled"])) for i in do("return MENU").values()]
def pick(text): do('for _, i in ipairs(MENU) do if i.text == "%s" then i.func() end end' % text)
catchlist.open_all(do, sim.pump)
do('S.UI_Page("catchup").unfolded = { ["hidden"] = false }; S.UI_Page("catchup").offset = 0')
before = names()
check("nothing hidden: no line about it", not any("Hidden" in n for n in before) and "Learning to Ride" in before and "12 quests" in total(), (before, total()))

# --- hide one
right("Learning to Ride"); check("a right-click has a menu", menu() == [("Learning to Ride", False), ("Hide from Catch-up", False), ("Quest details", False)], menu())
pick("Hide from Catch-up"); now = rows()
check("hidden: out of its zone, and a closed line at the bottom", "Learning to Ride" not in [r[0] for r in now] and now[-1][:2] == ("Hidden (1)", "common-button-list-plus"), now)
check("one quest less to go", "11 quests" in total(), total())
check("the first time it says where to find it", any("bottom of the Catch-up list" in str(c) for c in P.chat()), P.chat())
check("not on the map", not any(int(q) == 1 for q in do('local out = {}; for _, z in ipairs(S.CatchupZones(S.CatchupWho())) do for _, q in ipairs(z.quests) do out[#out + 1] = q end end return out').values()))
left("Hidden (1)"); check("a click opens it", names()[-2:] == ["Hidden (1)", "Learning to Ride"], names()[-3:])
check("it has its chips as always", catchlist.marks(catchlist.rows(do)[-1]) == ["!", "ok"], catchlist.rows(do)[-1])
right("Learning to Ride"); check("its menu brings it back", menu()[1] == ("Show in Catch-up again", False), menu())
check("so does the (show) behind it", link("Learning to Ride") == "(show)" and names() == before, names())

# --- what needs it goes along
hide(10); check("a chain's first quest takes the rest with it", names()[-2:] == ["Hidden (1)", "Step One"] and not any("Step" in n for n in names()[:-1]) and "9 quests" in total(), (names(), total()))
hide(20); check("one of two ways in: what's behind it stays", "Past the Doors" in str(do('local out = ""; for _, z in ipairs(S.CatchupZones(S.CatchupWho())) do for _, q in ipairs(z.quests) do out = out .. S.QuestName(q) end end return out')), names())
listed = lambda: sorted(int(q) for q in do('local out = {}; for _, z in ipairs(S.CatchupZones(S.CatchupWho())) do for _, q in ipairs(z.quests) do out[#out + 1] = q end end return out').values())
hide(21); check("both ways in: that goes too", listed() == [1, 2, 3, 30, 31, 32], listed())
hide(30); check("one of two it needs both of: gone", listed() == [1, 2, 3, 31], listed())
check("(show all) brings all of them back", link("Hidden (4)") == "(show all)" and names() == before, names())

# --- in its details
do('S.UI_QuestDetails(1)'); button = lambda: do('local b = QuestiesBestiesDetails.hide; return b:IsShown() and b:GetText() or nil')
check("the details have a Hide button", button() == "Hide", button())
do('QuestiesBestiesDetails.hide:Click()'); check("it hides it, and then brings it back", 1 not in listed() and button() == "Show", (listed(), button())); do('QuestiesBestiesDetails.hide:Click()'); check("...", 1 in listed() and button() == "Hide", listed())

# --- on the path
do('S.CatchupStart(S.CatchupWho(), S.ALL_ZONES)'); sim.pump(5); on_path = lambda: 1 in [int(x) for x in do('local out = {}; for _, s in ipairs(S.steps) do out[#out + 1] = s.qid or 0 end return out').values()]
check("setup: it's on the path", on_path())
hide(1); sim.pump(5); check("hidden: off the path", not on_path() and do('return #S.steps') > 0); do('S.StopFollowing()')

# --- it comes back by itself
P.lua('QLOG[#QLOG + 1] = { id = 1, title = "Learning to Ride" }'); do('S.Refresh()')
do("S.UI_Update()"); check("you pick it up: it's back", 1 in listed() and not do('return S.QuestHidden(1)') and button() is None, (listed(), button()))
P.lua('table.remove(QLOG)'); do('S.Refresh()'); check("and stays when you drop it", 1 in listed(), listed())
do('MINE = {}; for id in pairs(QUESTIE_Q) do if id ~= 1 then MINE[id] = true end end; S.Refresh()'); hide(1); do('S.UI_Page("catchup").unfolded = {}')
check("only hidden ones left: you're caught up, and they're still there", "caught up" in total() and names() == ["Hidden (1)"], (total(), names()))
do('MINE[1] = true; S.Refresh()'); check("finished: gone for good", names() == [] and do('return next(QuestiesBestiesDB.hiddenQuests)') is None, names())
do('QuestiesBestiesDB.opts.catchupMine = true; MINE[2] = true; S.snaps["%s"].completed[2] = nil; S.snaps["%s"].seq = 4; S.UI_Page("catchup").unfolded = setmetatable({}, { __index = function() return true end })' % (BRAN, BRAN)); names()
right("Boar Trouble"); check("a quest you did yourself can't be hidden", ("Hide from Catch-up", True) in menu(), menu())
check("no errors", P.errors() == 0 and not any("snag" in str(c) for c in P.chat()), P.chat())
print("ALL OK" if ok else "SOME FAILED")
