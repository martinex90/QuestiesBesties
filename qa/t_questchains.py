# Catch-up's list says how far you and each partner are with every quest, in chips coloured by it, and a quest that's part of a chain opens to show all
# of its steps: those in another zone, those you've done and those nobody has done yet, branches indented.
import os, sim, re, catchlist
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
for id = 110, 114 do quest(id, "The Wreck", { preQuestSingle = id > 110 and { id - 1 } or nil, zoneOrSort = 700 }) end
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
snap("%s", { 60, 61, 62, 63, 70, 71, 72, 73, 74, 94, 110, 111, 112, 113 }, { [65] = { title = "Right Branch", complete = false, objs = { "4/9 Gnolls" } } })
snap("%s", { 60, 70 }, { [61] = { title = "Back to Tal", complete = true, objs = {} }, [71] = { title = "Two Things", complete = false, objs = {} } })
TICK(S, S.CatchupJoin({ "%s", "%s" }))
S.UI_Toggle(true)
''' % (BRAN, YSO, BRAN, YSO, BRAN, YSO))

# The list, once the path is worked out again
def listed(): do('S.UI_Update()'); sim.pump(1); return catchlist.rows(do)
# The list as it shows: (text, step, reason, [marks]) with "ok" for a tick
def rows(): return [(clean(r["text"]).strip(), r["step"], r["meta"], catchlist.marks(r) if r["quest"] else []) for r in listed()]
def full(qid, chain=None): return next(r for r in listed() if r["qid"] == qid and r["chain"] == chain)
def row(text, among=None): return next((r for r in (among or rows()) if text in r[0]), None)
def fold(qid): return do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == %d and not r.chainStep and r.fold:IsShown() then r.fold:GetScript("OnClick")(r.fold); return true end end return false' % qid)

# --- before Questie's quests have all been read: what the list itself knows
at = [int(x) for x in do('for _, g in ipairs(S.CatchupPlan(S.CatchupWho(), 500).groups) do for _, it in ipairs(g.items) do if it.qid == 61 then local c = S.CatchupChain(S.CatchupWho(), 61, it.chain); return { c.at, #c } end end end').values()]
check("right away: the chain as far as the list knows it", at == [2, 3], at)
catchlist.open_all(do, sim.pump); r = rows()

# --- the groups and the marks
heads = [t[0] for t in r if not t[3]]
check("the groups say what they mean", heads == ["1.  Riverglades", "Your level is too low (2)"], heads)
check("you can pick it up: a !, and how far each partner is", row("Back to Tal")[3] == ["!", "ok", "?"] and row("On Its Own")[3] == ["!", "ok", "!"], r)
check("in your log: what you've done of it", row("Boar Trouble")[3] == ["3/8", "ok", "ok"], row("Boar Trouble"))
check("more than one objective: how many are finished; nothing to count: 'log'", row("Two Things")[3] == ["1/3", "ok", "log"], row("Two Things"))
check("your level is too low: it says which you need", row("High Road")[2] == "Requires: level 50" and row("High Road")[3] == ["-", "ok", "-"], row("High Road"))
check("what follows on it hangs off it instead of being listed too", row("Higher Road") is None, r)
names = do('local out = {}; for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it then out[#out + 1] = r.text:GetText():match("^|c(%x%x%x%x%x%x%x%x)") end end return out')
check("every quest's name has the same colour", len(set(names.values())) == 1, list(names.values()))

# --- the chips
chips = full(61)["chips"]
check("a chip has the partner's name in their class colour", [c["name"] for c in chips] == ["Brannoc", "Ysolde"] and [[round(v, 2) for v in c["color"][:3]] for c in chips] == [[.78, .61, .43], [.25, .78, .92]], chips)
fills = { c["state"]: tuple(c["fill"][:3]) for q in (61, 72, 73) for c in full(q)["chips"] }
check("its background says how far they are: turned in, in the log, can or can't be picked up", set(fills) == { "done", "ready", "can", "cannot" } and len(set(fills.values())) == 4, fills)
check("in the log and ready to turn in: the same colour", tuple(full(71)["chips"][1]["fill"][:3]) == fills["ready"] and full(71)["chips"][1]["state"] == "log")
you = full(61)["you"]
check("you and your partners side by side on the quest's own line, you first", full(61)["lines"] == 0 and full(61)["left"] < you["left"] < you["right"] <= chips[0]["left"] < chips[0]["right"] <= chips[1]["left"] and chips[1]["over"] < 0, (you, chips))
check("your chip says You, in your class colour", you["name"] == "You" and you["mark"] == "!" and you["state"] == "can", you)
check("everybody is in the same place under every quest", len({ (r["you"]["left"], *(c["left"] for c in r["chips"])) for r in listed() if r["quest"] }) == 1)
do('QuestiesBestiesDB.opts.size = { 380, 510 }; S.UI_Update(); S.UI_Update()'); r = full(61)
check("a narrow window: they get a line of their own", r["lines"] == 1 and r["you"]["left"] < r["chips"][0]["left"] and all(c["over"] <= 0 for c in r["chips"]), r)
do('QuestiesBestiesDB.opts.size = nil; S.UI_Update(); S.UI_Update()')
can = lambda who, qid: tuple(do('return { S.CatchupCan("%s", %d) }' % (who, qid)).values())
check("they can't: it says why", can(YSO, 73) == (False, "Requires: level 50") and can(YSO, 64) == (False, "Warrior only") and can(YSO, 66)[1] == "Requires: Right Branch", [can(YSO, q) for q in (73, 64, 66)])
do('QUESTIE_Q[72].requiredRaces = 4; S.FindPartner("%s").race = "Dwarf"' % YSO); dwarf = can(YSO, 72)[0]
do('S.FindPartner("%s").race = "Gnome"' % YSO); gnome = can(YSO, 72)[0]
elf = []
for flag, race in ((8, "Night Elf"), (16, "Night Elf"), (16, "Undead"), (4294967296, "Skyborne"), (8, "Skyborne")): do('QUESTIE_Q[72].requiredRaces = %d; S.snaps["%s"].seq = S.snaps["%s"].seq + 1; S.FindPartner("%s").race = "%s"' % (flag, YSO, YSO, YSO, race)); elf.append(can(YSO, 72)[0])
check("a race by the name partners send it", elf == [True, False, True, True, False], elf)
do('S.FindPartner("%s").race = nil' % YSO); check("another race can't; one we don't know may", (dwarf, gnome, can(YSO, 72)[0]) == (True, False, True), (dwarf, gnome))
do('QUESTIE_Q[72].requiredRaces = nil')
do('QUESTIE_Q[96] = { name = "Swapped", zoneOrSort = 500, requiredLevel = 30, exclusiveTo = { 70 } }; QUESTIE_Q[97] = { name = "After Swapped", zoneOrSort = 500, requiredLevel = 30, preQuestGroup = { 96 } }')
check("an earlier quest they did the other version of counts as done", can(YSO, 97) == (True,) and can(YSO, 96)[0] is False, (can(YSO, 97), can(YSO, 96)))
do('QUESTIE_Q[97].preQuestGroup = { -96 }; S.snaps["%s"].seq = 20' % YSO); check("unless it has to be that very one", can(YSO, 97) == (False, "Requires: Swapped", 96), can(YSO, 97))
do("""local Q = QUESTIE_Q
Q[96] = { name = "Go See Them", zoneOrSort = 500, requiredLevel = 30, breadcrumbForQuestId = 60 }
Q[97] = { name = "One Before", zoneOrSort = 500, requiredLevel = 30, nextQuestInChain = 61 }
Q[98] = { name = "Along The Way", zoneOrSort = 500, requiredLevel = 30, parentQuest = 65 }
Q[99] = { name = "Either List", zoneOrSort = 500, requiredLevel = 30, preQuestSingle = { 60 }, preQuestGroup = { 73 } }
S.snaps["%s"].seq, S.snaps["%s"].seq = 30, 30""" % (BRAN, YSO))
check("one that leads to a quest they did, or have, is gone for them", can(YSO, 96) == (False, "they already did Worn Shoes") and can(YSO, 97) == (False, "they already have Back to Tal"), (can(YSO, 96), can(YSO, 97)))
check("one that's only there during another quest", can(BRAN, 98) == (True,) and can(YSO, 98) == (False, "only during Right Branch"), (can(BRAN, 98), can(YSO, 98)))
check("'one of these' done: the other list doesn't count", can(YSO, 99) == (True,), can(YSO, 99))
do('for id = 96, 99 do QUESTIE_Q[id] = nil end')
do('local s = S.snaps["%s"]; KEPT = { s.log, s.completed }; s.log, s.completed, s.seq = {}, { [60] = true, [61] = true }, s.seq + 1; TICK(S, "%s"); S.UI_Update()' % (BRAN, BRAN))
check("a chain where they aren't ahead of you: which step it is, but no +", row("Back to Tal")[1].startswith("step 2 of") and not any(r["fold"] for r in listed() if r["quest"]), listed())
do('local s = S.snaps["%s"]; s.log, s.completed, s.seq = KEPT[1], KEPT[2], s.seq + 1' % BRAN)
do('TICK(S, "%s"); S.UI_Update()' % YSO); one = full(70)
check("one partner: the chip is on the quest's own line", one["lines"] == 0 and [c["name"] for c in one["chips"]] == ["Ysolde"] and one["chips"][0]["left"] > one["left"], one)
do('''RAID_CLASS_COLORS.SHAMAN = { r = 0, g = .44, b = .87 }
for i = 1, 8 do
    local name = ("Friend%s Person"):format(("abcdefgh"):sub(i, i))
    table.insert(QuestiesBestiesDB.partners, { name = name, on = true, k1 = "a" .. i, k2 = "b" .. i, class = "SHAMAN" })
    S.snaps[name] = { log = {}, completed = { [60] = true }, rank = {}, seq = 3, at = time() - 100, level = 39, source = "live", name = name }
