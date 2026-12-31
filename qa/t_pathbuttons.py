# The button in front of every line on the Catch-up tab: a path for that stop or that quest only. And Start path above the list.
# The test world is t_catchupall's: Riverglades (1500), Riverpaw Hollow (1600) and Stranglethorn Vale (1434).
exec(open("t_catchupall.py", encoding="utf-8").read().split("# ---- one path through every zone")[0])
import random, re
clean = lambda t: re.sub(r"\|c\w{8}|\|r|\|T.-\|t ?", "", str(t or ""))
ROWS = '''local out = {}
for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() then
    local go, tip = "", ""
    if r.go:IsShown() then go = r.go.icon:GetAtlas() or "?"; r.go:GetScript("OnEnter")(r.go); for _, l in ipairs(GameTooltip._lines or {}) do tip = tip .. tostring(type(l) == "table" and l[1] or l) .. "|" end; r.go:GetScript("OnLeave")(r.go) end
    out[#out + 1] = { r.text:GetText() or "", go, tip, r.go:IsShown() and r.go.icon:GetLeft() or -1, r.go:GetRight() or 0, r.info:IsShown() and r.info:GetLeft() or r.text:GetLeft(), r.it and r.it.qid or 0 }
end end
return out'''
def tab(g): g.do('S.UI_Toggle(true); S.UI_Tab("catchup"); S.UI_Update()'); g.wait(); g.do('S.UI_Update()')
def rows(g): return [dict(text=clean(r[1]), go={ "common-dropdown-icon-play": "go", "common-dropdown-icon-stop": "stop" }.get(str(r[2]), str(r[2])), tip=clean(r[3]), x=r[4], ends=r[5], next=r[6], qid=int(r[7])) for r in g.do(ROWS).values()]
def row(g, text): return next((r for r in rows(g) if text in r["text"]), None)
def go(g, text): return (row(g, text) or {}).get("go")
def press(g, text):
    done = g.do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.go:IsShown() and (r.text:GetText() or ""):find("%s", 1, true) then r.go:Click() return true end end' % text); g.wait(); g.went = g.do("return S.UI_CurrentTab()"); tab(g); return bool(done)   # went: the tab the click left you on
def fold(g, text): g.do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and (r.text:GetText() or ""):find("%s", 1, true) then r.fold:Click() return end end' % text); g.do('S.UI_Update()')
def openall(g): g.do('local p = S.UI_Page("catchup"); for _, l in ipairs(S.CatchupPlan(S.CatchupWho(), "all").legs or {}) do for i = 1, 4 do p.unfolded[l.map .. ":" .. i] = true end end; p.unfolded.locked = true; p.unfolded.level = true; p.unfolded.other = true; S.UI_Update()')
label = lambda g: g.do('return S.catchupLabel')
on = lambda g: [r["text"] for r in rows(g) if r["go"] == "stop"]
top = lambda g: g.do('local b = S.UI_Page("catchup").start; return b:IsShown() and b:GetText() or nil')
maps = lambda g: { int(s.map) for s in g.do("return S.steps").values() if s.map }
quests = lambda g: [q for _, q in g.steps()]

# --- every line has one, in the same spot
g = Game(Q, bran); tab(g); openall(g); r = rows(g)
check("every zone and quest you can start has a button", all(x["go"] == "go" for x in r if "Needs another" not in x["text"] and x["text"][:2] not in ("2.", "3.")), [(x["text"], x["go"]) for x in r])
check("a heading has none", go(g, "Needs another") == "", go(g, "Needs another"))
left = lambda kind: { x["x"] for x in r if x["go"] and bool(x["qid"]) == kind }
check("a zone's in one spot, a quest's under its name, clear of what's behind them", len(left(False)) == 1 and len(left(True)) == 1 and min(left(True)) - min(left(False)) == 20 and all(x["ends"] <= x["next"] for x in r), r)
check("the tooltips say what they do", "Start path|The quests listed here that you can do now, in Riverglades." in row(g, "1.  ")["tip"] and "Takes you to this quest." in row(g, "Loner Here")["tip"], (row(g, "1.  "), row(g, "Loner Here")))

