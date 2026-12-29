# Catch-up's list says how far you and each partner are with every quest, and a quest that's part of a chain opens to show all
# of its steps: those in another zone, those you've done and those nobody has done yet, branches indented.
import sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t))
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
BRAN, YSO = "Brannoc Ashvale", "Ysolde Fen"
P = sim.Player("Kaelith Emberfall", [(70, "Boar Trouble"), (71, "Two Things")], [60], level=38, account=ACC, questie=True, tomtom=True)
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
quest(60, "Worn Shoes")
quest(68, "Another Way In")
quest(61, "Back to Tal", { preQuestSingle = { 68, 60 } })
quest(62, "Baying Gnolls", { preQuestSingle = { 61 }, zoneOrSort = 600, startedBy = { { 12 } }, requiredLevel = 45, questLevel = 46 })
quest(63, "Left Branch", { preQuestSingle = { 62 } })
quest(64, "Warriors Alone", { preQuestSingle = { 62 }, requiredClasses = 1 })
quest(65, "Right Branch", { preQuestSingle = { 62 } })
quest(67, "Side Errand", { zoneOrSort = 600, startedBy = { { 12 } } })
quest(66, "Both Roads", { preQuestGroup = { 65, 67 } })
quest(75, "Lost Record", { preQuestSingle = { 999 }, zoneOrSort = 600 })     -- 999: one Questie doesn't have
quest(70, "Boar Trouble")
quest(94, "Assessing the Threat of the Hills", { zoneOrSort = 600 })
quest(95, "The Threat Assessed", { preQuestSingle = { 94 }, zoneOrSort = 600 })
quest(90, "Opener", { zoneOrSort = 600 })
quest(91, "Needs Both", { preQuestGroup = { 90, 92 }, zoneOrSort = 600 })
quest(92, "Shared", { preQuestSingle = { 90 }, zoneOrSort = 600 })
quest(93, "After Shared", { preQuestSingle = { 92 }, zoneOrSort = 600 })
quest(71, "Two Things")
quest(72, "On Its Own")
quest(73, "High Road", { requiredLevel = 50, questLevel = 52 })
quest(74, "Higher Road", { requiredLevel = 52, questLevel = 54, preQuestSingle = { 73 } })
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
S.ReadCompleted = function() return { [60] = true } end
C_QuestLog.GetQuestObjectives = function(id) return id == 70 and { { text = "3/8 Boars slain" } } or { { text = "2/2 Hides" }, { text = "1/5 Tusks" }, { text = "0/1 Boar King" } } end
RAID_CLASS_COLORS = { WARRIOR = { r = .78, g = .61, b = .43 }, MAGE = { r = .25, g = .78, b = .92 } }; C_ClassColor = false
QuestiesBestiesDB.partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb", class = "WARRIOR" }, { name = "%s", on = true, k1 = "cc", k2 = "dd", class = "MAGE" } }
local function snap(name, done, log)
    local all = {}; for _, id in ipairs(done) do all[id] = true end
    S.snaps[name] = { log = log, completed = all, rank = {}, seq = 3, at = time() - 100, level = 39, source = "live", name = name }