end
local all = {}; for _, p in ipairs(QuestiesBestiesDB.partners) do all[#all + 1] = p.name end
TICK(S, S.CatchupJoin(all)); S.UI_Update()''')
ten = full(61); check("ten partners at the standard size: a line of chips under the quest", ten["lines"] == 1 and all(c["over"] <= 0 for c in ten["chips"]), ten)
do('QuestiesBestiesDB.opts.size = { 520, 510 }; S.UI_Update()'); ten = full(61); names = [c["name"] for c in ten["chips"]]
check("in a narrower window: on as many lines as it takes", len(names) == 10 == len(set(names)) and ten["lines"] == 3 and all(c["over"] <= 0 for c in ten["chips"]), (names, ten["lines"]))
check("a dark class colour is lighter on a chip", ten["chips"][-1]["name"] == "Ysolde" and [round(v, 2) for v in ten["chips"][2]["color"][:3]] == [.3, .61, .91], ten["chips"][2])
do('QuestiesBestiesDB.opts.size = nil; for i = 1, 8 do table.remove(QuestiesBestiesDB.partners) end; TICK(S, S.CatchupJoin({ "%s", "%s" })); S.UI_Update()' % (BRAN, YSO)); sim.pump(1)

# --- chains
check("a quest in a chain says which step it is", row("Back to Tal")[1] == "step 2 of 7" and row("On Its Own")[1] == "", (row("Back to Tal"), row("On Its Own")))
check("closed to begin with", row("Worn Shoes") is None)
icons = lambda: { r["qid"]: r["fold"].rsplit("-", 1)[-1] for r in listed() if r["qid"] and r["fold"] }
check("it has the game's own +, a quest on its own has none", icons() == { 61: "plus", 62: "plus", 73: "plus", 110: "plus" }, icons())
check("at the end of the row, clear of the chips", do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == 61 then local last = 0; for _, c in ipairs(r.chips) do if c:IsShown() then last = math.max(last, c:GetRight()) end end return last > 0 and r.fold.icon:GetLeft() - last >= 10 and r:GetRight() - r.fold.icon:GetRight() >= 6 end end'))
bars = lambda: do('''local out = {}
for _, r in ipairs(S.UI_Page("catchup").planRows) do
    if r:IsShown() then
        local barred, opens = r.bar:IsShown() and r.barGlow:IsShown() and r.bar:GetAtlas() == "common-button-list-collapseExpand", r.fold:IsShown()
        if barred ~= opens or barred and (r.hl:GetAlpha() ~= 0 or r.text:GetLeft() < r.bar:GetLeft() + 6 or r.fold.icon:GetTop() > r.bar:GetTop() or r.fold.icon:GetBottom() < r.bar:GetBottom()) then out[#out + 1] = r.text:GetText() or "?" end
        out.n = (out.n or 0) + (barred and 1 or 0)
    end
end
return out.n .. " " .. table.concat(out, ", ")''')
# the stop, the group under it and those four quests
check("the game's framed bar behind a row that opens, and only there, with the + inside it", bars() == "6 ", bars())
tints = do('''local out = {}
for _, r in ipairs(S.UI_Page("catchup").planRows) do
    if r:IsShown() and r.tint:IsShown() ~= r.fold:IsShown() then return "tint without a +, or the other way round: " .. (r.text:GetText() or "?") end
    if r:IsShown() and r.tint:IsShown() then local c = r.tint._color; out[r.it and "quest" or "heading"] = c[4] end
end
return (out.heading or 0) .. " " .. (out.quest or 0)''')
check("in a colour that stands out, a heading's more than a quest's", tints == "0.24 0.12", tints)
check("a click on it", not fold(72) and fold(61) and icons()[61] == "minus", icons())
steps = [x for x in listed() if x["chain"]]; r = rows()
check("the + shows the steps where a partner is ahead, in order, with their own numbers", [(clean(x["text"]), x["step"]) for x in steps] == [("Baying Gnolls", "step 3 of 7"), ("Left Branch", "step 4 of 7"), ("Right Branch", "step 5 of 7")], steps)
check("not the ones you've done, nor those nobody has started", not any(n in t[0] for n in ("Worn Shoes", "Side Errand", "Both Roads") for t in r), r)
check("the quest's own step isn't there twice", sum("Back to Tal" in t[0] for t in r) == 1, r)
check("how far everyone is with a step", [catchlist.marks(x) for x in steps] == [["-", "ok", "-"], ["-", "ok", "-"], ["-", "4/9", "-"]], steps)
check("a step in another zone names it", [x["meta"] for x in steps] == ["Riverpaw Hollow", "", ""], steps)
check("they're indented under the quest", len({ x["left"] for x in steps }) == 1 and steps[0]["left"] > full(61)["left"], steps)

# --- a step's hover and details
tip = [clean(t) for t in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == 61 and not r.chainStep then r:GetScript("OnEnter")(r); return GameTooltip._lines or {} end end').values()]
check("hover the quest: its place in the chain", "Step 2 of 7 of its chain" in tip, tip)
do('QuestiesBestiesDB.opts.size = { 580, 700 }; S.UI_Update(); S.UI_Update()')
tip = [clean(t) for t in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep == 3 then r:GetScript("OnEnter")(r); return GameTooltip._lines or {} end end').values()]
check("hover a step: where it starts, and nothing about people", any(t.startswith("Starts at  Far Guy") for t in tip) and not any(n in t for n in ("You", "Brannoc", "Ysolde") for t in tip), tip)
def chips_say(step):
    return [[clean(l) for l in c.values()] for c in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep == %d then local out = {}; for _, c in ipairs(r.chips) do if c:IsShown() then GameTooltip._lines = {}; c:GetScript("OnEnter")(c); out[#out + 1] = GameTooltip._lines end end return out end end' % step).values()]
check("hover its chips: each about one of you", chips_say(3) == [["You require level 45 to pick up this quest."], [BRAN + " has turned in and completed this quest."], [YSO + " requires level 45 to pick up this quest."]], chips_say(3))
do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep == 5 then r:GetScript("OnClick")(r) end end')
info = clean(do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails.info:GetText()'))
check("click a step: its details, with the same place in the chain as its line", "Step 5 of 7 of its chain" in info and "Leads to" not in info, info)
do('QuestiesBestiesDetails:Hide()')
check("the - closes it again", fold(61) and not any(x["chain"] for x in listed()), rows())
check("nothing opened by that", not do('return QuestiesBestiesDetails:IsShown()'))

# --- a long name comes before the step, and a wider window has room for all of it
do('QuestiesBestiesDB.opts.size = { 580, 510 }; S.UI_Update(); S.UI_Update()'); long = row("Assessing")
check("a long name isn't cut off for the step", long[1] == "", rows())
do('QuestiesBestiesDB.opts.size = { 760, 510 }; S.UI_Update(); S.UI_Update()'); check("a wider window: 'step 1 of 2'", row("Assessing")[1] == "step 1 of 2", (do('return QuestiesBestiesFrame:GetWidth()'), rows()))
do('QuestiesBestiesDB.opts.size = nil; S.UI_Update(); S.UI_Update()')

# --- it keeps up
do('S.ReadCompleted = function() return { [60] = true, [61] = true } end; S.snaps["%s"].seq = 4; S.snaps["%s"].completed[61] = true; S.UI_Update()' % (YSO, YSO)); sim.pump(1)
check("after handing it in, the next step is yours", row("Baying Gnolls")[2] == "Requires: level 45" and row("Baying Gnolls")[3] == ["-", "ok", "-"], rows())
check("no errors", P.errors() == 0 and not any("snag" in str(t) for t in P.chat()), P.chat())

# --- a step that another one needs as well keeps what it leads to
check("a step that's there early because another needs it too: what follows on it is there", [str(do('return S.CatchupChain(nil, 90)[%d].name' % i)) for i in range(1, 5)] == ["Opener", "Shared", "Needs Both", "After Shared"])

# --- a line with a + opens wherever you click it, the i in front of a quest opens its details
def on_row(qid, code, line=False): return do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and r.it.qid == %d and not r.chainStep and (r.chipLine ~= nil) == %s then %s end end' % (qid, str(line).lower(), code))
steps_open = lambda: len([x for x in listed() if x["chain"]])
details = lambda: do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails.qid or nil')
do('QuestiesBestiesDetails:Hide(); QuestiesBestiesDB.opts.size = nil; S.UI_Page("catchup").openChains = {}; S.UI_Update()')
CLICK = 'r:GetScript("OnClick")(r) return true'
on_row(63, CLICK); check("a click on a quest with a + opens its chain, not its details", steps_open() > 0 and details() is None, (steps_open(), details()))
on_row(63, CLICK); check("and another one closes it", steps_open() == 0 and details() is None, steps_open())
on_row(63, 'r.info:GetScript("OnClick")(r.info) return true'); check("the i opens its details, and leaves the chain as it was", details() == 63 and steps_open() == 0, details())
do('QuestiesBestiesDetails:Hide()'); on_row(70, CLICK); check("a quest without a + opens its details", details() == 70, details()); do('QuestiesBestiesDetails:Hide()')
check("every quest has an i, right in front of its name", do('local n = 0; for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() then if (r.it ~= nil and not r.chipLine) ~= r.info:IsShown() then return false end; if r.it and not r.chipLine then n = n + 1; local gap = r.text:GetLeft() - r.info:GetRight(); if gap < -.5 or gap > 4 then return false end end end end return n > 3'))
do('QuestiesBestiesDB.opts.size = { 380, 700 }; S.UI_Update(); S.UI_Update()')
on_row(63, CLICK, line=True); check("the line of chips under it does the same", steps_open() > 0 and details() is None, (steps_open(), details()))
on_row(63, CLICK, line=True); do('QuestiesBestiesDB.opts.size = nil; S.UI_Update(); S.UI_Update()')

# --- an earlier quest Questie doesn't have isn't a step
check("a quest Questie doesn't know isn't a step", do('return S.CatchupChain(nil, 75) == nil'))

# --- five quests with one name: each step has its own row and says which one it is, and so does "Requires"
wreck = lambda: [(clean(x["text"]), x["step"], catchlist.marks(x)) for x in listed() if x["chain"]]
do('S.UI_Page("catchup").openChains = { [110] = true }; S.UI_Update()')
check("a row for every step, with its number", wreck() == [("The Wreck", "step %d of 5" % n, ["-", "ok", "-"]) for n in (2, 3, 4)], wreck())
tip = [clean(t) for t in do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.chainStep == 3 then r:GetScript("OnEnter")(r); return GameTooltip._lines or {} end end').values()]
check("hovering one: the same number", "Step 3 of 5 of its chain" in tip and "Quest 112" in tip[1], tip)
check("its chips: which step each of you needs first", [c[1:] for c in chips_say(2)] == [["The Wreck, step 1"], [], ["The Wreck, step 1"]], chips_say(2))
do('S.snaps["%s"].completed[110] = true; S.snaps["%s"].log[111] = { title = "The Wreck", complete = false, objs = {} }; S.snaps["%s"].seq = 30; S.UI_Update()' % (YSO, YSO, YSO))
check("how far a partner is with one of them", [m[2] for _, _, m in wreck()] == ["log", "-", "-"], wreck())
do('QuestiesBestiesDB.opts.size = { 380, 700 }; S.UI_Update(); S.UI_Update()'); check("a narrow window: the number stays", [s.replace("step ", "") for _, s, _ in wreck()] == ["2 of 5", "3 of 5", "4 of 5"], wreck())
do('QuestiesBestiesDB.opts.size = nil; S.UI_Update(); S.UI_Update()')

P.L.execute(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "audit.lua"), encoding="utf-8").read())
# --- the whole first name is on every chip, whatever the size of the letters; a long nickname too
def names(where, show):
    bad, seen = [], 0
    for scale in (.86, .93, 1, 1.07, 1.13, 1.25, 1.4):
        P.L.execute("FONT_SCALE = %s" % scale); do(show); sim.pump(2); out, n = do("return CUT_NAMES()"); seen += n; bad += ["%s: %s" % (scale, x) for x in out.values()]
    P.L.execute("FONT_SCALE = 1"); do(show); check("whole names on the chips " + where, seen > 10 and not bad, (seen, bad[:4]))
do('S.SetNickname("%s", "Wolfwhisperer")' % YSO)
for w in (380, 580, 920): names("on the Catch-up tab, %d wide" % w, "QuestiesBestiesDB.opts.size = { %d, 700 }; S.UI_Update(); S.UI_Update()" % w)
do('S.SetNickname("%s", nil); QuestiesBestiesDB.opts.size = nil; S.UI_Update()' % YSO)

# --- a circle in the data never hangs
do('''QUESTIE_Q[80] = { name = "Round", zoneOrSort = 500, requiredLevel = 30, questLevel = 36, preQuestSingle = { 81 }, startedBy = { { 10 } }, finishedBy = { { 10 } } }
QUESTIE_Q[81] = { name = "And Round", zoneOrSort = 500, requiredLevel = 30, questLevel = 36, preQuestSingle = { 80 }, startedBy = { { 10 } }, finishedBy = { { 10 } } }''')
check("quests that need each other: both once", sorted(str(s.name) for k, s in do('return S.CatchupChain(nil, 80)').items() if k != "at") == ["And Round", "Round"])
print("ALL OK" if ok else "SOME FAILED")
