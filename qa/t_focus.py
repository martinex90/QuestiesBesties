# A quest in your log: the list, the arrow and the details go to what's left to do before they go to who takes it. And the Focus button,
# which puts a quest in focus in Questie with Questie's own functions (a stand-in here).
import re, sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t))
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
BRAN = "Brannoc Ashvale"
P = sim.Player("Kaelith Emberfall", [(400, "Two Things To Do"), (401, "Just Talk")], [6], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('''
local Q, N = QUESTIE_Q, QUESTIE_N
for id in pairs(Q) do Q[id] = nil end
N[20] = { name = "Near Tal", spawns = { [500] = { { 10, 10 } } } }
N[22] = { name = "Across the Map", spawns = { [500] = { { 80, 70 } } } }
N[30] = { name = "Ravager", spawns = { [600] = { { 5, 5 } }, [500] = { { 40, 20 }, { 44, 24 } } } }
N[31] = { name = "Second Beast", spawns = { [500] = { { 60, 50 } } } }
local function quest(id, name, objectives) Q[id] = { name = name, zoneOrSort = 500, requiredLevel = 30, questLevel = 34, startedBy = { { 20 } }, finishedBy = { { 22 } }, objectives = objectives } end
quest(400, "Two Things To Do", { { { 30 }, { 31 } } })
quest(401, "Just Talk")
quest(402, "Not Yet Mine", { { { 30 } } })
WP = false
TomTom.AddWaypoint = function(self, map, x, y, opts) WP = { map = map, x = x * 100, y = y * 100, title = opts and opts.title }; return {} end
FIRST, SECOND, ASKED, REFUSE = 0, 0, {}, false
C_QuestLog.GetQuestObjectives = function(qid) return qid == 400 and { { text = "Ravagers slain: " .. FIRST .. "/30", finished = FIRST == 30 }, { text = "Beasts slain: " .. SECOND .. "/5", finished = SECOND == 5 } } or {} end
local char = Questie.db.char
local tracker, icons = QuestieLoader:ImportModule("TrackerUtils"), QuestieLoader:ImportModule("MapIconVisibility")
REAL = { FocusQuest = function(self, qid) ASKED[#ASKED + 1] = "focus " .. qid; if REFUSE then return false end; char.TrackerFocus = qid; return true end, UnFocus = function() ASKED[#ASKED + 1] = "unfocus"; char.TrackerFocus = nil end }
icons.ToggleQuestNotes = function(show) ASKED[#ASKED + 1] = show and "icons on" or "icons off" end
QuestiesBestiesDB.partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb", class = "HUNTER" } }
S.snaps["%s"] = { log = {}, completed = { [400] = true, [401] = true, [402] = true }, rank = {}, seq = 3, at = time(), level = 40, source = "live", name = "%s" }
S.CatchupPick("%s"); S.Refresh()''' % (BRAN, BRAN, BRAN, BRAN))
def places(): return { int(p["qid"]): (str(p["kind"]), str(p["npc"]), (p["spawns"][1]["x"], p["spawns"][1]["y"]) if p["spawns"] else None) for p in do('return S.UI_GameMap(1500, false).places').values() }
def wp(): w = L.globals().WP; return w and (round(w["x"]), round(w["y"]))
asked = lambda: [str(a) for a in do('local a = ASKED; ASKED = {}; return a').values()]

# --- where to go
p = places()
check("to do: the first thing that isn't finished, in this zone", p[400] == ("do", "Ravagers slain: 0/30", (42, 22)), p)
check("nothing to do: who takes it", p[401][0] == "turnin" and p[401][1] == "Across the Map", p)
check("not in your log: who gives it", p[402][0] == "pickup" and p[402][1] == "Near Tal", p)
do('FIRST = 30'); p = places()
check("the first one is finished: on to the second", p[400] == ("do", "Beasts slain: 0/5", (60, 50)), p)
do('SECOND = 5; S.log[400].complete = true'); p = places()
check("all finished: who takes it", p[400][:2] == ("turnin", "Across the Map"), p)

# --- the path's arrow goes from one objective to the next
do('FIRST, SECOND = 0, 0; QuestiesBestiesDB.path = true; S.Refresh(); S.steps = { { kind = "do", qid = 400, quest = "Two Things To Do", map = 1500, x = 42, y = 22 }, { kind = "turnin", qid = 400, quest = "Two Things To Do", npc = "Across the Map", map = 1500, x = 80, y = 70 } }; QuestiesBestiesDB.manual = {}; S.Recalc(false)')
check("path: the arrow is on the first objective", wp() == (42, 22), wp())
do('FIRST = 30; S.Recalc(false)'); check("path: and on the second one when that's finished", wp() == (60, 50), wp())

# --- Focus. Without Questie's own functions for it there's no button.
do('S.UI_QuestDetails(400)'); button = 'QuestiesBestiesDetails.focus'
check("a Questie that can't focus: no button", not do('return %s:IsShown()' % button))
do('local t = QuestieLoader:ImportModule("TrackerUtils"); t.FocusQuest, t.UnFocus = REAL.FocusQuest, REAL.UnFocus; S.UI_Update()')
check("details: a button for a quest in your log", do('return %s:IsShown() and %s:GetText()' % (button, button)) == "Focus")
block = lambda n: clean(do('local b = QuestiesBestiesDetails.blocks[%d]; return b:IsShown() and b.text:GetText() or ""' % n))
check("details: what's left to do, then who takes it", block(1).startswith("To do: Beasts slain: 0/5") and block(2).startswith("Hand in: Across the Map"), (block(1), block(2)))
do('SECOND = 2; S.UI_Update()'); check("details: it counts along while it's open", block(1).startswith("To do: Beasts slain: 2/5"), block(1))
do('WP = false; local b = %s; b:GetScript("OnClick")(b)' % button)
a = asked(); check("a click: Questie focuses it and hides the other icons", a == ["focus 400", "icons off"], a)
check("and the arrow goes to what's left to do", wp() == (60, 50), wp())
check("the button takes it out again", do('return %s:GetText()' % button) == "Unfocus")
do('S.steps[1].x = 1; local b = %s; b:GetScript("OnClick")(b)' % button)
a = asked(); check("which it does", a == ["unfocus", "icons on"] and do('return %s:GetText()' % button) == "Focus", a)
P.chat(); do('REFUSE = true; local b = %s; b:GetScript("OnClick")(b)' % button); a = asked(); c = " ".join(str(x) for x in P.chat())
check("when Questie won't, it says so and nothing changes", a == ["focus 400"] and "can't focus" in c and do('return %s:GetText()' % button) == "Focus", (a, c)); do('REFUSE = false')
do('S.UI_QuestDetails(402)'); check("details: none for a quest you don't have", not do('return %s:IsShown()' % button) and block(1).startswith("Pick up: Near Tal"), block(1))

# --- the path's card
do('S.UI_Toggle(true); S.UI_Tab("path"); S.UI_Update()'); card = 'S.UI_Page("path").card'
check("the path's card has it for something to do", do('return %s.focus:IsShown() and %s.focus:GetRight() <= %s.done:GetLeft() and %s.npc:GetRight() <= %s.focus:GetLeft()' % ((card,) * 5)))
do('SECOND = 5; S.log[400].complete = true; S.UI_Update()'); check("and not for handing in", not do('return %s.focus:IsShown()' % card))

# --- our tab on the game's map
do('SECOND = 0; S.Refresh(); S.catchupLabel = nil; S.steps = {}; WorldMapFrame:SetMapID(1500); WorldMapFrame._shown = true'); sim.pump(1); do('QuestiesBestiesMapTab._scripts.OnMouseUp(QuestiesBestiesMapTab, "LeftButton", true)'); sim.pump(1)
rows = [(clean(r["label"]), r["focus"], r["sub"]) for r in do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") then out[#out + 1] = { label = c.label:GetText(), sub = c.sub:GetText(), focus = c.focus:IsShown() and c.focus:GetText() or "" } end; walk(c) end end end
walk(QuestiesBestiesMapPanel); return out''').values()]
check("the map's list has it on the quests in your log", sorted((n, f) for n, f, _ in rows) == [("Just Talk", "Focus"), ("Not Yet Mine", ""), ("Two Things To Do", "Focus")], rows)
check("with chips a row is the quest's name, without who gives it", all(not s for _, _, s in rows), rows)
check("no errors", not P.errors() and not [c for c in P.chat() if "snag" in str(c)], P.errors())
print("ALL OK" if ok else "SOME FAILED")
