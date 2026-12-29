# A quest that only sends you to the giver of another one (a breadcrumb). Once it's in your log that other quest waits for it:
# Catch-up shows it as the first step of the chain, not as "Not available to you", and the path hands it in first.
import sim, re, catchlist
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t))
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
BRAN, YSO = "Brannoc Ashvale", "Ysolde Fen"
P = sim.Player("Kaelith Emberfall", [(40, "See the Warden")], [], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('''
local Q, DB = QUESTIE_Q, QuestieLoader:ImportModule("QuestieDB")
for id in pairs(Q) do Q[id] = nil end
local function quest(id, name, more)
    local q = { name = name, zoneOrSort = 500, requiredLevel = 30, questLevel = 36, startedBy = { { 10 } }, finishedBy = { { 10 } } }
    for k, v in pairs(more or {}) do q[k] = v end
    Q[id] = q
end
quest(40, "See the Warden", { startedBy = { { 12 } }, breadcrumbForQuestId = 41 })
quest(41, "The Warden's Work", { breadcrumbs = { 40, 39 } })
quest(42, "More Work", { preQuestSingle = { 41 } })
quest(43, "All Done", { preQuestSingle = { 42 } })
quest(50, "On Its Own")
-- like Questie: a quest waits for the breadcrumb in your log
local function why(id)
    for _, crumb in ipairs(Q[id].breadcrumbs or {}) do if S.log[crumb] then return "A breadcrumb is active" end end
    for _, pre in ipairs(Q[id].preQuestSingle or {}) do if not S.IsFlaggedDone(pre) then return "Incomplete pre-quest" end end
end
DB.IsDoable = function(id) return why(id) == nil end
DB.IsDoableVerbose = function(id) local text = why(id); return text and "Unavailable: " .. text or "Available", true, 0 end
local all = {}; for id in pairs(Q) do all[id] = true end
QuestiesBestiesDB.partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb" }, { name = "%s", on = true, k1 = "cc", k2 = "dd" } }
S.snaps["%s"] = { log = {}, completed = all, rank = {}, seq = 3, at = time(), level = 40, source = "live", name = "%s" }
S.snaps["%s"] = { log = { [40] = { title = "See the Warden", objs = {} } }, completed = {}, rank = {}, seq = 3, at = time(), level = 40, source = "live", name = "%s" }
S.CatchupPick("%s"); S.UI_Toggle(true); S.UI_Tab("catchup"); S.UI_Page("catchup").zone = 500; S.UI_Update()''' % (BRAN, YSO, BRAN, BRAN, YSO, YSO, BRAN)); sim.pump(1)
def rows(): return [clean(r["text"]) for r in catchlist.rows(do)]
def row(name): return next((r for r in catchlist.rows(do) if name in str(r["text"])), None)

r = rows()
check("the quest it leads to isn't 'Not available to you'", not any("Not available" in t for t in r), r)
check("it hangs off the breadcrumb in your log, like the rest of the chain", [t for t in r if re.match(r"\d", t)] == ["1.  On Its Own", "2.  See the Warden"] and row("See the Warden")["step"] == "step 1 of 4", r)
do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == 40 then r.fold._scripts.OnClick(r.fold) end end'); sim.pump(1)
check("the + shows the steps after it", [clean(x["text"]) for x in catchlist.rows(do) if x["chain"]] == ["2.  The Warden's Work", "3.  More Work", "4.  All Done"], rows())
item = lambda key: do('for _, it in ipairs(S.CatchupPlan(S.catchupWho, 500).ordered) do if it.qid == 41 then return it.%s end end' % key)
check("what it says it waits for", item("state") == "locked" and item("why") == "Requires: See the Warden (in your log)", (item("state"), item("why")))
do('for _, it in ipairs(S.CatchupPlan(S.catchupWho, 500).ordered) do if it.qid == 41 then S.UI_QuestDetails(41, it) end end')
info = clean(do('return QuestiesBestiesDetails.info:GetText()'))
check("the details say it once", info.count("See the Warden") == 1 and "Step 2 of 4 of its chain" in info, info)
do('QuestiesBestiesDetails:Hide(); S.UI_QuestDetails(41)'); info = clean(do('return QuestiesBestiesDetails.info:GetText()'))
check("opened from somewhere else too", "Requires: See the Warden" in info, info)
do('QuestiesBestiesDetails:Hide()')

do('S.CatchupStart("%s", 500, true)' % BRAN); sim.pump(1)
steps = [str(x) for x in do('local out = {}; for i, s in ipairs(S.steps) do out[i] = s.kind .. ":" .. s.qid end return out').values()]
at = lambda qid, kinds: min(i for i, s in enumerate(steps) if s in ["%s:%d" % (k, qid) for k in kinds])
check("the path hands it in, and only then picks up the next one", at(40, ("turnin", "deliver")) < at(41, ("pickup", "deliver")) < at(42, ("pickup", "deliver")), steps)
can = lambda qid: tuple(do('return { S.CatchupCan("%s", %d) }' % (YSO, qid)).values())
check("a partner with the breadcrumb in their log can't pick it up yet either", can(41) == (False, "Requires: See the Warden", 40), can(41))
do('S.StopFollowing()')

# --- handed in: the next one is yours, and it still counts as a step
P.lua('QLOG[1] = nil'); do('S.ReadCompleted = function() return { [40] = true } end; S.completed = { [40] = true }; S.Refresh(); S.UI_Update()'); sim.pump(1)
r = catchlist.rows(do); picks = [clean(x["text"]) for x in r[:3]]
check("handed in: the next one is yours, as step 2", picks == ["You can pick these up (2)", "1.  On Its Own", "2.  The Warden's Work"] and row("The Warden's Work")["step"] == "step 2 of 4", (picks, row("The Warden's Work")))
do('S.IsFlaggedDone = function() return false end; S.ReadCompleted = function() return {} end; S.completed = {}; S.Refresh(); S.UI_Update()'); sim.pump(1)
r = rows(); check("not in your log and never done: both are yours to pick up", "You can pick these up (3)" in r and row("The Warden's Work")["step"] == "step 1 of 3", r)
check("no errors", P.errors() == 0, P.errors())
print("ALL OK" if ok else "SOME FAILED")