# --- a zone
g.chat(); check("a click on a zone's button", press(g, "1.  ")); said = " ".join(clean(c) for c in g.chat())
check("only that zone's steps", quests(g) and set(quests(g)) == { 51, 54 } and maps(g) == { 1500 } and ("turnin", 51) not in g.steps(), g.steps())
check("it says so, and takes you to the Path tab", "in Riverglades" in label(g) and re.search(r"Catch-up path: \d+ steps in Riverglades", said) and g.went == "path", (label(g), said, g.went))
check("back on Catch-up, what was open still is", [x["text"] for x in rows(g)] == [x["text"] for x in r], ([x["text"] for x in r], [x["text"] for x in rows(g)]))
check("its button is a stop button now, the only one", on(g) == [row(g, "1.  ")["text"]], on(g))
check("Start path is still there for all zones", top(g) == "Start path for all zones", top(g))
press(g, "Loner Far"); check("another line's button switches to that", set(quests(g)) == { 55 } and g.went == "path" and on(g) == ["Loner Far"] and label(g).endswith(": Loner Far"), (g.steps(), on(g), label(g)))
check("the stop button's tooltip", row(g, "Loner Far")["tip"].startswith("Stop path"), row(g, "Loner Far"))
press(g, "Loner Far"); check("the stop button ends the path, and you stay on the tab", g.went == "catchup" and g.steps() == [] and label(g) is None and on(g) == [] and go(g, "Loner Far") == "go", (g.steps(), label(g)))

g.chat(); g.do('S.UI_Page("catchup").planRows[1].SetGo({ quests = { 1 }, name = "Not There" }); S.UI_Page("catchup").planRows[1].go:Click()'); said = " ".join(clean(c) for c in g.chat())
check("one that can't start leaves you where you are, and says why", g.do("return S.UI_CurrentTab()") == "catchup" and g.steps() == [] and "You can't do Not There yet." in said, (g.steps(), said)); tab(g)

# --- a quest with others before it
g.chat(); press(g, "Needs What He Skipped"); said = " ".join(clean(c) for c in g.chat())
check("a quest that needs one your friend skipped: that one first", [q for q in dict.fromkeys(quests(g))] == [99, 56] and "with 1 quest you need first" in said, (g.steps(), said))
g = Game(Q, bran); tab(g); openall(g); fold(g, "Chain One"); r = rows(g)
x = lambda n: next(y["x"] for y in r if n in y["text"]); check("and are in further than the quest they're under", x("Chain Two") - x("Chain One") == 20, r)
check("the steps of an open chain have one too", all(go(g, n) == "go" for n in ("Chain Two", "Chain Three")), [(x["text"], x["go"]) for x in r])
press(g, "Chain Three"); check("a later step of a chain: what comes before it, then that quest", [q for q in dict.fromkeys(quests(g))] == [51, 52, 53] and g.early()[0] == [] and g.steps()[-1][1] == 53, g.steps())
check("its tooltip says so", "by way of the ones you need first" in (press(g, "Chain Three"), row(g, "Chain Three"))[1]["tip"], row(g, "Chain Three"))
press(g, "Chain Two"); check("no further than the one you asked for", 53 not in quests(g), g.steps())

# --- it goes on as you do them, through a /reload, and ends
def reload(g): g.do('S.catchupLabel = nil; S.SetLegs({}); S.CatchupRestore()'); g.wait()
g = Game(Q, bran); tab(g); openall(g); fold(g, "Chain One"); press(g, "Chain Two"); g.take(51); check("picked up: on to the next step", g.now()[1] == 51 and g.now()[0] != "pickup", g.now())
reload(g); check("after a /reload it's the same path, from where you are", [q for q in dict.fromkeys(quests(g))] == [51, 52] and ("pickup", 51) not in g.steps() and label(g).endswith(": Chain Two"), (g.steps(), label(g)))
g.turnin(51); g.take(52); g.chat(); g.turnin(52); said = " ".join(clean(c) for c in g.chat())
check("the quest is done: the path is, too", g.now() is None and "Path complete" in said and "Next zone" not in said, (g.now(), said))
tab(g); check("no stop button is left, and Start path is back", on(g) == [] and top(g) == "Start path for all zones", (on(g), top(g)))
g = Game(Q, bran); tab(g); press(g, "1.  "); before = g.steps(); reload(g); check("a zone's path after a /reload", g.steps() == before and maps(g) == { 1500 }, (before, g.steps()))
g.chat(); g.take(54); g.turnin(54); g.take(51); g.chat(); said = " ".join(clean(c) for c in (g.turnin(51), g.chat())[1])
check("a zone done: it says where there's more", g.now() is None and "Next zone: Riverpaw Hollow, 1 quest you can do now" in " ".join(clean(c) for c in [g.do("return (S.CatchupNext())")]), (g.now(), said, g.do("return (S.CatchupNext())")))

