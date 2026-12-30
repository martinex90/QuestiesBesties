# "Show my completed quests" on Catch-up: the quests you did that a partner still needs, in their own zone, with how many on the zone's line.
# Without what's out of reach for them or grey for them. Your own list, the path and its numbers stay the same.
import sim, re, catchlist

ok = True

def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))

    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t)).strip()

ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
BRAN, YSO = "Brannoc Ashvale", "Ysolde Fen"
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

quest(1, "Yours To Do")
quest(2, "All Done")
quest(10, "Step One"); quest(12, "Step Two", { preQuestSingle = { 10 } }); quest(11, "Step Three", { preQuestSingle = { 12 } })
quest(13, "Side Step", { preQuestSingle = { 12 } }); quest(14, "Both Steps", { preQuestGroup = { 13, 11 } })
quest(20, "Hunters Alone", { requiredClasses = 4 }); quest(21, "After Hunters", { preQuestSingle = { 20 } })
quest(22, "Moonglow Vest", { requiredSkill = { 165, 90 } })
quest(23, "This Way", { exclusiveTo = { 24 } }); quest(24, "Or That Way", { exclusiveTo = { 23 } })
quest(30, "Grey Start", { requiredLevel = 10, questLevel = 12 }); quest(31, "Not Grey", { requiredLevel = 28, questLevel = 34, preQuestSingle = { 30 } })
quest(32, "Grey All Through", { requiredLevel = 10, questLevel = 12 })
quest(40, "Far One", { zoneOrSort = 600, startedBy = { { 12 } } }); quest(41, "Far Two", { zoneOrSort = 600, startedBy = { { 12 } }, requiredLevel = 38, questLevel = 40 })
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

MINE = { [2] = true, [10] = true, [12] = true, [11] = true, [20] = true, [21] = true, [22] = true, [23] = true, [30] = true, [31] = true, [32] = true, [40] = true, [41] = true }
S.ReadCompleted = function() return MINE end
UnitQuestTrivialLevelRange = function(unit) return unit == "player" and 8 or nil end
RAID_CLASS_COLORS = { WARRIOR = { r = .78, g = .61, b = .43 }, MAGE = { r = .25, g = .78, b = .92 } }; C_ClassColor = false
QuestiesBestiesDB.partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb", class = "WARRIOR" }, { name = "%s", on = true, k1 = "cc", k2 = "dd", class = "MAGE" } }
local function snap(name, done, log) local all = {}; for _, id in ipairs(done) do all[id] = true end
    S.snaps[name] = { log = log or {}, completed = all, rank = {}, seq = 3, at = time() - 100, level = 36, source = "live", name = name } end