end
snap("%s", { 60, 61, 62, 63, 70, 71, 72, 73, 74, 94 }, { [65] = { title = "Right Branch", complete = false, objs = { "4/9 Gnolls" } } })
snap("%s", { 60, 70 }, { [61] = { title = "Back to Tal", complete = true, objs = {} }, [71] = { title = "Two Things", complete = false, objs = {} } })
S.catchupWho = S.CatchupJoin({ "%s", "%s" })
S.UI_Toggle(true); S.UI_Tab("catchup"); local p = S.UI_Page("catchup"); p.zone = 500; p.manual = true; S.UI_Update()
''' % (BRAN, YSO, BRAN, YSO, BRAN, YSO))

# The list as it shows: (text, step, reason, [marks]) with "ok" for a tick
def rows():
    out = []
    for r in do('return S.UI_Page("catchup").planRows').values():
        if not r.IsShown(r): continue
        marks = ["ok" if m.tick.IsShown(m.tick) else str(m.text.GetText(m.text)) for k, m in sorted(r.marks.items()) if m.tick.IsShown(m.tick) or m.text.IsShown(m.text)]
        out.append((clean(r.text.GetText(r.text)).strip(), str(r.step.GetText(r.step) or ""), str(r.meta.GetText(r.meta) or ""), marks))
    return out
def row(text, among=None): return next((r for r in (among or rows()) if text in r[0]), None)
def fold(qid): return do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == %d and r.fold:IsShown() then r.fold:GetScript("OnClick")(r.fold); return true end end return false' % qid)

# --- before Questie's quests have all been read: what the list itself knows
check("right away: the chain as far as the list knows it", row("Back to Tal")[1] == "2 of 3" and row("Left Branch") is None, rows())
sim.pump(1); r = rows()

# --- the groups and the marks
heads = [t[0] for t in r if not t[3]]
check("the groups say what they mean", heads == ["You can pick these up (2)", "In your log (2)", "Your level is too low (1)"], heads)
check("you can pick it up: a !, and how far each partner is", row("Back to Tal")[3] == ["!", "ok", "?"] and row("On Its Own")[3] == ["!", "ok", "-"], r)
check("in your log: what you've done of it", row("Boar Trouble")[3] == ["3/8", "ok", "ok"], row("Boar Trouble"))
check("more than one objective: how many are finished; nothing to count: 'log'", row("Two Things")[3] == ["1/3", "ok", "log"], row("Two Things"))
check("your level is too low: it says which you need", row("High Road")[2] == "needs lvl 50" and row("High Road")[3] == ["-", "ok", "-"], row("High Road"))
check("what follows on it hangs off it instead of being listed too", row("Higher Road") is None, r)
names = do('local out = {}; for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it then out[#out + 1] = r.text:GetText():match("^|c(%x%x%x%x%x%x%x%x)") end end return out')
check("every quest's name has the same colour", len(set(names.values())) == 1, list(names.values()))
marks = do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == 70 then return { { r.marks[1].tick:GetVertexColor() }, { r.marks[2].tick:GetVertexColor() } } end end')
check("a partner's mark is in their class colour", [round(float(v), 2) for v in list(marks[1].values())[:3]] == [.78, .61, .43] and [round(float(v), 2) for v in list(marks[2].values())[:3]] == [.25, .78, .92], [list(m.values()) for m in marks.values()])

# --- chains
check("a quest in a chain says which step it is", row("Back to Tal")[1] == "2 of 7" and row("On Its Own")[1] == "", (row("Back to Tal"), row("On Its Own")))
check("closed to begin with", row("Worn Shoes") is None)
icons = lambda: { int(r.it.qid): str(r.fold.icon.GetAtlas(r.fold.icon)).rsplit("-", 1)[-1] for r in do('return S.UI_Page("catchup").planRows').values() if r.IsShown(r) and r.it and not r.chainStep and r.fold.IsShown(r.fold) }
check("it has the game's own +, a quest on its own has none", icons() == { 61: "plus", 73: "plus" }, icons())
check("at the end of the row, after the level", do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == 61 then return r.fold.icon:GetLeft() >= r.lvl:GetRight() and r.fold.icon:GetRight() <= r:GetRight() end end'))
check("a click on it", not fold(72) and fold(61) and icons()[61] == "minus", icons())
r = rows(); at = next(i for i, t in enumerate(r) if "Back to Tal" in t[0]); steps = r[at + 1:at + 8]
check("the + opens every step in order: what it needs first, what comes after, what else that needs", [t[0] for t in steps] == ["1.  Worn Shoes", "2.  Back to Tal", "3.  Baying Gnolls", "4.  Left Branch", "5.  Right Branch", "6.  Side Errand", "7.  Both Roads"], steps)
check("steps you've done have a tick, steps nobody has done are there too", steps[0][3] == ["ok", "ok", "ok"] and steps[6][3] == ["-", "-", "-"], steps)
check("the step you're at is a !", steps[1][3] == ["!", "ok", "?"], steps[1])
check("a partner who's working on a step: how far", steps[4][3] == ["-", "4/9", "-"], steps[4])
check("a step in another zone names it", steps[2][2] == "Riverpaw Hollow" and steps[5][2] == "Riverpaw Hollow" and steps[3][2] == "", steps)
check("the other way in isn't a step, nor is one for another class", not any("Another Way" in t[0] or "Warriors" in t[0] for t in r), r)
left = do('local out = {}; for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep then out[r.chainStep] = { r.text:GetLeft(), r.here:IsShown() } end end return out')
x = [round(float(left[i][1])) for i in range(1, 8)]
check("branches are indented under the step where they split", x[0] == x[1] == x[2] < x[3] == x[4] and x[6] == x[4], x)
check("the row you opened it from is lit up", [bool(left[i][2]) for i in range(1, 8)] == [False, True] + [False] * 5)
check("the numbers of the quests themselves stay as they are on the map", row("On Its Own", r)[0].startswith("2."), row("On Its Own", r))

# --- a step's hover and details
tip = [clean(t) for t in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == 61 and not r.chainStep then r:GetScript("OnEnter")(r); return GameTooltip._lines or {} end end').values()]
check("hover the quest: its place in the chain", "Step 2 of 7 of its chain" in tip, tip)
tip = [clean(t) for t in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep == 3 then r:GetScript("OnEnter")(r); return GameTooltip._lines or {} end end').values()]
check("hover a step: where it starts, and how far everyone is", any(t.startswith("Starts at  Far Guy") for t in tip) and "Brannoc: turned in" in tip and "Ysolde: not started" in tip, tip)
do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep == 5 then r:GetScript("OnClick")(r) end end')
info = clean(do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails.info:GetText()'))
check("click a step: its details, with its place in the chain and all that follows", "Step 4 of 6 of its chain" in info and "Leads to: Side Errand > Both Roads" in info and "in their log, 4/9" in info, info)
do('QuestiesBestiesDetails:Hide()')
check("the - closes it again", fold(61) and row("Worn Shoes") is None, rows())
check("nothing opened by that", not do('return QuestiesBestiesDetails:IsShown()'))

# --- a long name comes before the step, and a wider window has room for all of it
do('S.UI_Page("catchup").zone = 600; S.UI_Update()'); long = row("Assessing")
check("a long name isn't cut off for the step", long[1] == "" and icons().get(94) == "plus", rows())
do('QuestiesBestiesDB.opts.mainW, QuestiesBestiesDB.opts.mainH = 560, 510; S.UI_Update(); S.UI_Update()'); check("a wider window: 'step 1 of 2'", row("Assessing")[1] == "step 1 of 2", (do('return QuestiesBestiesFrame:GetWidth()'), rows()))
do('QuestiesBestiesDB.opts.mainW, QuestiesBestiesDB.opts.mainH = nil, nil; S.UI_Update(); S.UI_Update()')

# --- it keeps up
do('S.ReadCompleted = function() return { [60] = true, [61] = true } end; S.snaps["%s"].seq = 4; S.snaps["%s"].completed[61] = true; S.UI_Page("catchup").zone = 600; S.UI_Update()' % (YSO, YSO)); sim.pump(1)
check("after handing it in, the next step is yours", row("Baying Gnolls")[2] == "needs lvl 45" and row("Baying Gnolls")[3] == ["-", "ok", "-"], rows())
check("no errors", P.errors() == 0 and not any("snag" in str(t) for t in P.chat()), P.chat())

# --- a step that another one needs as well keeps what it leads to
check("a step that's there early because another needs it too: what follows on it is there", [str(do('return S.CatchupChain(nil, 90)[%d].name' % i)) for i in range(1, 5)] == ["Opener", "Shared", "Needs Both", "After Shared"])

# --- an earlier quest Questie doesn't have isn't a step
check("a quest Questie doesn't know isn't a step", do('return S.CatchupChain(nil, 75) == nil'))

# --- a circle in the data never hangs
do('''QUESTIE_Q[80] = { name = "Round", zoneOrSort = 500, requiredLevel = 30, questLevel = 36, preQuestSingle = { 81 }, startedBy = { { 10 } }, finishedBy = { { 10 } } }
QUESTIE_Q[81] = { name = "And Round", zoneOrSort = 500, requiredLevel = 30, questLevel = 36, preQuestSingle = { 80 }, startedBy = { { 10 } }, finishedBy = { { 10 } } }''')
check("quests that need each other: both once", sorted(str(s.name) for k, s in do('return S.CatchupChain(nil, 80)').items() if k != "at") == ["And Round", "Round"])
print("ALL OK" if ok else "SOME FAILED")