# --- no button where there's nothing to start
B = dict(Q); B[57] = dict(name="Too High", req=60); B[58] = dict(name="After Too High", single=[57]); B[59] = dict(name="After Two", single=[58, 54])
g = Game(B, bran + [57, 58, 59]); tab(g); openall(g)
check("not on a quest above your level, or behind one", go(g, "Too High") == "" and go(g, "After Too High") in ("", None), [(x["text"], x["go"]) for x in rows(g)])
check("one with a way around it: that way", set(int(q) for q in g.do('return S.CatchupFirst("%s", 59)' % BRAN).values()) == { 54 })
check("nor on one you've done, or one that isn't there", g.do('return S.CatchupFirst("%s", 1)' % BRAN) is None)
g.do("S.HideQuest(54, true); S.UI_Page(\"catchup\").unfolded.hidden = true; S.UI_Update()"); g.wait(); g.do("S.UI_Update()"); check("nor on a hidden one", go(g, "Loner Here") == "", go(g, "Loner Here"))
g = Game(Q, bran); tab(g); openall(g); press(g, "Loner Here"); g.do("S.HideQuest(54, true)"); g.wait(); check("hiding the quest you're on the way to ends the path", g.steps() == [] and label(g) is None, (g.steps(), label(g)))
g = Game({ 51: Q[51], 52: Q[52] }, [51, 52]); tab(g); openall(g); s = [x for x in rows(g) if re.match(r"\d\.", x["text"])]
check("a stop that only has something once you've been to another has none", [x["go"] for x in s] == ["go", ""], s)

# --- Start path above the list
g = Game(Q, bran); tab(g); g.do('S.UI_Page("catchup").start:Click()'); g.wait(); tab(g)
check("Start path takes all zones", len(g.legs()) == 4 and top(g) == "Stop path" and on(g) == [], (g.legs(), top(g), on(g)))
press(g, "1.  "); check("a zone's button during it: only that zone", maps(g) == { 1500 } and top(g) == "Start path for all zones" and len(on(g)) == 1, (maps(g), top(g), on(g)))
g.do('S.UI_Page("catchup").start:Click()'); g.wait(); tab(g); g.do('S.UI_Page("catchup").start:Click()'); check("Stop path ends it", g.steps() == [] and label(g) is None)
g = Game(Q, bran); g.start(zone=HERE); tab(g); check("a path from the game's map has its stop button here", len(on(g)) == 1 and on(g)[0].startswith("1.  Riverglades"), on(g))
FIT = '''local p = S.UI_Page("catchup"); local s, b, m = p.summary, p.start, p.mine
local right = m.text:GetRight()
return b:GetLeft() >= s:GetLeft() + s:GetStringWidth() and b:GetRight() <= p:GetRight() + 1 and right <= p:GetRight() + 1 and (b:GetRight() <= m:GetLeft() or b:GetBottom() >= m:GetTop() - 2) and p.plan:GetTop() <= math.min(b:GetBottom(), m:GetBottom()) + 4'''
for w in (380, 460, 520, 620, 920, 1300):
    g.do('QuestiesBestiesDB.opts.size = { %d, 640 }; S.UI_Update(); S.UI_Update()' % w); check("the line above the list fits, %d wide" % w, g.do(FIT), g.do('local p = S.UI_Page("catchup"); return ("%s %s %s %s %s"):format(p.summary:GetRight(), p.start:GetLeft(), p.start:GetRight(), p.mine:GetLeft(), p:GetRight())'))
check("no errors", g.P.errors() == 0)

# --- any set of chains: a quest's path is possible and ends there; a stop's path stays there
random.seed(8); bad, errors, tried = [], 0, 0
for n in range(24):
    W = {}
    for q in range(100, 100 + random.randint(4, 12)):
        W[q] = dict(name="Quest %d" % q, zone=random.choice((HERE, THERE, FAR)), giver=random.choice((10, 11, 12, 13)), ender=random.choice((10, 11, 12, 13)))
        if q > 100 and random.random() < .55: W[q]["single"] = random.sample(range(100, q), min(q - 100, random.choice((1, 1, 2))))
    g = Game(W, list(W), order=random.choice(("route", "theirs"))); tab(g)
    for q in W:
        first = g.do('return S.CatchupFirst("%s", %d) ~= nil' % (BRAN, q)); g.do('S.CatchupGo("%s", { quests = { %d }, name = "x" })' % (BRAN, q)); s = g.steps(); tried += 1
        if not first or g.early()[0] or not s or s[-1] not in (("turnin", q), ("deliver", q)): bad.append(("quest", n, q, s))
    g.do("S.StopFollowing()"); g.wait(); legs = g.do('local out = {}; for _, l in ipairs(S.CatchupPlan("%s", "all").legs or {}) do local ids, n = {}, 0; for _, i in ipairs(l.quests) do ids[#ids + 1] = i.qid end; out[#out + 1] = { l.map, table.concat(ids, ", "), #l.steps, S.CatchupCanBegin(l) } end return out' % BRAN)
    for l in legs.values():
        began = g.do('return S.CatchupGo("%s", { quests = { %s }, map = %d, name = "x" })' % (BRAN, l[2], int(l[1]))); s = g.steps(); tried += 1
        if l[4] and not began or began and maps(g) != { int(l[1]) }: bad.append(("stop", n, dict(l), began, s))
        g.do("S.StopFollowing()")
    errors += g.P.errors()
check("%d paths in random sets of chains" % tried, not bad and errors == 0, bad[:3])
print("ALL OK" if ok else "SOME FAILED")