snap("%s", { 1, 2, 10 }, { [24] = { title = "Or That Way", complete = false, objs = {} }, [12] = { title = "Step Two", complete = false, objs = { "2/5 Hides" } } })
snap("%s", { 1, 2, 10, 12, 11, 30, 31, 40, 23 })
S.UI_Toggle(true); S.UI_Tab("catchup")
''' % (BRAN, YSO, BRAN, YSO))

def listed(): do('S.UI_Update()'); sim.pump(1); return catchlist.rows(do)
# Each row: (text, { partner: mark })
def rows(): return [(clean(r["text"]), r["step"], { c["name"]: c["mark"] for c in r["chips"] }) for r in listed()]
def row(text, among=None): return next((r for r in (among or rows()) if text in r[0]), None)
def names(): return [r[0] for r in rows()]
def click(text): return do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.text:GetText():find("%s", 1, true) then r:GetScript("OnClick")(r) return true end end return false' % text)
def tick(): do('local c = S.UI_Page("catchup").mine; c:SetChecked(not c:GetChecked()); c:GetScript("OnClick")(c)'); sim.pump(1)
summary = lambda: clean(do('return S.UI_Page("catchup").summary:GetText()'))
sim.pump(3)

# --- off: only what you still have to do
off, before = names(), summary()
check("off to begin with", do('return S.UI_Page("catchup").mine:IsShown() and not S.UI_Page("catchup").mine:GetChecked()') and off == ["1.  Riverglades", "Yours To Do"], off)

# --- on
tick(); on = rows()
ZONE = [r[0] for r in on]
check("yours first", ZONE[:2] == ["1.  Riverglades", "Yours To Do"], ZONE)
check("a chain in its own order, not by name or number", ZONE.index("Step Two") + 1 == ZONE.index("Step Three"), ZONE)
check("what everybody has done isn't there", "All Done" not in ZONE and "Step One" not in ZONE, ZONE)
check("another class, and what follows on it: not there", not any("Hunters" in z for z in ZONE), ZONE)
check("a profession: not there", "Moonglow Vest" not in ZONE, ZONE)
check("they have the one that replaces it: not there", "This Way" not in ZONE, ZONE)
check("grey for them: only when something that isn't grey needs it", "Grey Start" in ZONE and "Grey All Through" not in ZONE, ZONE)
check("who's where with it", row("Step Two", on)[2] == { "Brannoc": "2/5", "Ysolde": "ok" } and row("Step Three", on)[2] == { "Brannoc": "-", "Ysolde": "ok" }, on)
check("all steps count from the first one, also where the chain branches", [row(n, on)[1] for n in ("Step Two", "Step Three")] == ["step 2 of 5", "step 3 of 5"], on)
check("you: a tick", all(r["mine"] == "ok" for r in listed() if r["text"] and "Step T" in r["text"]))
check("the line of a zone: how many each of them still needs, and nobody who needs nothing", row("Riverglades", on)[2] == { "Brannoc": "4" }, on)
check("a zone where only they have something left: under yours, without a number, closed", ZONE[-1] == "Riverpaw Hollow" and on[-1][2] == { "Brannoc": "2", "Ysolde": "1" }, on)
click("Riverpaw Hollow"); check("a click opens it", names()[-3:] == ["Riverpaw Hollow", "Far One", "Far Two"], names())
click("Riverpaw Hollow"); check("and closes it", names()[-1] == "Riverpaw Hollow", names())
check("the numbers of your own path don't change", summary() == before, (before, summary()))
tip = [clean(t) for t in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.text:GetText():find("Riverglades", 1, true) then for _, c in ipairs(r.chips) do if c:IsShown() then GameTooltip._lines = {}; c:GetScript("OnEnter")(c) return GameTooltip._lines end end end end return {}').values()]
check("hovering a number says what it is", tip == [BRAN + " still needs 4 quests here that you've done."], tip)
click("Step Two"); check("a click on one opens its details", do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails.qid') == 12); do('QuestiesBestiesDetails:Hide()')
check("no + on one: there's nothing to open", not any(r["fold"] for r in listed() if r["quest"]))

do('QuestiesBestiesDB.opts.size = { 380, 700 }; S.UI_Update(); S.UI_Update()'); narrow = rows()
check("a narrow window: the numbers are under the zone", row("Riverglades", narrow)[2] == { "Brannoc": "4" } and row("Riverpaw Hollow", narrow)[2] == { "Brannoc": "2", "Ysolde": "1" }, narrow)
check("and the line above the list keeps clear of the checkbox", do('local p = S.UI_Page("catchup"); return p.summary:GetBottom() >= p.mine:GetTop() - 4 or p.summary:GetLeft() + p.summary:GetStringWidth() <= p.mine:GetLeft() + 1'), do('local p = S.UI_Page("catchup"); return tostring(p.summary:GetLeft() + p.summary:GetStringWidth()) .. " " .. p.mine:GetLeft()'))
do('QuestiesBestiesDB.opts.size = nil; S.UI_Update(); S.UI_Update()')
check("the tick counts here too", (do('for _, p in ipairs(QuestiesBestiesDB.partners) do p.on = p.name ~= "%s" end' % BRAN), row("Riverpaw Hollow")[2])[1] == { "Ysolde": "1" }, rows())
do('for _, p in ipairs(QuestiesBestiesDB.partners) do p.on = true end')

# --- it keeps up

do('S.snaps["%s"].completed[12] = true; S.snaps["%s"].log[12] = nil; S.snaps["%s"].seq = 4' % (BRAN, BRAN, BRAN))
check("they hand one in: it goes, and the number with it", "Step Two" not in names() and row("Riverglades")[2] == { "Brannoc": "3" }, rows())

do('MINE[1] = true'); do('S.Refresh()'); sim.pump(2); done = rows()
check("nothing left for you: it says so, and what they need is still there", summary() == "You're caught up with your 2 partners everywhere." and [r[0] for r in done] == ["Riverglades", "Riverpaw Hollow"], (summary(), done))
check("and there's no path to start", not do('return S.UI_Page("catchup").start:IsShown()'))
tick(); check("off again: just that you're caught up", names() == [] and "caught up" in str(do('return S.UI_Page("catchup").planEmpty:GetText()')) and do('return S.UI_Page("catchup").mine:IsShown()'), rows())
check("it's remembered", do('return QuestiesBestiesDB.opts.catchupMine') is False)
check("no errors", P.errors() == 0 and not any("snag" in str(t) for t in P.chat()), P.chat())
print("ALL OK" if ok else "SOME FAILED")
